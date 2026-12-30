using Gtk;

namespace Win11 {

private const string CSS_INICIO = """
#inicio { background: transparent; }
#marco {
    margin: 16px;
    background: #f3f3f3;
    border: 1px solid rgba(0,0,0,0.10);
    border-radius: 8px;
    box-shadow: 0 8px 16px rgba(0,0,0,0.18);
}
#marco * { font-family: "Inter"; }
#cuerpo { padding: 32px 32px 8px 32px; }
#busqueda {
    min-height: 34px; padding: 0 12px; border-radius: 4px;
    background: #ffffff; border: 1px solid #e5e5e5; border-bottom: 2px solid #0067c0;
    box-shadow: none; color: #1b1b1b; font-size: 9.5pt;
}
.titulo { font-weight: 600; font-size: 10pt; color: #1b1b1b; }
.boton-sec {
    background: #fbfbfb; border: 1px solid #e5e5e5; border-radius: 4px; box-shadow: none;
    padding: 2px 10px; min-height: 22px; font-size: 8.5pt; color: #1b1b1b;
}
.boton-sec:hover { background: #f6f6f6; }
.app {
    background: transparent; border: 0; box-shadow: none; border-radius: 4px;
    padding: 8px 2px 6px 2px; color: #1b1b1b; font-size: 8.5pt;
}
.app:hover, .app:focus { background: rgba(255,255,255,0.9); }
.fila {
    background: transparent; border: 0; box-shadow: none; border-radius: 4px;
    padding: 6px 8px; color: #1b1b1b; font-size: 9pt;
}
.fila:hover, .fila:focus { background: rgba(255,255,255,0.9); }
.sub { color: #5f5f5f; font-size: 8pt; }
.letra { color: #0067c0; font-weight: 600; padding: 8px 8px 2px 8px; }
#pie {
    background: #eaeaea; border-top: 1px solid rgba(0,0,0,0.08);
    border-radius: 0 0 8px 8px; padding: 0 44px; min-height: 63px;
}
#usuario, #encendido {
    background: transparent; border: 0; box-shadow: none; border-radius: 4px;
    padding: 6px 10px; color: #1b1b1b; font-size: 9pt;
}
#usuario:hover, #encendido:hover { background: rgba(255,255,255,0.7); }
scrolledwindow, viewport { background: transparent; border: 0; }
menu { padding: 4px; border-radius: 8px; }
menuitem { padding: 6px 12px; border-radius: 4px; }
#menu-energia menuitem { padding: 7px 16px 7px 12px; min-height: 18px; color: #1b1b1b; }
#menu-energia label { font-family: "Inter"; font-size: 9pt; font-weight: 400; color: #1b1b1b; }
""";

private const string[] ICONOS_AJUSTES = {
    "xfce-keyboard-settings.desktop", "preferences-desktop-keyboard",
    "xfce-mouse-settings.desktop", "input-mouse",
    "xfce-display-settings.desktop", "video-display",
    "xfce-ui-settings.desktop", "preferences-desktop-theme",
    "xfce-backdrop-settings.desktop", "preferences-desktop-wallpaper",
    "xfce4-accessibility-settings.desktop", "preferences-desktop-accessibility",
    "xfce4-power-manager-settings.desktop", "preferences-system-power",
    "xfce4-notifyd-config.desktop", "preferences-system-notifications",
    "xfce4-color-settings.desktop", "preferences-desktop-color",
    "xfce4-mime-settings.desktop", "preferences-desktop-default-applications",
    "xfce-wm-settings.desktop", "preferences-system-windows",
    "xfce-wmtweaks-settings.desktop", "window-new",
    "xfce-workspaces-settings.desktop", "preferences-desktop-workspaces",
    "xfce-session-settings.desktop", "preferences-system-session",
    "panel-preferences.desktop", "view-list",
    "thunar-volman-settings.desktop", "media-removable",
};

private const string TERMINAL_XFCE = "xfce4-terminal.desktop";
private const string TERMINAL_PERSONAL = "xfce-win11-terminal.desktop";
private const string NAVEGADOR_XFCE = "xfce4-web-browser.desktop";

private string[] favoritos_por_defecto () {
    return { "xfce4-file-manager.desktop", NAVEGADOR_XFCE, "org.xfce.mousepad.desktop",
             "xfce-settings-manager.desktop", TERMINAL_XFCE, "xfce4-taskmanager.desktop" };
}

// GIO conserva la propiedad de las palabras clave y el catálogo solo las lee.
[CCode (cname = "(gchar **) g_desktop_app_info_get_keywords", cheader_filename = "gio/gdesktopappinfo.h",
        array_length = false, array_null_terminated = true)]
private extern unowned string[]? palabras_clave (DesktopAppInfo app);

private class EntradaCatalogo {
    public DesktopAppInfo app;
    public string nombre;
    public string campos;

    public EntradaCatalogo (DesktopAppInfo app) {
        this.app = app;
        nombre = app.get_display_name ().casefold ();
        unowned string[]? palabras = palabras_clave (app);
        campos = "%s %s %s %s %s".printf (nombre, app.get_name (), app.get_description () ?? "",
                                          app.get_executable () ?? "",
                                          palabras == null ? "" : string.joinv (" ", palabras)).casefold ();
    }
}

internal class Inicio : Gtk.Window {
    private const int ANCHO = 640;
    private const int ALTO = 640;
    private const int SOMBRA = 16;
    private const int HUECO = 12;
    private const int COLUMNAS = 6;
    private const int ALTO_MOSAICO = 84;
    private const string XFCONF = "org.xfce.Xfconf";
    private const string CANAL_PANEL = "xfce4-panel";
    private const string RUTA_FAVORITOS = "/plugins/plugin-19/favorites";
    private const int RECOMENDADOS = 6;

    public Barra? barra { get; set; }
    private SearchEntry busqueda;
    private Stack paginas;
    private Grid anclados;
    private Grid recomendados;
    private Box lista_todas;
    private Box resultados;
    private Gtk.Menu menu_energia;
    private Gtk.Menu? menu_app;
    private DesktopAppInfo? navegador;
    private GenericArray<EntradaCatalogo>? catalogo;
    private DesktopAppInfo? mejor_resultado;
    private string consulta_mostrada = "";
    private string[] favoritos = favoritos_por_defecto ();
    private bool lista_preparada;
    private bool leyendo_preferencias;
    private DBusConnection? xfconf;
    private int64 oculto_en;

    public Inicio () throws Error {
        Object (title: "Inicio", decorated: false, skip_taskbar_hint: true, skip_pager_hint: true,
                resizable: false, type_hint: Gdk.WindowTypeHint.DIALOG);
        name = "inicio";
        set_keep_above (true);
        var visual = get_screen ().get_rgba_visual ();
        if (visual != null)
            set_visual (visual);
        set_app_paintable (true);
        set_default_size (ANCHO + 2 * SOMBRA, ALTO + 2 * SOMBRA);
        aplicar_css (CSS_INICIO);

        var marco = new Box (Orientation.VERTICAL, 0);
        marco.name = "marco";
        marco.set_size_request (ANCHO, ALTO);
        add (marco);
        var cuerpo = new Box (Orientation.VERTICAL, 0);
        cuerpo.name = "cuerpo";
        marco.pack_start (cuerpo, true, true, 0);

        busqueda = new SearchEntry ();
        busqueda.name = "busqueda";
        busqueda.placeholder_text = "Escribe aquí para buscar";
        busqueda.search_changed.connect (buscar);
        busqueda.activate.connect (aceptar_busqueda);
        cuerpo.pack_start (busqueda, false, false, 0);

        paginas = new Stack ();
        paginas.transition_type = StackTransitionType.CROSSFADE;
        paginas.transition_duration = 120;
        paginas.margin_top = 20;
        cuerpo.pack_start (paginas, true, true, 0);
        paginas.add_named (pagina_inicio (), "inicio");
        paginas.add_named (pagina_todas (), "todas");
        resultados = new Box (Orientation.VERTICAL, 2);
        paginas.add_named (desplazar (resultados), "buscar");
        marco.pack_start (pie (), false, false, 0);

        focus_out_event.connect (() => {
            if (!menu_energia.visible && menu_app == null)
                ocultar ();
            return Gdk.EVENT_PROPAGATE;
        });
        delete_event.connect (() => {
            ocultar ();
            return Gdk.EVENT_STOP;
        });
        key_press_event.connect (tecla);
        actualizar_preferencias.begin ();
    }

    private static ScrolledWindow desplazar (Widget contenido) {
        var widget = new ScrolledWindow (null, null);
        widget.set_policy (PolicyType.NEVER, PolicyType.AUTOMATIC);
        widget.add (contenido);
        return widget;
    }

    private static Box cabecera (string titulo, string? texto = null, owned Accion? accion = null, bool atras = false) {
        var caja = new Box (Orientation.HORIZONTAL, 8);
        caja.margin_start = 24;
        caja.margin_end = 20;
        caja.pack_start (etiqueta (titulo, "titulo"), true, true, 0);
        if (texto != null && accion != null) {
            var boton = new Button ();
            boton.get_style_context ().add_class ("boton-sec");
            var fila = new Box (Orientation.HORIZONTAL, 6);
            var flecha = new Image.from_icon_name (atras ? "go-previous-symbolic" : "go-next-symbolic", IconSize.MENU);
            if (atras)
                fila.pack_start (flecha, false, false, 0);
            fila.pack_start (new Label (texto), false, false, 0);
            if (!atras)
                fila.pack_start (flecha, false, false, 0);
            boton.add (fila);
            boton.clicked.connect (() => accion ());
            caja.pack_end (boton, false, false, 0);
        }
        return caja;
    }

    private Box pagina_inicio () {
        var caja = new Box (Orientation.VERTICAL, 0);
        caja.pack_start (cabecera ("Anclado", "Todas las aplicaciones", mostrar_todas), false, false, 0);
        anclados = new Grid ();
        anclados.column_homogeneous = true;
        var rejilla = desplazar (anclados);
        rejilla.margin_top = 12;
        rejilla.set_min_content_height (ALTO_MOSAICO * 3);
        caja.pack_start (rejilla, false, false, 0);
        caja.pack_start (cabecera ("Recomendado"), false, false, 0);
        recomendados = new Grid ();
        recomendados.column_homogeneous = true;
        recomendados.column_spacing = 16;
        recomendados.row_spacing = 2;
        recomendados.margin_top = 10;
        recomendados.margin_start = recomendados.margin_end = 16;
        caja.pack_start (recomendados, false, false, 0);
        return caja;
    }

    private Box pagina_todas () {
        var caja = new Box (Orientation.VERTICAL, 8);
        caja.pack_start (cabecera ("Todas las aplicaciones", "Atrás", () => { paginas.visible_child_name = "inicio"; },
                                   true), false, false, 0);
        lista_todas = new Box (Orientation.VERTICAL, 0);
        lista_todas.margin_start = lista_todas.margin_end = 16;
        caja.pack_start (desplazar (lista_todas), true, true, 0);
        return caja;
    }

    private Box pie () {
        var pie = new Box (Orientation.HORIZONTAL, 0);
        pie.name = "pie";
        var usuario = new Button ();
        usuario.name = "usuario";
        usuario.valign = Align.CENTER;
        var fila = new Box (Orientation.HORIZONTAL, 12);
        fila.pack_start (avatar (), false, false, 0);
        unowned var cuenta = Posix.getpwuid (Posix.getuid ());
        string nombre = Environment.get_user_name ();
        if (cuenta != null) {
            string[] campos = cuenta.pw_gecos.split (",", 2);
            if (campos.length > 0 && campos[0] != "")
                nombre = campos[0];
        }
        fila.pack_start (new Label (nombre), false, false, 0);
        usuario.add (fila);
        usuario.clicked.connect (() => lanzar_comando ({ "xfce4-settings-manager" }));
        pie.pack_start (usuario, false, false, 0);

        var encendido = new Button ();
        encendido.name = "encendido";
        encendido.valign = Align.CENTER;
        encendido.tooltip_text = "Inicio/apagado";
        encendido.add (new Image.from_icon_name ("system-shutdown-symbolic", IconSize.LARGE_TOOLBAR));
        menu_energia = new Gtk.Menu ();
        menu_energia.name = "menu-energia";
        menu_energia.reserve_toggle_size = false;
        energia ("bloquear", "Bloquear", { "xflock4" });
        energia ("suspender", "Suspender", { "xfce4-session-logout", "--suspend" });
        energia ("salir", "Cerrar sesión", { "xfce4-session-logout", "--logout", "--fast" });
        energia ("reiniciar", "Reiniciar", { "xfce4-session-logout", "--reboot", "--fast" });
        energia ("apagar", "Apagar", { "xfce4-session-logout", "--halt", "--fast" });
        menu_energia.show_all ();
        menu_energia.deactivate.connect (() => { if (visible) presentar (); });
        encendido.clicked.connect (() => menu_energia.popup_at_widget (encendido, Gdk.Gravity.NORTH,
                                                                       Gdk.Gravity.SOUTH, null));
        pie.pack_end (encendido, false, false, 0);
        return pie;
    }

    private void energia (string icono, string texto, owned string[] comando) {
        var item = new Gtk.MenuItem ();
        var fila = new Box (Orientation.HORIZONTAL, 12);
        var dibujo = new DrawingArea ();
        dibujo.set_size_request (16, 16);
        dibujo.halign = dibujo.valign = Align.CENTER;
        dibujo.draw.connect (cr => {
            var color = dibujo.get_style_context ().get_color (dibujo.get_state_flags ());
            cr.set_source_rgba (color.red, color.green, color.blue, color.alpha);
            dibujar_energia (cr, icono);
            return Gdk.EVENT_PROPAGATE;
        });
        fila.pack_start (dibujo, false, false, 0);
        var texto_widget = etiqueta (texto);
        texto_widget.valign = Align.CENTER;
        fila.pack_start (texto_widget, true, true, 0);
        item.add (fila);
        item.get_accessible ().set_name (texto);
        item.activate.connect (() => lanzar_comando (comando));
        Win11Gtk.agregar (menu_energia, item);
    }

    private static Image avatar () {
        try {
            var pixbuf = new Gdk.Pixbuf.from_file_at_scale (Path.build_filename (Environment.get_home_dir (), ".face"),
                                                           32, 32, true);
            return new Image.from_pixbuf (pixbuf);
        } catch (Error e) {
            var imagen = new Image.from_icon_name ("avatar-default-symbolic", IconSize.LARGE_TOOLBAR);
            imagen.pixel_size = 32;
            return imagen;
        }
    }

    private static async string consultar (string[] comando, uint milisegundos) {
        try {
            var proceso = Win11Gio.crear (comando, SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE);
            var cancelar = new Cancellable ();
            uint espera = 0;
            espera = Timeout.add (milisegundos, () => {
                espera = 0;
                cancelar.cancel ();
                proceso.force_exit ();
                return Source.REMOVE;
            });
            try {
                string? texto;
                yield proceso.communicate_utf8_async (null, cancelar, out texto, null);
                return proceso.get_successful () ? (texto ?? "") : "";
            } finally {
                if (espera != 0)
                    Source.remove (espera);
            }
        } catch (Error e) {
            return "";
        }
    }

    private static DesktopAppInfo? resolver_navegador (string id) {
        if (id == "" || id == NAVEGADOR_XFCE)
            return null;
        if (id != "debian-sensible-browser.desktop") {
            var app = new DesktopAppInfo (id);
            return app != null && app.should_show () ? app : null;
        }

        string? preferido = Environment.get_variable ("BROWSER");
        var ejecutable = Environment.find_program_in_path (preferido != null && preferido != "" ? preferido : "x-www-browser");
        if (ejecutable == null)
            return null;
        var ruta = Posix.realpath (ejecutable);
        if (ruta == null)
            return null;
        foreach (var info in AppInfo.get_all ()) {
            var app = info as DesktopAppInfo;
            if (app == null || !app.should_show () || !("WebBrowser" in (app.get_categories () ?? "").split (";")))
                continue;
            var candidato = Environment.find_program_in_path (app.get_executable ());
            if (candidato != null && Posix.realpath (candidato) == ruta)
                return app;
        }
        return null;
    }

    private async void actualizar_preferencias () {
        if (leyendo_preferencias)
            return;
        leyendo_preferencias = true;
        try {
            xfconf = xfconf ?? (yield Bus.get (BusType.SESSION));
            var respuesta = yield xfconf.call (XFCONF, "/org/xfce/Xfconf", XFCONF, "GetProperty",
                new Variant ("(ss)", CANAL_PANEL, RUTA_FAVORITOS), null, DBusCallFlags.NONE, 2000);
            var lista = respuesta.get_child_value (0).get_variant ();
            if (lista.get_type_string () == "av") {
                string[] ids = {};
                for (size_t i = 0; i < lista.n_children (); i++) {
                    var valor = lista.get_child_value (i).get_variant ();
                    if (valor.is_of_type (VariantType.STRING) && valor.get_string ().has_suffix (".desktop"))
                        ids += valor.get_string ();
                }
                mostrar_favoritos (ids);
            }
        } catch (Error e) {
            if (DBusError.get_remote_error (e) == XFCONF + ".Error.PropertyNotFound")
                mostrar_favoritos (favoritos_por_defecto ());
            else
                warning ("No se pudieron leer los anclados de Inicio: %s", e.message);
        }

        string id_navegador = (yield consultar ({ "xdg-settings", "get", "default-web-browser" }, 1000)).strip ();
        var nuevo = resolver_navegador (id_navegador);
        if ((nuevo == null ? null : nuevo.get_id ()) != (navegador == null ? null : navegador.get_id ())) {
            navegador = nuevo;
            invalidar_lista ();
            if (visible && menu_app == null) {
                rellenar_anclados ();
                if (paginas.visible_child_name == "todas")
                    mostrar_todas ();
                else if (paginas.visible_child_name == "buscar")
                    buscar ();
            }
        }
        leyendo_preferencias = false;
    }

    private static string clave_app (DesktopAppInfo app) {
        string id = app.get_id () ?? "";
        if (id == TERMINAL_XFCE || id == TERMINAL_PERSONAL)
            return TERMINAL_XFCE;
        return app.get_display_name ().strip ().casefold () + "\n" + (app.get_commandline () ?? id);
    }

    private static void agregar_app (GenericArray<DesktopAppInfo> apps, HashTable<string, uint> indices,
                                     DesktopAppInfo app) {
        string clave = clave_app (app);
        uint indice = indices.lookup (clave);
        if (indice == 0) {
            indices.insert (clave, apps.length + 1);
            apps.add (app);
        } else if (app.get_id () == TERMINAL_PERSONAL) {
            apps.set (indice - 1, app);
        }
    }

    private GenericArray<EntradaCatalogo> aplicaciones () {
        if (catalogo != null)
            return catalogo;
        var unicas = new GenericArray<DesktopAppInfo> ();
        var indices = new HashTable<string, uint> (str_hash, str_equal);
        foreach (var info in AppInfo.get_all ()) {
            var app = info as DesktopAppInfo;
            if (app == null || !app.should_show () || (app.get_id () == NAVEGADOR_XFCE && navegador != null))
                continue;
            agregar_app (unicas, indices, app);
        }
        catalogo = new GenericArray<EntradaCatalogo> ();
        foreach (var app in unicas)
            catalogo.add (new EntradaCatalogo (app));
        catalogo.sort_values ((a, b) => strcmp (a.nombre, b.nombre));
        return catalogo;
    }

    private static Image icono_app (DesktopAppInfo app, int tam) {
        var tema = IconTheme.get_default ();
        Image? imagen = null;
        for (int i = 0; i < ICONOS_AJUSTES.length; i += 2) {
            if (app.get_id () == ICONOS_AJUSTES[i] && tema.has_icon (ICONOS_AJUSTES[i + 1])) {
                imagen = new Image.from_icon_name (ICONOS_AJUSTES[i + 1], IconSize.DIALOG);
                break;
            }
        }
        if (imagen == null) {
            var icono = app.get_icon ();
            if (icono != null && tema.lookup_by_gicon (icono, tam, 0) != null)
                imagen = new Image.from_gicon (icono, IconSize.DIALOG);
            else
                imagen = new Image.from_icon_name ("application-x-executable", IconSize.DIALOG);
        }
        imagen.pixel_size = tam;
        return imagen;
    }

    private Button boton_app (DesktopAppInfo app, bool mosaico, string? subtitulo = null) {
        var boton = new Button ();
        boton.get_style_context ().add_class (mosaico ? "app" : "fila");
        boton.get_accessible ().set_name (app.get_display_name ());
        if (mosaico) {
            boton.set_size_request (96, ALTO_MOSAICO);
            var caja = new Box (Orientation.VERTICAL, 6);
            caja.pack_start (icono_app (app, 32), false, false, 0);
            caja.pack_start (etiqueta (app.get_display_name (), null, 0.5f, 11), false, false, 0);
            boton.add (caja);
            boton.tooltip_text = app.get_description () ?? app.get_display_name ();
        } else {
            boton.add (fila (icono_app (app, 24), app.get_display_name (), subtitulo));
        }
        boton.clicked.connect (() => lanzar (app));
        unowned Button origen = boton;
        boton.button_press_event.connect ((evento) => menu_contexto (origen, evento, app));
        return boton;
    }

    private static Box fila (Image imagen, string nombre, string? subtitulo, int ancho = -1) {
        var caja = new Box (Orientation.HORIZONTAL, 12);
        caja.pack_start (imagen, false, false, 0);
        var textos = new Box (Orientation.VERTICAL, 0);
        textos.valign = Align.CENTER;
        textos.pack_start (etiqueta (nombre, null, 0, ancho), false, false, 0);
        if (subtitulo != null && subtitulo != "")
            textos.pack_start (etiqueta (subtitulo, "sub"), false, false, 0);
        caja.pack_start (textos, true, true, 0);
        return caja;
    }

    private bool menu_contexto (Button boton, Gdk.EventButton evento, DesktopAppInfo app) {
        if (evento.button != Gdk.BUTTON_SECONDARY)
            return Gdk.EVENT_PROPAGATE;

        var menu = new Gtk.Menu ();
        menu_app = menu;
        menu.deactivate.connect (() => {
            menu_app = null;
            if (visible)
                presentar ();
        });
        bool anclada = false;
        foreach (var id in favoritos) {
            if (coincide_anclado (id, app)) {
                anclada = true;
                break;
            }
        }
        Barra.opcion (menu, anclada ? "Desanclar de Inicio" : "Anclar a Inicio",
                      () => cambiar_favorito (app, anclada),
                      anclada ? "list-remove-symbolic" : "list-add-symbolic");
        if (barra != null) {
            Win11Gtk.agregar (menu, new SeparatorMenuItem ());
            barra.opcion_anclado_inicio (menu, app);
        }
        Barra.mostrar_menu (menu, boton, evento);
        return Gdk.EVENT_STOP;
    }

    private DesktopAppInfo? aplicacion_anclada (string id) {
        if (id == TERMINAL_XFCE) {
            var terminal = new DesktopAppInfo (TERMINAL_PERSONAL);
            if (terminal != null)
                return terminal;
        }
        if (id == NAVEGADOR_XFCE && navegador != null)
            return navegador;
        return new DesktopAppInfo (id);
    }

    private bool coincide_anclado (string id, DesktopAppInfo app) {
        if (id == app.get_id ())
            return true;
        var anclada = aplicacion_anclada (id);
        return anclada != null && clave_app (anclada) == clave_app (app);
    }

    private void mostrar_favoritos (string[] ids) {
        if (string.joinv ("\n", favoritos) == string.joinv ("\n", ids))
            return;
        favoritos = ids;
        if (visible) {
            Idle.add (() => {
                if (visible && menu_app == null)
                    rellenar_anclados ();
                return Source.REMOVE;
            });
        }
    }

    private void cambiar_favorito (DesktopAppInfo app, bool quitar) {
        var id_app = app.get_id ();
        if (xfconf == null || id_app == null)
            return;
        string[] ids = {};
        bool encontrada = false;
        foreach (var id in favoritos) {
            bool coincide = coincide_anclado (id, app);
            encontrada = encontrada || coincide;
            if (!quitar || !coincide)
                ids += id;
        }
        if (encontrada != quitar)
            return;
        if (!quitar)
            ids += id_app;
        var lista = new VariantBuilder (new VariantType ("av"));
        foreach (var id in ids)
            lista.add ("v", new Variant.string (id));
        try {
            xfconf.call_sync (XFCONF, "/org/xfce/Xfconf", XFCONF, "SetProperty",
                new Variant ("(ssv)", CANAL_PANEL, RUTA_FAVORITOS, lista.end ()), null, DBusCallFlags.NONE, 2000);
            mostrar_favoritos (ids);
        } catch (Error e) {
            var aviso = new MessageDialog (this, DialogFlags.MODAL | DialogFlags.DESTROY_WITH_PARENT,
                                           MessageType.ERROR, ButtonsType.CLOSE,
                                           "No se pudo guardar el cambio en Inicio.");
            aviso.secondary_text = e.message;
            aviso.response.connect (() => { aviso.destroy (); if (visible) presentar (); });
            aviso.show ();
        }
    }

    private static void vaciar (Container caja) {
        foreach (unowned var hijo in caja.get_children ())
            hijo.destroy ();
    }

    private void rellenar_anclados () {
        vaciar (anclados);
        var apps = new GenericArray<DesktopAppInfo> ();
        var indices = new HashTable<string, uint> (str_hash, str_equal);
        foreach (var id in favoritos) {
            var app = aplicacion_anclada (id);
            if (app != null)
                agregar_app (apps, indices, app);
        }
        int n = 0;
        foreach (var app in apps) {
            anclados.attach (boton_app (app, true), n % COLUMNAS, n / COLUMNAS, 1, 1);
            n++;
        }
        for (; n < COLUMNAS; n++) {
            var relleno = new Box (Orientation.VERTICAL, 0);
            relleno.set_size_request (96, ALTO_MOSAICO);
            anclados.attach (relleno, n, 0, 1, 1);
        }
        anclados.show_all ();
    }

    private static string hace (int64 marca) {
        int64 segundos = int64.max (0, get_real_time () / 1000000 - marca);
        if (segundos < 3600)
            return "Hace %lld min".printf (int64.max (1, segundos / 60));
        if (segundos < 86400)
            return "Hace %lld h".printf (segundos / 3600);
        int64 dias = segundos / 86400;
        return dias == 1 ? "Ayer" : "Hace %lld días".printf (dias);
    }

    private void rellenar_recientes () {
        vaciar (recomendados);
        var recientes = RecentManager.get_default ().get_items ();
        recientes.sort ((a, b) => a.get_modified () > b.get_modified () ? -1 :
                                 (a.get_modified () < b.get_modified () ? 1 : 0));
        int n = 0;
        foreach (var item in recientes) {
            if (n >= RECOMENDADOS)
                break;
            if (!item.exists ())
                continue;
            var boton = new Button ();
            boton.get_style_context ().add_class ("fila");
            var icono = item.get_gicon ();
            var imagen = icono != null ? new Image.from_gicon (icono, IconSize.DIALOG)
                                       : new Image.from_icon_name ("text-x-generic", IconSize.DIALOG);
            imagen.pixel_size = 28;
            boton.add (fila (imagen, item.get_display_name (), hace (item.get_modified ()), 22));
            string uri = item.get_uri ();
            boton.tooltip_text = item.get_uri_display ();
            boton.clicked.connect (() => lanzar_comando ({ "exo-open", uri }));
            recomendados.attach (boton, n % 2, n / 2, 1, 1);
            n++;
        }
    }

    private void invalidar_lista () {
        catalogo = null;
        lista_preparada = false;
    }

    private void mostrar_todas () {
        if (!lista_preparada) {
            vaciar (lista_todas);
            string anterior = "";
            foreach (var entrada in aplicaciones ()) {
                unichar inicial = entrada.app.get_display_name ().get_char ();
                string letra = inicial.isalpha () ? inicial.toupper ().to_string () : "#";
                if (letra != anterior) {
                    lista_todas.pack_start (etiqueta (letra, "letra"), false, false, 0);
                    anterior = letra;
                }
                lista_todas.pack_start (boton_app (entrada.app, false), false, false, 0);
            }
            lista_todas.show_all ();
            lista_preparada = true;
        }
        paginas.visible_child_name = "todas";
    }

    private void buscar () {
        string consulta = busqueda.text.strip ().casefold ();
        consulta_mostrada = consulta;
        mejor_resultado = null;
        vaciar (resultados);
        if (consulta == "") {
            if (paginas.visible_child_name == "buscar")
                paginas.visible_child_name = "inicio";
            return;
        }

        var coincidencias = new GenericArray<DesktopAppInfo> ();
        var parciales = new GenericArray<DesktopAppInfo> ();
        foreach (var entrada in aplicaciones ()) {
            if (entrada.nombre.has_prefix (consulta))
                coincidencias.add (entrada.app);
            else if (consulta in entrada.campos)
                parciales.add (entrada.app);
        }
        foreach (var app in parciales) {
            if (coincidencias.length >= 12)
                break;
            coincidencias.add (app);
        }
        if (coincidencias.length > 0)
            mejor_resultado = coincidencias.get (0);
        resultados.pack_start (cabecera (mejor_resultado == null ? "Sin resultados" : "Mejor coincidencia"),
                                false, false, 4);
        for (uint i = 0; i < uint.min (12, coincidencias.length); i++) {
            var app = coincidencias.get (i);
            resultados.pack_start (boton_app (app, false, app.get_description ()), false, false, 0);
        }
        resultados.show_all ();
        paginas.visible_child_name = "buscar";
    }

    private void aceptar_busqueda () {
        if (busqueda.text.strip ().casefold () != consulta_mostrada)
            buscar ();
        if (mejor_resultado != null && paginas.visible_child_name == "buscar")
            lanzar (mejor_resultado);
    }

    private void lanzar (DesktopAppInfo app) {
        ocultar ();
        abrir_app (app, get_display ());
    }

    private void lanzar_comando (string[] comando) {
        ocultar ();
        ejecutar (comando);
    }

    private void colocar () {
        var display = get_display ();
        var monitor = (barra == null ? null : barra.monitor_panel) ?? display.get_primary_monitor ()
                      ?? display.get_monitor (0);
        if (monitor != null) {
            var area = monitor.get_workarea ();
            move (area.x + (area.width - ANCHO) / 2 - SOMBRA,
                  int.max (area.y - SOMBRA, area.y + area.height - HUECO - ALTO - SOMBRA));
        }
    }

    private void presentar () {
        present_with_time (tiempo_x11 (get_window ()));
    }

    public bool mostrar () {
        busqueda.text = "";
        consulta_mostrada = "";
        mejor_resultado = null;
        paginas.visible_child_name = "inicio";
        vaciar (resultados);
        invalidar_lista ();
        vaciar (lista_todas);
        rellenar_anclados ();
        rellenar_recientes ();
        colocar ();
        show_all ();
        presentar ();
        busqueda.grab_focus ();
        actualizar_preferencias.begin ();
        return Source.REMOVE;
    }

    private void ocultar () {
        if (visible) {
            oculto_en = get_monotonic_time ();
            hide ();
        }
    }

    public bool alternar () {
        if (visible)
            ocultar ();
        else if (get_monotonic_time () - oculto_en > 350000)
            mostrar ();
        return Source.CONTINUE;
    }

    private bool tecla (Gdk.EventKey evento) {
        if (evento.keyval == Gdk.Key.Escape) {
            if (paginas.visible_child_name != "inicio" || busqueda.text != "") {
                busqueda.text = "";
                paginas.visible_child_name = "inicio";
            } else {
                ocultar ();
            }
            return Gdk.EVENT_STOP;
        }
        if (!busqueda.has_focus && evento.str != null && evento.str.get_char ().isprint ())
            busqueda.grab_focus_without_selecting ();
        return Gdk.EVENT_PROPAGATE;
    }
}

}
