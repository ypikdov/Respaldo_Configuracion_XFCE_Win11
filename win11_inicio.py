"""Menú Inicio al estilo Windows 11 para XFCE.

Queda residente para abrirse al instante: la señal SIGUSR1 lo muestra u oculta
(ver win11_inicio.sh). Medidas tomadas de Windows 11 a escala 100 %:
ancho 640, flota 12 px sobre la barra, esquinas de 8 px, cuadrícula de anclados
de 6 columnas (96 x 84 px, iconos de 32 px) y pie de 64 px con usuario y apagado.
"""

import os
import pwd
import shutil
import signal
import subprocess
import time
from pathlib import Path

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("GdkX11", "3.0")
from gi.repository import Gdk, GdkPixbuf, GdkX11, Gio, GLib, Gtk, Pango

ANCHO, ALTO, HUECO, SOMBRA = 640, 640, 12, 16
COLUMNAS, RECOMENDADOS = 6, 6
TERMINAL_XFCE = "xfce4-terminal.desktop"
TERMINAL_PERSONAL = "xfce-win11-terminal.desktop"
NAVEGADOR_XFCE = "xfce4-web-browser.desktop"
ICONOS_AJUSTES = {
    "xfce-keyboard-settings.desktop": "preferences-desktop-keyboard",
    "xfce-mouse-settings.desktop": "input-mouse",
    "xfce-display-settings.desktop": "video-display",
    "xfce-ui-settings.desktop": "preferences-desktop-theme",
    "xfce-backdrop-settings.desktop": "preferences-desktop-wallpaper",
    "xfce4-accessibility-settings.desktop": "preferences-desktop-accessibility",
    "xfce4-power-manager-settings.desktop": "preferences-system-power",
    "xfce4-notifyd-config.desktop": "preferences-system-notifications",
    "xfce4-color-settings.desktop": "preferences-desktop-color",
    "xfce4-mime-settings.desktop": "preferences-desktop-default-applications",
    "xfce-wm-settings.desktop": "preferences-system-windows",
    "xfce-wmtweaks-settings.desktop": "window-new",
    "xfce-workspaces-settings.desktop": "preferences-desktop-workspaces",
    "xfce-session-settings.desktop": "preferences-system-session",
    "panel-preferences.desktop": "view-list",
    "thunar-volman-settings.desktop": "media-removable",
}
FAVORITOS_POR_DEFECTO = [
    "xfce4-file-manager.desktop", NAVEGADOR_XFCE, "org.xfce.mousepad.desktop",
    "xfce-settings-manager.desktop", TERMINAL_XFCE, "xfce4-taskmanager.desktop",
]
ENERGIA = (
    ("system-lock-screen-symbolic", "Bloquear", ["xflock4"]),
    ("weather-clear-night-symbolic", "Suspender", ["xfce4-session-logout", "--suspend"]),
    ("system-log-out-symbolic", "Cerrar sesión", ["xfce4-session-logout", "--logout", "--fast"]),
    ("view-refresh-symbolic", "Reiniciar", ["xfce4-session-logout", "--reboot", "--fast"]),
    ("system-shutdown-symbolic", "Apagar", ["xfce4-session-logout", "--halt", "--fast"]),
)

CSS = f"""
#inicio {{ background: transparent; }}
#marco {{
    margin: {SOMBRA}px;
    background: #f3f3f3;
    border: 1px solid rgba(0,0,0,0.10);
    border-radius: 8px;
    box-shadow: 0 8px 16px rgba(0,0,0,0.18);
}}
#marco * {{ font-family: "Inter"; }}
#cuerpo {{ padding: 32px 32px 8px 32px; }}
#busqueda {{
    min-height: 34px; padding: 0 12px; border-radius: 4px;
    background: #ffffff; border: 1px solid #e5e5e5; border-bottom: 2px solid #0067c0;
    box-shadow: none; color: #1b1b1b; font-size: 9.5pt;
}}
.titulo {{ font-weight: 600; font-size: 10pt; color: #1b1b1b; }}
.boton-sec {{
    background: #fbfbfb; border: 1px solid #e5e5e5; border-radius: 4px; box-shadow: none;
    padding: 2px 10px; min-height: 22px; font-size: 8.5pt; color: #1b1b1b;
}}
.boton-sec:hover {{ background: #f6f6f6; }}
.app {{
    background: transparent; border: 0; box-shadow: none; border-radius: 4px;
    padding: 8px 2px 6px 2px; color: #1b1b1b; font-size: 8.5pt;
}}
.app:hover, .app:focus {{ background: rgba(255,255,255,0.9); }}
.fila {{
    background: transparent; border: 0; box-shadow: none; border-radius: 4px;
    padding: 6px 8px; color: #1b1b1b; font-size: 9pt;
}}
.fila:hover, .fila:focus {{ background: rgba(255,255,255,0.9); }}
.sub {{ color: #5f5f5f; font-size: 8pt; }}
.letra {{ color: #0067c0; font-weight: 600; padding: 8px 8px 2px 8px; }}
#pie {{
    background: #eaeaea; border-top: 1px solid rgba(0,0,0,0.08);
    border-radius: 0 0 8px 8px; padding: 0 44px; min-height: 63px;
}}
#usuario, #encendido {{
    background: transparent; border: 0; box-shadow: none; border-radius: 4px;
    padding: 6px 10px; color: #1b1b1b; font-size: 9pt;
}}
#usuario:hover, #encendido:hover {{ background: rgba(255,255,255,0.7); }}
scrolledwindow, viewport {{ background: transparent; border: 0; }}
menu {{ padding: 4px; border-radius: 8px; }}
menuitem {{ padding: 6px 12px; border-radius: 4px; }}
"""


def icono_app(info, tam):
    icono = ICONOS_AJUSTES.get(info.get_id()) if info else None
    tema = Gtk.IconTheme.get_default()
    if icono and tema.has_icon(icono):
        imagen = Gtk.Image.new_from_icon_name(icono, Gtk.IconSize.DIALOG)
    else:
        gicon = info.get_icon() if info else None
        if gicon and tema.lookup_by_gicon(gicon, tam, Gtk.IconLookupFlags(0)):
            imagen = Gtk.Image.new_from_gicon(gicon, Gtk.IconSize.DIALOG)
        else:
            imagen = Gtk.Image.new_from_icon_name("application-x-executable", Gtk.IconSize.DIALOG)
    imagen.set_pixel_size(tam)
    return imagen


def navegador_preferido():
    try:
        consulta = subprocess.run(["xdg-settings", "get", "default-web-browser"],
                                 capture_output=True, text=True, timeout=1, check=True)
    except (OSError, subprocess.SubprocessError):
        return None
    identificador = consulta.stdout.strip()
    if not identificador or identificador == NAVEGADOR_XFCE:
        return None
    if identificador != "debian-sensible-browser.desktop":
        info = Gio.DesktopAppInfo.new(identificador)
        return info if info is not None and info.should_show() else None

    comando = os.environ.get("BROWSER") or "x-www-browser"
    ejecutable = shutil.which(comando)
    if ejecutable is None:
        return None
    ruta = os.path.realpath(ejecutable)
    for info in Gio.AppInfo.get_all():
        if not info.should_show() or "WebBrowser" not in (info.get_categories() or "").split(";"):
            continue
        candidato = shutil.which(info.get_executable())
        if candidato and os.path.realpath(candidato) == ruta:
            return info
    return None


def etiqueta(texto, clase=None, xalign=0.0, lineas=1, chars=None):
    label = Gtk.Label(label=texto, xalign=xalign)
    label.set_ellipsize(Pango.EllipsizeMode.END)
    if lineas > 1:
        label.set_lines(lineas)
        label.set_line_wrap(True)
        label.set_justify(Gtk.Justification.CENTER)
    if chars:
        label.set_max_width_chars(chars)
    if clase:
        label.get_style_context().add_class(clase)
    return label


def marca(valor):
    return valor if isinstance(valor, (int, float)) else valor.to_unix()


def hace(segundos):
    segundos = max(0, int(time.time() - segundos))
    if segundos < 3600:
        return f"Hace {max(1, segundos // 60)} min"
    if segundos < 86400:
        horas = segundos // 3600
        return f"Hace {horas} h"
    dias = segundos // 86400
    return "Ayer" if dias == 1 else f"Hace {dias} días"


class Inicio(Gtk.Window):
    def __init__(self):
        super().__init__(title="Inicio")
        self.monitor_barra = None
        self.barra = None
        self.menu_app = None
        self.navegador = None
        self.set_name("inicio")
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
        self.set_default_size(ANCHO + 2 * SOMBRA, ALTO + 2 * SOMBRA)
        self.oculto_en = 0.0

        marco = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        marco.set_name("marco")
        marco.set_size_request(ANCHO, ALTO)
        self.add(marco)

        cuerpo = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        cuerpo.set_name("cuerpo")
        marco.pack_start(cuerpo, True, True, 0)

        self.busqueda = Gtk.SearchEntry()
        self.busqueda.set_name("busqueda")
        self.busqueda.set_placeholder_text("Escribe aquí para buscar")
        self.busqueda.connect("search-changed", self.al_buscar)
        self.busqueda.connect("activate", self.al_enter)
        cuerpo.pack_start(self.busqueda, False, False, 0)

        self.paginas = Gtk.Stack()
        self.paginas.set_transition_type(Gtk.StackTransitionType.CROSSFADE)
        self.paginas.set_transition_duration(120)
        self.paginas.set_margin_top(20)
        cuerpo.pack_start(self.paginas, True, True, 0)

        self.paginas.add_named(self.pagina_inicio(), "inicio")
        self.paginas.add_named(self.pagina_todas(), "todas")
        self.resultados = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        desplazar = Gtk.ScrolledWindow()
        desplazar.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        desplazar.add(self.resultados)
        self.paginas.add_named(desplazar, "buscar")

        marco.pack_start(self.pie(), False, False, 0)

        self.connect("focus-out-event", self.al_perder_foco)
        self.connect("key-press-event", self.al_tecla)
        self.connect("delete-event", lambda *_: self.ocultar() or True)

    # ---------- páginas ----------
    def cabecera(self, titulo, texto_boton, accion, flecha="go-next-symbolic"):
        caja = Gtk.Box(spacing=8)
        caja.set_margin_start(24)
        caja.set_margin_end(20)
        caja.pack_start(etiqueta(titulo, "titulo"), True, True, 0)
        if texto_boton:
            boton = Gtk.Button()
            boton.get_style_context().add_class("boton-sec")
            fila = Gtk.Box(spacing=6)
            if flecha == "go-previous-symbolic":
                fila.pack_start(Gtk.Image.new_from_icon_name(flecha, Gtk.IconSize.MENU), False, False, 0)
            fila.pack_start(Gtk.Label(label=texto_boton), False, False, 0)
            if flecha == "go-next-symbolic":
                fila.pack_start(Gtk.Image.new_from_icon_name(flecha, Gtk.IconSize.MENU), False, False, 0)
            boton.add(fila)
            boton.connect("clicked", lambda *_: accion())
            caja.pack_end(boton, False, False, 0)
        return caja

    def pagina_inicio(self):
        caja = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        caja.pack_start(self.cabecera("Anclado", "Todas las aplicaciones",
                                      lambda: self.paginas.set_visible_child_name("todas")), False, False, 0)
        self.anclados = Gtk.Grid(column_homogeneous=True, row_spacing=0, column_spacing=0)
        self.anclados.set_margin_top(12)
        self.anclados.set_size_request(-1, 84 * 3)
        caja.pack_start(self.anclados, False, False, 0)

        caja.pack_start(self.cabecera("Recomendado", None, None), False, False, 0)
        self.recomendados = Gtk.Grid(column_homogeneous=True, row_spacing=2, column_spacing=16)
        self.recomendados.set_margin_top(10)
        self.recomendados.set_margin_start(16)
        self.recomendados.set_margin_end(16)
        caja.pack_start(self.recomendados, False, False, 0)
        return caja

    def pagina_todas(self):
        caja = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        caja.pack_start(self.cabecera("Todas las aplicaciones", "Atrás",
                                      lambda: self.paginas.set_visible_child_name("inicio"),
                                      "go-previous-symbolic"), False, False, 0)
        self.lista_todas = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        self.lista_todas.set_margin_start(16)
        self.lista_todas.set_margin_end(16)
        desplazar = Gtk.ScrolledWindow()
        desplazar.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        desplazar.add(self.lista_todas)
        caja.pack_start(desplazar, True, True, 0)
        return caja

    def pie(self):
        pie = Gtk.Box(spacing=0)
        pie.set_name("pie")
        usuario = Gtk.Button()
        usuario.set_name("usuario")
        usuario.set_valign(Gtk.Align.CENTER)
        fila = Gtk.Box(spacing=12)
        fila.pack_start(self.avatar(), False, False, 0)
        datos = pwd.getpwuid(os.getuid())
        nombre = (datos.pw_gecos.split(",")[0] or datos.pw_name)
        fila.pack_start(Gtk.Label(label=nombre), False, False, 0)
        usuario.add(fila)
        usuario.connect("clicked", lambda *_: self.lanzar_comando(["xfce4-settings-manager"]))
        pie.pack_start(usuario, False, False, 0)

        encendido = Gtk.Button()
        encendido.set_name("encendido")
        encendido.set_valign(Gtk.Align.CENTER)
        encendido.set_tooltip_text("Inicio/apagado")
        encendido.add(Gtk.Image.new_from_icon_name("system-shutdown-symbolic", Gtk.IconSize.LARGE_TOOLBAR))
        menu = Gtk.Menu()
        for icono, texto, comando in ENERGIA:
            item = Gtk.MenuItem()
            caja = Gtk.Box(spacing=12)
            caja.pack_start(Gtk.Image.new_from_icon_name(icono, Gtk.IconSize.MENU), False, False, 0)
            caja.pack_start(Gtk.Label(label=texto, xalign=0), True, True, 0)
            item.add(caja)
            item.connect("activate", lambda _i, c=comando: self.lanzar_comando(c))
            menu.append(item)
        menu.show_all()
        menu.connect("deactivate", lambda *_: self.present_con_foco())
        self.menu_energia = menu
        encendido.connect("clicked", lambda b: menu.popup_at_widget(
            b, Gdk.Gravity.NORTH, Gdk.Gravity.SOUTH, None))
        pie.pack_end(encendido, False, False, 0)
        return pie

    def avatar(self):
        cara = Path.home() / ".face"
        try:
            pix = GdkPixbuf.Pixbuf.new_from_file_at_scale(str(cara), 32, 32, True)
            return Gtk.Image.new_from_pixbuf(pix)
        except GLib.Error:
            imagen = Gtk.Image.new_from_icon_name("avatar-default-symbolic", Gtk.IconSize.LARGE_TOOLBAR)
            imagen.set_pixel_size(32)
            return imagen

    # ---------- contenido ----------
    @staticmethod
    def apps_unicas(infos):
        unicas = {}
        for info in infos:
            identificador = info.get_id()
            if identificador in (TERMINAL_XFCE, TERMINAL_PERSONAL):
                clave = (None, TERMINAL_XFCE)
            else:
                clave = (info.get_display_name().strip().casefold(),
                         info.get_commandline() or identificador)
            if clave not in unicas or identificador == TERMINAL_PERSONAL:
                unicas[clave] = info
        return list(unicas.values())

    def apps(self):
        todas = self.apps_unicas(
            a for a in Gio.AppInfo.get_all()
            if a.should_show() and (a.get_id() != NAVEGADOR_XFCE or self.navegador is None)
        )
        return sorted(todas, key=lambda a: a.get_display_name().casefold())

    def favoritos(self):
        try:
            salida = subprocess.run(
                ["xfconf-query", "-c", "xfce4-panel", "-p", "/plugins/plugin-19/favorites"],
                capture_output=True, text=True, timeout=2).stdout.splitlines()
            ids = [l.strip() for l in salida if l.strip().endswith(".desktop")]
        except (OSError, subprocess.TimeoutExpired):
            ids = []
        terminal_personal = Gio.DesktopAppInfo.new(TERMINAL_PERSONAL)
        preferidos = {TERMINAL_XFCE: terminal_personal, NAVEGADOR_XFCE: self.navegador}
        infos = []
        for i in ids or FAVORITOS_POR_DEFECTO:
            try:
                info = preferidos.get(i) or Gio.DesktopAppInfo.new(i)
            except TypeError:
                info = None
            if info:
                infos.append(info)
        return self.apps_unicas(infos)[:COLUMNAS * 3]

    def boton_app(self, info):
        boton = Gtk.Button()
        boton.get_style_context().add_class("app")
        boton.set_size_request(96, 84)
        caja = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        caja.pack_start(icono_app(info, 32), False, False, 0)
        caja.pack_start(etiqueta(info.get_display_name(), xalign=0.5, chars=11), False, False, 0)
        boton.add(caja)
        boton.set_tooltip_text(info.get_description() or info.get_display_name())
        boton.connect("clicked", lambda *_: self.lanzar(info))
        boton.connect("button-press-event", self.menu_contexto_app, info)
        return boton

    def fila_app(self, info, subtitulo=None):
        boton = Gtk.Button()
        boton.get_style_context().add_class("fila")
        caja = Gtk.Box(spacing=12)
        caja.pack_start(icono_app(info, 24), False, False, 0)
        textos = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        textos.set_valign(Gtk.Align.CENTER)
        textos.pack_start(etiqueta(info.get_display_name()), False, False, 0)
        if subtitulo:
            textos.pack_start(etiqueta(subtitulo, "sub"), False, False, 0)
        caja.pack_start(textos, True, True, 0)
        boton.add(caja)
        boton.connect("clicked", lambda *_: self.lanzar(info))
        boton.connect("button-press-event", self.menu_contexto_app, info)
        return boton

    def menu_contexto_app(self, boton, evento, info):
        if evento.button != Gdk.BUTTON_SECONDARY or self.barra is None:
            return False
        menu = Gtk.Menu()
        self.menu_app = menu
        menu.connect("deactivate", lambda _: setattr(self, "menu_app", None))
        self.barra.pin_action(menu, info, self.barra.pin_for(info))
        self.barra.show_menu(menu, boton, evento)
        return True

    def rellenar(self):
        self.navegador = navegador_preferido()
        for hijo in self.anclados.get_children():
            hijo.destroy()
        for n, info in enumerate(self.favoritos()):
            self.anclados.attach(self.boton_app(info), n % COLUMNAS, n // COLUMNAS, 1, 1)
        for n in range(len(self.anclados.get_children()), COLUMNAS):
            relleno = Gtk.Box()
            relleno.set_size_request(96, 84)
            self.anclados.attach(relleno, n, 0, 1, 1)

        for hijo in self.recomendados.get_children():
            hijo.destroy()
        recientes = [r for r in Gtk.RecentManager.get_default().get_items() if r.exists()]
        recientes.sort(key=lambda r: marca(r.get_modified()), reverse=True)
        for n, item in enumerate(recientes[:RECOMENDADOS]):
            self.recomendados.attach(self.fila_reciente(item), n % 2, n // 2, 1, 1)

        for hijo in self.lista_todas.get_children():
            hijo.destroy()
        letra_actual = None
        for info in self.apps():
            letra = info.get_display_name()[:1].upper()
            letra = letra if letra.isalpha() else "#"
            if letra != letra_actual:
                self.lista_todas.pack_start(etiqueta(letra, "letra"), False, False, 0)
                letra_actual = letra
            self.lista_todas.pack_start(self.fila_app(info), False, False, 0)
        self.show_all()

    def fila_reciente(self, item):
        boton = Gtk.Button()
        boton.get_style_context().add_class("fila")
        caja = Gtk.Box(spacing=12)
        imagen = Gtk.Image.new_from_gicon(item.get_gicon(), Gtk.IconSize.DIALOG)
        imagen.set_pixel_size(28)
        caja.pack_start(imagen, False, False, 0)
        textos = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        textos.set_valign(Gtk.Align.CENTER)
        textos.pack_start(etiqueta(item.get_display_name(), chars=22), False, False, 0)
        textos.pack_start(etiqueta(hace(marca(item.get_modified())), "sub"), False, False, 0)
        caja.pack_start(textos, True, True, 0)
        boton.add(caja)
        boton.set_tooltip_text(item.get_uri_display() or "")
        boton.connect("clicked", lambda *_: self.abrir_uri(item.get_uri()))
        return boton

    # ---------- búsqueda ----------
    def al_buscar(self, entrada):
        texto = entrada.get_text().strip().casefold()
        for hijo in self.resultados.get_children():
            hijo.destroy()
        if not texto:
            self.paginas.set_visible_child_name("inicio")
            return
        encontrados = []
        for info in self.apps():
            campos = " ".join(filter(None, [
                info.get_display_name(), info.get_name(), info.get_description() or "",
                info.get_executable() or "",
                " ".join(info.get_keywords() or []) if hasattr(info, "get_keywords") else "",
            ])).casefold()
            if texto in campos:
                prioridad = 0 if info.get_display_name().casefold().startswith(texto) else 1
                encontrados.append((prioridad, info))
        encontrados.sort(key=lambda p: (p[0], p[1].get_display_name().casefold()))
        self.encontrados = [i for _p, i in encontrados]
        self.resultados.pack_start(self.cabecera("Mejor coincidencia" if encontrados else "Sin resultados",
                                                 None, None), False, False, 4)
        for info in self.encontrados[:12]:
            self.resultados.pack_start(self.fila_app(info, info.get_description()), False, False, 0)
        self.resultados.show_all()
        self.paginas.set_visible_child_name("buscar")

    def al_enter(self, _entrada):
        if getattr(self, "encontrados", None) and self.paginas.get_visible_child_name() == "buscar":
            self.lanzar(self.encontrados[0])

    # ---------- acciones ----------
    def lanzar(self, info):
        self.ocultar()
        try:
            info.launch([], Gdk.Display.get_default().get_app_launch_context())
        except GLib.Error:
            pass

    def lanzar_comando(self, comando):
        self.ocultar()
        subprocess.Popen(comando, start_new_session=True)

    def abrir_uri(self, uri):
        self.ocultar()
        subprocess.Popen(["exo-open", uri], start_new_session=True)

    # ---------- mostrar / ocultar ----------
    def colocar(self):
        pantalla = Gdk.Display.get_default()
        monitor = self.monitor_barra() if self.monitor_barra else None
        monitor = monitor or pantalla.get_primary_monitor() or pantalla.get_monitor(0)
        area = monitor.get_workarea()
        x = area.x + (area.width - ANCHO) // 2 - SOMBRA
        y = area.y + area.height - HUECO - ALTO - SOMBRA
        self.move(x, max(area.y - SOMBRA, y))

    def present_con_foco(self):
        ventana = self.get_window()
        if ventana is not None and isinstance(ventana, GdkX11.X11Window):
            self.present_with_time(GdkX11.x11_get_server_time(ventana))
        else:
            self.present()

    def mostrar(self):
        self.busqueda.set_text("")
        self.paginas.set_visible_child_name("inicio")
        self.rellenar()
        self.colocar()
        self.show_all()
        self.present_con_foco()
        self.busqueda.grab_focus()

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

    def al_perder_foco(self, *_):
        if not self.menu_energia.get_visible() and self.menu_app is None:
            self.ocultar()
        return False

    def al_tecla(self, _w, evento):
        if evento.keyval == Gdk.KEY_Escape:
            if self.paginas.get_visible_child_name() != "inicio" or self.busqueda.get_text():
                self.busqueda.set_text("")
                self.paginas.set_visible_child_name("inicio")
            else:
                self.ocultar()
            return True
        if not self.busqueda.has_focus() and evento.string and evento.string.isprintable():
            self.busqueda.grab_focus_without_selecting()
        return False


def main():
    proveedor = Gtk.CssProvider()
    proveedor.load_from_data(CSS.encode())
    Gtk.StyleContext.add_provider_for_screen(
        Gdk.Screen.get_default(), proveedor, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
    inicio = Inicio()
    barra = None
    if os.path.isfile(os.path.join(os.path.dirname(__file__), "barra-activa")):
        from win11_barra import Barra
        barra = Barra(inicio.alternar)
        inicio.barra = barra
        inicio.monitor_barra = lambda: barra.panel_monitor
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGUSR1, inicio.alternar)
    if os.environ.get("WIN11_INICIO_OCULTO") != "1":
        GLib.idle_add(inicio.mostrar)
    Gtk.main()
    if barra is not None:
        barra.destroy()


if __name__ == "__main__":
    main()
