"""Ajustes rápidos al estilo Windows 11 (residente; SIGUSR1 lo muestra u oculta).

Medidas de Windows 11 a escala 100 %: ancho 360, flota 12 px sobre la barra y
del borde derecho, esquinas de 8 px, botones de 96 x 48 con texto debajo y
deslizador de volumen; pie de 48 px con acceso a Configuración.
"""

import os
import signal
import subprocess
import time

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("GdkX11", "3.0")
from gi.repository import Gdk, GdkX11, GLib, Gtk

ANCHO, HUECO, SOMBRA = 360, 12, 16

CSS = f"""
#rapidos {{ background: transparent; }}
#marco {{
    margin: {SOMBRA}px; background: #f3f3f3; border: 1px solid rgba(0,0,0,0.10);
    border-radius: 8px; box-shadow: 0 8px 16px rgba(0,0,0,0.18);
}}
#marco * {{ font-family: "Inter"; color: #1b1b1b; }}
#cuerpo {{ padding: 24px 24px 20px 24px; }}
.tile {{
    min-width: 96px; min-height: 48px; padding: 0; border-radius: 4px; box-shadow: none;
    background: #fbfbfb; border: 1px solid #e5e5e5;
}}
.tile:hover {{ background: #f6f6f6; }}
.tile.activo, .tile.activo:hover {{ background: #0067c0; border-color: #0067c0; }}
.tile.activo image {{ color: #ffffff; }}
.tile.izq {{ border-radius: 4px 0 0 4px; min-width: 60px; }}
.tile.der {{ border-radius: 0 4px 4px 0; min-width: 35px; border-left-color: rgba(255,255,255,0.35); }}
.nombre {{ font-size: 8pt; margin-top: 6px; }}
.icono {{
    background: transparent; border: 0; box-shadow: none; border-radius: 4px;
    padding: 6px; min-width: 0; min-height: 0;
}}
.icono:hover {{ background: rgba(0,0,0,0.05); }}
#pie {{
    background: #eaeaea; border-top: 1px solid rgba(0,0,0,0.08);
    border-radius: 0 0 8px 8px; padding: 0 16px; min-height: 47px;
}}
.dato {{ font-size: 8.5pt; }}
scale {{ padding: 0 6px; }}
#marco scale.horizontal trough {{ min-height: 4px; padding: 0; margin: 0; border-radius: 2px; background: #8a8a8a; border: 0; box-shadow: none; }}
#marco scale.horizontal highlight {{ min-height: 4px; background: #0067c0; border-radius: 2px; border: 0; box-shadow: none; }}
#marco scale.horizontal slider {{
    background: #0067c0; border: 5px solid #ffffff; box-shadow: 0 0 0 1px rgba(0,0,0,0.12);
    min-width: 20px; min-height: 20px; border-radius: 50%; margin: -13px 0;
}}
"""


def salida(*cmd):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=3).stdout
    except (OSError, subprocess.TimeoutExpired):
        return ""


def imagen(nombre, tam=16):
    img = Gtk.Image.new_from_icon_name(nombre, Gtk.IconSize.MENU)
    img.set_pixel_size(tam)
    return img


def boton_icono(nombre, tooltip, accion):
    boton = Gtk.Button()
    boton.get_style_context().add_class("icono")
    boton.add(imagen(nombre))
    boton.set_tooltip_text(tooltip)
    boton.connect("clicked", lambda *_: accion())
    return boton


class Rapidos(Gtk.Window):
    def __init__(self):
        super().__init__(title="Ajustes rápidos")
        self.set_name("rapidos")
        self.set_decorated(False)
        self.set_skip_taskbar_hint(True)
        self.set_skip_pager_hint(True)
        self.set_keep_above(True)
        self.set_resizable(False)
        self.set_type_hint(Gdk.WindowTypeHint.DIALOG)
        visual = self.get_screen().get_rgba_visual()
        if visual is not None:
            self.set_visual(visual)
        self.set_app_paintable(True)
        self.oculto_en = 0.0
        self.actualizando = False

        marco = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        marco.set_name("marco")
        marco.set_size_request(ANCHO, -1)
        self.add(marco)

        cuerpo = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=24)
        cuerpo.set_name("cuerpo")
        marco.pack_start(cuerpo, True, True, 0)

        rejilla = Gtk.Grid(column_spacing=12, row_spacing=0, column_homogeneous=True)
        cuerpo.pack_start(rejilla, False, False, 0)

        # Wi-Fi: botón partido (activar / ver redes), como en Windows 11
        wifi = Gtk.Box(spacing=0)
        self.b_wifi = Gtk.Button()
        self.b_wifi.get_style_context().add_class("tile")
        self.b_wifi.get_style_context().add_class("izq")
        self.i_wifi = imagen("network-wireless-signal-excellent-symbolic")
        self.b_wifi.add(self.i_wifi)
        self.b_wifi.connect("clicked", self.alternar_wifi)
        self.b_redes = Gtk.Button()
        self.b_redes.get_style_context().add_class("tile")
        self.b_redes.get_style_context().add_class("der")
        self.b_redes.add(imagen("go-next-symbolic"))
        self.b_redes.set_tooltip_text("Administrar conexiones")
        self.b_redes.connect("clicked", lambda *_: self.lanzar("nm-connection-editor"))
        wifi.pack_start(self.b_wifi, True, True, 0)
        wifi.pack_start(self.b_redes, False, False, 0)
        self.n_wifi = self.nombre("Wi-Fi")
        rejilla.attach(wifi, 0, 0, 1, 1)
        rejilla.attach(self.n_wifi, 0, 1, 1, 1)

        self.b_avion = self.tile("airplane-mode-symbolic", self.alternar_avion)
        rejilla.attach(self.b_avion, 1, 0, 1, 1)
        rejilla.attach(self.nombre("Modo avión"), 1, 1, 1, 1)

        self.b_dnd = self.tile("notifications-disabled-symbolic", self.alternar_dnd)
        rejilla.attach(self.b_dnd, 2, 0, 1, 1)
        rejilla.attach(self.nombre("No molestar"), 2, 1, 1, 1)

        fila = Gtk.Box(spacing=4)
        self.b_mute = boton_icono("audio-volume-high-symbolic", "Silenciar", self.alternar_mute)
        fila.pack_start(self.b_mute, False, False, 0)
        self.barra = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, 0, 100, 1)
        self.barra.set_draw_value(False)
        self.barra.connect("value-changed", self.cambiar_volumen)
        fila.pack_start(self.barra, True, True, 0)
        fila.pack_start(boton_icono("go-next-symbolic", "Más opciones de sonido",
                                    lambda: self.lanzar("pavucontrol")), False, False, 0)
        cuerpo.pack_start(fila, False, False, 0)

        pie = Gtk.Box(spacing=4)
        pie.set_name("pie")
        self.dato = Gtk.Label(xalign=0)
        self.dato.get_style_context().add_class("dato")
        pie.pack_start(self.dato, True, True, 0)
        pie.pack_end(boton_icono("emblem-system-symbolic", "Todas las configuraciones",
                                 lambda: self.lanzar("xfce4-settings-manager")), False, False, 0)
        marco.pack_start(pie, False, False, 0)

        self.connect("focus-out-event", lambda *_: self.ocultar() or False)
        self.connect("key-press-event",
                     lambda _w, e: e.keyval == Gdk.KEY_Escape and (self.ocultar() or True))
        self.connect("delete-event", lambda *_: self.ocultar() or True)

    def tile(self, icono, accion):
        boton = Gtk.Button()
        boton.get_style_context().add_class("tile")
        boton.add(imagen(icono))
        boton.connect("clicked", accion)
        return boton

    def nombre(self, texto):
        label = Gtk.Label(label=texto)
        label.get_style_context().add_class("nombre")
        label.set_ellipsize(3)
        label.set_max_width_chars(12)
        return label

    @staticmethod
    def activo(boton, valor):
        contexto = boton.get_style_context()
        (contexto.add_class if valor else contexto.remove_class)("activo")

    # ---------- estado ----------
    def leer_estado(self):
        self.actualizando = True
        wifi_on = "enabled" in salida("nmcli", "radio", "wifi")
        red = ""
        for linea in salida("nmcli", "-t", "-f", "TYPE,STATE,CONNECTION", "dev").splitlines():
            partes = linea.split(":", 2)
            if len(partes) == 3 and partes[1] == "connected" and partes[0] in ("wifi", "ethernet"):
                red = partes[2]
                break
        self.activo(self.b_wifi, wifi_on)
        self.activo(self.b_redes, wifi_on)
        self.i_wifi.set_from_icon_name(
            "network-wireless-signal-excellent-symbolic" if wifi_on else "network-wireless-offline-symbolic",
            Gtk.IconSize.MENU)
        self.n_wifi.set_text(red if wifi_on and red else ("Wi-Fi" if wifi_on else "Desactivado"))
        radios = salida("nmcli", "-t", "radio", "all").strip().split(":")
        self.activo(self.b_avion, len(radios) == 4 and radios[1] == "disabled" and radios[3] == "disabled")
        self.activo(self.b_dnd, salida("xfconf-query", "-c", "xfce4-notifyd", "-p",
                                       "/do-not-disturb").strip() == "true")
        texto = salida("wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@").split()
        try:
            nivel = round(float(texto[1]) * 100)
        except (IndexError, ValueError):
            nivel = 0
        silencio = "[MUTED]" in texto
        self.barra.set_value(nivel)
        self.b_mute.get_child().set_from_icon_name(
            "audio-volume-muted-symbolic" if silencio else "audio-volume-high-symbolic", Gtk.IconSize.MENU)
        self.dato.set_text(f"Volumen {nivel} %" + (" (silenciado)" if silencio else ""))
        self.actualizando = False

    # ---------- acciones ----------
    def alternar_wifi(self, *_):
        on = "enabled" in salida("nmcli", "radio", "wifi")
        subprocess.run(["nmcli", "radio", "wifi", "off" if on else "on"])
        self.leer_estado()

    def alternar_avion(self, boton):
        activo = boton.get_style_context().has_class("activo")
        subprocess.run(["nmcli", "radio", "all", "on" if activo else "off"])
        self.leer_estado()

    def alternar_dnd(self, boton):
        activo = boton.get_style_context().has_class("activo")
        subprocess.run(["xfconf-query", "-c", "xfce4-notifyd", "-p", "/do-not-disturb",
                        "-n", "-t", "bool", "-s", "false" if activo else "true"])
        self.leer_estado()

    def alternar_mute(self):
        subprocess.run([os.path.join(os.path.dirname(__file__), "win11_estado.sh"),
                        "--audio", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"])
        self.leer_estado()

    def cambiar_volumen(self, barra):
        if self.actualizando:
            return
        nivel = int(barra.get_value())
        subprocess.Popen(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", f"{nivel}%"])
        self.dato.set_text(f"Volumen {nivel} %")
        if getattr(self, "actualizacion_bandeja", 0):
            GLib.source_remove(self.actualizacion_bandeja)
        self.actualizacion_bandeja = GLib.timeout_add(250, self.refrescar_bandeja)

    def refrescar_bandeja(self):
        self.actualizacion_bandeja = 0
        subprocess.Popen(["xfce4-panel", "--plugin-event=genmon-46:refresh:bool:true"])
        return GLib.SOURCE_REMOVE

    def lanzar(self, *cmd):
        self.ocultar()
        subprocess.Popen(cmd, start_new_session=True)

    # ---------- mostrar / ocultar ----------
    def mostrar(self):
        self.leer_estado()
        self.show_all()
        pantalla = Gdk.Display.get_default()
        monitor = pantalla.get_primary_monitor() or pantalla.get_monitor(0)
        area = monitor.get_workarea()
        ancho, alto = self.get_size()
        self.move(area.x + area.width - HUECO - ancho + SOMBRA,
                  area.y + area.height - HUECO - alto + SOMBRA)
        ventana = self.get_window()
        if isinstance(ventana, GdkX11.X11Window):
            self.present_with_time(GdkX11.x11_get_server_time(ventana))
        else:
            self.present()
        return False

    def ocultar(self):
        if self.get_visible():
            self.oculto_en = time.monotonic()
            self.hide()

    def alternar(self):
        if self.get_visible():
            self.ocultar()
        elif time.monotonic() - self.oculto_en > 0.35:
            self.mostrar()
        return GLib.SOURCE_CONTINUE


def main():
    proveedor = Gtk.CssProvider()
    proveedor.load_from_data(CSS.encode())
    Gtk.StyleContext.add_provider_for_screen(
        Gdk.Screen.get_default(), proveedor, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
    rapidos = Rapidos()
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGUSR1, rapidos.alternar)
    import os
    if os.environ.get("WIN11_INICIO_OCULTO") != "1":
        GLib.idle_add(rapidos.mostrar)
    Gtk.main()


if __name__ == "__main__":
    main()
