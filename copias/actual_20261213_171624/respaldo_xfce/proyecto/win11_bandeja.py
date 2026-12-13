"""Abre o pliega la bandeja auxiliar junto al botón de la barra."""

import argparse
import ctypes
import os
import re
import subprocess
import time

import gi

gi.require_version("Gdk", "3.0")
gi.require_version("GdkX11", "3.0")
from gi.repository import Gdk, GdkX11, Gio, GLib

PANEL = "xfce4-panel"
OVERFLOW = "/panels/panel-2"
AUTOHIDE = f"{OVERFLOW}/autohide-behavior"
POSITION = f"{OVERFLOW}/position"
# Marca del último cierre: si la flecha se pulsa justo después de que la bandeja
# se cerrara por ese mismo clic, no se vuelve a abrir (abrir/cerrar como en Windows 11).
CIERRE = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "win11-bandeja-cerrada")
PANEL_WINDOWS = re.compile(
    r'^\s*(0x[0-9a-f]+) "xfce4-panel":.*? (\d+)x(\d+)[+-]\d+[+-]\d+'
    r'\s+([+-]\d+)([+-]\d+)\s*$',
    re.MULTILINE,
)


def x11_library():
    x11 = ctypes.CDLL("libX11.so.6")
    x11.XOpenDisplay.argtypes = [ctypes.c_char_p]
    x11.XOpenDisplay.restype = ctypes.c_void_p
    x11.XCloseDisplay.argtypes = [ctypes.c_void_p]
    return x11


def hide_trigger(display, position):
    coordinates = re.fullmatch(r"p=0;x=(-?\d+);y=(-?\d+)", position)
    if coordinates is None or not isinstance(display, GdkX11.X11Display):
        return
    x, y = map(int, coordinates.groups())
    # XFCE crea una franja de activación al terminar de plegar el panel.
    for _ in range(18):
        tree = subprocess.check_output(["xwininfo", "-root", "-tree"], text=True)
        for xid, width, height, left, top in PANEL_WINDOWS.findall(tree):
            width, height, left, top = map(int, (width, height, left, top))
            if width < 10 or not 1 <= height <= 5:
                continue
            if abs(y - (top + height // 2)) > 3 or abs(x - (left + width // 2)) > width:
                continue
            x11 = x11_library()
            x11.XUnmapWindow.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
            connection = x11.XOpenDisplay(display.get_name().encode())
            if connection:
                x11.XUnmapWindow(connection, int(xid, 16))
                x11.XCloseDisplay(connection)
                return
        time.sleep(0.1)


class EventMask(ctypes.Structure):
    _fields_ = [
        ("deviceid", ctypes.c_int),
        ("mask_len", ctypes.c_int),
        ("mask", ctypes.POINTER(ctypes.c_ubyte)),
    ]


class GenericEventCookie(ctypes.Structure):
    _fields_ = [
        ("type", ctypes.c_int),
        ("serial", ctypes.c_ulong),
        ("send_event", ctypes.c_int),
        ("display", ctypes.c_void_p),
        ("extension", ctypes.c_int),
        ("evtype", ctypes.c_int),
        ("cookie", ctypes.c_uint),
        ("data", ctypes.c_void_p),
    ]


class RawEventHeader(ctypes.Structure):
    _fields_ = GenericEventCookie._fields_[:6] + [
        ("time", ctypes.c_ulong),
        ("deviceid", ctypes.c_int),
        ("sourceid", ctypes.c_int),
        ("detail", ctypes.c_int),
    ]


class XEvent(ctypes.Union):
    _fields_ = [("cookie", GenericEventCookie), ("pad", ctypes.c_long * 24)]


class X11Input:
    """Escucha clics y comprueba Esc únicamente mientras la bandeja está abierta."""

    KEY_PRESS = 13
    BUTTON_PRESS = 15
    GENERIC_EVENT = 35
    ALL_MASTER_DEVICES = 1

    def __init__(self, display):
        self.x11 = x11_library()
        self.xi = ctypes.CDLL("libXi.so.6")
        pointer, integer, ulong = ctypes.c_void_p, ctypes.c_int, ctypes.c_ulong
        self.x11.XDefaultRootWindow.argtypes = [pointer]
        self.x11.XDefaultRootWindow.restype = ulong
        self.x11.XConnectionNumber.argtypes = [pointer]
        self.x11.XConnectionNumber.restype = integer
        self.x11.XQueryPointer.argtypes = [
            pointer, ulong, ctypes.POINTER(ulong), ctypes.POINTER(ulong),
            *([ctypes.POINTER(integer)] * 4), ctypes.POINTER(ctypes.c_uint),
        ]
        self.x11.XQueryPointer.restype = integer
        self.x11.XQueryExtension.argtypes = [
            pointer, ctypes.c_char_p, *([ctypes.POINTER(integer)] * 3),
        ]
        self.x11.XQueryExtension.restype = integer
        self.x11.XPending.argtypes = [pointer]
        self.x11.XNextEvent.argtypes = [pointer, ctypes.POINTER(XEvent)]
        self.x11.XGetEventData.argtypes = [pointer, ctypes.POINTER(GenericEventCookie)]
        self.x11.XGetEventData.restype = integer
        self.x11.XFreeEventData.argtypes = [pointer, ctypes.POINTER(GenericEventCookie)]
        self.x11.XStringToKeysym.argtypes = [ctypes.c_char_p]
        self.x11.XStringToKeysym.restype = ulong
        self.x11.XKeysymToKeycode.argtypes = [pointer, ulong]
        self.x11.XKeysymToKeycode.restype = ctypes.c_ubyte
        self.x11.XSync.argtypes = [pointer, integer]
        self.xi.XIQueryVersion.argtypes = [pointer, ctypes.POINTER(integer), ctypes.POINTER(integer)]
        self.xi.XISelectEvents.argtypes = [pointer, ulong, ctypes.POINTER(EventMask), integer]
        self.connection = self.x11.XOpenDisplay(display.get_name().encode())
        if not self.connection:
            raise RuntimeError("No se pudo conectar con X11.")
        self.opcode = integer()
        major, minor = integer(2), integer(1)
        if not self.x11.XQueryExtension(
            self.connection, b"XInputExtension", ctypes.byref(self.opcode),
            ctypes.byref(integer()), ctypes.byref(integer()),
        ) or self.xi.XIQueryVersion(self.connection, ctypes.byref(major), ctypes.byref(minor)):
            self.close()
            raise RuntimeError("XInput2 no está disponible.")
        bits = (ctypes.c_ubyte * 2)()
        for event in (self.KEY_PRESS, self.BUTTON_PRESS):
            bits[event // 8] |= 1 << (event % 8)
        mask = EventMask(self.ALL_MASTER_DEVICES, len(bits), bits)
        self.root = self.x11.XDefaultRootWindow(self.connection)
        if self.xi.XISelectEvents(self.connection, self.root, ctypes.byref(mask), 1):
            self.close()
            raise RuntimeError("No se pudo activar el cierre por clic y Esc.")
        self.x11.XSync(self.connection, 0)
        self.fd = self.x11.XConnectionNumber(self.connection)
        self.escape = self.x11.XKeysymToKeycode(
            self.connection, self.x11.XStringToKeysym(b"Escape"),
        )

    def events(self):
        event = XEvent()
        while self.x11.XPending(self.connection):
            self.x11.XNextEvent(self.connection, ctypes.byref(event))
            cookie = event.cookie
            if cookie.type != self.GENERIC_EVENT or cookie.extension != self.opcode.value:
                continue
            if not self.x11.XGetEventData(self.connection, ctypes.byref(cookie)):
                continue
            try:
                detail = ctypes.cast(cookie.data, ctypes.POINTER(RawEventHeader)).contents.detail
                if cookie.evtype == self.KEY_PRESS and detail == self.escape:
                    yield "escape"
                elif cookie.evtype == self.BUTTON_PRESS and detail in (1, 2, 3):
                    yield "click"
            finally:
                self.x11.XFreeEventData(self.connection, ctypes.byref(cookie))

    def position(self):
        root, child = ctypes.c_ulong(), ctypes.c_ulong()
        x, y, child_x, child_y = (ctypes.c_int() for _ in range(4))
        mask = ctypes.c_uint()
        self.x11.XQueryPointer(
            self.connection, self.root, ctypes.byref(root), ctypes.byref(child),
            ctypes.byref(x), ctypes.byref(y), ctypes.byref(child_x), ctypes.byref(child_y),
            ctypes.byref(mask),
        )
        return x.value, y.value

    def close(self):
        self.x11.XCloseDisplay(self.connection)


def pointer_in_tray(x, y, anchor_x, anchor_y):
    tree = subprocess.check_output(["xwininfo", "-root", "-tree"], text=True)
    for _, width, height, left, top in PANEL_WINDOWS.findall(tree):
        width, height, left, top = map(int, (width, height, left, top))
        if not 37 <= height <= 55 or abs(top + height // 2 - anchor_y) > 4:
            continue
        if left <= anchor_x <= left + width and left <= x < left + width and top <= y < top + height:
            return True
    return False


def wait_for_dismissal(proxy, watcher, anchor_x, anchor_y, taskbar_top):
    loop = GLib.MainLoop()
    timeout = None
    close_requested = False

    def close():
        nonlocal close_requested, timeout
        timeout = None
        close_requested = True
        loop.quit()
        return GLib.SOURCE_REMOVE

    def received(_source, condition):
        nonlocal timeout
        events = ("escape",) if condition & (GLib.IO_HUP | GLib.IO_ERR) else watcher.events()
        for event in events:
            if event == "escape":
                if timeout is not None:
                    GLib.source_remove(timeout)
                close()
                break
            pointer_x, pointer_y = watcher.position()
            if pointer_in_tray(pointer_x, pointer_y, anchor_x, anchor_y):
                continue
            if timeout is None:
                # Da tiempo al lanzador de la flecha para procesar su segundo clic.
                delay = 60
                timeout = GLib.timeout_add(delay, close)
        return GLib.SOURCE_CONTINUE

    def changed(_proxy, _sender, name, parameters):
        if name == "PropertyChanged" and parameters.unpack()[:2] == (PANEL, AUTOHIDE):
            if parameters.unpack()[2] != 0:
                loop.quit()

    subscription = proxy.connect("g-signal", changed)
    source = GLib.io_add_watch(watcher.fd, GLib.PRIORITY_DEFAULT,
                               GLib.IO_IN | GLib.IO_HUP | GLib.IO_ERR, received)
    try:
        loop.run()
    finally:
        proxy.disconnect(subscription)
        GLib.source_remove(source)
        if timeout is not None:
            GLib.source_remove(timeout)
    return close_requested


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--hide", action="store_true", help="pliega la bandeja al iniciar sesión")
    options = parser.parse_args()
    proxy = Gio.DBusProxy.new_for_bus_sync(
        Gio.BusType.SESSION, Gio.DBusProxyFlags.DO_NOT_LOAD_PROPERTIES, None,
        "org.xfce.Xfconf", "/org/xfce/Xfconf", "org.xfce.Xfconf", None,
    )

    def set_property(key, value):
        proxy.call_sync(
            "SetProperty", GLib.Variant("(ssv)", (PANEL, key, value)),
            Gio.DBusCallFlags.NONE, 2000, None,
        )

    def get_property(key):
        value, = proxy.call_sync(
            "GetProperty", GLib.Variant("(ss)", (PANEL, key)), Gio.DBusCallFlags.NONE, 2000, None,
        ).unpack()
        return value

    display = Gdk.Display.get_default()
    if display is None:
        parser.exit(1, "La bandeja requiere una sesión gráfica.\n")
    state = get_property(AUTOHIDE)
    try:
        if not options.hide and state != 0 and time.time() - os.path.getmtime(CIERRE) < 1.5:
            return
    except OSError:
        pass
    if options.hide or state == 0:
        if state != 2:
            set_property(AUTOHIDE, GLib.Variant("u", 2))
        hide_trigger(display, get_property(POSITION))
        return
    pointer = display.get_default_seat().get_pointer()
    _, x, y = pointer.get_position()
    work = display.get_monitor_at_point(x, y).get_workarea()
    taskbar_top = work.y + work.height
    # Centro vertical del panel auxiliar (40 px) y ocho píxeles libres sobre la barra.
    tray_y = taskbar_top - 28
    position = f"p=0;x={x};y={tray_y}"
    watcher = X11Input(display)
    try:
        set_property(POSITION, GLib.Variant("s", position))
        set_property(AUTOHIDE, GLib.Variant("u", 0))
        if wait_for_dismissal(proxy, watcher, x, tray_y, taskbar_top):
            if get_property(AUTOHIDE) == 0 and get_property(POSITION) == position:
                px, py = watcher.position()
                if py >= taskbar_top and abs(px - x) <= 24:
                    with open(CIERRE, "w"):
                        pass
                set_property(AUTOHIDE, GLib.Variant("u", 2))
                hide_trigger(display, position)
    finally:
        watcher.close()


if __name__ == "__main__":
    main()
