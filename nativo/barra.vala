using Gtk;

namespace Win11 {

private const string CSS_BARRA = """
#barra-aplicaciones {
    background-color: #f0f4fa;
    border-top: 1px solid #d2dbe8;
}
#barra-aplicaciones button {
    min-width: 0;
    min-height: 34px;
    padding: 0;
    margin: 4px 2px;
    border: 0;
    border-radius: 8px;
    background: transparent;
    box-shadow: none;
    color: #213044;
    transition: none;
}
#barra-aplicaciones button:hover { background-color: #e0e8f5; }
#barra-aplicaciones button.abierta {
    background-image: linear-gradient(#8a98ac, #8a98ac);
    background-size: 6px 3px;
    background-position: center bottom;
    background-repeat: no-repeat;
}
#barra-aplicaciones button.actual {
    background-color: #e3ebf7;
    background-image: linear-gradient(#0067c0, #0067c0);
    background-size: 16px 3px;
}
""";

private const string BUS_BARRA = "org.xfce.Win11Bar";
private const string RUTA_BUS = "/org/xfce/Win11Bar";
private const string RED = "org.freedesktop.NetworkManager";

[DBus (name = "org.xfce.Win11Bar")]
private interface AtajosBarra : Object {
    public abstract void shortcut (string tecla) throws DBusError, IOError;
    public abstract void copy_paths (string[] rutas) throws DBusError, IOError;
}

private class Grupo {
    public string clave;
    public GenericArray<Wnck.Window> ventanas = new GenericArray<Wnck.Window> ();
    public Grupo (string clave) {
        this.clave = clave;
    }
}

internal class Barra : Gtk.Window, AtajosBarra {
    private const int ANCHO_BOTON = 44;
    private const int ICONO_APP = 24;
    private const int ALTO = 48;
    private const int ANCHO_BANDEJA = 242;
    private const int MARGEN = 8;

    private Wnck.Handle gestor;
    private unowned Wnck.Screen pantalla;
    private Gtk.EventBox superficie;
    private Fixed disposicion;
    private Box caja;
    private Button inicio;
    private Button mas;
    private Anclados anclados;
    private string tareas;
    private Gtk.Menu? menu_atajos;
    private GenericArray<Grupo> orden = new GenericArray<Grupo> ();
    private HashTable<string, Grupo> grupos = new HashTable<string, Grupo> (str_hash, str_equal);
    private HashTable<string, Button> botones = new HashTable<string, Button> (str_hash, str_equal);
    private uint pendiente;
    private uint refresco_bandeja;
    private int posicion_x = int.MIN;
    private int posicion_y = int.MIN;
    public Gdk.Monitor? monitor_panel { get; private set; }

    public Barra (string directorio, owned Accion alternar) throws Error {
        Object (title: "Aplicaciones de XFCE", decorated: false, resizable: false,
                accept_focus: false, focus_on_map: false, type_hint: Gdk.WindowTypeHint.DOCK,
                skip_taskbar_hint: true, skip_pager_hint: true);
        name = "barra-aplicaciones";
        set_keep_above (true);
        stick ();
        aplicar_css (CSS_BARRA);
        tareas = Path.build_filename (directorio, "win11_tareas_nativo");
        anclados = new Anclados (Path.build_filename (directorio, "barra-anclados"));
        anclados.changed.connect (programar);

        superficie = new EventBox ();
        superficie.visible_window = false;
        superficie.add_events (Gdk.EventMask.BUTTON_PRESS_MASK);
        superficie.button_press_event.connect (menu_barra);
        disposicion = new Fixed ();
        superficie.add (disposicion);
        add (superficie);
        caja = new Box (Orientation.HORIZONTAL, 0);
        disposicion.put (caja, 0, 0);

        inicio = boton ("Inicio", new Image.from_icon_name ("start-here-symbolic", IconSize.LARGE_TOOLBAR));
        inicio.clicked.connect (() => alternar ());
        inicio.button_press_event.connect ((evento) => {
            if (evento.button != Gdk.BUTTON_SECONDARY)
                return Gdk.EVENT_PROPAGATE;
            accesos_rapidos (evento);
            return Gdk.EVENT_STOP;
        });
        caja.pack_start (inicio, false, false, 0);

        mas = boton ("Más aplicaciones", new Image.from_icon_name ("view-more-symbolic", IconSize.LARGE_TOOLBAR));
        mas.no_show_all = true;
        mas.clicked.connect (menu_desbordamiento);
        caja.pack_end (mas, false, false, 0);

        gestor = new Wnck.Handle (Wnck.ClientType.APPLICATION);
        unowned var wnck = gestor.get_default_screen ();
        if (wnck == null)
            throw new IOError.NOT_SUPPORTED ("La barra de tareas necesita una sesión X11.");
        pantalla = wnck;
        pantalla.force_update ();
        pantalla.active_window_changed.connect (programar);
        pantalla.active_workspace_changed.connect (programar);
        pantalla.window_stacking_changed.connect (programar);
        pantalla.showing_desktop_changed.connect (programar);
        pantalla.window_opened.connect (ventana_abierta);
        pantalla.window_closed.connect (programar);
        foreach (unowned var ventana in pantalla.get_windows ())
            ventana_abierta (ventana);
        get_screen ().monitors_changed.connect (programar);
        get_screen ().size_changed.connect (programar);
        notify["scale-factor"].connect (programar);

        uint propietario = Bus.own_name (BusType.SESSION, BUS_BARRA, BusNameOwnerFlags.NONE,
                                        registrar, null, null);
        uint monitor_red = Bus.watch_name (BusType.SYSTEM, RED, BusNameWatcherFlags.NONE, vigilar_red, null);
        destroy.connect (() => {
            Bus.unown_name (propietario);
            Bus.unwatch_name (monitor_red);
        });
        programar ();
    }

    private void registrar (DBusConnection conexion) {
        try {
            conexion.register_object<AtajosBarra> (RUTA_BUS, this);
        } catch (Error e) {
            warning ("No se pudieron registrar los atajos: %s", e.message);
        }
    }

    public void shortcut (string tecla) throws DBusError, IOError {
        if (tecla == "quick-links")
            accesos_rapidos ();
        else if (tecla.length == 1 && tecla[0] >= '1' && tecla[0] <= '9')
            activar_anclado ((uint) (tecla[0] - '1'));
        else
            throw new DBusError.INVALID_ARGS ("Atajo desconocido");
    }

    public void copy_paths (string[] rutas) throws DBusError, IOError {
        if (rutas.length > 0) {
            var clipboard = Clipboard.get (Gdk.SELECTION_CLIPBOARD);
            clipboard.set_text (string.joinv ("\n", rutas), -1);
            clipboard.set_can_store (null);
            clipboard.store ();
        }
    }

    private bool vigila_red;
    private void vigilar_red (DBusConnection conexion, string nombre) {
        if (vigila_red)
            return;
        vigila_red = true;
        conexion.signal_subscribe (nombre, "org.freedesktop.DBus.Properties", "PropertiesChanged",
            "/org/freedesktop/NetworkManager", RED, DBusSignalFlags.NONE, (
                _conn, _sender, _path, _iface, _signal, parametros) => {
                var cambios = parametros.get_child_value (1);
                if (refresco_bandeja != 0 || (cambios.lookup_value ("State", null) == null
                    && cambios.lookup_value ("PrimaryConnection", null) == null
                    && cambios.lookup_value ("WirelessEnabled", null) == null))
                    return;
                refresco_bandeja = Timeout.add (400, () => {
                    refresco_bandeja = 0;
                    ejecutar ({ "xfce4-panel", "--plugin-event=genmon-46:refresh:bool:true" });
                    return Source.REMOVE;
                });
            });
    }

    private static bool es_aplicacion (Wnck.Window ventana) {
        var tipo = ventana.get_window_type ();
        return tipo == Wnck.WindowType.NORMAL || tipo == Wnck.WindowType.DIALOG;
    }

    private static bool es_panel (Wnck.Window ventana) {
        return ventana.get_window_type () == Wnck.WindowType.DOCK
               && (ventana.get_class_group_name () ?? "").casefold () == "xfce4-panel";
    }

    private void ventana_abierta (Wnck.Window ventana) {
        if (es_aplicacion (ventana)) {
            ventana.state_changed.connect (programar);
            ventana.workspace_changed.connect (programar);
            ventana.class_changed.connect (programar);
            ventana.icon_changed.connect (programar);
            ventana.name_changed.connect (programar);
        } else if (es_panel (ventana)) {
            ventana.geometry_changed.connect (programar);
        }
        programar ();
    }

    private void programar () {
        if (pendiente == 0)
            pendiente = Idle.add (actualizar);
    }

    private static Gdk.Rectangle geometria (Wnck.Window ventana, int escala) {
        Gdk.Rectangle area = {};
        ventana.get_geometry (out area.x, out area.y, out area.width, out area.height);
        // Wnck devuelve píxeles físicos y GTK coloca sus ventanas en coordenadas lógicas.
        area.x = (int) Math.floor ((double) area.x / escala);
        area.y = (int) Math.floor ((double) area.y / escala);
        area.width /= escala;
        area.height /= escala;
        return area;
    }

    private Gdk.Monitor? elegir_panel (out Gdk.Rectangle panel, out int escala) {
        var display = get_display ();
        var primario = display.get_primary_monitor ();
        escala = primario == null ? get_scale_factor () : primario.get_scale_factor ();
        panel = {};
        Gdk.Monitor? elegido = null;
        int64 mejor_area = 0;
        foreach (unowned var ventana in pantalla.get_windows ()) {
            if (!es_panel (ventana))
                continue;
            var candidato = geometria (ventana, escala);
            if (candidato.width <= candidato.height)
                continue;
            for (int i = 0; i < display.get_n_monitors (); i++) {
                var monitor = display.get_monitor (i);
                var area = monitor.get_geometry ();
                int ancho = int.min (candidato.x + candidato.width, area.x + area.width) - int.max (candidato.x, area.x);
                int alto = int.min (candidato.y + candidato.height, area.y + area.height) - int.max (candidato.y, area.y);
                if (alto <= 0 || ancho * 4 < area.width * 3)
                    continue;
                int64 superficie = (int64) ancho * alto;
                if (candidato.width > panel.width || (candidato.width == panel.width &&
                    (superficie > mejor_area || (superficie == mejor_area && monitor == primario)))) {
                    panel = candidato;
                    elegido = monitor;
                    mejor_area = superficie;
                }
            }
        }
        return elegido;
    }

    private static int espacio (Gdk.Rectangle monitor, Gdk.Rectangle panel, int cantidad, out int y) {
        int centro = 2 * monitor.x + monitor.width;
        int izquierda = int.max (monitor.x + MARGEN, panel.x);
        int derecha = int.min (monitor.x + monitor.width - MARGEN, panel.x + panel.width - ANCHO_BANDEJA);
        int puestos = int.min (centro - 2 * izquierda, 2 * derecha - centro) / ANCHO_BOTON;
        y = panel.y + int.max (0, (panel.height - ALTO) / 2);
        if (puestos < int.min (2, cantidad + 1)) {
            puestos = int.max (2, (monitor.width - 2 * MARGEN) / ANCHO_BOTON);
            if (2 * panel.y + panel.height >= 2 * monitor.y + monitor.height)
                y = int.max (monitor.y, panel.y - ALTO);
            else
                y = int.min (monitor.y + monitor.height - ALTO, panel.y + panel.height);
        }
        return cantidad + 1 <= puestos ? cantidad : puestos - 2;
    }

    private void colocar (Gdk.Rectangle monitor, Gdk.Rectangle panel, int y, int cantidad) {
        int ancho = ANCHO_BOTON * cantidad;
        int grupo_x = monitor.x + (monitor.width - ancho) / 2;
        int izquierda = grupo_x;
        int derecha = grupo_x + ancho;
        if (panel.y <= y && y < panel.y + panel.height) {
            izquierda = int.min (izquierda, int.max (monitor.x, panel.x));
            derecha = int.max (derecha, int.min (monitor.x + monitor.width, panel.x + panel.width - ANCHO_BANDEJA));
        }
        caja.set_size_request (ancho, ALTO);
        superficie.set_size_request (derecha - izquierda, ALTO);
        disposicion.move (caja, grupo_x - izquierda, 0);
        if (posicion_x != izquierda || posicion_y != y) {
            posicion_x = izquierda;
            posicion_y = y;
            move (izquierda, y);
        }
    }

    private static string clase_ventana (Wnck.Window ventana) {
        string? clase = ventana.get_class_group_name ();
        if (clase != null && clase != "")
            return clase.casefold ();
        clase = ventana.get_class_instance_name ();
        if (clase != null && clase != "")
            return clase.casefold ();
        var app = ventana.get_application ();
        return (app == null ? ventana.get_xid () : app.get_xid ()).to_string ();
    }

    private Grupo grupo (string clave) {
        var grupo = grupos.lookup (clave);
        if (grupo == null) {
            grupo = new Grupo (clave);
            grupos.insert (clave, grupo);
            orden.add (grupo);
        }
        return grupo;
    }

    private bool actualizar () {
        pendiente = 0;
        Gdk.Rectangle panel;
        int escala;
        monitor_panel = elegir_panel (out panel, out escala);
        if (monitor_panel == null) {
            hide ();
            return Source.REMOVE;
        }
        var monitor = monitor_panel.get_geometry ();
        unowned var actual = pantalla.get_active_window ();
        Gdk.Rectangle interseccion;
        if (actual != null && actual.is_fullscreen () && geometria (actual, escala).intersect (monitor, out interseccion)) {
            hide ();
            return Source.REMOVE;
        }

        grupos.remove_all ();
        orden.length = 0;
        foreach (var anclado in anclados.ordenados)
            grupo (anclado.clave);
        unowned var espacio_actual = pantalla.get_active_workspace ();
        foreach (unowned var ventana in pantalla.get_windows ()) {
            if (!es_aplicacion (ventana) || ventana.is_skip_tasklist () ||
                (espacio_actual != null && !ventana.is_on_workspace (espacio_actual)))
                continue;
            grupo (anclados.grupo (clase_ventana (ventana))).ventanas.add (ventana);
        }

        int y;
        int visibles = espacio (monitor, panel, (int) orden.length, out y);
        var conservar = new HashTable<string, bool> (str_hash, str_equal);
        for (int i = 0; i < visibles; i++) {
            var entrada = orden.get (i);
            conservar.insert (entrada.clave, true);
            dibujar_boton (entrada, actual, i + 1);
        }
        var iterador = HashTableIter<string, Button> (botones);
        unowned string clave;
        unowned Button widget;
        while (iterador.next (out clave, out widget)) {
            if (!conservar.contains (clave)) {
                widget.destroy ();
                iterador.remove ();
            }
        }

        inicio.show_all ();
        bool desborda = visibles < orden.length;
        mas.visible = desborda;
        caja.show ();
        disposicion.show ();
        superficie.show ();
        colocar (monitor, panel, y, 1 + visibles + (desborda ? 1 : 0));
        show ();
        return Source.REMOVE;
    }

    private static Button boton (string titulo, Image imagen) {
        var widget = new Button ();
        widget.can_focus = false;
        widget.tooltip_text = titulo;
        widget.get_accessible ().set_name (titulo);
        widget.set_size_request (ANCHO_BOTON - 4, -1);
        imagen.set_size_request (ICONO_APP, ICONO_APP);
        imagen.halign = imagen.valign = Align.CENTER;
        imagen.pixel_size = ICONO_APP;
        widget.set_image (imagen);
        return widget;
    }

    private void dibujar_boton (Grupo grupo, Wnck.Window? actual, int indice) {
        var pin = anclados.buscar (grupo.clave);
        unowned var ventana = grupo.ventanas.length > 0 ? grupo.ventanas.get (0) : null;
        var clase = ventana == null ? null : ventana.get_class_group ();
        string? nombre_clase = clase == null ? null : clase.get_name ();
        string titulo = pin != null ? pin.get_name ()
                        : (nombre_clase != null && nombre_clase != "" ? nombre_clase : ventana.get_name ());
        var widget = botones.lookup (grupo.clave);
        if (widget == null) {
            string clave = grupo.clave;
            widget = boton (titulo, new Image ());
            unowned Button nuevo = widget;
            nuevo.clicked.connect (() => activar_grupo (nuevo, clave));
            nuevo.button_press_event.connect ((evento) => {
                if (evento.button != Gdk.BUTTON_SECONDARY)
                    return Gdk.EVENT_PROPAGATE;
                menu_ventanas (nuevo, clave, evento);
                return Gdk.EVENT_STOP;
            });
            botones.insert (clave, nuevo);
            caja.pack_start (nuevo, false, false, 0);
            nuevo.show_all ();
        } else {
            widget.tooltip_text = titulo;
            widget.get_accessible ().set_name (titulo);
        }
        caja.reorder_child (widget, indice);
        var imagen = (Image) widget.get_image ();
        var icono = pin == null ? null : pin.get_icon ();
        if (icono != null)
            imagen.set_from_gicon (icono, IconSize.LARGE_TOOLBAR);
        else if (ventana != null) {
            var pixbuf = ventana.get_icon ();
            if (pixbuf != null) {
                double escala = (double) ICONO_APP / int.max (pixbuf.width, pixbuf.height);
                imagen.set_from_pixbuf (pixbuf.scale_simple (int.max (1, (int) Math.round (pixbuf.width * escala)),
                                                            int.max (1, (int) Math.round (pixbuf.height * escala)),
                                                            Gdk.InterpType.BILINEAR));
            }
        }
        imagen.pixel_size = ICONO_APP;
        var estilo = widget.get_style_context ();
        indicador (estilo, "abierta", grupo.ventanas.length > 0);
        indicador (estilo, "actual", actual != null && grupo.ventanas.find (actual));
    }

    private static void indicador (StyleContext estilo, string clase, bool activo) {
        if (activo)
            estilo.add_class (clase);
        else
            estilo.remove_class (clase);
    }

    private void abrir (string clave) {
        var app = anclados.buscar (clave);
        if (app != null)
            abrir_app (app, get_display ());
    }

    private void activar_anclado (uint indice) {
        if (indice >= anclados.ordenados.length)
            return;
        string clave = anclados.ordenados.get (indice).clave;
        unowned var actual = pantalla.get_active_workspace ();
        unowned Wnck.Window? objetivo = null;
        foreach (unowned var ventana in pantalla.get_windows_stacked ()) {
            if (!es_aplicacion (ventana) || ventana.is_skip_tasklist ()
                || anclados.grupo (clase_ventana (ventana)) != clave)
                continue;
            if (objetivo == null || actual == null || ventana.is_on_workspace (actual)
                || !objetivo.is_on_workspace (actual))
                objetivo = ventana;
        }
        if (objetivo == null) {
            abrir (clave);
        } else if (!objetivo.is_active ()) {
            uint32 fecha = tiempo_x11 (Gdk.get_default_root_window ());
            var espacio = objetivo.get_workspace ();
            if (espacio != null && espacio != actual)
                espacio.activate (fecha);
            objetivo.activate (fecha);
        }
    }

    private void activar_grupo (Button boton, string clave) {
        var grupo = grupos.lookup (clave);
        if (grupo == null || grupo.ventanas.length == 0) {
            abrir (clave);
        } else if (grupo.ventanas.length > 1) {
            menu_ventanas (boton, clave);
        } else {
            var ventana = grupo.ventanas.get (0);
            if (ventana.is_active () && !ventana.is_minimized ())
                ventana.minimize ();
            else
                ventana.activate (Gtk.get_current_event_time ());
        }
    }

    private static DesktopAppInfo? app_para_ventana (string clave) {
        DesktopAppInfo? mejor = null;
        int prioridad = int.MAX;
        foreach (var info in AppInfo.get_all ()) {
            var app = info as DesktopAppInfo;
            if (app == null || !app.should_show ())
                continue;
            string[] claves = Anclados.claves_app (app);
            for (int i = 0; i < claves.length; i++) {
                if (claves[i] != clave)
                    continue;
                if (i < prioridad || (i == prioridad && strcmp (app.get_id (), mejor.get_id ()) < 0)) {
                    mejor = app;
                    prioridad = i;
                }
                break;
            }
        }
        return mejor;
    }

    internal static Gtk.MenuItem opcion (Gtk.Menu menu, string texto, owned Accion? accion = null, string? icono = null) {
        var item = new Gtk.MenuItem ();
        var fila = new Box (Orientation.HORIZONTAL, 9);
        if (icono != null) {
            var imagen = new Image.from_icon_name (icono, IconSize.MENU);
            imagen.pixel_size = 16;
            imagen.set_size_request (16, 16);
            fila.pack_start (imagen, false, false, 0);
        }
        fila.pack_start (etiqueta (texto, null, 0, 42), true, true, 0);
        item.add (fila);
        item.get_accessible ().set_name (texto);
        if (accion != null)
            item.activate.connect (() => accion ());
        Win11Gtk.agregar (menu, item);
        return item;
    }

    internal static void mostrar_menu (Gtk.Menu menu, Widget boton, Gdk.Event? evento = null) {
        preparar_menu (menu, boton);
        menu.popup_at_widget (boton, Gdk.Gravity.NORTH_WEST, Gdk.Gravity.SOUTH_WEST, evento);
    }

    private static void preparar_menu (Gtk.Menu menu, Widget widget) {
        menu.attach_to_widget (widget, null);
        menu.deactivate.connect (() => Idle.add (() => {
            menu.destroy ();
            return Source.REMOVE;
        }));
        menu.show_all ();
    }

    private void opcion_ventana (Gtk.Menu menu, Wnck.Window ventana, bool cerrar = false, string? texto = null) {
        ulong xid = ventana.get_xid ();
        opcion (menu, texto ?? ventana.get_name (), () => {
            unowned var objetivo = gestor.get_window (xid);
            if (objetivo != null) {
                if (cerrar)
                    objetivo.close (Gtk.get_current_event_time ());
                else
                    objetivo.activate (Gtk.get_current_event_time ());
            }
        }, cerrar ? "window-close-symbolic" : "window-symbolic");
    }

    internal void opcion_anclado (Gtk.Menu menu, DesktopAppInfo app, string? clave = null, string? clase = null) {
        opcion (menu, clave == null ? "Anclar a la barra de tareas" : "Desanclar de la barra de tareas",
                () => anclados.cambiar (app, clave, clase),
                clave == null ? "list-add-symbolic" : "list-remove-symbolic");
    }

    internal void opcion_anclado_inicio (Gtk.Menu menu, DesktopAppInfo app) {
        opcion_anclado (menu, app, anclados.para_app (app));
    }

    private void menu_ventanas (Button boton, string clave, Gdk.Event? evento = null) {
        var menu = new Gtk.Menu ();
        var grupo = grupos.lookup (clave);
        var cerrables = new GenericArray<Wnck.Window> ();
        if (grupo != null) {
            foreach (var ventana in grupo.ventanas) {
                opcion_ventana (menu, ventana);
                if (evento != null && Wnck.WindowActions.CLOSE in ventana.get_actions ())
                    cerrables.add (ventana);
            }
        }
        var pin = anclados.buscar (clave);
        var app = evento != null && pin == null ? app_para_ventana (clave) : null;
        if (grupo != null && grupo.ventanas.length > 0 && (pin != null || app != null || cerrables.length > 0))
            Win11Gtk.agregar (menu, new SeparatorMenuItem ());
        if (pin != null)
            opcion (menu, "Abrir " + pin.get_name (), () => abrir (clave), "list-add-symbolic");
        if (evento != null && pin != null)
            opcion_anclado (menu, pin, clave);
        else if (app != null)
            opcion_anclado (menu, app, null, clave);
        if (cerrables.length == 1) {
            opcion_ventana (menu, cerrables.get (0), true, "Cerrar ventana");
        } else if (cerrables.length > 1) {
            var submenu = new Gtk.Menu ();
            foreach (var ventana in cerrables)
                opcion_ventana (submenu, ventana, true);
            Win11Gtk.submenu (opcion (menu, "Cerrar una ventana", null, "window-close-symbolic"), submenu);
        }
        mostrar_menu (menu, boton, evento);
    }

    private bool menu_barra (Gdk.EventButton evento) {
        if (evento.button != Gdk.BUTTON_SECONDARY)
            return Gdk.EVENT_PROPAGATE;
        var menu = new Gtk.Menu ();
        opcion (menu, "Administrador de tareas", abrir_tareas, "utilities-system-monitor-symbolic");
        opcion (menu, "Configuración de la barra de tareas", () => ejecutar ({ "xfce4-panel", "--preferences=1" }),
                "preferences-system-symbolic");
        Win11Gtk.agregar (menu, new SeparatorMenuItem ());
        opcion (menu, "Mostrar escritorio", () => pantalla.toggle_showing_desktop (!pantalla.get_showing_desktop ()),
                "user-desktop-symbolic");
        preparar_menu (menu, superficie);
        menu.popup_at_pointer (evento);
        return Gdk.EVENT_STOP;
    }

    private void abrir_tareas () {
        ejecutar ({ tareas });
    }

    private void accesos_rapidos (owned Gdk.Event? evento = null) {
        if (menu_atajos != null) {
            menu_atajos.popdown ();
            return;
        }
        if (!inicio.get_mapped ())
            return;
        var menu = new Gtk.Menu ();
        menu_atajos = menu;
        menu.deactivate.connect (() => { menu_atajos = null; });
        opcion (menu, "Administrador de tareas", abrir_tareas, "utilities-system-monitor-symbolic");
        opcion (menu, "Configuración", () => ejecutar ({ "xfce4-settings-manager" }), "preferences-system-symbolic");
        opcion (menu, "Explorador de archivos", () => ejecutar ({ "thunar" }), "system-file-manager-symbolic");
        opcion (menu, "Terminal", () => ejecutar ({ "xfce4-terminal", "--working-directory", Environment.get_home_dir () }),
                "utilities-terminal-symbolic");
        opcion (menu, "Ejecutar", () => ejecutar ({ "xfce4-appfinder", "--collapsed" }), "system-run-symbolic");
        Win11Gtk.agregar (menu, new SeparatorMenuItem ());
        opcion (menu, "Opciones de apagado", () => ejecutar ({ "xfce4-session-logout" }), "system-shutdown-symbolic");
        if (evento == null) {
            evento = new Gdk.Event (Gdk.EventType.KEY_PRESS);
            unowned var tecla = (Gdk.EventKey) evento;
            var teclado = get_display ().get_default_seat ().get_keyboard ();
            if (teclado != null)
                evento.set_device (teclado);
            tecla.time = tiempo_x11 (Gdk.get_default_root_window ());
            var ventana = get_window ();
            if (ventana != null) {
                ventana.ref ();
                tecla.window = ventana;
            }
        }
        mostrar_menu (menu, inicio, evento);
    }

    private void menu_desbordamiento () {
        var menu = new Gtk.Menu ();
        foreach (var grupo in orden) {
            string clave = grupo.clave;
            if (botones.contains (clave))
                continue;
            foreach (var ventana in grupo.ventanas)
                opcion_ventana (menu, ventana);
            var pin = anclados.buscar (clave);
            if (pin != null) {
                if (grupo.ventanas.length == 0)
                    opcion (menu, "Abrir " + pin.get_name (), () => abrir (clave), "list-add-symbolic");
                opcion_anclado (menu, pin, clave);
            }
        }
        mostrar_menu (menu, mas);
    }
}

}
