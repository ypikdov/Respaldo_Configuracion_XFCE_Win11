"""Acciones de ventana ejecutadas solo al pulsar un atajo."""

import argparse

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("Wnck", "3.0")
from gi.repository import Gdk, Gtk, Wnck


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=("desktop", "left", "right", "up", "down"))
    action = parser.parse_args().action
    screen = Wnck.Screen.get_default()
    if screen is None:
        parser.exit(1, "Se necesita una sesión X11.\n")
    screen.force_update()

    if action == "desktop":
        screen.toggle_showing_desktop(not screen.get_showing_desktop())
        Gdk.Display.get_default().sync()
        return

    window = screen.get_active_window()
    if window is None or window.get_window_type() in (
        Wnck.WindowType.DESKTOP, Wnck.WindowType.DOCK,
    ):
        return

    if action == "up":
        window.maximize()
    elif action == "down":
        if window.is_maximized() or window.is_maximized_horizontally() or window.is_maximized_vertically():
            window.unmaximize()
        else:
            window.minimize()
    else:
        x, y, width, height = window.get_geometry()
        monitor = Gdk.Display.get_default().get_monitor_at_point(x + width // 2, y + height // 2)
        work = monitor.get_workarea()
        half = work.width // 2
        left = action == "left"
        window.unmaximize()
        window.set_geometry(
            Wnck.WindowGravity.STATIC, Wnck.WindowMoveResizeMask(15),
            work.x if left else work.x + half, work.y,
            half if left else work.width - half, work.height,
        )
    Gdk.Display.get_default().sync()


if __name__ == "__main__":
    main()
