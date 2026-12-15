"""Botones de Inicio y aplicaciones sobre el centro libre del panel de XFCE."""

import os
from pathlib import Path
from tempfile import NamedTemporaryFile
from typing import NamedTuple

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("GdkX11", "3.0")
gi.require_version("Wnck", "3.0")
from gi.repository import Gdk, GdkX11, Gio, GLib, Gtk, Pango, Wnck

BUTTON_WIDTH = 44
APP_ICON_SIZE = 24
MENU_ICON_SIZE = 16
HEIGHT = 48
TRAY_WIDTH = 242
EDGE_MARGIN = 8
REFRESH = "genmon-46:refresh:bool:true"
CONFIG = Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config"))
PINS = Path(__file__).resolve().parent / "barra-anclados"
WINDOW_TYPES = {Wnck.WindowType.NORMAL, Wnck.WindowType.DIALOG}
BUS = "org.xfce.Win11Bar"
BUS_PATH = "/org/xfce/Win11Bar"
PIN_ID = "X-Xfce-Win11-DesktopId"
PIN_ORDER = "X-Xfce-Win11-PinOrder"
SHARED_EXECUTABLES = {"env", "exo-open", "flatpak", "sh", "bash", "python", "python3", "wine"}
SHORTCUTS = Gio.DBusNodeInfo.new_for_xml(
    f'<node><interface name="{BUS}">'
    '<method name="Shortcut"><arg type="s" direction="in"/></method>'
    '<method name="CopyPaths"><arg type="as" direction="in"/></method>'
    '</interface></node>'
).interfaces[0]

CSS = b"""
#barra-aplicaciones {
    background-color: #f0f4fa;
    border-top: 1px solid #d2dbe8;
}
#barra-aplicaciones button {
    min-width: 0;
    min-height: 34px;
    padding: 0;
    margin: 4px 2px;
    border: 0;
    border-radius: 8px;
    background: transparent;
    box-shadow: none;
    color: #213044;
    transition: none;
}
#barra-aplicaciones button:hover { background-color: #e0e8f5; }
#barra-aplicaciones button.abierta {
    background-image: linear-gradient(#8a98ac, #8a98ac);
    background-size: 6px 3px;
    background-position: center bottom;
    background-repeat: no-repeat;
}
#barra-aplicaciones button.actual {
    background-color: #e3ebf7;
    background-image: linear-gradient(#0067c0, #0067c0);
    background-size: 16px 3px;
}
"""


class Rectangle(NamedTuple):
    x: int
    y: int
    width: int
    height: int

    @property
    def right(self):
        return self.x + self.width

    @property
    def bottom(self):
        return self.y + self.height


def panel_on_monitor(monitors, panels, primary):
    """Match the main horizontal XFCE dock to the monitor it actually occupies."""
    best = None
    highest = (0, 0, False)
    for panel in panels:
        if panel.width <= panel.height:
            continue
        for index, monitor in enumerate(monitors):
            width = min(panel.right, monitor.right) - max(panel.x, monitor.x)
            height = min(panel.bottom, monitor.bottom) - max(panel.y, monitor.y)
            # The taskbar spans its monitor. Ignore the small floating tray.
            if height <= 0 or width * 4 < monitor.width * 3:
                continue
            score = (panel.width, width * height, index == primary)
            if score > highest:
                highest = score
                best = index, panel
    return best


def fit_buttons(monitor, panel, count):
    """Fit Start, visible apps and overflow around the exact monitor midpoint."""
    center = monitor.x + monitor.right
    left = max(monitor.x + EDGE_MARGIN, panel.x)
    tray_edge = panel.right - TRAY_WIDTH
    right = min(monitor.right - EDGE_MARGIN, tray_edge)
    slots = min(center - 2 * left, 2 * right - center) // BUTTON_WIDTH
    top = panel.y + max(0, (panel.height - HEIGHT) // 2)
    if slots < min(2, count + 1):
        # On very narrow screens move the group inward instead of covering the tray.
        slots = max(2, (monitor.width - 2 * EDGE_MARGIN) // BUTTON_WIDTH)
        if panel.y + panel.bottom >= monitor.y + monitor.bottom:
            top = max(monitor.y, panel.y - HEIGHT)
        else:
            top = min(monitor.bottom - HEIGHT, panel.bottom)
    shown = count if count + 1 <= slots else slots - 2
    return shown, top


def window_key(window):
    return (window.get_class_group_name() or window.get_class_instance_name() or
            str(window.get_application().get_xid() if window.get_application() else
                window.get_xid())).casefold()


def application_keys(info):
    desktop = (info.get_id() or "").removesuffix(".desktop").casefold()
    wm_class = (info.get_startup_wm_class() or "").casefold()
    executable = Path(info.get_executable() or "").name.casefold()
    if executable in SHARED_EXECUTABLES:
        executable = ""
    return tuple(dict.fromkeys(key for key in (wm_class, desktop, executable) if key))


def refresh_tray():
    Gio.Subprocess.new(["xfce4-panel", "--plugin-event=" + REFRESH], Gio.SubprocessFlags.NONE)


def browser_classes():
    for path in (CONFIG / "xfce4/helpers.rc", Path("/etc/xdg/xfce4/helpers.rc")):
        if not path.is_file():
            continue
        helper = next((line.split("=", 1)[1].strip() for line in path.read_text().splitlines()
                       if line.startswith("WebBrowser=")), "")
        if helper and helper != "debian-sensible-browser":
            return {helper.casefold(), helper.casefold().removesuffix("-browser")}
        if helper:
            break
    browser = Path("/etc/alternatives/x-www-browser")
    name = browser.resolve().name.casefold() if browser.exists() else "firefox"
    if name.startswith("firefox"):
        return {"firefox", "firefox-esr", "navigator"}
    return {name, name.removesuffix("-browser")}


class Barra(Gtk.Window):
    def __init__(self, toggle_start):
        super().__init__(title="Aplicaciones de XFCE")
        self.set_name("barra-aplicaciones")
        self.set_decorated(False)
        self.set_resizable(False)
        self.set_accept_focus(False)
        self.set_focus_on_map(False)
        self.set_type_hint(Gdk.WindowTypeHint.DOCK)
        self.set_skip_taskbar_hint(True)
        self.set_skip_pager_hint(True)
        self.set_keep_above(True)
        self.stick()
        self.surface = Gtk.EventBox(visible_window=False)
        self.surface.add_events(Gdk.EventMask.BUTTON_PRESS_MASK)
        self.surface.connect("button-press-event", self.taskbar_context_menu)
        self.layout = Gtk.Fixed()
        self.surface.add(self.layout)
        self.add(self.surface)
        self.box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL)
        self.layout.put(self.box, 0, 0)
        self.start = self.button("Inicio", Gtk.Image.new_from_icon_name("start-here-symbolic",
                                                                        Gtk.IconSize.LARGE_TOOLBAR))
        self.start.connect("clicked", lambda _: toggle_start())
        self.start.connect("button-press-event", self.start_context_menu)
        self.box.pack_start(self.start, False, False, 0)
        self.provider = Gtk.CssProvider()
        self.provider.load_from_data(CSS)
        Gtk.StyleContext.add_provider_for_screen(
            self.get_screen(), self.provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        self.screen = Wnck.Screen.get_default()
        self.screen.force_update()
        self.windows = {}
        self.browser = browser_classes()
        self.load_pins()
        self.buttons = {}
        self.groups = {}
        self.visible_keys = ()
        self.pending_update = 0
        self.pending_tray = 0
        self.position = None
        self.panel_monitor = None
        self.quick_menu = None
        self.overflow = self.button("Más aplicaciones", Gtk.Image.new_from_icon_name(
            "view-more-symbolic", Gtk.IconSize.LARGE_TOOLBAR))
        self.overflow.connect("clicked", self.show_overflow)
        self.overflow.set_no_show_all(True)
        self.box.pack_end(self.overflow, False, False, 0)
        for signal in ("active-window-changed", "active-workspace-changed",
                       "window-stacking-changed", "showing-desktop-changed"):
            self.screen.connect(signal, self.queue_update)
        self.screen.connect("window-opened", self.window_opened)
        self.screen.connect("window-closed", self.window_closed)
        for window in self.screen.get_windows():
            self.window_opened(self.screen, window)
        self.get_screen().connect("monitors-changed", self.queue_update)
        self.get_screen().connect("size-changed", self.queue_update)
        self.connect("notify::scale-factor", self.queue_update)
        if PINS.is_dir():
            self.pin_files = Gio.File.new_for_path(str(PINS)).monitor_directory(
                Gio.FileMonitorFlags.NONE, None)
            self.pin_files.connect("changed", self.pins_changed)
        self.network = Gio.bus_watch_name(Gio.BusType.SYSTEM, "org.freedesktop.NetworkManager",
                                          Gio.BusNameWatcherFlags.NONE, self.network_available, None)
        self.connect("destroy", lambda _: Gio.bus_unwatch_name(self.network))
        self.bus_owner = Gio.bus_own_name(Gio.BusType.SESSION, BUS, Gio.BusNameOwnerFlags.NONE,
                                          self.register_shortcuts, None, None)
        self.connect("destroy", lambda _: Gio.bus_unown_name(self.bus_owner))
        self.queue_update()

    def register_shortcuts(self, connection, _name):
        connection.register_object(BUS_PATH, SHORTCUTS, self.shortcut_call, None, None)

    def shortcut_call(self, _conn, _sender, _path, _interface, method, parameters, reply):
        if method == "CopyPaths":
            paths, = parameters.unpack()
            if paths:
                clipboard = Gtk.Clipboard.get(Gdk.SELECTION_CLIPBOARD)
                clipboard.set_text("\n".join(paths), -1)
                clipboard.set_can_store(None)
                clipboard.store()
            reply.return_value(None)
            return
        command, = parameters.unpack()
        if command == "quick-links":
            self.quick_links()
        elif command in "123456789" and len(command) == 1:
            self.switch_to_pin(int(command) - 1)
        else:
            reply.return_dbus_error(BUS + ".InvalidShortcut", "Atajo desconocido")
            return
        reply.return_value(None)

    def network_available(self, connection, name, _owner):
        if not getattr(self, "network_subscription", 0):
            self.network_subscription = connection.signal_subscribe(
                name, "org.freedesktop.DBus.Properties", "PropertiesChanged",
                "/org/freedesktop/NetworkManager", "org.freedesktop.NetworkManager",
                Gio.DBusSignalFlags.NONE, self.network_changed)

    def network_changed(self, _conn, _sender, _path, _iface, _signal, parameters):
        _, changed, _ = parameters.unpack()
        if changed.keys() & {"State", "PrimaryConnection", "WirelessEnabled"} and not self.pending_tray:
            self.pending_tray = GLib.timeout_add(400, self.update_tray)

    def update_tray(self):
        self.pending_tray = 0
        refresh_tray()
        return GLib.SOURCE_REMOVE

    def button(self, name, image):
        button = Gtk.Button()
        button.set_can_focus(False)
        button.set_tooltip_text(name)
        button.get_accessible().set_name(name)
        button.set_size_request(BUTTON_WIDTH - 4, -1)
        image.set_size_request(APP_ICON_SIZE, APP_ICON_SIZE)
        image.set_halign(Gtk.Align.CENTER)
        image.set_valign(Gtk.Align.CENTER)
        image.set_pixel_size(APP_ICON_SIZE)
        button.set_image(image)
        return button

    def load_pins(self):
        self.pins = {}
        self.pin_keys = {}
        entries = []
        for path in PINS.glob("*.desktop"):
            info = Gio.DesktopAppInfo.new_from_filename(str(path))
            if not info:
                continue
            order = info.get_string(PIN_ORDER) or ""
            rank = int(order) if order.isdecimal() else {"thunar": 0, "browser": 1}.get(path.stem, 2)
            entries.append((rank, path.name, path.stem, info))
        self.last_pin_order = max((entry[0] for entry in entries), default=2)
        for _, _, key, info in sorted(entries):
            self.pins[key] = info
            for identity in application_keys(info):
                self.pin_keys.setdefault(identity, key)
            self.pin_keys.setdefault(key.casefold(), key)
        if "browser" in self.pins:
            for name in self.browser:
                self.pin_keys.setdefault(name, "browser")

    def pins_changed(self, *_args):
        self.load_pins()
        self.queue_update()

    def pin_for(self, info):
        desktop = info.get_id()
        for key, pin in self.pins.items():
            if pin.get_string(PIN_ID) == desktop:
                return key
        return next((self.pin_keys[identity] for identity in application_keys(info)
                     if identity in self.pin_keys), None)

    def change_pin(self, info, key=None, window_class=None):
        try:
            if key is not None:
                (PINS / (key + ".desktop")).unlink(missing_ok=True)
            else:
                desktop = info.get_id()
                if not desktop or Path(desktop).name != desktop or self.pin_for(info) is not None:
                    return
                data = GLib.KeyFile()
                flags = GLib.KeyFileFlags.KEEP_COMMENTS | GLib.KeyFileFlags.KEEP_TRANSLATIONS
                data.load_from_file(info.get_filename(), flags)
                group = "Desktop Entry"
                data.set_string(group, PIN_ID, desktop)
                data.set_string(group, PIN_ORDER, str(self.last_pin_order + 1))
                if window_class:
                    data.set_string(group, "StartupWMClass", window_class)
                PINS.mkdir(parents=True, exist_ok=True)
                with NamedTemporaryFile(mode="w", encoding="utf-8", dir=PINS, delete=False) as output:
                    pending = Path(output.name)
                    try:
                        output.write(data.to_data()[0])
                        output.flush()
                        pending.replace(PINS / desktop)
                    finally:
                        pending.unlink(missing_ok=True)
        except (OSError, GLib.Error) as error:
            print(f"No se pudo guardar el anclado: {error}", flush=True)
        self.pins_changed()

    def app_for_window(self, key):
        matches = []
        for app in Gio.AppInfo.get_all():
            if isinstance(app, Gio.DesktopAppInfo) and app.should_show():
                identities = application_keys(app)
                if key in identities:
                    matches.append((identities.index(key), app.get_id(), app))
        return min(matches, key=lambda match: match[:2])[2] if matches else None

    def window_opened(self, _screen, window):
        kind = window.get_window_type()
        if kind in WINDOW_TYPES:
            self.windows[window.get_xid()] = window
            window.connect("state-changed", self.queue_update)
            window.connect("workspace-changed", self.queue_update)
            window.connect("class-changed", self.queue_update)
            window.connect("icon-changed", self.queue_update)
        elif self.is_panel(window):
            window.connect("geometry-changed", self.queue_update)
        self.queue_update()

    def window_closed(self, _screen, window):
        self.windows.pop(window.get_xid(), None)
        self.queue_update()

    def queue_update(self, *_args):
        if not self.pending_update:
            self.pending_update = GLib.idle_add(self.update)

    @staticmethod
    def is_panel(window):
        return (window.get_window_type() == Wnck.WindowType.DOCK
                and (window.get_class_group_name() or "").casefold() == "xfce4-panel")

    def panel_geometry(self):
        display = self.get_display()
        monitors = [display.get_monitor(i) for i in range(display.get_n_monitors())]
        dimensions = []
        for monitor in monitors:
            area = monitor.get_geometry()
            dimensions.append(Rectangle(area.x, area.y, area.width, area.height))
        primary = display.get_primary_monitor()
        scale = primary.get_scale_factor() if primary else self.get_scale_factor()
        panels = [Rectangle(*(value // scale for value in window.get_geometry()))
                  for window in self.screen.get_windows() if self.is_panel(window)]
        primary_index = next((i for i, monitor in enumerate(monitors) if monitor == primary), 0)
        match = panel_on_monitor(dimensions, panels, primary_index)
        if match is None:
            self.panel_monitor = None
            return None
        index, panel = match
        self.panel_monitor = monitors[index]
        return dimensions[index], panel, scale

    def place(self, monitor, panel, top, button_count):
        width = BUTTON_WIDTH * button_count
        group_x = monitor.x + (monitor.width - width) // 2
        left, right = group_x, group_x + width
        if panel.y <= top < panel.bottom:
            left = min(left, max(monitor.x, panel.x))
            right = max(right, min(monitor.right, panel.right - TRAY_WIDTH))
        self.box.set_size_request(width, HEIGHT)
        self.surface.set_size_request(right - left, HEIGHT)
        self.layout.move(self.box, group_x - left, 0)
        position = (left, top)
        if self.position != position:
            self.position = position
            self.move(*position)

    def update(self):
        self.pending_update = 0
        target = self.panel_geometry()
        if target is None:
            self.hide()
            return GLib.SOURCE_REMOVE
        monitor, panel, scale = target
        workspace = self.screen.get_active_workspace()
        active = self.screen.get_active_window()
        if active and active.is_fullscreen():
            full = Rectangle(*(value // scale for value in active.get_geometry()))
            if (full.x < monitor.right and full.right > monitor.x
                    and full.y < monitor.bottom and full.bottom > monitor.y):
                self.hide()
                return GLib.SOURCE_REMOVE

        groups = {key: [] for key in self.pins}
        for window in self.windows.values():
            if window.is_skip_tasklist() or (workspace and not window.is_on_workspace(workspace)):
                continue
            window_class = window_key(window)
            key = self.pin_keys.get(window_class, window_class)
            groups.setdefault(key, []).append(window)
        self.groups = groups
        keys = tuple(groups)
        visible, top = fit_buttons(monitor, panel, len(keys))
        shown = keys[:visible]
        for key in self.visible_keys:
            if key not in shown:
                self.buttons.pop(key).destroy()
        for index, key in enumerate(shown, start=1):
            pin = self.pins.get(key)
            group = groups[key]
            name = pin.get_name() if pin else (group[0].get_class_group().get_name() or group[0].get_name())
            button = self.buttons.get(key)
            if button is None:
                button = self.button(name, Gtk.Image())
                button.connect("clicked", self.activate_group, key)
                button.connect("button-press-event", self.right_click, key)
                self.buttons[key] = button
                self.box.pack_start(button, False, False, 0)
                button.show_all()
            else:
                button.set_tooltip_text(name)
                button.get_accessible().set_name(name)
            self.box.reorder_child(button, index)
            image = button.get_image()
            if pin and pin.get_icon():
                image.set_from_gicon(pin.get_icon(), Gtk.IconSize.LARGE_TOOLBAR)
            elif group:
                pixbuf = group[0].get_icon()
                ratio = APP_ICON_SIZE / max(pixbuf.get_width(), pixbuf.get_height())
                image.set_from_pixbuf(pixbuf.scale_simple(max(1, round(pixbuf.get_width() * ratio)),
                                                         max(1, round(pixbuf.get_height() * ratio)), 2))
            image.set_pixel_size(APP_ICON_SIZE)
            context = button.get_style_context()
            for css, enabled in (("abierta", bool(group)), ("actual", active in group)):
                (context.add_class if enabled else context.remove_class)(css)
        self.visible_keys = shown
        self.start.show_all()
        self.overflow.set_visible(shown != keys)
        self.box.show()
        self.layout.show()
        self.surface.show()
        self.place(monitor, panel, top, 1 + len(shown) + (shown != keys))
        self.show()
        return GLib.SOURCE_REMOVE

    def launch(self, key):
        app = self.pins.get(key)
        if app:
            try:
                app.launch([], self.get_display().get_app_launch_context())
            except GLib.Error as error:
                print(f"No se pudo abrir {app.get_name()}: {error.message}", flush=True)

    def switch_to_pin(self, index):
        keys = tuple(self.pins)
        if index >= len(keys):
            return
        key = keys[index]
        current = self.screen.get_active_workspace()
        candidates = [window for window in reversed(self.screen.get_windows_stacked())
                      if window.get_xid() in self.windows and not window.is_skip_tasklist()
                      and self.pin_keys.get(window_key(window), window_key(window)) == key]
        target = next((window for window in candidates if current and window.is_on_workspace(current)),
                      candidates[0] if candidates else None)
        if target is None:
            self.launch(key)
        elif not target.is_active():
            stamp = GdkX11.x11_get_server_time(Gdk.get_default_root_window())
            workspace = target.get_workspace()
            if workspace and workspace != current:
                workspace.activate(stamp)
            target.activate(stamp)

    def activate_group(self, button, key):
        windows = self.groups.get(key, [])
        stamp = Gtk.get_current_event_time()
        if len(windows) > 1:
            self.window_menu(button, key)
        elif windows:
            window = windows[0]
            if window.is_active() and not window.is_minimized():
                window.minimize()
            else:
                window.activate(stamp)
        else:
            self.launch(key)

    def right_click(self, button, event, key):
        if event.button == 3:
            self.window_menu(button, key, event)
            return True
        return False

    @staticmethod
    def menu_item(menu, label, action=None, icon=None):
        item = Gtk.MenuItem()
        row = Gtk.Box(spacing=9)
        if icon is not None:
            image = Gtk.Image.new_from_icon_name(icon, Gtk.IconSize.MENU)
            image.set_pixel_size(MENU_ICON_SIZE)
            image.set_size_request(MENU_ICON_SIZE, MENU_ICON_SIZE)
            row.pack_start(image, False, False, 0)
        text = Gtk.Label(label=label, xalign=0, max_width_chars=42,
                         ellipsize=Pango.EllipsizeMode.END)
        row.pack_start(text, True, True, 0)
        item.add(row)
        item.get_accessible().set_name(label)
        if action is not None:
            item.connect("activate", action)
        menu.append(item)
        return item

    @staticmethod
    def show_menu(menu, button, event=None):
        menu.attach_to_widget(button, None)
        menu.connect("deactivate", lambda widget: GLib.idle_add(widget.destroy))
        menu.show_all()
        menu.popup_at_widget(button, Gdk.Gravity.NORTH_WEST, Gdk.Gravity.SOUTH_WEST, event)

    def window_menu(self, button, key, event=None):
        menu = Gtk.Menu()
        windows = self.groups.get(key, [])
        for window in windows:
            self.menu_item(menu, window.get_name(),
                           lambda _, w=window: w.activate(Gtk.get_current_event_time()),
                           "window-symbolic")
        pin = self.pins.get(key)
        app = self.app_for_window(key) if event and not pin else None
        closeable = [w for w in windows if w.get_actions() & Wnck.WindowActions.CLOSE] if event else []
        if windows and (pin or app or closeable):
            menu.append(Gtk.SeparatorMenuItem())
        if pin:
            self.menu_item(menu, "Abrir " + pin.get_name(), lambda _: self.launch(key), "list-add-symbolic")
        if event and (pin or app):
            self.pin_action(menu, pin or app, key if pin else None, key if app else None)
        if len(closeable) == 1:
            window = closeable[0]
            self.menu_item(menu, "Cerrar ventana",
                           lambda _: window.close(Gtk.get_current_event_time()), "window-close-symbolic")
        elif closeable:
            submenu = Gtk.Menu()
            for window in closeable:
                self.menu_item(submenu, window.get_name(),
                               lambda _, w=window: w.close(Gtk.get_current_event_time()))
            self.menu_item(menu, "Cerrar una ventana", icon="window-close-symbolic").set_submenu(submenu)
        self.show_menu(menu, button, event)

    def pin_action(self, menu, info, key=None, window_class=None):
        label = "Desanclar de la barra de tareas" if key is not None else "Anclar a la barra de tareas"
        icon = "list-remove-symbolic" if key is not None else "list-add-symbolic"
        self.menu_item(menu, label, lambda _: self.change_pin(info, key, window_class), icon)

    def start_context_menu(self, _button, event):
        if event.button == Gdk.BUTTON_SECONDARY:
            self.quick_links(event)
            return True
        return False

    def taskbar_context_menu(self, _widget, event):
        if event.button != Gdk.BUTTON_SECONDARY:
            return False
        menu = Gtk.Menu()
        for label, icon, command in (
            ("Administrador de tareas", "utilities-system-monitor-symbolic", ["python3", "-B", str(Path.home() / ".local/share/xfce-win11/win11_tareas.py")]),
            ("Configuración de la barra de tareas", "preferences-system-symbolic",
             ["xfce4-panel", "--preferences=1"]),
        ):
            self.menu_item(menu, label,
                           lambda _, cmd=command: Gio.Subprocess.new(cmd, Gio.SubprocessFlags.NONE), icon)
        menu.append(Gtk.SeparatorMenuItem())
        self.menu_item(menu, "Mostrar escritorio",
                       lambda _: self.screen.toggle_showing_desktop(not self.screen.get_showing_desktop()),
                       "user-desktop-symbolic")
        menu.attach_to_widget(self.surface, None)
        menu.connect("deactivate", lambda widget: GLib.idle_add(widget.destroy))
        menu.show_all()
        menu.popup_at_pointer(event)
        return True

    def quick_links(self, event=None):
        if self.quick_menu is not None:
            self.quick_menu.popdown()
            return
        if not self.start.get_mapped():
            return
        menu = Gtk.Menu()
        self.quick_menu = menu
        menu.connect("deactivate", lambda _: setattr(self, "quick_menu", None))
        links = (
            ("Administrador de tareas", "utilities-system-monitor-symbolic", ["python3", "-B", str(Path.home() / ".local/share/xfce-win11/win11_tareas.py")]),
            ("Configuración", "preferences-system-symbolic", ["xfce4-settings-manager"]),
            ("Explorador de archivos", "system-file-manager-symbolic", ["thunar"]),
            ("Terminal", "utilities-terminal-symbolic", ["xfce4-terminal", "--working-directory", str(Path.home())]),
            ("Ejecutar", "system-run-symbolic", ["xfce4-appfinder", "--collapsed"]),
        )
        for label, icon, command in links:
            self.menu_item(menu, label,
                           lambda _, cmd=command: Gio.Subprocess.new(cmd, Gio.SubprocessFlags.NONE), icon)
        menu.append(Gtk.SeparatorMenuItem())
        self.menu_item(menu, "Opciones de apagado",
                       lambda _: Gio.Subprocess.new(["xfce4-session-logout"], Gio.SubprocessFlags.NONE),
                       "system-shutdown-symbolic")
        if event is None:
            event = Gdk.Event.new(Gdk.EventType.KEY_PRESS)
            event.set_device(self.get_display().get_default_seat().get_keyboard())
            event.key.time = GdkX11.x11_get_server_time(Gdk.get_default_root_window())
            event.key.window = self.get_window()
        self.show_menu(menu, self.start, event)

    def show_overflow(self, button):
        menu = Gtk.Menu()
        for key in self.groups:
            if key in self.visible_keys:
                continue
            for window in self.groups[key]:
                self.menu_item(menu, window.get_name(),
                               lambda _, w=window: w.activate(Gtk.get_current_event_time()), "window-symbolic")
            pin = self.pins.get(key)
            if pin and not self.groups[key]:
                self.menu_item(menu, "Abrir " + pin.get_name(),
                               lambda _, app_key=key: self.launch(app_key), "list-add-symbolic")
            if pin:
                self.pin_action(menu, pin, key)
        self.show_menu(menu, button)
