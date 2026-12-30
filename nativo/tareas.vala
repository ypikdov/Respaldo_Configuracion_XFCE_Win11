using Gtk;

namespace Win11Tareas {

private const string CSS = """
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
""";

private const string[] PAGINAS = { "procesos", "rendimiento", "arranque", "usuarios", "detalles", "servicios" };
private const string[] TITULOS = { "Procesos", "Rendimiento", "Aplicaciones de arranque", "Usuarios", "Detalles", "Servicios" };
private const string[] ICONOS = { "view-grid-symbolic", "utilities-system-monitor-symbolic", "system-run-symbolic",
                                 "system-users-symbolic", "view-list-symbolic", "preferences-system-symbolic" };
private const string[] SECCIONES = { "Aplicaciones", "Procesos en segundo plano", "Procesos del sistema" };

private string tam (double cantidad) {
    foreach (string u in new string[] { "B", "KB", "MB", "GB", "TB" }) {
        if (cantidad.abs () < 1024 || u == "TB")
            return u == "B" ? "%d B".printf ((int) cantidad) : "%.1f %s".printf (cantidad, u).replace (".", ",");
        cantidad /= 1024;
    }
    return "";
}

private string bits (double tasa) {
    return tasa >= 125000 ? "%.1f Mbps".printf (tasa * 8 / 1e6).replace (".", ",")
                          : "%.0f Kbps".printf (tasa * 8 / 1000);
}

private string porcentaje (double n) {
    return "%.1f %%".printf (n).replace (".", ",");
}

private string? calor (double pct) {
    if (pct < 0.5) return null;
    if (pct < 5) return "#fff4c4";
    if (pct < 15) return "#ffe9a8";
    if (pct < 35) return "#ffd97a";
    if (pct < 60) return "#ffc04d";
    return "#ff9c2a";
}

private Label rotulo (string texto, string? clase = null) {
    var etiqueta = new Label (texto);
    etiqueta.xalign = 0;
    if (clase != null)
        etiqueta.get_style_context ().add_class (clase);
    return etiqueta;
}

private async string consultar (string[] comando, uint timeout = 5000) {
    try {
        var lanzador = new SubprocessLauncher (SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE);
        lanzador.setenv ("LC_ALL", "C.UTF-8", true);
        var p = Win11Gio.lanzar (lanzador, comando);
        var cancelar = new Cancellable ();
        uint fuente = 0;
        fuente = Timeout.add (timeout, () => {
            fuente = 0;
            cancelar.cancel ();
            p.force_exit ();
            return Source.REMOVE;
        });
        try {
            string? texto;
            yield p.communicate_utf8_async (null, cancelar, out texto, null);
            return texto ?? "";
        } finally {
            if (fuente != 0)
                Source.remove (fuente);
        }
    } catch (Error e) {
        return "";
    }
}

private class Iconos {
    private HashTable<string, DesktopAppInfo> apps = new HashTable<string, DesktopAppInfo> (str_hash, str_equal);
    private HashTable<string, Gdk.Pixbuf> cache = new HashTable<string, Gdk.Pixbuf> (str_hash, str_equal);

    public Iconos () {
        foreach (var info in AppInfo.get_all ()) {
            var app = info as DesktopAppInfo;
            if (app == null)
                continue;
            string id = app.get_id () ?? "";
            if (id.has_suffix (".desktop"))
                id = id.substring (0, id.length - 8);
            string[] partes = id.split (".");
            string ultimo = partes.length != 0 ? partes[partes.length - 1] : "";
            string[] claves = { Path.get_basename (app.get_executable () ?? ""), app.get_startup_wm_class () ?? "", ultimo };
            foreach (var clave in claves) {
                var normal = clave.down ();
                if (normal != "" && normal != "." && !apps.contains (normal))
                    apps.insert (normal, app);
            }
        }
    }

    public DesktopAppInfo? buscar (Proceso p) {
        return apps.lookup (p.nombre.down ()) ?? apps.lookup (Path.get_basename (p.ejecutable).down ());
    }

    public Gdk.Pixbuf? buscar_icono (Icon? icono) {
        string clave = icono == null ? "" : (icono.to_string () ?? "");
        var existente = cache.lookup (clave);
        if (existente != null)
            return existente;
        var tema = IconTheme.get_default ();
        try {
            var consulta = icono == null ? null : tema.lookup_by_gicon (icono, 16, IconLookupFlags.FORCE_SIZE);
            var pix = consulta != null ? consulta.load_icon () : tema.load_icon ("system-run", 16, IconLookupFlags.FORCE_SIZE);
            cache.insert (clave, pix);
            return pix;
        } catch (Error e) {
            return null;
        }
    }
}

private class Grupo {
    public int seccion;
    public string nombre;
    public GenericArray<Proceso> miembros = new GenericArray<Proceso> ();
    public Gdk.Pixbuf? icono;
    public double cpu;
    public double disco;
    public uint64 mem;
    public Grupo (int seccion, string nombre, Gdk.Pixbuf? icono) {
        this.seccion = seccion;
        this.nombre = nombre;
        this.icono = icono;
    }
    public void agregar (Proceso p) {
        miembros.add (p);
        cpu += p.cpu;
        disco += p.disco;
        mem += p.memoria;
    }
}

private class Grafica : DrawingArea {
    private Historial datos;
    private Gdk.RGBA color;
    private double maximo;
    private bool rejilla;

    public Grafica (Historial datos, string color, double maximo, bool rejilla) {
        this.datos = datos;
        this.color.parse (color);
        this.maximo = maximo;
        this.rejilla = rejilla;
    }

    public override bool draw (Cairo.Context cr) {
        int w = get_allocated_width (), h = get_allocated_height ();
        cr.set_source_rgb (1, 1, 1);
        cr.paint ();
        if (rejilla) {
            cr.set_source_rgba (color.red, color.green, color.blue, 0.15);
            cr.set_line_width (1);
            for (int i = 1; i < 10; i++) {
                double x = w * i / 10 + 0.5, y = h * i / 10 + 0.5;
                cr.move_to (x, 0); cr.line_to (x, h);
                cr.move_to (0, y); cr.line_to (w, y);
            }
            cr.stroke ();
        }
        double limite = maximo;
        if (limite == 0) {
            limite = 1;
            foreach (double valor in datos.valores)
                limite = double.max (limite, valor);
            limite *= 1.2;
        }
        double paso = (double) w / (datos.valores.length - 1);
        cr.move_to (0, h);
        for (int i = 0; i < datos.valores.length; i++)
            cr.line_to (i * paso, h - double.min (datos.valores[i], limite) * (h - 1) / limite);
        cr.line_to (w, h);
        cr.close_path ();
        cr.set_source_rgba (color.red, color.green, color.blue, 0.12);
        cr.fill ();
        for (int i = 0; i < datos.valores.length; i++)
            cr.line_to (i * paso, h - double.min (datos.valores[i], limite) * (h - 1) / limite);
        cr.set_source_rgb (color.red, color.green, color.blue);
        cr.set_line_width (1.2);
        cr.stroke ();
        cr.rectangle (0.5, 0.5, w - 1, h - 1);
        cr.set_line_width (1);
        cr.stroke ();
        return false;
    }
}

private class Recurso {
    public Button boton;
    public Grafica mini;
    public Grafica grande;
    public Label lectura;
    public Grid datos;
    public string nombre;
    public Recurso (string nombre, Button boton, Grafica mini, Grafica grande, Label lectura, Grid datos) {
        this.nombre = nombre;
        this.boton = boton;
        this.mini = mini;
        this.grande = grande;
        this.lectura = lectura;
        this.datos = datos;
    }
}

private delegate void Accion ();

private class Administrador : ApplicationWindow {
    private Muestra datos;
    private Iconos iconos = new Iconos ();
    private Stack stack;
    private Stack recursos;
    private Box tarjetas;
    private HashTable<string, Recurso> graficas = new HashTable<string, Recurso> (str_hash, str_equal);
    private TreeView vista_procesos;
    private TreeView vista_detalles;
    private TreeView vista_inicio;
    private TreeView vista_servicios;
    private TreeStore procesos;
    private Gtk.ListStore detalles;
    private Gtk.ListStore usuarios;
    private Gtk.ListStore arranque;
    private Gtk.ListStore servicios;
    private ScrolledWindow scroll_procesos;
    private ScrolledWindow scroll_detalles;
    private TreeViewColumn col_cpu;
    private TreeViewColumn col_mem;
    private TreeViewColumn col_io;
    private Button finalizar_boton;
    private Button finalizar_detalles;
    private HashTable<string, bool> expandidos = new HashTable<string, bool> (str_hash, str_equal);
    private HashTable<string, string> entradas = new HashTable<string, string> (str_hash, str_equal);
    private HashTable<string, string> nombres_red = new HashTable<string, string> (str_hash, str_equal);
    private HashTable<string, string> ip4 = new HashTable<string, string> (str_hash, str_equal);
    private HashTable<string, string> ip6 = new HashTable<string, string> (str_hash, str_equal);
    private HashTable<string, bool> sesiones = new HashTable<string, bool> (str_hash, str_equal);
    private int64 ultima_red;
    private int64 ultimo_usuario;
    private bool cargando_servicios;
    private bool reconstruyendo;
    private string filtro = "";
    private string orden = "cpu";
    private bool descendente = true;
    private Wnck.Handle gestor;

    public Administrador (Gtk.Application aplicacion) {
        Object (application: aplicacion, title: "Administrador de tareas", default_width: 1000, default_height: 640,
                icon_name: "utilities-system-monitor");
        gestor = new Wnck.Handle (Wnck.ClientType.APPLICATION);
        datos = new Muestra ();
        expandidos.insert (SECCIONES[0], true);
        expandidos.insert (SECCIONES[1], true);
        var header = new HeaderBar ();
        header.title = "Administrador de tareas";
        header.show_close_button = true;
        header.pack_start (new Image.from_icon_name ("utilities-system-monitor", IconSize.MENU));
        header.pack_start (rotulo ("Administrador de tareas", "titulo-app"));
        var buscador = new SearchEntry ();
        buscador.name = "buscar";
        buscador.placeholder_text = "Escribe un nombre, publicador o PID para buscar";
        buscador.search_changed.connect (() => { filtro = buscador.text.strip ().casefold (); refrescar (); });
        header.custom_title = buscador;
        set_titlebar (header);
        title = "Administrador de tareas";
        var cuerpo = new Box (Orientation.HORIZONTAL, 0);
        add (cuerpo);
        var nav = new ListBox ();
        nav.name = "nav";
        nav.set_size_request (220, -1);
        cuerpo.pack_start (nav, false, false, 0);
        stack = new Stack ();
        stack.get_style_context ().add_class ("contenido");
        cuerpo.pack_start (stack, true, true, 0);
        Widget[] widgets = { pagina_procesos (), pagina_rendimiento (), pagina_inicio (),
                             pagina_usuarios (), pagina_detalles (), pagina_servicios () };
        for (int i = 0; i < PAGINAS.length; i++) {
            var row = new ListBoxRow ();
            var caja = new Box (Orientation.HORIZONTAL, 12);
            var marca = new Box (Orientation.HORIZONTAL, 0);
            marca.get_style_context ().add_class ("marca");
            caja.pack_start (marca, false, false, 0);
            caja.pack_start (new Image.from_icon_name (ICONOS[i], IconSize.MENU), false, false, 4);
            caja.pack_start (rotulo (TITULOS[i]), true, true, 0);
            row.add (caja);
            nav.add (row);
            stack.add_named (widgets[i], PAGINAS[i]);
        }
        nav.row_selected.connect (fila => {
            if (fila != null)
                stack.visible_child_name = PAGINAS[fila.get_index ()];
        });
        stack.notify["visible-child-name"].connect (() => {
            if (stack.visible_child_name == "servicios")
                cargar_servicios.begin ();
            else if (stack.visible_child_name == "arranque")
                cargar_arranque ();
            refrescar ();
        });
        string pagina = Environment.get_variable ("WIN11_TAREAS_PAGINA") ?? "";
        int indice = 0;
        for (int i = 0; i < PAGINAS.length; i++) {
            if (PAGINAS[i] == pagina)
                indice = i;
        }
        nav.select_row (nav.get_row_at_index (indice));
        refrescar ();
        uint reloj = Timeout.add_seconds (1, () => {
            datos.actualizar ();
            refrescar ();
            return Source.CONTINUE;
        });
        destroy.connect (() => { Source.remove (reloj); });
    }

    private static Box pagina (string nombre, out Box cabecera) {
        var caja = new Box (Orientation.VERTICAL, 0);
        cabecera = new Box (Orientation.HORIZONTAL, 4);
        cabecera.border_width = 12;
        cabecera.pack_start (rotulo (nombre, "titulo-pag"), true, true, 8);
        caja.pack_start (cabecera, false, false, 0);
        return caja;
    }

    private static Button comando (Box barra, string texto, string icono, owned Accion accion) {
        var b = new Button ();
        b.get_style_context ().add_class ("comando");
        var fila = new Box (Orientation.HORIZONTAL, 8);
        fila.pack_start (new Image.from_icon_name (icono, IconSize.MENU), false, false, 0);
        fila.pack_start (new Label (texto), false, false, 0);
        b.add (fila);
        b.get_accessible ().set_name (texto);
        b.clicked.connect (() => accion ());
        barra.pack_start (b, false, false, 0);
        return b;
    }

    private static ScrolledWindow desplazar (Widget contenido) {
        var scroll = new ScrolledWindow (null, null);
        scroll.set_policy (PolicyType.AUTOMATIC, PolicyType.AUTOMATIC);
        scroll.add (contenido);
        return scroll;
    }

    private TreeViewColumn columna (TreeView vista, string titulo, int indice, int ancho, bool expande = false,
                                    bool derecha = false, int fondo = -1, string? ordenar = null,
                                    int icono = -1, int peso = -1) {
        var col = new TreeViewColumn ();
        col.title = titulo;
        col.min_width = ancho;
        col.resizable = true;
        col.expand = expande;
        if (icono >= 0) {
            var img = new CellRendererPixbuf ();
            col.pack_start (img, false);
            col.add_attribute (img, "pixbuf", icono);
        }
        var celda = new CellRendererText ();
        celda.ellipsize = Pango.EllipsizeMode.END;
        if (derecha)
            celda.xalign = 1;
        col.pack_start (celda, true);
        col.add_attribute (celda, "text", indice);
        if (fondo >= 0)
            col.add_attribute (celda, "cell-background", fondo);
        if (peso >= 0)
            col.add_attribute (celda, "weight", peso);
        if (ordenar != null) {
            col.clickable = true;
            col.clicked.connect (() => {
                descendente = orden == ordenar ? !descendente : ordenar != "nombre";
                orden = ordenar;
                refrescar ();
            });
        }
        vista.append_column (col);
        return col;
    }

    private Widget pagina_procesos () {
        Box cab;
        var caja = pagina ("Procesos", out cab);
        comando (cab, "Ejecutar nueva tarea", "list-add-symbolic", nueva_tarea);
        finalizar_boton = comando (cab, "Finalizar tarea", "process-stop-symbolic", finalizar_grupo);
        procesos = new TreeStore (12, typeof (string), typeof (string), typeof (string), typeof (string),
            typeof (string), typeof (string), typeof (string), typeof (string), typeof (Gdk.Pixbuf),
            typeof (string), typeof (string), typeof (int));
        vista_procesos = new TreeView.with_model (procesos);
        vista_procesos.enable_search = false;
        columna (vista_procesos, "Nombre", 0, 245, true, false, -1, "nombre", 8, 11);
        columna (vista_procesos, "Estado", 1, 90);
        col_cpu = columna (vista_procesos, "CPU", 2, 80, false, true, 5, "cpu");
        col_mem = columna (vista_procesos, "Memoria", 3, 100, false, true, 6, "mem");
        col_io = columna (vista_procesos, "Disco", 4, 100, false, true, 7, "disco");
        vista_procesos.row_expanded.connect ((it, path) => {
            if (!reconstruyendo)
                expandidos.insert (cadena (procesos, it, 9), true);
        });
        vista_procesos.row_collapsed.connect ((it, path) => {
            if (!reconstruyendo)
                expandidos.remove (cadena (procesos, it, 9));
        });
        vista_procesos.get_selection ().changed.connect (() => {
            finalizar_boton.sensitive = seleccion (vista_procesos, 10) != "";
        });
        finalizar_boton.sensitive = false;
        scroll_procesos = desplazar (vista_procesos);
        caja.pack_start (scroll_procesos, true, true, 0);
        return caja;
    }

    private static string cadena (TreeModel modelo, TreeIter it, int col) {
        string? valor;
        modelo.get (it, col, out valor, -1);
        return valor ?? "";
    }

    private static string seleccion (TreeView vista, int col) {
        TreeModel modelo;
        TreeIter it;
        return vista.get_selection ().get_selected (out modelo, out it) ? cadena (modelo, it, col) : "";
    }

    private bool coincide (Proceso p) {
        return filtro == "" || filtro in p.nombre.casefold () || filtro == p.pid.to_string () || filtro in p.cmd.casefold ();
    }

    private void sumar_arbol (Grupo grupo, Proceso p, HashTable<int, GenericArray<Proceso>> hijos,
                              HashTable<int, bool> vistos) {
        if (vistos.contains (p.pid))
            return;
        vistos.insert (p.pid, true);
        grupo.agregar (p);
        var ramas = hijos.lookup (p.pid);
        if (ramas != null) {
            foreach (var h in ramas)
                sumar_arbol (grupo, h, hijos, vistos);
        }
    }

    private GenericArray<Grupo> agrupar () {
        var hijos = new HashTable<int, GenericArray<Proceso>> (direct_hash, direct_equal);
        var vistos = new HashTable<int, bool> (direct_hash, direct_equal);
        var grupos = new GenericArray<Grupo> ();
        foreach (var p in datos.lista) {
            var ramas = hijos.lookup (p.padre);
            if (ramas == null) {
                ramas = new GenericArray<Proceso> ();
                hijos.insert (p.padre, ramas);
            }
            ramas.add (p);
        }
        unowned var pantalla = gestor.get_default_screen ();
        if (pantalla != null) {
            pantalla.force_update ();
            foreach (unowned var w in pantalla.get_windows ()) {
                if (w.get_window_type () != Wnck.WindowType.NORMAL || w.is_skip_tasklist ())
                    continue;
                var p = datos.procesos.lookup (w.get_pid ());
                if (p == null || vistos.contains (p.pid))
                    continue;
                while (true) {
                    var padre = datos.procesos.lookup (p.padre);
                    if (padre == null || padre.pid == p.pid || padre.nombre != p.nombre)
                        break;
                    p = padre;
                }
                if (vistos.contains (p.pid))
                    continue;
                var app = iconos.buscar (p);
                string nombre = app != null ? app.get_display_name () : w.get_class_group_name ();
                var pix = app == null ? w.get_mini_icon () : iconos.buscar_icono (app.get_icon ());
                if (p.pid == Posix.getpid ()) {
                    nombre = "Administrador de tareas";
                    pix = iconos.buscar_icono (new ThemedIcon ("utilities-system-monitor"));
                }
                var grupo = new Grupo (0, nombre != null && nombre != "" ? nombre : p.nombre, pix);
                sumar_arbol (grupo, p, hijos, vistos);
                grupos.add (grupo);
            }
        }
        var fondo = new HashTable<string, Grupo> (str_hash, str_equal);
        foreach (var p in datos.lista) {
            if (vistos.contains (p.pid))
                continue;
            string clave = "%d/%s".printf (p.propio ? 1 : 2, p.nombre);
            var grupo = fondo.lookup (clave);
            if (grupo == null) {
                var app = iconos.buscar (p);
                grupo = new Grupo (p.propio ? 1 : 2, app != null && p.propio ? app.get_display_name () : p.nombre,
                                   iconos.buscar_icono (app == null ? null : app.get_icon ()));
                fondo.insert (clave, grupo);
                grupos.add (grupo);
            }
            grupo.agregar (p);
        }
        return grupos;
    }

    private static int comparar (double a, double b) {
        return a == b ? 0 : a < b ? -1 : 1;
    }

    private void fila_proceso (TreeIter padre, string nombre, string id, string pids, double cpu, uint64 memoria,
                               double io, Gdk.Pixbuf? pix, bool hijo, string elegido) {
        TreeIter it;
        procesos.append (out it, padre);
        double total = double.max (datos.mem_total, 1);
        procesos.set (it, 0, nombre, 1, "", 2, porcentaje (cpu), 3, tam (memoria),
            4, "%.1f MB/s".printf (io / 1e6).replace (".", ","), 5, calor (cpu),
            6, hijo ? null : calor (memoria * 200.0 / total), 7, hijo ? null : calor (io / 1e5),
            8, pix, 9, id, 10, pids, 11, (int) Pango.Weight.NORMAL, -1);
        if (elegido == id)
            vista_procesos.get_selection ().select_iter (it);
    }

    private void refrescar_procesos () {
        var grupos = agrupar ();
        grupos.sort_values_with_data ((a, b) => {
            int diferencia;
            switch (this.orden) {
                case "nombre": diferencia = strcmp (a.nombre.casefold (), b.nombre.casefold ()); break;
                case "mem": diferencia = comparar (a.mem, b.mem); break;
                case "disco": diferencia = comparar (a.disco, b.disco); break;
                default: diferencia = comparar (a.cpu, b.cpu); break;
            }
            return this.descendente ? -diferencia : diferencia;
        });
        col_cpu.title = "%.0f%%\nCPU".printf (datos.cpu);
        col_mem.title = "%.0f%%\nMemoria".printf (datos.mem_pct ());
        col_io.title = "%.0f%%\nDisco".printf (datos.disco_pct);
        string elegido = seleccion (vista_procesos, 9);
        double ajuste = scroll_procesos.vadjustment.value;
        reconstruyendo = true;
        procesos.clear ();
        for (int i = 0; i < SECCIONES.length; i++) {
            string seccion = SECCIONES[i];
            var filtrados = new GenericArray<Grupo> ();
            foreach (var grupo in grupos) {
                if (grupo.seccion != i)
                    continue;
                bool mostrar = filtro == "" || filtro in grupo.nombre.casefold ();
                if (!mostrar) {
                    foreach (var p in grupo.miembros) {
                        if (coincide (p)) {
                            mostrar = true;
                            break;
                        }
                    }
                }
                if (mostrar)
                    filtrados.add (grupo);
            }
            if (filtrados.length == 0)
                continue;
            TreeIter cab;
            procesos.append (out cab, null);
            procesos.set (cab, 0, "%s (%u)".printf (seccion, filtrados.length), 1, "", 2, "", 3, "", 4, "",
                          9, seccion, 10, "", 11, (int) Pango.Weight.BOLD, -1);
            foreach (var grupo in filtrados) {
                string id = seccion + "/" + grupo.nombre + "/" + grupo.miembros.get (0).pid.to_string ();
                var etiqueta = grupo.miembros.length == 1 ? grupo.nombre
                             : "%s (%u)".printf (grupo.nombre, grupo.miembros.length);
                var pids = new StringBuilder ();
                foreach (var p in grupo.miembros) {
                    if (pids.len != 0)
                        pids.append_c (' ');
                    pids.append (p.pid.to_string ());
                }
                TreeIter fila;
                procesos.append (out fila, cab);
                double total = double.max (datos.mem_total, 1);
                procesos.set (fila, 0, etiqueta, 1, "", 2, porcentaje (grupo.cpu), 3, tam (grupo.mem),
                    4, "%.1f MB/s".printf (grupo.disco / 1e6).replace (".", ","), 5, calor (grupo.cpu),
                    6, calor (grupo.mem * 200.0 / total), 7, calor (grupo.disco / 1e5), 8, grupo.icono,
                    9, id, 10, pids.str, 11, (int) Pango.Weight.NORMAL, -1);
                if (grupo.miembros.length > 1) {
                    grupo.miembros.sort_values ((a, b) => comparar (b.cpu, a.cpu));
                    foreach (var p in grupo.miembros)
                        fila_proceso (fila, "%s  ·  PID %d".printf (p.nombre, p.pid), "pid:" + p.pid.to_string (),
                                      p.pid.to_string (), p.cpu, p.memoria, p.disco, grupo.icono, true, elegido);
                }
                if (expandidos.contains (id))
                    vista_procesos.expand_row (procesos.get_path (fila), false);
                if (id == elegido)
                    vista_procesos.get_selection ().select_iter (fila);
            }
            if (expandidos.contains (seccion) || filtro != "")
                vista_procesos.expand_row (procesos.get_path (cab), false);
        }
        reconstruyendo = false;
        Idle.add (() => { scroll_procesos.vadjustment.value = ajuste; return Source.REMOVE; });
    }

    private void aviso (string titulo, string texto) {
        var dialogo = new MessageDialog (this, DialogFlags.MODAL, MessageType.WARNING, ButtonsType.OK, "%s", titulo);
        dialogo.format_secondary_text ("%s", texto);
        dialogo.run ();
        dialogo.destroy ();
    }

    private void terminar (string pids) {
        bool permiso = false;
        foreach (var token in campos (pids)) {
            var p = datos.procesos.lookup (int.parse (token));
            if (p != null && p.pid > 1 && p.sigue_activo () && Posix.kill (p.pid, Posix.Signal.TERM) != 0
                && Posix.errno == Posix.EPERM)
                permiso = true;
        }
        if (permiso)
            aviso ("No se pudo finalizar la tarea", "Es un proceso del sistema o de otro usuario. Hace falta permiso de administrador.");
    }

    private void finalizar_grupo () {
        terminar (seleccion (vista_procesos, 10));
    }

    private void nueva_tarea () {
        var dialogo = new Dialog.with_buttons ("Crear nueva tarea", this, DialogFlags.MODAL, "Cancelar",
                                               ResponseType.CANCEL, "Aceptar", ResponseType.OK);
        dialogo.set_default_response (ResponseType.OK);
        unowned var interior = (Gtk.Box) Win11Gtk.contenido (dialogo);
        interior.border_width = 16;
        interior.spacing = 10;
        interior.add (rotulo ("Escribe el nombre del programa, carpeta o documento que quieres abrir."));
        var entrada = new Entry ();
        entrada.activates_default = true;
        interior.add (entrada);
        dialogo.show_all ();
        if (dialogo.run () == ResponseType.OK) {
            string texto = entrada.text.strip ();
            string ruta = texto.has_prefix ("~/") ? Path.build_filename (Environment.get_home_dir (), texto.substring (2)) : texto;
            if (texto != "") {
                try {
                    if (FileUtils.test (ruta, FileTest.EXISTS))
                        Win11Gio.crear ({ "exo-open", ruta }, SubprocessFlags.NONE);
                    else
                        Process.spawn_command_line_async (texto);
                } catch (Error e) {
                    aviso ("No se pudo abrir", e.message);
                }
            }
        }
        dialogo.destroy ();
    }

    private Widget pagina_detalles () {
        Box cab;
        var caja = pagina ("Detalles", out cab);
        finalizar_detalles = comando (cab, "Finalizar tarea", "process-stop-symbolic",
                                      () => terminar (seleccion (vista_detalles, 2)));
        detalles = new Gtk.ListStore (8, typeof (Gdk.Pixbuf), typeof (string), typeof (string), typeof (string),
                                       typeof (string), typeof (string), typeof (string), typeof (string));
        vista_detalles = new TreeView.with_model (detalles);
        columna (vista_detalles, "Nombre", 1, 190, false, false, -1, "nombre", 0);
        columna (vista_detalles, "PID", 2, 65, false, true, -1, "pid");
        columna (vista_detalles, "Estado", 3, 100);
        columna (vista_detalles, "Usuario", 4, 100);
        columna (vista_detalles, "CPU", 5, 70, false, true, -1, "cpu");
        columna (vista_detalles, "Memoria", 6, 85, false, true, -1, "mem");
        columna (vista_detalles, "Descripción", 7, 150, true);
        vista_detalles.get_selection ().changed.connect (() => {
            finalizar_detalles.sensitive = seleccion (vista_detalles, 2) != "";
        });
        finalizar_detalles.sensitive = false;
        scroll_detalles = desplazar (vista_detalles);
        caja.pack_start (scroll_detalles, true, true, 0);
        return caja;
    }

    private static string estado_proceso (string id) {
        switch (id) {
            case "R": case "S": case "I": return "En ejecución";
            case "T": case "t": return "Suspendido";
            case "Z": return "Zombi";
            case "D": return "Esperando disco";
            default: return id;
        }
    }

    private void refrescar_detalles () {
        var lista = new GenericArray<Proceso> ();
        foreach (var p in datos.lista) {
            if (coincide (p))
                lista.add (p);
        }
        lista.sort_values_with_data ((a, b) => {
            int diferencia;
            switch (this.orden) {
                case "nombre": diferencia = strcmp (a.nombre.casefold (), b.nombre.casefold ()); break;
                case "pid": diferencia = comparar (a.pid, b.pid); break;
                case "mem": diferencia = comparar (a.memoria, b.memoria); break;
                case "disco": diferencia = comparar (a.disco, b.disco); break;
                default: diferencia = comparar (a.cpu, b.cpu); break;
            }
            return this.descendente ? -diferencia : diferencia;
        });
        string pid = seleccion (vista_detalles, 2);
        double ajuste = scroll_detalles.vadjustment.value;
        detalles.clear ();
        foreach (var p in lista) {
            TreeIter it;
            detalles.append (out it);
            var app = iconos.buscar (p);
            string id = p.pid.to_string ();
            detalles.set (it, 0, iconos.buscar_icono (app == null ? null : app.get_icon ()), 1, p.nombre,
                          2, id, 3, estado_proceso (p.estado), 4, p.usuario, 5, "%.0f".printf (p.cpu),
                          6, tam (p.memoria), 7, app != null ? app.get_display_name () : p.cmd, -1);
            if (pid == id)
                vista_detalles.get_selection ().select_iter (it);
        }
        Idle.add (() => { scroll_detalles.vadjustment.value = ajuste; return Source.REMOVE; });
    }

    private Widget pagina_rendimiento () {
        Box cab;
        var caja = pagina ("Rendimiento", out cab);
        var cuerpo = new Box (Orientation.HORIZONTAL, 12);
        cuerpo.border_width = 12;
        caja.pack_start (cuerpo, true, true, 0);
        tarjetas = new Box (Orientation.VERTICAL, 4);
        var lateral = desplazar (tarjetas);
        lateral.set_policy (PolicyType.NEVER, PolicyType.AUTOMATIC);
        lateral.set_size_request (240, -1);
        cuerpo.pack_start (lateral, false, false, 0);
        recursos = new Stack ();
        cuerpo.pack_start (recursos, true, true, 0);
        crear_recurso ("cpu", "CPU", "#117dbb", datos.modelo, 100);
        crear_recurso ("mem", "Memoria", "#8b12ae", tam (datos.mem_total), 100);
        crear_recurso ("disco", "Disco 0 (C:)", "#4da60c", datos.modelo_disco, 100);
        actualizar_tarjetas ();
        elegir_recurso ("cpu");
        return caja;
    }

    private void crear_recurso (string clave, string nombre, string color, string modelo, double maximo) {
        var tarjeta = new Button ();
        tarjeta.get_style_context ().add_class ("tarjeta");
        var fila = new Box (Orientation.HORIZONTAL, 10);
        var historial = datos.historial (clave);
        var mini = new Grafica (historial, color, maximo, false);
        mini.set_size_request (70, 46);
        fila.pack_start (mini, false, false, 0);
        var textos = new Box (Orientation.VERTICAL, 2);
        textos.valign = Align.CENTER;
        textos.pack_start (rotulo (nombre, "t-nombre"), false, false, 0);
        var lectura = rotulo ("", "t-valor");
        textos.pack_start (lectura, false, false, 0);
        fila.pack_start (textos, true, true, 0);
        tarjeta.add (fila);
        tarjeta.clicked.connect (() => { elegir_recurso (clave); refrescar_rendimiento (); });
        tarjetas.pack_start (tarjeta, false, false, 0);
        tarjeta.show_all ();

        var detalle = new Box (Orientation.VERTICAL, 4);
        var superior = new Box (Orientation.HORIZONTAL, 5);
        superior.pack_start (rotulo (nombre, "g-titulo"), true, true, 0);
        superior.pack_end (rotulo (modelo, "g-modelo"), false, false, 0);
        detalle.pack_start (superior, false, false, 0);
        var espacio = new Box (Orientation.HORIZONTAL, 0);
        string etiqueta = clave == "cpu" ? "% de uso" : clave == "mem" ? "Uso de memoria" :
                          clave == "disco" ? "Tiempo activo" : "Rendimiento";
        espacio.pack_start (rotulo (etiqueta, "g-eti"), true, true, 0);
        if (maximo > 0)
            espacio.pack_end (rotulo ("100%", "g-eti"), false, false, 0);
        detalle.pack_start (espacio, false, false, 0);
        var grafica = new Grafica (historial, color, maximo, true);
        grafica.set_size_request (150, 100);
        detalle.pack_start (grafica, true, true, 0);
        var pie = new Box (Orientation.HORIZONTAL, 4);
        pie.pack_start (rotulo ("60 segundos", "g-eti"), true, true, 0);
        pie.pack_end (rotulo ("0", "g-eti"), false, false, 0);
        detalle.pack_start (pie, false, false, 0);
        var grid = new Grid ();
        grid.column_spacing = 28;
        grid.row_spacing = 2;
        grid.margin_top = 10;
        detalle.pack_start (grid, false, false, 0);
        recursos.add_named (detalle, clave);
        detalle.show_all ();
        graficas.insert (clave, new Recurso (nombre, tarjeta, mini, grafica, lectura, grid));
    }

    private void elegir_recurso (string clave) {
        var iterador = HashTableIter<string, Recurso> (graficas);
        unowned string k;
        unowned Recurso recurso;
        while (iterador.next (out k, out recurso)) {
            var estilo = recurso.boton.get_style_context ();
            if (k == clave)
                estilo.add_class ("activa");
            else
                estilo.remove_class ("activa");
        }
        recursos.visible_child_name = clave;
    }

    private void actualizar_tarjetas () {
        var existentes = datos.redes.get_keys ();
        existentes.sort ((a, b) => strcmp (a, b));
        foreach (unowned string nic in existentes) {
            string clave = "red:" + nic;
            if (!graficas.contains (clave))
                crear_recurso (clave, nic.has_prefix ("w") ? "Wi-Fi" : "Ethernet", "#a74f01", nic, 0);
        }
        var iter = HashTableIter<string, Recurso> (graficas);
        unowned string clave;
        unowned Recurso recurso;
        while (iter.next (out clave, out recurso)) {
            if (!clave.has_prefix ("red:") || datos.redes.contains (clave.substring (4)))
                continue;
            if (recursos.visible_child_name == clave)
                elegir_recurso ("cpu");
            recurso.boton.destroy ();
            recursos.get_child_by_name (clave).destroy ();
            iter.remove ();
        }
    }

    private static void metricas (Grid grid, string[] grandes, string[] pequenos) {
        foreach (unowned var hijo in grid.get_children ())
            hijo.destroy ();
        for (int i = 0; i + 1 < grandes.length; i += 2) {
            int columna = (i / 2) % 2, fila = (i / 4) * 2;
            grid.attach (rotulo (grandes[i], "g-eti"), columna, fila, 1, 1);
            grid.attach (rotulo (grandes[i + 1], "g-dato"), columna, fila + 1, 1, 1);
        }
        for (int i = 0; i + 1 < pequenos.length; i += 2) {
            grid.attach (rotulo (pequenos[i], "g-eti"), 2, i / 2, 1, 1);
            grid.attach (rotulo (pequenos[i + 1], "g-dato-p"), 3, i / 2, 1, 1);
        }
        grid.show_all ();
    }

    private async void consultar_red () {
        string r = yield consultar ({ "ip", "-o", "addr", "show" }, 1800);
        ip4.remove_all ();
        ip6.remove_all ();
        foreach (var linea in r.split ("\n")) {
            var c = campos (linea);
            if (c.length < 4)
                continue;
            string nic = c[1].split ("@", 2)[0];
            string ip = c[3].split ("/", 2)[0];
            if (c[2] == "inet" && !ip4.contains (nic))
                ip4.insert (nic, ip);
            if (c[2] == "inet6" && !ip6.contains (nic))
                ip6.insert (nic, ip);
        }
        string conexiones = yield consultar ({ "nmcli", "-t", "-e", "no", "-f", "DEVICE,CONNECTION", "dev" }, 1500);
        nombres_red.remove_all ();
        foreach (var linea in conexiones.split ("\n")) {
            var p = linea.split (":", 2);
            if (p.length == 2 && p[1] != "")
                nombres_red.insert (p[0], p[1]);
        }
        if (stack.visible_child_name == "rendimiento")
            refrescar_rendimiento ();
    }

    private void refrescar_rendimiento () {
        actualizar_tarjetas ();
        string frecuencia = datos.mhz > 0 ? "%.2f GHz".printf (datos.mhz / 1000).replace (".", ",") : "—";
        string tipo = datos.rotacional ? "HDD" : "SSD";
        graficas.lookup ("cpu").lectura.label = "%.0f%%  %s".printf (datos.cpu, frecuencia);
        graficas.lookup ("mem").lectura.label = "%s/%s (%.0f%%)".printf (
            tam (datos.mem_total - datos.mem_libre), tam (datos.mem_total), datos.mem_pct ());
        graficas.lookup ("disco").lectura.label = "%s\n%.0f%%".printf (tipo, datos.disco_pct);
        var iterador = HashTableIter<string, Recurso> (graficas);
        unowned string nombre;
        unowned Recurso recurso;
        while (iterador.next (out nombre, out recurso)) {
            if (nombre.has_prefix ("red:")) {
                var red = datos.redes.lookup (nombre.substring (4));
                if (red != null)
                    recurso.lectura.label = "E: %s R: %s".printf (bits (red.envio), bits (red.recepcion));
            }
            recurso.mini.queue_draw ();
        }
        string clave = recursos.visible_child_name ?? "cpu";
        var actual = graficas.lookup (clave);
        if (actual == null)
            return;
        actual.grande.queue_draw ();
        if (clave == "cpu") {
            int t = (int) datos.tiempo_activo;
            string tiempo = "%d:%02d:%02d:%02d".printf (t / 86400, t / 3600 % 24, t / 60 % 60, t % 60);
            metricas (actual.datos, { "Uso", "%.0f%%".printf (datos.cpu), "Velocidad", frecuencia,
                "Procesos", datos.lista.length.to_string (), "Subprocesos", datos.hilos.to_string (), "Tiempo activo", tiempo },
                { "Velocidad base:", datos.velocidad_base > 0 ? "%.2f GHz".printf (datos.velocidad_base / 1000).replace (".", ",") : "—",
                  "Sockets:", datos.sockets.to_string (), "Núcleos:", datos.nucleos.to_string (), "Procesadores lógicos:",
                  datos.logicos.to_string (), "Virtualización:", datos.virtualizacion ? "Habilitado" : "—" });
        } else if (clave == "mem") {
            metricas (actual.datos, { "En uso", tam (datos.mem_total - datos.mem_libre), "Disponible", tam (datos.mem_libre),
                "En caché", tam (datos.mem_cache), "Archivo de paginación (swap)",
                "%s/%s".printf (tam (datos.swap_total - datos.swap_libre), tam (datos.swap_total)) },
                { "Total:", tam (datos.mem_total), "Compartida:", tam (datos.mem_compartida) });
        } else if (clave == "disco") {
            Posix.statvfs fs = {};
            Posix.statvfs_exec ("/", out fs);
            metricas (actual.datos, { "Tiempo activo", "%.0f%%".printf (datos.disco_pct),
                "Velocidad de lectura", tam (datos.lectura) + "/s", "Velocidad de escritura", tam (datos.escritura) + "/s",
                "Libre en /", tam ((double) fs.f_bavail * fs.f_frsize) },
                { "Capacidad:", tam ((double) fs.f_blocks * fs.f_frsize), "Tipo:", tipo,
                  "Disco del sistema:", "Sí", "Modelo:", datos.modelo_disco });
        } else {
            if (get_monotonic_time () - ultima_red > 4000000) {
                ultima_red = get_monotonic_time ();
                consultar_red.begin ();
            }
            string nic = clave.substring (4);
            var red = datos.redes.lookup (nic);
            if (red != null)
                metricas (actual.datos, { "Enviar", bits (red.envio), "Recibir", bits (red.recepcion) },
                    { "Nombre del adaptador:", nic, "SSID:", nic.has_prefix ("w") ? nombres_red.lookup (nic) ?? "—" : "—",
                      "Tipo de conexión:", nic.has_prefix ("w") ? "802.11 (Wi-Fi)" : "Ethernet",
                      "Dirección IPv4:", ip4.lookup (nic) ?? "—", "Dirección IPv6:", ip6.lookup (nic) ?? "—",
                      "Estado:", ip4.contains (nic) ? "Conectado" : "Desconectado" });
        }
    }

    private Widget pagina_inicio () {
        Box cab;
        var caja = pagina ("Aplicaciones de arranque", out cab);
        comando (cab, "Habilitar", "object-select-symbolic", () => cambiar_arranque (true));
        comando (cab, "Deshabilitar", "action-unavailable-symbolic", () => cambiar_arranque (false));
        arranque = new Gtk.ListStore (6, typeof (Gdk.Pixbuf), typeof (string), typeof (string),
                                       typeof (string), typeof (string), typeof (string));
        vista_inicio = new TreeView.with_model (arranque);
        columna (vista_inicio, "Nombre", 1, 225, true, false, -1, null, 0);
        columna (vista_inicio, "Descripción", 2, 220, true);
        columna (vista_inicio, "Estado", 3, 105);
        columna (vista_inicio, "Impacto de inicio", 4, 105);
        caja.pack_start (desplazar (vista_inicio), true, true, 0);
        return caja;
    }

    private const string GRUPO = "Desktop Entry";

    private static string clave (KeyFile archivo, string nombre, string respaldo = "") {
        try {
            return archivo.get_string (GRUPO, nombre);
        } catch (KeyFileError e) {
            return respaldo;
        }
    }

    private static string localizado (KeyFile archivo, string nombre, string respaldo) {
        try {
            return archivo.get_locale_string (GRUPO, nombre);
        } catch (KeyFileError e) {
            return respaldo;
        }
    }

    private void leer_entradas (string carpeta) {
        try {
            var dir = Dir.open (carpeta);
            unowned string? nombre;
            while ((nombre = dir.read_name ()) != null) {
                if (nombre.has_suffix (".desktop"))
                    entradas.insert (nombre, Path.build_filename (carpeta, nombre));
            }
        } catch (FileError e) {
            return;
        }
    }

    private void cargar_arranque () {
        entradas.remove_all ();
        unowned string[] sistemas = Win11Gio.directorios_configuracion ();
        for (int i = sistemas.length - 1; i >= 0; i--)
            leer_entradas (Path.build_filename (sistemas[i], "autostart"));
        leer_entradas (Path.build_filename (Environment.get_user_config_dir (), "autostart"));
        string marcado = seleccion (vista_inicio, 5);
        arranque.clear ();
        var ordenadas = entradas.get_keys ();
        ordenadas.sort ((a, b) => strcmp (a, b));
        foreach (unowned string nombre in ordenadas) {
            var clavef = new KeyFile ();
            try {
                clavef.load_from_file (entradas.lookup (nombre), KeyFileFlags.NONE);
            } catch (Error e) {
                continue;
            }
            if (!clavef.has_group (GRUPO))
                continue;
            string solo = clave (clavef, "OnlyShowIn"), ninguno = clave (clavef, "NotShowIn");
            if ((solo != "" && !("XFCE" in solo.split (";"))) || "XFCE" in ninguno.split (";"))
                continue;
            bool oculto = clave (clavef, "Hidden").down () == "true" ||
                          clave (clavef, "X-GNOME-Autostart-enabled").down () == "false";
            string n_icono = clave (clavef, "Icon", "system-run");
            Icon icono = n_icono.has_prefix ("/") ? (Icon) new FileIcon (File.new_for_path (n_icono))
                                                  : (Icon) new ThemedIcon (n_icono);
            TreeIter it;
            arranque.append (out it);
            arranque.set (it, 0, iconos.buscar_icono (icono), 1, localizado (clavef, "Name", nombre),
                          2, localizado (clavef, "Comment", ""), 3, oculto ? "Deshabilitado" : "Habilitado",
                          4, "No medido", 5, nombre, -1);
            if (marcado == nombre)
                vista_inicio.get_selection ().select_iter (it);
        }
    }

    private void cambiar_arranque (bool habilitar) {
        string nombre = seleccion (vista_inicio, 5);
        string? origen = entradas.lookup (nombre);
        if (origen == null)
            return;
        try {
            var ini = new KeyFile ();
            ini.load_from_file (origen, KeyFileFlags.KEEP_COMMENTS | KeyFileFlags.KEEP_TRANSLATIONS);
            if (habilitar)
                ini.set_boolean (GRUPO, "X-GNOME-Autostart-enabled", true);
            ini.set_boolean (GRUPO, "Hidden", !habilitar);
            string carpeta = Path.build_filename (Environment.get_user_config_dir (), "autostart");
            if (DirUtils.create_with_parents (carpeta, 0755) != 0)
                throw new IOError.FAILED ("No se pudo crear la carpeta de arranque.");
            FileUtils.set_contents_full (Path.build_filename (carpeta, nombre), ini.to_data (), -1,
                                         FileSetContentsFlags.CONSISTENT, 0644);
            cargar_arranque ();
        } catch (Error e) {
            aviso ("No se pudo actualizar la aplicación de arranque", e.message);
        }
    }

    private Widget pagina_usuarios () {
        Box cab;
        var caja = pagina ("Usuarios", out cab);
        usuarios = new Gtk.ListStore (6, typeof (string), typeof (string), typeof (string), typeof (string),
                                       typeof (string), typeof (string));
        var vista = new TreeView.with_model (usuarios);
        columna (vista, "Usuario", 0, 210, true);
        columna (vista, "Estado", 1, 100);
        columna (vista, "CPU", 2, 80, false, true, 4);
        columna (vista, "Memoria", 3, 110, false, true, 5);
        caja.pack_start (desplazar (vista), true, true, 0);
        return caja;
    }

    private async void consultar_sesiones () {
        string texto = yield consultar ({ "who" }, 1500);
        sesiones.remove_all ();
        sesiones.insert (Environment.get_user_name (), true);
        foreach (string linea in texto.split ("\n")) {
            var p = campos (linea);
            if (p.length > 0)
                sesiones.insert (p[0], true);
        }
        if (stack.visible_child_name == "usuarios")
            refrescar_usuarios ();
    }

    private void refrescar_usuarios () {
        if (get_monotonic_time () - ultimo_usuario > 6000000) {
            ultimo_usuario = get_monotonic_time ();
            consultar_sesiones.begin ();
        }
        sesiones.insert (Environment.get_user_name (), true);
        var nombres = sesiones.get_keys ();
        nombres.sort ((a, b) => strcmp (a, b));
        usuarios.clear ();
        foreach (unowned string usuario in nombres) {
            double cpu = 0;
            uint64 mem = 0;
            foreach (var p in datos.lista) {
                if (p.usuario == usuario) {
                    cpu += p.cpu;
                    mem += p.memoria;
                }
            }
            string real = usuario;
            unowned var cuenta = Posix.getpwnam (usuario);
            if (cuenta != null) {
                string[] gecos = cuenta.pw_gecos.split (",", 2);
                if (gecos.length > 0 && gecos[0] != "" && gecos[0] != usuario)
                    real = "%s (%s)".printf (gecos[0], usuario);
            }
            TreeIter it;
            usuarios.append (out it);
            usuarios.set (it, 0, real, 1, "Conectado", 2, porcentaje (cpu), 3, tam (mem),
                          4, calor (cpu), 5, calor (mem * 400.0 / double.max (1, datos.mem_total)), -1);
        }
    }

    private Widget pagina_servicios () {
        Box cab;
        var caja = pagina ("Servicios", out cab);
        comando (cab, "Iniciar", "media-playback-start-symbolic", () => operar_servicio ("start"));
        comando (cab, "Detener", "media-playback-stop-symbolic", () => operar_servicio ("stop"));
        comando (cab, "Reiniciar", "view-refresh-symbolic", () => operar_servicio ("restart"));
        servicios = new Gtk.ListStore (4, typeof (string), typeof (string), typeof (string), typeof (string));
        vista_servicios = new TreeView.with_model (servicios);
        columna (vista_servicios, "Nombre", 0, 200);
        columna (vista_servicios, "Descripción", 1, 280, true);
        columna (vista_servicios, "Estado", 2, 110);
        columna (vista_servicios, "Tipo de inicio", 3, 105);
        caja.pack_start (desplazar (vista_servicios), true, true, 0);
        return caja;
    }

    private async void cargar_servicios () {
        if (cargando_servicios)
            return;
        cargando_servicios = true;
        var tipos = new HashTable<string, string> (str_hash, str_equal);
        string archivos = yield consultar ({ "systemctl", "list-unit-files", "--type=service", "--no-pager", "--plain", "--no-legend" });
        foreach (var linea in archivos.split ("\n")) {
            string[] p = campos (linea);
            if (p.length < 2)
                continue;
            string estado;
            switch (p[1]) {
                case "enabled": case "enabled-runtime": estado = "Automático"; break;
                case "disabled": estado = "Deshabilitado"; break;
                case "static": case "indirect": estado = "Manual"; break;
                case "masked": case "masked-runtime": estado = "Bloqueado"; break;
                default: estado = p[1]; break;
            }
            tipos.insert (p[0], estado);
        }
        string unidades = yield consultar ({ "systemctl", "list-units", "--type=service", "--all",
                                             "--no-pager", "--plain", "--no-legend" });
        string elegida = seleccion (vista_servicios, 0);
        servicios.clear ();
        foreach (var linea in unidades.split ("\n")) {
            string[] p = campos (linea, 5);
            if (p.length < 5 || p[1] == "not-found" || !p[0].has_suffix (".service"))
                continue;
            string nombre = p[0].substring (0, p[0].length - ".service".length);
            string estado = p[3] == "running" ? "En ejecución" : p[2] == "active" ? "Activo" : "Detenido";
            TreeIter it;
            servicios.append (out it);
            servicios.set (it, 0, nombre, 1, p[4], 2, estado, 3, tipos.lookup (p[0]) ?? "Manual", -1);
            if (elegida == nombre)
                vista_servicios.get_selection ().select_iter (it);
        }
        cargando_servicios = false;
    }

    private async void ejecutar_servicio (string accion, string nombre) {
        try {
            var proceso = Win11Gio.crear ({ "pkexec", "systemctl", accion, nombre + ".service" }, SubprocessFlags.NONE);
            yield proceso.wait_async ();
        } catch (Error e) {
            aviso ("No se pudo ejecutar la acción del servicio", e.message);
        }
        cargar_servicios.begin ();
    }

    private void operar_servicio (string accion) {
        string nombre = seleccion (vista_servicios, 0);
        if (nombre != "")
            ejecutar_servicio.begin (accion, nombre);
    }

    private void refrescar () {
        switch (stack.visible_child_name) {
            case "procesos": refrescar_procesos (); break;
            case "rendimiento": refrescar_rendimiento (); break;
            case "usuarios": refrescar_usuarios (); break;
            case "detalles": refrescar_detalles (); break;
        }
    }
}

private int main (string[] argumentos) {
    Environment.set_prgname ("win11-tareas");
    var app = new Gtk.Application ("org.xfce.Win11Tareas", ApplicationFlags.DEFAULT_FLAGS);
    app.activate.connect (() => {
        unowned var ventana = app.get_active_window ();
        if (ventana != null) {
            ventana.present ();
            return;
        }
        var css = new CssProvider ();
        try {
            css.load_from_data (CSS);
        } catch (Error e) {
            warning ("%s", e.message);
        }
        StyleContext.add_provider_for_screen (Gdk.Screen.get_default (), css, STYLE_PROVIDER_PRIORITY_APPLICATION);
        var nueva = new Administrador (app);
        nueva.show_all ();
    });
    return app.run (argumentos);
}

}
