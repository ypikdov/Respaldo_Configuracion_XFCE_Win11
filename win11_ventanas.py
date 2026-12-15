"""Acciones de ventana ejecutadas solo al pulsar un atajo."""

import argparse

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("Wnck", "3.0")
from gi.repository import Gdk, Gtk, Wnck


def workarea(window):
    x, y, width, height = window.get_geometry()
    display = Gdk.Display.get_default()
    monitor = display.get_monitor_at_point(x + width // 2, y + height // 2)
    return monitor.get_workarea()


def place(window, area, column, row, rows):
    half_width = area.width // 2
    row_height = area.height // rows
    window.unmaximize()
    window.set_geometry(
        Wnck.WindowGravity.STATIC, Wnck.WindowMoveResizeMask(15),
        area.x + column * half_width, area.y + row * row_height,
        half_width if column == 0 else area.width - half_width,
        row_height if row < rows - 1 else area.height - row * row_height,
    )


def choose_layout(area):
    dialog = Gtk.Dialog(title="Organizar ventana")
    dialog.set_resizable(False)
    dialog.set_keep_above(True)
    dialog.set_skip_taskbar_hint(True)
    dialog.set_skip_pager_hint(True)
    dialog.set_type_hint(Gdk.WindowTypeHint.UTILITY)
    dialog.move(area.x + max(0, (area.width - 322) // 2), area.y + 28)
    grid = Gtk.Grid(column_homogeneous=True, column_spacing=8, row_spacing=8, margin=12)
    dialog.get_content_area().pack_start(grid, True, True, 0)
    layouts = [
        ("Mitad izquierda", 0, 0, 1), ("Mitad derecha", 1, 0, 1),
        ("Arriba izquierda", 0, 0, 2), ("Arriba derecha", 1, 0, 2),
        ("Abajo izquierda", 0, 1, 2), ("Abajo derecha", 1, 1, 2),
    ]
    for index, (label, _, _, _) in enumerate(layouts):
        button = Gtk.Button(label=f"{index + 1}  {label}", width_request=145, height_request=42)
        button.connect("clicked", lambda _, i=index: dialog.response(i + 1))
        grid.attach(button, index % 2, index // 2, 1, 1)

    def key_pressed(_dialog, event):
        if Gdk.KEY_1 <= event.keyval <= Gdk.KEY_6:
            dialog.response(event.keyval - Gdk.KEY_0)
            return True
        if Gdk.KEY_KP_1 <= event.keyval <= Gdk.KEY_KP_6:
            dialog.response(event.keyval - Gdk.KEY_KP_0)
            return True
        if event.keyval == Gdk.KEY_Escape:
            dialog.response(Gtk.ResponseType.CANCEL)
            return True
        return False

    dialog.connect("key-press-event", key_pressed)
    dialog.show_all()
    choice = dialog.run()
    dialog.destroy()
    return layouts[choice - 1][1:] if 1 <= choice <= len(layouts) else None


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=("desktop", "left", "right", "up", "down", "snap"))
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
    if window is None or window.get_window_type() in (Wnck.WindowType.DESKTOP, Wnck.WindowType.DOCK):
        return
    if action == "snap" and not (
        window.get_actions() & Wnck.WindowActions.RESIZE
        and window.get_actions() & Wnck.WindowActions.MOVE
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
        area = workarea(window)
        layout = choose_layout(area) if action == "snap" else (int(action == "right"), 0, 1)
        if layout and Wnck.Window.get(window.get_xid()) is not None:
            place(window, area, *layout)
    Gdk.Display.get_default().sync()


if __name__ == "__main__":
    main()
