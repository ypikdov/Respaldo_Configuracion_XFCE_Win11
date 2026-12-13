"""Genera las imágenes fijas de la bandeja: flecha ^ fina (16 px) y franja de Mostrar escritorio."""

import sys
from pathlib import Path

import cairo

destino = Path(sys.argv[1] if len(sys.argv) > 1 else Path.home() / ".local/share/xfce-win11")
destino.mkdir(parents=True, exist_ok=True)

# Flecha ^ como la de Windows 11: trazo fino de 1,5 px
s = cairo.ImageSurface(cairo.FORMAT_ARGB32, 16, 16)
c = cairo.Context(s)
c.set_source_rgb(0x1b / 255, 0x1b / 255, 0x1b / 255)
c.set_line_width(1.5)
c.set_line_cap(cairo.LINE_CAP_ROUND)
c.set_line_join(cairo.LINE_JOIN_ROUND)
c.move_to(3.5, 10.5)
c.line_to(8, 6)
c.line_to(12.5, 10.5)
c.stroke()
s.write_to_png(str(destino / "flecha.png"))

# Franja de Mostrar escritorio: 6 px transparentes con línea de 1 px a la izquierda
s = cairo.ImageSurface(cairo.FORMAT_ARGB32, 6, 40)
c = cairo.Context(s)
c.set_source_rgba(0, 0, 0, 0.18)
c.rectangle(0, 8, 1, 24)
c.fill()
s.write_to_png(str(destino / "franja.png"))
