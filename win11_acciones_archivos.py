"""Acciones del menú de archivos de Thunar."""

import fcntl
import os
import sys
from pathlib import Path
from tempfile import NamedTemporaryFile

from gi.repository import Gio, GLib


def copy_paths(paths):
    connection = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    connection.call_sync("org.xfce.Win11Bar", "/org/xfce/Win11Bar", "org.xfce.Win11Bar",
                         "CopyPaths", GLib.Variant("(as)", (paths,)), None,
                         Gio.DBusCallFlags.NONE, 2500, None)


def pin_folders(paths):
    config = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
    parent = config / "gtk-3.0"
    parent.mkdir(parents=True, exist_ok=True)
    bookmarks = parent / "bookmarks"
    with (parent / ".xfce-win11-bookmarks.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        current = bookmarks.read_text(encoding="utf-8") if bookmarks.exists() else ""
        known = {line.split(" ", 1)[0] for line in current.splitlines()}
        folders = dict.fromkeys(Path(path).absolute().as_uri() for path in paths if Path(path).is_dir())
        added = [uri for uri in folders if uri not in known]
        if not added:
            return
        if current and not current.endswith("\n"):
            current += "\n"
        with NamedTemporaryFile(mode="w", encoding="utf-8", dir=parent, delete=False) as output:
            temporary = Path(output.name)
            try:
                output.write(current + "\n".join(added) + "\n")
                output.flush()
                temporary.replace(bookmarks)
            finally:
                temporary.unlink(missing_ok=True)


if __name__ == "__main__" and len(sys.argv) > 2:
    action, *paths = sys.argv[1:]
    if action == "copiar-ruta":
        copy_paths(paths)
    elif action == "anclar-carpeta":
        pin_folders(paths)
