"""Win+Mayús+S como en Windows 11: recorte de una zona, guardada en
Imágenes/Capturas de pantalla y copiada al portapapeles, con aviso."""

import os
import subprocess
import time
from pathlib import Path

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GdkPixbuf, GLib, Gtk  # noqa: E402


def carpeta_imagenes():
    ruta = GLib.get_user_special_dir(GLib.UserDirectory.DIRECTORY_PICTURES) or str(Path.home() / "Imágenes")
    destino = Path(ruta) / "Capturas de pantalla"
    destino.mkdir(parents=True, exist_ok=True)
    return destino


def main():
    archivo = carpeta_imagenes() / time.strftime("Captura de pantalla %Y-%m-%d %H%M%S.png")
    subprocess.run(["xfce4-screenshooter", os.environ.get("WIN11_CAPTURA_MODO", "-r"), "-s", str(archivo)], check=False)
    if not archivo.exists():  # se canceló con Esc
        return
    imagen = GdkPixbuf.Pixbuf.new_from_file(str(archivo))
    portapapeles = Gtk.Clipboard.get(Gdk.SELECTION_CLIPBOARD)
    portapapeles.set_image(imagen)
    portapapeles.set_can_store(None)
    portapapeles.store()
    subprocess.Popen(["notify-send", "-i", str(archivo), "-a", "Recortes",
                      "Captura copiada al portapapeles",
                      f"También se guardó en {archivo.parent.name}"])
    # Mantener el contenido disponible un rato por si no hay gestor de portapapeles que lo guarde
    GLib.timeout_add_seconds(600, Gtk.main_quit)
    cambios = []

    def al_cambiar(*_):  # el primer aviso es el nuestro; el siguiente significa que otro copió algo
        cambios.append(1)
        if len(cambios) > 1:
            Gtk.main_quit()

    portapapeles.connect("owner-change", al_cambiar)
    Gtk.main()


if __name__ == "__main__":
    main()
