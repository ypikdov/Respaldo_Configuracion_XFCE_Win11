"""Menú desplegable de encendido al estilo Windows 11 (se abre junto al puntero)."""

import subprocess

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, Gtk

OPCIONES = (
    ("system-lock-screen-symbolic", "Bloquear", ["xflock4"]),
    ("weather-clear-night-symbolic", "Suspender", ["xfce4-session-logout", "--suspend"]),
    ("system-log-out-symbolic", "Cerrar sesión", ["xfce4-session-logout", "--logout", "--fast"]),
    ("view-refresh-symbolic", "Reiniciar", ["xfce4-session-logout", "--reboot", "--fast"]),
    ("system-shutdown-symbolic", "Apagar", ["xfce4-session-logout", "--halt", "--fast"]),
)

CSS = b"""
#energia { background: #f9f9fb; border: 1px solid #d5dbe5; border-radius: 8px; }
#energia button { background: transparent; border: 0; box-shadow: none;
    border-radius: 5px; padding: 7px 14px 7px 10px; color: #1b1b1b; }
#energia button:hover, #energia button:focus { background: #e9edf3; }
#energia image { margin-right: 10px; color: #1b1b1b; }
"""


def ejecutar(_boton, comando, ventana):
    ventana.destroy()
    subprocess.Popen(comando, start_new_session=True)
    Gtk.main_quit()


def main():
    proveedor = Gtk.CssProvider()
    proveedor.load_from_data(CSS)
    Gtk.StyleContext.add_provider_for_screen(
        Gdk.Screen.get_default(), proveedor, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)

    ventana = Gtk.Window(type=Gtk.WindowType.TOPLEVEL)
    ventana.set_name("energia")
    ventana.set_decorated(False)
    ventana.set_skip_taskbar_hint(True)
    ventana.set_skip_pager_hint(True)
    ventana.set_keep_above(True)
    ventana.set_type_hint(Gdk.WindowTypeHint.POPUP_MENU)
    visual = ventana.get_screen().get_rgba_visual()
    if visual is not None:
        ventana.set_visual(visual)
        ventana.set_app_paintable(False)

    caja = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
    caja.set_border_width(5)
    for icono, texto, comando in OPCIONES:
        fila = Gtk.Box(spacing=0)
        fila.pack_start(Gtk.Image.new_from_icon_name(icono, Gtk.IconSize.MENU), False, False, 0)
        fila.pack_start(Gtk.Label(label=texto, xalign=0), True, True, 0)
        boton = Gtk.Button()
        boton.add(fila)
        boton.connect("clicked", ejecutar, comando, ventana)
        caja.pack_start(boton, False, False, 0)
    ventana.add(caja)

    ventana.connect("focus-out-event", lambda *_: Gtk.main_quit())
    ventana.connect("key-press-event",
                    lambda _w, e: e.keyval == Gdk.KEY_Escape and Gtk.main_quit())
    ventana.show_all()

    # Colocar encima del puntero (el botón de encendido está abajo a la derecha del menú)
    pantalla = Gdk.Display.get_default()
    _s, x, y = pantalla.get_default_seat().get_pointer().get_position()
    ancho, alto = ventana.get_size()
    area = pantalla.get_monitor_at_point(x, y).get_workarea()
    x = max(area.x, min(x - ancho // 2, area.x + area.width - ancho))
    y = max(area.y, y - alto - 10)
    ventana.move(x, y)
    ventana.present()
    Gtk.main()


if __name__ == "__main__":
    main()
