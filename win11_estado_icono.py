"""Dibuja varios iconos simbólicos juntos en un PNG (grupo de la bandeja)."""

import sys

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GdkPixbuf, Gtk

TAM, HUECO, COLOR = 16, 8, "#1b1b1b"


def main():
    destino, nombres = sys.argv[1], sys.argv[2:]
    tema = Gtk.IconTheme.get_default()
    color = Gdk.RGBA()
    color.parse(COLOR)
    ancho = TAM * len(nombres) + HUECO * (len(nombres) - 1)
    lienzo = GdkPixbuf.Pixbuf.new(GdkPixbuf.Colorspace.RGB, True, 8, ancho, TAM)
    lienzo.fill(0)
    for i, nombre in enumerate(nombres):
        info = tema.lookup_icon(nombre, TAM, Gtk.IconLookupFlags.FORCE_SIZE)
        if info is None:
            continue
        icono, _ = info.load_symbolic(color, None, None, None)
        icono.composite(lienzo, i * (TAM + HUECO), 0, TAM, TAM, i * (TAM + HUECO), 0,
                        1, 1, GdkPixbuf.InterpType.BILINEAR, 255)
    lienzo.savev(destino, "png", [], [])


if __name__ == "__main__":
    main()
