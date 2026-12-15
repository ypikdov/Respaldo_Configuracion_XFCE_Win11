"""Administrador de tareas al estilo Windows 11 para XFCE (GTK 3 + psutil).

Secciones como en Windows 11: Procesos, Rendimiento, Aplicaciones de arranque,
Usuarios, Detalles y Servicios. Se actualiza cada segundo.
"""

import configparser
import os
import pwd
import signal
import socket
import subprocess
import time
from collections import defaultdict, deque
from pathlib import Path

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("Wnck", "3.0")
import psutil  # noqa: E402
from gi.repository import Gdk, GdkPixbuf, Gio, GLib, Gtk, Pango, Wnck  # noqa: E402

INTERVALO = 1000
HISTORIAL = 60
YO = os.getuid()
COLORES = {  # colores de las gráficas de Windows
    "cpu": (0x11 / 255, 0x7D / 255, 0xBB / 255),
    "mem": (0x8B / 255, 0x12 / 255, 0xAE / 255),
    "disco": (0x4D / 255, 0xA6 / 255, 0x0C / 255),
    "red": (0xA7 / 255, 0x4F / 255, 0x01 / 255),
}

CSS = """
window, .fondo { background: #f3f3f3; }
* { font-family: "Inter"; }
headerbar { background: #f3f3f3; border: 0; box-shadow: none; min-height: 44px; padding: 0 6px; }
headerbar .titulo-app { font-size: 9pt; margin-left: 6px; }
#buscar { min-height: 30px; min-width: 420px; border-radius: 4px; background: #ffffff;
    border: 1px solid #e5e5e5; box-shadow: none; font-size: 9pt; }
#nav { background: transparent; }
#nav row { border-radius: 4px; padding: 0; margin: 1px 6px; min-height: 36px; }
#nav row:hover { background: rgba(0,0,0,0.04); }
#nav row:selected { background: rgba(0,0,0,0.06); color: #1b1b1b; }
#nav row:selected .marca { background: #0067c0; }
.marca { min-width: 3px; border-radius: 2px; margin: 10px 0; }
#nav label { font-size: 9.5pt; }
.contenido { background: #f9f9f9; border: 1px solid #e5e5e5; border-radius: 8px 0 0 0;
    border-right: 0; border-bottom: 0; }
.titulo-pag { font-size: 13pt; font-weight: 600; }
.comando { background: transparent; border: 0; box-shadow: none; border-radius: 4px;
    padding: 4px 10px; font-size: 9pt; }
.comando:hover { background: rgba(0,0,0,0.05); }
.comando:disabled { opacity: 0.4; }
treeview { font-size: 9pt; background: #f9f9f9; }
treeview:selected { background: #cce4f7; color: #1b1b1b; }
treeview header button { background: #f9f9f9; border: 0; border-right: 1px solid #ebebeb;
    border-bottom: 1px solid #ebebeb; box-shadow: none; font-size: 8.5pt; padding: 2px 8px; }
.tarjeta { background: transparent; border: 0; box-shadow: none; border-radius: 4px; padding: 6px; }
.tarjeta:hover { background: rgba(0,0,0,0.04); }
.tarjeta.activa { background: rgba(0,103,192,0.10); }
.t-nombre { font-size: 10pt; font-weight: 600; }
.t-valor { font-size: 8.5pt; color: #5f5f5f; }
.g-titulo { font-size: 20pt; font-weight: 600; }
.g-modelo { font-size: 11pt; }
.g-eti { font-size: 8.5pt; color: #5f5f5f; }
.g-dato { font-size: 13pt; }
.g-dato-p { font-size: 9pt; }
"""


# ---------------------------------------------------------------- utilidades
def tam(bytes_, dec=1):
    for unidad in ("B", "KB", "MB", "GB", "TB"):
        if abs(bytes_) < 1024 or unidad == "TB":
            return f"{bytes_:.{dec}f} {unidad}".replace(".", ",") if unidad != "B" else f"{int(bytes_)} B"
        bytes_ /= 1024
    return ""


def velocidad_bits(bps):
    bits = bps * 8
    if bits >= 1e6:
        return f"{bits / 1e6:.1f} Mbps".replace(".", ",")
    return f"{bits / 1e3:.0f} Kbps"


def duracion(seg):
    seg = int(seg)
    d, seg = divmod(seg, 86400)
    h, seg = divmod(seg, 3600)
    m, s = divmod(seg, 60)
    return f"{d}:{h:02d}:{m:02d}:{s:02d}"


def calor(pct):
    """Color de celda tipo Windows: de amarillo muy claro a naranja según el uso."""
    if pct is None or pct < 0.5:
        return None
    pasos = ((5, "#fff4c4"), (15, "#ffe9a8"), (35, "#ffd97a"), (60, "#ffc04d"), (101, "#ff9c2a"))
    for limite, color in pasos:
        if pct < limite:
            return color
    return "#ff9c2a"


class Iconos:
    """Asocia procesos con iconos y nombres de aplicación (.desktop)."""

    def __init__(self):
        self.por_clave = {}
        self.tema = Gtk.IconTheme.get_default()
        for info in Gio.AppInfo.get_all():
            if not isinstance(info, Gio.DesktopAppInfo):
                continue
            nombre = info.get_display_name()
            icono = info.get_icon()
            claves = set()
            exe = (info.get_executable() or "").split("/")[-1]
            if exe:
                claves.add(exe.lower())
            wm = info.get_startup_wm_class()
            if wm:
                claves.add(wm.lower())
            claves.add((info.get_id() or "").removesuffix(".desktop").split(".")[-1].lower())
            for clave in claves:
                if clave and clave not in self.por_clave:
                    self.por_clave[clave] = (nombre, icono)
        self.cache = {}

    def buscar(self, proc_nombre, cmd0=""):
        for clave in (proc_nombre.lower(), os.path.basename(cmd0).lower()):
            if clave in self.por_clave:
                return self.por_clave[clave]
        return None

    def pixbuf(self, gicon, tam_px=16):
        clave = (gicon.to_string() if gicon else "", tam_px)
        if clave not in self.cache:
            pix = None
            if gicon is not None:
                info = self.tema.lookup_by_gicon(gicon, tam_px, Gtk.IconLookupFlags.FORCE_SIZE)
                if info:
                    try:
                        pix = info.load_icon()
                    except GLib.Error:
                        pix = None
            if pix is None:
                pix = self.tema.load_icon("system-run", tam_px, Gtk.IconLookupFlags.FORCE_SIZE)
            self.cache[clave] = pix
        return self.cache[clave]


# ---------------------------------------------------------------- muestreo
class Muestra:
    """Lee el sistema una vez por segundo y guarda el historial para las gráficas."""

    def __init__(self):
        self.procs = {}
        self.io_prev = {}
        self.t_prev = time.monotonic()
        self.hist = defaultdict(lambda: deque([0.0] * HISTORIAL, maxlen=HISTORIAL))
        self.disco_prev = psutil.disk_io_counters(perdisk=True)
        self.red_prev = psutil.net_io_counters(pernic=True)
        self.datos = []
        self.tot = {}
        psutil.cpu_percent(percpu=True)

    def actualizar(self):
        ahora = time.monotonic()
        dt = max(0.2, ahora - self.t_prev)
        self.t_prev = ahora
        lista = []
        vistos = set()
        for p in psutil.process_iter(["pid", "ppid", "name", "username", "status", "cmdline",
                                      "memory_info", "num_threads", "uids", "exe"]):
            info = p.info
            pid = info["pid"]
            vistos.add(pid)
            try:
                cpu = p.cpu_percent(None) / psutil.cpu_count()
            except psutil.Error:
                cpu = 0.0
            disco = 0.0
            try:
                io = p.io_counters()
                total = io.read_bytes + io.write_bytes
                previo = self.io_prev.get(pid)
                if previo is not None:
                    disco = max(0, total - previo) / dt
                self.io_prev[pid] = total
            except (psutil.Error, AttributeError):
                pass
            mi = info["memory_info"]
            # Aproximación al "espacio de trabajo privado" de Windows: residente menos compartida
            mem = max(0, mi.rss - getattr(mi, "shared", 0)) if mi else 0
            uids = info["uids"]
            lista.append({
                "pid": pid, "ppid": info["ppid"], "nombre": info["name"] or "?",
                "usuario": info["username"] or "", "estado": info["status"],
                "cmd": info["cmdline"] or [], "exe": info["exe"] or "",
                "cpu": cpu, "mem": mem, "disco": disco, "hilos": info["num_threads"] or 0,
                "propio": bool(uids and uids.real == YO),
            })
        for pid in list(self.io_prev):
            if pid not in vistos:
                del self.io_prev[pid]
        self.datos = lista

        cpu = psutil.cpu_percent()
        mem = psutil.virtual_memory()
        disco = psutil.disk_io_counters(perdisk=True)
        d_sda, d_prev = disco.get("sda"), self.disco_prev.get("sda")
        if d_sda and d_prev:
            ocupado = (d_sda.busy_time - d_prev.busy_time) / (dt * 1000) * 100 if hasattr(d_sda, "busy_time") else 0
            lect = (d_sda.read_bytes - d_prev.read_bytes) / dt
            escr = (d_sda.write_bytes - d_prev.write_bytes) / dt
        else:
            ocupado = lect = escr = 0
        self.disco_prev = disco
        red = psutil.net_io_counters(pernic=True)
        redes = {}
        for nic, c in red.items():
            if nic == "lo" or nic not in self.red_prev:
                continue
            prev = self.red_prev[nic]
            redes[nic] = ((c.bytes_sent - prev.bytes_sent) / dt, (c.bytes_recv - prev.bytes_recv) / dt)
        self.red_prev = red
        self.tot = {"cpu": cpu, "mem": mem, "disco_pct": min(100, ocupado), "lect": lect,
                    "escr": escr, "redes": redes, "cpus": psutil.cpu_percent(percpu=True)}
        self.hist["cpu"].append(cpu)
        self.hist["mem"].append(mem.percent)
        self.hist["disco"].append(min(100, ocupado))
        for nic, (env, rec) in redes.items():
            self.hist["red:" + nic].append((env + rec) * 8)


# ---------------------------------------------------------------- gráficas
class Grafica(Gtk.DrawingArea):
    def __init__(self, serie, color, maximo=100.0, rejilla=True, alto=None):
        super().__init__()
        self.serie, self.color, self.maximo, self.rejilla = serie, color, maximo, rejilla
        if alto:
            self.set_size_request(-1, alto)
        self.connect("draw", self.dibujar)

    def dibujar(self, _w, cr):
        a, h = self.get_allocated_width(), self.get_allocated_height()
        r, g, b = self.color
        cr.set_source_rgb(1, 1, 1)
        cr.rectangle(0, 0, a, h)
        cr.fill()
        datos = list(self.serie())
        maximo = self.maximo or max(max(datos), 1) * 1.2
        if self.rejilla:
            cr.set_source_rgba(r, g, b, 0.15)
            cr.set_line_width(1)
            for i in range(1, 10):
                x = int(a * i / 10) + 0.5
                cr.move_to(x, 0)
                cr.line_to(x, h)
            for i in range(1, 10):
                y = int(h * i / 10) + 0.5
                cr.move_to(0, y)
                cr.line_to(a, y)
            cr.stroke()
        n = len(datos)
        if n > 1:
            paso = a / (n - 1)
            cr.move_to(0, h)
            for i, v in enumerate(datos):
                cr.line_to(i * paso, h - min(v, maximo) / maximo * (h - 1))
            cr.line_to(a, h)
            cr.close_path()
            cr.set_source_rgba(r, g, b, 0.12)
            cr.fill_preserve()
            cr.new_path()
            for i, v in enumerate(datos):
                cr.line_to(i * paso, h - min(v, maximo) / maximo * (h - 1))
            cr.set_source_rgb(r, g, b)
            cr.set_line_width(1.2)
            cr.stroke()
        cr.set_source_rgb(r, g, b)
        cr.set_line_width(1)
        cr.rectangle(0.5, 0.5, a - 1, h - 1)
        cr.stroke()
        return False


# ---------------------------------------------------------------- ventana
class Administrador(Gtk.Window):
    def __init__(self):
        super().__init__(title="Administrador de tareas")
        self.set_default_size(1000, 640)
        self.set_icon_name("utilities-system-monitor")
        self.muestra = Muestra()
        self.iconos = Iconos()
        self.filtro = ""
        self.orden = ("cpu", True)
        self.expandidos = {"Aplicaciones", "Procesos en segundo plano"}
        Wnck.Screen.get_default().force_update()

        barra = Gtk.HeaderBar(show_close_button=True)
        icono = Gtk.Image.new_from_icon_name("utilities-system-monitor", Gtk.IconSize.MENU)
        barra.pack_start(icono)
        titulo = Gtk.Label(label="Administrador de tareas")
        titulo.get_style_context().add_class("titulo-app")
        barra.pack_start(titulo)
        self.buscar = Gtk.SearchEntry(placeholder_text="Escribe un nombre, publicador o PID para buscar")
        self.buscar.set_name("buscar")
        self.buscar.connect("search-changed", self.al_buscar)
        barra.set_custom_title(self.buscar)
        self.set_titlebar(barra)

        cuerpo = Gtk.Box()
        self.add(cuerpo)
        self.nav = Gtk.ListBox()
        self.nav.set_name("nav")
        self.nav.set_size_request(220, -1)
        cuerpo.pack_start(self.nav, False, False, 0)
        self.paginas = Gtk.Stack()
        self.paginas.get_style_context().add_class("contenido")
        cuerpo.pack_start(self.paginas, True, True, 0)

        secciones = (
            ("procesos", "view-grid-symbolic", "Procesos", self.pagina_procesos),
            ("rendimiento", "utilities-system-monitor-symbolic", "Rendimiento", self.pagina_rendimiento),
            ("arranque", "system-run-symbolic", "Aplicaciones de arranque", self.pagina_arranque),
            ("usuarios", "system-users-symbolic", "Usuarios", self.pagina_usuarios),
            ("detalles", "view-list-symbolic", "Detalles", self.pagina_detalles),
            ("servicios", "preferences-system-symbolic", "Servicios", self.pagina_servicios),
        )
        self.claves = []
        for clave, icono_n, texto, crear in secciones:
            fila = Gtk.ListBoxRow()
            caja = Gtk.Box(spacing=12)
            marca = Gtk.Box()
            marca.get_style_context().add_class("marca")
            caja.pack_start(marca, False, False, 0)
            img = Gtk.Image.new_from_icon_name(icono_n, Gtk.IconSize.MENU)
            caja.pack_start(img, False, False, 4)
            caja.pack_start(Gtk.Label(label=texto, xalign=0), True, True, 0)
            fila.add(caja)
            self.nav.add(fila)
            self.claves.append(clave)
            self.paginas.add_named(crear(), clave)
        self.nav.connect("row-selected", self.al_navegar)
        inicial = os.environ.get("WIN11_TAREAS_PAGINA", "procesos")
        self.nav.select_row(self.nav.get_row_at_index(self.claves.index(inicial) if inicial in self.claves else 0))

        self.actualizar()
        GLib.timeout_add(INTERVALO, self.actualizar)

    # ----------------------------------------------------- utilidades de interfaz
    def cabecera(self, titulo, botones):
        caja = Gtk.Box(spacing=4)
        caja.set_border_width(12)
        etiqueta = Gtk.Label(label=titulo, xalign=0)
        etiqueta.get_style_context().add_class("titulo-pag")
        caja.pack_start(etiqueta, True, True, 8)
        for texto, icono, accion in botones:
            b = Gtk.Button()
            b.get_style_context().add_class("comando")
            fila = Gtk.Box(spacing=8)
            fila.pack_start(Gtk.Image.new_from_icon_name(icono, Gtk.IconSize.MENU), False, False, 0)
            fila.pack_start(Gtk.Label(label=texto), False, False, 0)
            b.add(fila)
            b.connect("clicked", lambda *_a, f=accion: f())
            caja.pack_start(b, False, False, 0)
            setattr(self, "b_" + texto.split()[0].lower(), b)
        return caja

    def columna(self, vista, titulo, col_texto, ancho=90, derecha=False, col_fondo=None, clave_orden=None,
                expandir=False):
        celda = Gtk.CellRendererText()
        if derecha:
            celda.set_property("xalign", 1.0)
        celda.set_property("ellipsize", Pango.EllipsizeMode.END)
        col = Gtk.TreeViewColumn(titulo, celda, text=col_texto)
        if col_fondo is not None:
            col.add_attribute(celda, "cell-background", col_fondo)
        col.set_resizable(True)
        col.set_min_width(ancho)
        col.set_expand(expandir)
        if clave_orden:
            col.set_clickable(True)
            col.connect("clicked", lambda *_: self.ordenar(clave_orden))
        vista.append_column(col)
        return col

    def ordenar(self, clave):
        actual, desc = self.orden
        self.orden = (clave, not desc if actual == clave else clave != "nombre")
        self.refrescar_procesos()
        self.refrescar_detalles()

    def al_navegar(self, _lista, fila):
        if fila is not None:
            self.paginas.set_visible_child_name(self.claves[fila.get_index()])
            self.actualizar_visible()

    def al_buscar(self, entrada):
        self.filtro = entrada.get_text().strip().casefold()
        self.refrescar_procesos()
        self.refrescar_detalles()

    def coincide(self, p):
        if not self.filtro:
            return True
        return self.filtro in p["nombre"].casefold() or self.filtro == str(p["pid"]) \
            or self.filtro in " ".join(p["cmd"]).casefold()

    @staticmethod
    def con_desplazamiento(widget):
        d = Gtk.ScrolledWindow()
        d.set_policy(Gtk.PolicyType.AUTOMATIC, Gtk.PolicyType.AUTOMATIC)
        d.add(widget)
        return d

    # ----------------------------------------------------- Procesos
    def pagina_procesos(self):
        caja = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        caja.pack_start(self.cabecera("Procesos", (
            ("Ejecutar nueva tarea", "list-add-symbolic", self.nueva_tarea),
            ("Finalizar tarea", "process-stop-symbolic", self.finalizar),
        )), False, False, 0)
        # nombre, estado, cpu, mem, disco, fondo cpu, fondo mem, fondo disco, icono, clave, pids, peso
        self.m_proc = Gtk.TreeStore(str, str, str, str, str, str, str, str, GdkPixbuf.Pixbuf, str, str, int)
        self.v_proc = Gtk.TreeView(model=self.m_proc)
        self.v_proc.set_enable_search(False)
        col = Gtk.TreeViewColumn("Nombre")
        c_icono = Gtk.CellRendererPixbuf()
        col.pack_start(c_icono, False)
        col.add_attribute(c_icono, "pixbuf", 8)
        c_txt = Gtk.CellRendererText(ellipsize=Pango.EllipsizeMode.END)
        col.pack_start(c_txt, True)
        col.add_attribute(c_txt, "text", 0)
        col.add_attribute(c_txt, "weight", 11)
        col.set_expand(True)
        col.set_resizable(True)
        col.set_min_width(260)
        col.set_clickable(True)
        col.connect("clicked", lambda *_: self.ordenar("nombre"))
        self.v_proc.append_column(col)
        self.columna(self.v_proc, "Estado", 1, 90)
        self.c_cpu = self.columna(self.v_proc, "CPU", 2, 80, True, 5, "cpu")
        self.c_mem = self.columna(self.v_proc, "Memoria", 3, 100, True, 6, "mem")
        self.c_disco = self.columna(self.v_proc, "Disco", 4, 100, True, 7, "disco")
        self.v_proc.connect("row-expanded", lambda _v, it, _p: self.expandidos.add(self.m_proc[it][9]))
        self.v_proc.connect("row-collapsed", lambda _v, it, _p: self.expandidos.discard(self.m_proc[it][9]))
        self.v_proc.get_selection().connect("changed", lambda *_: self.estado_botones())
        self.d_proc = self.con_desplazamiento(self.v_proc)
        caja.pack_start(self.d_proc, True, True, 0)
        return caja

    def agrupar(self):
        ventanas = {}
        for v in Wnck.Screen.get_default().get_windows():
            if v.get_window_type() == Wnck.WindowType.NORMAL and not v.is_skip_tasklist():
                ventanas.setdefault(v.get_pid(), v)
        datos = [p for p in self.muestra.datos if p["pid"] != 0]
        hijos = defaultdict(list)
        for p in datos:
            hijos[p["ppid"]].append(p)
        por_pid = {p["pid"]: p for p in datos}

        def descendientes(pid):
            pila, salida = [pid], []
            while pila:
                actual = pila.pop()
                for h in hijos.get(actual, []):
                    salida.append(h)
                    pila.append(h["pid"])
            return salida

        usados, grupos = set(), []
        # Aplicaciones: procesos con ventana y sus hijos
        for pid, ventana in ventanas.items():
            if pid not in por_pid or pid in usados:
                continue
            raiz = por_pid[pid]
            # sube mientras el padre sea el mismo programa (p. ej. navegadores)
            while raiz["ppid"] in por_pid and por_pid[raiz["ppid"]]["nombre"] == raiz["nombre"]:
                raiz = por_pid[raiz["ppid"]]
            miembros = [raiz] + [d for d in descendientes(raiz["pid"]) if d["pid"] not in usados]
            miembros = [m for m in miembros if m["pid"] not in usados]
            usados.update(m["pid"] for m in miembros)
            app = self.iconos.buscar(raiz["nombre"], (raiz["cmd"] or [""])[0])
            nombre = app[0] if app else (ventana.get_class_group_name() or raiz["nombre"])
            icono = self.iconos.pixbuf(app[1]) if app else ventana.get_mini_icon()
            if raiz["pid"] == os.getpid():
                nombre = "Administrador de tareas"
                icono = self.iconos.pixbuf(Gio.ThemedIcon.new("utilities-system-monitor"))
            grupos.append(("Aplicaciones", nombre, icono, miembros))
        # Resto: agrupado por programa
        resto = defaultdict(list)
        for p in datos:
            if p["pid"] not in usados:
                resto[(p["propio"], p["nombre"])].append(p)
        for (propio, nombre), miembros in resto.items():
            app = self.iconos.buscar(nombre, (miembros[0]["cmd"] or [""])[0])
            icono = self.iconos.pixbuf(app[1] if app else None)
            seccion = "Procesos en segundo plano" if propio else "Procesos del sistema"
            grupos.append((seccion, app[0] if app and propio else nombre, icono, miembros))
        return grupos

    def refrescar_procesos(self):
        if not hasattr(self, "m_proc"):
            return
        clave, desc = self.orden
        grupos = [g for g in self.agrupar() if any(self.coincide(m) for m in g[3]) or
                  (self.filtro and self.filtro in g[1].casefold())]

        def suma(miembros, campo):
            return sum(m[campo] for m in miembros)

        def valor(g):
            return g[1].casefold() if clave == "nombre" else suma(g[3], clave)

        grupos.sort(key=valor, reverse=desc)
        tot = self.muestra.tot
        if tot:
            self.c_cpu.set_title(f"{tot['cpu']:.0f}%\nCPU")
            self.c_mem.set_title(f"{tot['mem'].percent:.0f}%\nMemoria")
            self.c_disco.set_title(f"{tot['disco_pct']:.0f}%\nDisco")

        seleccion = None
        modelo, it = self.v_proc.get_selection().get_selected()
        if it:
            seleccion = modelo[it][9]
        ajuste = self.d_proc.get_vadjustment().get_value()
        self.m_proc.clear()
        total_mem = tot["mem"].total if tot else 1
        objetivo = None
        for seccion in ("Aplicaciones", "Procesos en segundo plano", "Procesos del sistema"):
            del_seccion = [g for g in grupos if g[0] == seccion]
            if not del_seccion:
                continue
            padre = self.m_proc.append(None, [f"{seccion} ({len(del_seccion)})", "", "", "", "", None, None,
                                              None, None, seccion, "", Pango.Weight.BOLD])
            for _s, nombre, icono, miembros in del_seccion:
                cpu, mem, disco = suma(miembros, "cpu"), suma(miembros, "mem"), suma(miembros, "disco")
                etiqueta = f"{nombre} ({len(miembros)})" if len(miembros) > 1 else nombre
                clave_g = f"{seccion}/{nombre}"
                fila = self.m_proc.append(padre, [
                    etiqueta, "", f"{cpu:.1f} %".replace(".", ","), tam(mem), f"{disco / 1e6:.1f} MB/s".replace(".", ","),
                    calor(cpu), calor(mem / total_mem * 100 * 2), calor(disco / 1e6 * 10), icono, clave_g,
                    " ".join(str(m["pid"]) for m in miembros), Pango.Weight.NORMAL])
                if clave_g == seleccion:
                    objetivo = fila
                if len(miembros) > 1:
                    for m in sorted(miembros, key=lambda x: x["cpu"], reverse=True):
                        h = self.m_proc.append(fila, [
                            f"{m['nombre']}  ·  PID {m['pid']}", "", f"{m['cpu']:.1f} %".replace(".", ","),
                            tam(m["mem"]), f"{m['disco'] / 1e6:.1f} MB/s".replace(".", ","),
                            calor(m["cpu"]), None, None, icono, f"pid:{m['pid']}", str(m["pid"]),
                            Pango.Weight.NORMAL])
                        if f"pid:{m['pid']}" == seleccion:
                            objetivo = h
            ruta = self.m_proc.get_path(padre)
            if seccion in self.expandidos or self.filtro:
                self.v_proc.expand_row(ruta, False)
            fila_it = self.m_proc.iter_children(padre)
            while fila_it:
                if self.m_proc[fila_it][9] in self.expandidos:
                    self.v_proc.expand_row(self.m_proc.get_path(fila_it), False)
                fila_it = self.m_proc.iter_next(fila_it)
        if objetivo is not None:
            self.v_proc.get_selection().select_iter(objetivo)
        GLib.idle_add(self.d_proc.get_vadjustment().set_value, ajuste)
        self.estado_botones()

    def estado_botones(self):
        if hasattr(self, "b_finalizar"):
            modelo, it = self.v_proc.get_selection().get_selected()
            self.b_finalizar.set_sensitive(bool(it and modelo[it][10]))

    def finalizar(self):
        modelo, it = self.v_proc.get_selection().get_selected()
        if not it or not modelo[it][10]:
            return
        fallos = []
        for pid in map(int, modelo[it][10].split()):
            try:
                os.kill(pid, signal.SIGTERM)
            except PermissionError:
                fallos.append(pid)
            except ProcessLookupError:
                pass
        if fallos:
            self.aviso("No se pudo finalizar la tarea",
                       "Es un proceso del sistema o de otro usuario. Hace falta permiso de administrador.")

    def nueva_tarea(self):
        dialogo = Gtk.Dialog(title="Crear nueva tarea", transient_for=self, modal=True)
        dialogo.add_buttons("Cancelar", Gtk.ResponseType.CANCEL, "Aceptar", Gtk.ResponseType.OK)
        dialogo.set_default_response(Gtk.ResponseType.OK)
        caja = dialogo.get_content_area()
        caja.set_border_width(16)
        caja.set_spacing(10)
        caja.add(Gtk.Label(label="Escribe el nombre del programa, carpeta o documento que quieres abrir.",
                           xalign=0))
        entrada = Gtk.Entry(activates_default=True)
        caja.add(entrada)
        dialogo.show_all()
        if dialogo.run() == Gtk.ResponseType.OK and entrada.get_text().strip():
            texto = entrada.get_text().strip()
            try:
                if os.path.exists(os.path.expanduser(texto)):
                    subprocess.Popen(["exo-open", os.path.expanduser(texto)], start_new_session=True)
                else:
                    GLib.spawn_command_line_async(texto)
            except GLib.Error as e:
                self.aviso("No se pudo abrir", e.message)
        dialogo.destroy()

    def aviso(self, titulo, texto):
        d = Gtk.MessageDialog(transient_for=self, modal=True, message_type=Gtk.MessageType.WARNING,
                              buttons=Gtk.ButtonsType.OK, text=titulo)
        d.format_secondary_text(texto)
        d.run()
        d.destroy()

    # ----------------------------------------------------- Rendimiento
    def pagina_rendimiento(self):
        caja = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        caja.pack_start(self.cabecera("Rendimiento", ()), False, False, 0)
        cuerpo = Gtk.Box(spacing=12)
        cuerpo.set_border_width(12)
        caja.pack_start(cuerpo, True, True, 0)
        lista = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        lateral = self.con_desplazamiento(lista)
        lateral.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        lateral.set_size_request(240, -1)
        cuerpo.pack_start(lateral, False, False, 0)
        self.detalle = Gtk.Stack()
        cuerpo.pack_start(self.detalle, True, True, 0)
        self.tarjetas = {}

        nics = [n for n in psutil.net_if_stats() if n != "lo"]
        recursos = [("cpu", "CPU", COLORES["cpu"], lambda: self.muestra.hist["cpu"], 100),
                    ("mem", "Memoria", COLORES["mem"], lambda: self.muestra.hist["mem"], 100),
                    ("disco", "Disco 0 (C:)", COLORES["disco"], lambda: self.muestra.hist["disco"], 100)]
        for nic in nics:
            nombre = "Wi-Fi" if nic.startswith("w") else "Ethernet"
            recursos.append(("red:" + nic, nombre, COLORES["red"],
                             lambda n=nic: self.muestra.hist["red:" + n], 0))
        for clave, nombre, color, serie, maximo in recursos:
            boton = Gtk.Button()
            boton.get_style_context().add_class("tarjeta")
            fila = Gtk.Box(spacing=10)
            mini = Grafica(serie, color, maximo, rejilla=False)
            mini.set_size_request(70, 46)
            fila.pack_start(mini, False, False, 0)
            textos = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
            textos.set_valign(Gtk.Align.CENTER)
            t1 = Gtk.Label(label=nombre, xalign=0)
            t1.get_style_context().add_class("t-nombre")
            t2 = Gtk.Label(label="", xalign=0)
            t2.get_style_context().add_class("t-valor")
            textos.pack_start(t1, False, False, 0)
            textos.pack_start(t2, False, False, 0)
            fila.pack_start(textos, True, True, 0)
            boton.add(fila)
            boton.connect("clicked", lambda _b, c=clave: self.elegir_recurso(c))
            lista.pack_start(boton, False, False, 0)
            self.tarjetas[clave] = (boton, mini, t2)
            self.detalle.add_named(self.panel_recurso(clave, nombre, color, serie, maximo), clave)
        self.elegir_recurso("cpu")
        return caja

    def elegir_recurso(self, clave):
        for c, (boton, _m, _t) in self.tarjetas.items():
            (boton.get_style_context().add_class if c == clave else boton.get_style_context().remove_class)("activa")
        self.detalle.set_visible_child_name(clave)

    def panel_recurso(self, clave, nombre, color, serie, maximo):
        caja = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        cab = Gtk.Box()
        t = Gtk.Label(label=nombre.split(" (")[0], xalign=0)
        t.get_style_context().add_class("g-titulo")
        cab.pack_start(t, True, True, 0)
        modelo = Gtk.Label(label=self.modelo_recurso(clave), xalign=1)
        modelo.get_style_context().add_class("g-modelo")
        modelo.set_ellipsize(Pango.EllipsizeMode.END)
        cab.pack_end(modelo, False, False, 0)
        caja.pack_start(cab, False, False, 0)
        sub = Gtk.Box()
        izq = Gtk.Label(label={"cpu": "% de uso", "mem": "Uso de memoria", "disco": "Tiempo activo"}.get(
            clave, "Rendimiento"), xalign=0)
        izq.get_style_context().add_class("g-eti")
        sub.pack_start(izq, True, True, 0)
        der = Gtk.Label(label="100%" if maximo else "", xalign=1)
        der.get_style_context().add_class("g-eti")
        sub.pack_end(der, False, False, 0)
        caja.pack_start(sub, False, False, 0)
        grafica = Grafica(serie, color, maximo)
        caja.pack_start(grafica, True, True, 0)
        pie = Gtk.Box()
        a = Gtk.Label(label="60 segundos", xalign=0)
        a.get_style_context().add_class("g-eti")
        pie.pack_start(a, True, True, 0)
        b = Gtk.Label(label="0", xalign=1)
        b.get_style_context().add_class("g-eti")
        pie.pack_end(b, False, False, 0)
        caja.pack_start(pie, False, False, 0)
        datos = Gtk.Grid(column_spacing=28, row_spacing=2)
        datos.set_margin_top(10)
        caja.pack_start(datos, False, False, 0)
        setattr(self, "g_" + clave.replace(":", "_"), (grafica, datos))
        return caja

    def modelo_recurso(self, clave):
        if clave == "cpu":
            for linea in Path("/proc/cpuinfo").read_text().splitlines():
                if linea.startswith("model name"):
                    return linea.split(":", 1)[1].strip()
        if clave == "mem":
            return f"{tam(psutil.virtual_memory().total)}"
        if clave == "disco":
            try:
                return Path("/sys/block/sda/device/model").read_text().strip()
            except OSError:
                return ""
        if clave.startswith("red:"):
            return clave[4:]
        return ""

    def llenar_datos(self, grid, pares_grandes, pares_peq):
        for hijo in grid.get_children():
            grid.remove(hijo)
        col = 0
        for i, (eti, val) in enumerate(pares_grandes):
            fila, col = divmod(i, 2)
            e = Gtk.Label(label=eti, xalign=0)
            e.get_style_context().add_class("g-eti")
            v = Gtk.Label(label=val, xalign=0)
            v.get_style_context().add_class("g-dato")
            grid.attach(e, col, fila * 2, 1, 1)
            grid.attach(v, col, fila * 2 + 1, 1, 1)
        for i, (eti, val) in enumerate(pares_peq):
            e = Gtk.Label(label=eti, xalign=0)
            e.get_style_context().add_class("g-eti")
            v = Gtk.Label(label=val, xalign=0)
            v.get_style_context().add_class("g-dato-p")
            grid.attach(e, 2, i, 1, 1)
            grid.attach(v, 3, i, 1, 1)
        grid.show_all()

    def refrescar_rendimiento(self):
        tot = self.muestra.tot
        if not tot or not hasattr(self, "tarjetas"):
            return
        mem = tot["mem"]
        freq = psutil.cpu_freq()
        procesos = len(self.muestra.datos)
        hilos = sum(p["hilos"] for p in self.muestra.datos)
        arranque = time.time() - psutil.boot_time()
        textos = {
            "cpu": f"{tot['cpu']:.0f}%  {freq.current / 1000:.2f} GHz".replace(".", ",") if freq else f"{tot['cpu']:.0f}%",
            "mem": f"{tam(mem.used)}/{tam(mem.total)} ({mem.percent:.0f}%)",
            "disco": f"HDD\n{tot['disco_pct']:.0f}%",
        }
        for nic, (env, rec) in tot["redes"].items():
            textos["red:" + nic] = f"E: {velocidad_bits(env)} R: {velocidad_bits(rec)}"
        for clave, (_b, mini, etiqueta) in self.tarjetas.items():
            etiqueta.set_text(textos.get(clave, ""))
            mini.queue_draw()
        visible = self.detalle.get_visible_child_name()
        grafica, grid = getattr(self, "g_" + visible.replace(":", "_"))
        grafica.queue_draw()
        if visible == "cpu":
            self.llenar_datos(grid, [
                ("Uso", f"{tot['cpu']:.0f}%"), ("Velocidad", f"{freq.current / 1000:.2f} GHz".replace(".", ",") if freq else "—"),
                ("Procesos", str(procesos)), ("Subprocesos", str(hilos)),
                ("Tiempo activo", duracion(arranque)),
            ], [
                ("Velocidad base:", f"{freq.max / 1000:.2f} GHz".replace(".", ",") if freq else "—"),
                ("Sockets:", "1"), ("Núcleos:", str(psutil.cpu_count(logical=False))),
                ("Procesadores lógicos:", str(psutil.cpu_count())),
                ("Virtualización:", "Habilitado" if "vmx" in Path("/proc/cpuinfo").read_text() else "—"),
            ])
        elif visible == "mem":
            swap = psutil.swap_memory()
            self.llenar_datos(grid, [
                ("En uso", tam(mem.used)), ("Disponible", tam(mem.available)),
                ("En caché", tam(getattr(mem, "cached", 0) + getattr(mem, "buffers", 0))),
                ("Archivo de paginación (swap)", f"{tam(swap.used)}/{tam(swap.total)}"),
            ], [("Total:", tam(mem.total)), ("Compartida:", tam(getattr(mem, "shared", 0)))])
        elif visible == "disco":
            uso = psutil.disk_usage("/")
            self.llenar_datos(grid, [
                ("Tiempo activo", f"{tot['disco_pct']:.0f}%"), ("Velocidad de lectura", f"{tam(tot['lect'])}/s"),
                ("Velocidad de escritura", f"{tam(tot['escr'])}/s"), ("Libre en /", tam(uso.free)),
            ], [("Capacidad:", tam(uso.total)), ("Tipo:", "HDD"),
                ("Disco del sistema:", "Sí"), ("Modelo:", self.modelo_recurso("disco"))])
        elif visible.startswith("red:"):
            nic = visible[4:]
            env, rec = tot["redes"].get(nic, (0, 0))
            direcciones = psutil.net_if_addrs().get(nic, [])
            ipv4 = next((a.address for a in direcciones if a.family == socket.AF_INET), "—")
            ipv6 = next((a.address.split("%")[0] for a in direcciones if a.family == socket.AF_INET6), "—")
            stats = psutil.net_if_stats().get(nic)
            ssid = ""
            if nic.startswith("w"):
                try:
                    ssid = subprocess.run(["nmcli", "-t", "-f", "GENERAL.CONNECTION", "dev", "show", nic],
                                          capture_output=True, text=True, timeout=1).stdout.split(":", 1)[-1].strip()
                except (OSError, subprocess.TimeoutExpired):
                    pass
            self.llenar_datos(grid, [("Enviar", velocidad_bits(env)), ("Recibir", velocidad_bits(rec))], [
                ("Nombre del adaptador:", nic), ("SSID:", ssid or "—"),
                ("Tipo de conexión:", "802.11 (Wi-Fi)" if nic.startswith("w") else "Ethernet"),
                ("Dirección IPv4:", ipv4), ("Dirección IPv6:", ipv6),
                ("Estado:", "Conectado" if stats and stats.isup and ipv4 != "—" else "Desconectado"),
            ])

    # ----------------------------------------------------- Aplicaciones de arranque
    def pagina_arranque(self):
        caja = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        caja.pack_start(self.cabecera("Aplicaciones de arranque", (
            ("Habilitar", "object-select-symbolic", lambda: self.cambiar_arranque(True)),
            ("Deshabilitar", "action-unavailable-symbolic", lambda: self.cambiar_arranque(False)),
        )), False, False, 0)
        self.m_arr = Gtk.ListStore(GdkPixbuf.Pixbuf, str, str, str, str, str)
        vista = Gtk.TreeView(model=self.m_arr)
        col = Gtk.TreeViewColumn("Nombre")
        ci = Gtk.CellRendererPixbuf()
        col.pack_start(ci, False)
        col.add_attribute(ci, "pixbuf", 0)
        ct = Gtk.CellRendererText(ellipsize=Pango.EllipsizeMode.END)
        col.pack_start(ct, True)
        col.add_attribute(ct, "text", 1)
        col.set_expand(True)
        col.set_min_width(260)
        vista.append_column(col)
        self.columna(vista, "Descripción", 2, 260, expandir=True)
        self.columna(vista, "Estado", 3, 110)
        self.columna(vista, "Impacto de inicio", 4, 120)
        self.v_arr = vista
        caja.pack_start(self.con_desplazamiento(vista), True, True, 0)
        self.cargar_arranque()
        return caja

    def cargar_arranque(self):
        self.m_arr.clear()
        usuario = Path.home() / ".config/autostart"
        entradas = {}
        for carpeta in (Path("/etc/xdg/autostart"), usuario):
            for f in sorted(carpeta.glob("*.desktop")):
                entradas[f.name] = f
        for nombre_f, ruta in sorted(entradas.items()):
            ini = configparser.ConfigParser(interpolation=None, strict=False)
            try:
                ini.read(ruta, encoding="utf-8")
                d = ini["Desktop Entry"]
            except (configparser.Error, KeyError, UnicodeDecodeError):
                continue
            solo = d.get("OnlyShowIn", "")
            no = d.get("NotShowIn", "")
            if (solo and "XFCE" not in solo) or "XFCE" in no:
                continue
            oculto = d.get("Hidden", "false").lower() == "true" or \
                d.get("X-GNOME-Autostart-enabled", "true").lower() == "false"
            nombre = d.get("Name[es]", d.get("Name", nombre_f))
            icono_n = d.get("Icon", "system-run")
            try:
                gicon = Gio.ThemedIcon.new(icono_n) if not icono_n.startswith("/") else \
                    Gio.FileIcon.new(Gio.File.new_for_path(icono_n))
            except GLib.Error:
                gicon = None
            self.m_arr.append([self.iconos.pixbuf(gicon), nombre, d.get("Comment[es]", d.get("Comment", "")),
                               "Deshabilitado" if oculto else "Habilitado", "No medido", nombre_f])

    def cambiar_arranque(self, habilitar):
        modelo, it = self.v_arr.get_selection().get_selected()
        if not it:
            return
        nombre_f = modelo[it][5]
        usuario = Path.home() / ".config/autostart" / nombre_f
        sistema = Path("/etc/xdg/autostart") / nombre_f
        origen = usuario if usuario.exists() else sistema
        lineas = [l for l in origen.read_text(encoding="utf-8").splitlines()
                  if not l.startswith(("Hidden=", "X-GNOME-Autostart-enabled="))]
        if not habilitar:
            lineas.append("Hidden=true")
        usuario.parent.mkdir(parents=True, exist_ok=True)
        usuario.write_text("\n".join(lineas) + "\n", encoding="utf-8")
        self.cargar_arranque()

    # ----------------------------------------------------- Usuarios
    def pagina_usuarios(self):
        caja = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        caja.pack_start(self.cabecera("Usuarios", ()), False, False, 0)
        self.m_usr = Gtk.ListStore(str, str, str, str, str, str)
        vista = Gtk.TreeView(model=self.m_usr)
        self.columna(vista, "Usuario", 0, 220, expandir=True)
        self.columna(vista, "Estado", 1, 100)
        self.columna(vista, "CPU", 2, 80, True, 4)
        self.columna(vista, "Memoria", 3, 110, True, 5)
        caja.pack_start(self.con_desplazamiento(vista), True, True, 0)
        return caja

    def refrescar_usuarios(self):
        if not hasattr(self, "m_usr"):
            return
        conectados = {u.name for u in psutil.users()} | {pwd.getpwuid(YO).pw_name}
        tot = self.muestra.tot
        datos = defaultdict(lambda: [0.0, 0])
        for p in self.muestra.datos:
            if p["usuario"] in conectados:
                datos[p["usuario"]][0] += p["cpu"]
                datos[p["usuario"]][1] += p["mem"]
        self.m_usr.clear()
        for nombre in sorted(conectados):
            cpu, mem = datos[nombre]
            try:
                real = pwd.getpwnam(nombre).pw_gecos.split(",")[0] or nombre
            except KeyError:
                real = nombre
            self.m_usr.append([f"{real} ({nombre})" if real != nombre else nombre, "Conectado",
                               f"{cpu:.1f} %".replace(".", ","), tam(mem), calor(cpu),
                               calor(mem / tot["mem"].total * 400) if tot else None])

    # ----------------------------------------------------- Detalles
    def pagina_detalles(self):
        caja = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        caja.pack_start(self.cabecera("Detalles", (
            ("Finalizar tarea", "process-stop-symbolic", self.finalizar_detalle),)), False, False, 0)
        self.m_det = Gtk.ListStore(GdkPixbuf.Pixbuf, str, str, str, str, str, str, str)
        self.v_det = Gtk.TreeView(model=self.m_det)
        col = Gtk.TreeViewColumn("Nombre")
        ci = Gtk.CellRendererPixbuf()
        col.pack_start(ci, False)
        col.add_attribute(ci, "pixbuf", 0)
        ct = Gtk.CellRendererText(ellipsize=Pango.EllipsizeMode.END)
        col.pack_start(ct, True)
        col.add_attribute(ct, "text", 1)
        col.set_min_width(200)
        col.set_resizable(True)
        col.set_clickable(True)
        col.connect("clicked", lambda *_: self.ordenar("nombre"))
        self.v_det.append_column(col)
        self.columna(self.v_det, "PID", 2, 70, True, clave_orden="pid")
        self.columna(self.v_det, "Estado", 3, 90)
        self.columna(self.v_det, "Usuario", 4, 100)
        self.columna(self.v_det, "CPU", 5, 70, True, clave_orden="cpu")
        self.columna(self.v_det, "Memoria", 6, 100, True, clave_orden="mem")
        self.columna(self.v_det, "Descripción", 7, 200, expandir=True)
        self.d_det = self.con_desplazamiento(self.v_det)
        caja.pack_start(self.d_det, True, True, 0)
        return caja

    def refrescar_detalles(self):
        if not hasattr(self, "m_det") or self.paginas.get_visible_child_name() != "detalles":
            return
        clave, desc = self.orden
        datos = [p for p in self.muestra.datos if self.coincide(p)]
        datos.sort(key=lambda p: p["nombre"].casefold() if clave == "nombre" else p.get(clave, 0), reverse=desc)
        modelo, it = self.v_det.get_selection().get_selected()
        sel = modelo[it][2] if it else None
        ajuste = self.d_det.get_vadjustment().get_value()
        self.m_det.clear()
        estados = {"running": "En ejecución", "sleeping": "En ejecución", "idle": "En ejecución",
                   "stopped": "Suspendido", "zombie": "Zombi", "disk-sleep": "Esperando disco"}
        for p in datos:
            app = self.iconos.buscar(p["nombre"], (p["cmd"] or [""])[0])
            fila = self.m_det.append([self.iconos.pixbuf(app[1] if app else None), p["nombre"], str(p["pid"]),
                                      estados.get(p["estado"], p["estado"]), p["usuario"],
                                      f"{p['cpu']:.0f}", tam(p["mem"]), app[0] if app else " ".join(p["cmd"])[:120]])
            if str(p["pid"]) == sel:
                self.v_det.get_selection().select_iter(fila)
        GLib.idle_add(self.d_det.get_vadjustment().set_value, ajuste)

    def finalizar_detalle(self):
        modelo, it = self.v_det.get_selection().get_selected()
        if it:
            try:
                os.kill(int(modelo[it][2]), signal.SIGTERM)
            except PermissionError:
                self.aviso("No se pudo finalizar la tarea", "Hace falta permiso de administrador.")
            except ProcessLookupError:
                pass

    # ----------------------------------------------------- Servicios
    def pagina_servicios(self):
        caja = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        caja.pack_start(self.cabecera("Servicios", (
            ("Iniciar", "media-playback-start-symbolic", lambda: self.servicio("start")),
            ("Detener", "media-playback-stop-symbolic", lambda: self.servicio("stop")),
            ("Reiniciar", "view-refresh-symbolic", lambda: self.servicio("restart")),
        )), False, False, 0)
        self.m_srv = Gtk.ListStore(str, str, str, str)
        self.v_srv = Gtk.TreeView(model=self.m_srv)
        self.columna(self.v_srv, "Nombre", 0, 220)
        self.columna(self.v_srv, "Descripción", 1, 300, expandir=True)
        self.columna(self.v_srv, "Estado", 2, 110)
        self.columna(self.v_srv, "Tipo de inicio", 3, 120)
        caja.pack_start(self.con_desplazamiento(self.v_srv), True, True, 0)
        self.cargar_servicios()
        return caja

    def cargar_servicios(self):
        self.m_srv.clear()
        try:
            unidades = subprocess.run(
                ["systemctl", "list-units", "--type=service", "--all", "--no-pager", "--plain", "--no-legend"],
                capture_output=True, text=True, timeout=5).stdout.splitlines()
            archivos = subprocess.run(
                ["systemctl", "list-unit-files", "--type=service", "--no-pager", "--plain", "--no-legend"],
                capture_output=True, text=True, timeout=5).stdout.splitlines()
        except (OSError, subprocess.TimeoutExpired):
            return
        inicio = {}
        for linea in archivos:
            partes = linea.split()
            if len(partes) >= 2:
                inicio[partes[0]] = {"enabled": "Automático", "disabled": "Deshabilitado", "static": "Manual",
                                     "masked": "Bloqueado", "indirect": "Manual"}.get(partes[1], partes[1])
        for linea in unidades:
            partes = linea.split(None, 4)
            if len(partes) < 5 or partes[1] == "not-found":
                continue
            nombre, _carga, activo, sub, descr = partes
            estado = "En ejecución" if sub == "running" else ("Detenido" if activo != "active" else "Activo")
            self.m_srv.append([nombre.removesuffix(".service"), descr, estado, inicio.get(nombre, "Manual")])

    def servicio(self, accion):
        modelo, it = self.v_srv.get_selection().get_selected()
        if not it:
            return
        subprocess.run(["pkexec", "systemctl", accion, modelo[it][0] + ".service"])
        self.cargar_servicios()

    # ----------------------------------------------------- ciclo
    def actualizar_visible(self):
        visible = self.paginas.get_visible_child_name()
        if visible == "procesos":
            self.refrescar_procesos()
        elif visible == "rendimiento":
            self.refrescar_rendimiento()
        elif visible == "usuarios":
            self.refrescar_usuarios()
        elif visible == "detalles":
            self.refrescar_detalles()

    def actualizar(self):
        self.muestra.actualizar()
        self.actualizar_visible()
        return GLib.SOURCE_CONTINUE


def main():
    GLib.set_prgname("win11-tareas")
    app = Gtk.Application(application_id="org.xfce.Win11Tareas")

    def activar(aplicacion):
        ventanas = aplicacion.get_windows()
        if ventanas:  # ya abierto: traerlo al frente en vez de abrir otro
            ventanas[0].present()
            return
        proveedor = Gtk.CssProvider()
        proveedor.load_from_data(CSS.encode())
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(), proveedor, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        ventana = Administrador()
        aplicacion.add_window(ventana)
        ventana.show_all()

    app.connect("activate", activar)
    app.run(None)


if __name__ == "__main__":
    main()
