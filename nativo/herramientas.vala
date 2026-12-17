using Gtk;

namespace Win11 {

private const string CSS_ENERGIA = """
#energia { background: #f9f9fb; border: 1px solid #d5dbe5; border-radius: 8px; }
#energia button { background: transparent; border: 0; box-shadow: none;
    border-radius: 4px; padding: 7px 14px 7px 12px; min-height: 18px; color: #1b1b1b; }
#energia label { font-family: "Inter"; font-size: 9pt; font-weight: 400; color: #1b1b1b; }
#energia button:hover, #energia button:focus { background: #e9edf3; }
""";

[CCode (cname = "flock", cheader_filename = "sys/file.h")]
private extern int bloquear (int fd, int operacion);
[CCode (cname = "LOCK_EX", cheader_filename = "sys/file.h")]
private extern const int LOCK_EX;

private void enviar_rutas (string[] rutas) throws Error {
    var bus = Bus.get_sync (BusType.SESSION);
    bus.call_sync ("org.xfce.Win11Bar", "/org/xfce/Win11Bar", "org.xfce.Win11Bar", "CopyPaths",
                   new Variant ("(^as)", rutas), null, DBusCallFlags.NONE, 2500);
}

private void anclar_carpetas (string[] rutas) throws Error {
    string carpeta = Path.build_filename (Environment.get_user_config_dir (), "gtk-3.0");
    if (DirUtils.create_with_parents (carpeta, 0755) != 0)
        throw new IOError.FAILED ("No se pudo preparar la carpeta de marcadores.");
    int fd = Posix.open (Path.build_filename (carpeta, ".xfce-win11-bookmarks.lock"),
                         Posix.O_CREAT | Posix.O_WRONLY | Posix.O_CLOEXEC, 0600);
    if (fd < 0)
        throw new IOError.FAILED ("No se pudo abrir el bloqueo de marcadores.");
    try {
        int resultado = -1;
        do {
            resultado = bloquear (fd, LOCK_EX);
        } while (resultado != 0 && Posix.errno == Posix.EINTR);
        if (resultado != 0)
            throw new IOError.FAILED ("No se pudo bloquear el archivo de marcadores.");
        string ruta = Path.build_filename (carpeta, "bookmarks");
        string actual;
        try {
            FileUtils.get_contents (ruta, out actual);
        } catch (FileError.NOENT e) {
            actual = "";
        }
        var vistos = new HashTable<string, bool> (str_hash, str_equal);
        foreach (string linea in actual.split ("\n")) {
            if (linea != "")
                vistos.insert (linea.split (" ", 2)[0], true);
        }
        var nuevos = new StringBuilder ();
        foreach (string origen in rutas) {
            if (!FileUtils.test (origen, FileTest.IS_DIR))
                continue;
            string uri = File.new_for_path (origen).get_uri ();
            if (!vistos.contains (uri)) {
                vistos.insert (uri, true);
                nuevos.append (uri + "\n");
            }
        }
        if (nuevos.len > 0) {
            if (actual != "" && !actual.has_suffix ("\n"))
                actual += "\n";
            FileUtils.set_contents_full (ruta, actual + nuevos.str, -1, FileSetContentsFlags.CONSISTENT, 0600);
        }
    } finally {
        Posix.close (fd);
    }
}

private void lanzar_utilidad (string[] comando) throws Error {
    new Subprocess.newv (comando, SubprocessFlags.NONE);
}

private void capturar () throws Error {
    string imagenes = Environment.get_user_special_dir (UserDirectory.PICTURES)
                     ?? Path.build_filename (Environment.get_home_dir (), "Imágenes");
    string destino = Path.build_filename (imagenes, "Capturas de pantalla");
    if (DirUtils.create_with_parents (destino, 0755) != 0)
        throw new IOError.FAILED ("No se pudo preparar la carpeta de capturas.");
    string archivo = Path.build_filename (destino, new DateTime.now_local ().format ("Captura de pantalla %Y-%m-%d %H%M%S.png"));
    var proceso = new Subprocess.newv ({ "xfce4-screenshooter", Environment.get_variable ("WIN11_CAPTURA_MODO") ?? "-r",
                                        "-s", archivo }, SubprocessFlags.NONE);
    proceso.wait ();
    if (!FileUtils.test (archivo, FileTest.IS_REGULAR))
        return;
    var pixbuf = new Gdk.Pixbuf.from_file (archivo);
    var clipboard = Clipboard.get (Gdk.SELECTION_CLIPBOARD);
    clipboard.set_image (pixbuf);
    clipboard.set_can_store (null);
    clipboard.store ();
    try {
        lanzar_utilidad ({ "notify-send", "-i", archivo, "-a", "Recortes", "Captura copiada al portapapeles",
                           "También se guardó en " + Path.get_basename (destino) });
    } catch (Error e) {
        warning ("%s", e.message);
    }
    var ciclo = new MainLoop ();
    uint contador = 0;
    clipboard.owner_change.connect (() => {
        if (++contador > 1)
            ciclo.quit ();
    });
    Timeout.add_seconds (600, () => { ciclo.quit (); return Source.REMOVE; });
    ciclo.run ();
}

private void boton_energia (Box caja, Gtk.Window ventana, string tipo, string texto, owned string[] comando) {
    var boton = new Button ();
    var fila = new Box (Orientation.HORIZONTAL, 12);
    var icono = new DrawingArea ();
    icono.set_size_request (16, 16);
    icono.halign = icono.valign = Align.CENTER;
    unowned DrawingArea dibujo = icono;
    icono.draw.connect (cr => {
        var color = dibujo.get_style_context ().get_color (dibujo.get_state_flags ());
        cr.set_source_rgba (color.red, color.green, color.blue, color.alpha);
        dibujar_energia (cr, tipo);
        return Gdk.EVENT_PROPAGATE;
    });
    var etiqueta = new Label (texto);
    etiqueta.xalign = 0;
    etiqueta.valign = Align.CENTER;
    fila.pack_start (icono, false, false, 0);
    fila.pack_start (etiqueta, true, true, 0);
    boton.add (fila);
    boton.get_accessible ().set_name (texto);
    unowned Gtk.Window ventana_menu = ventana;
    boton.clicked.connect (() => {
        try {
            lanzar_utilidad (comando);
        } catch (Error e) {
            warning ("%s", e.message);
        }
        ventana_menu.destroy ();
    });
    caja.pack_start (boton, false, false, 0);
}

private void menu_energia () throws Error {
    var css = new CssProvider ();
    css.load_from_data (CSS_ENERGIA);
    StyleContext.add_provider_for_screen (Gdk.Screen.get_default (), css, STYLE_PROVIDER_PRIORITY_APPLICATION);
    var ventana = new Gtk.Window (WindowType.TOPLEVEL);
    ventana.name = "energia";
    ventana.decorated = false;
    ventana.skip_taskbar_hint = ventana.skip_pager_hint = true;
    ventana.set_keep_above (true);
    ventana.type_hint = Gdk.WindowTypeHint.POPUP_MENU;
    var visual = ventana.get_screen ().get_rgba_visual ();
    if (visual != null)
        ventana.set_visual (visual);
    var caja = new Box (Orientation.VERTICAL, 2);
    caja.border_width = 5;
    boton_energia (caja, ventana, "bloquear", "Bloquear", { "xflock4" });
    boton_energia (caja, ventana, "suspender", "Suspender", { "xfce4-session-logout", "--suspend" });
    boton_energia (caja, ventana, "salir", "Cerrar sesión", { "xfce4-session-logout", "--logout", "--fast" });
    boton_energia (caja, ventana, "reiniciar", "Reiniciar", { "xfce4-session-logout", "--reboot", "--fast" });
    boton_energia (caja, ventana, "apagar", "Apagar", { "xfce4-session-logout", "--halt", "--fast" });
    ventana.add (caja);
    ventana.destroy.connect (Gtk.main_quit);
    ventana.focus_out_event.connect (() => { Gtk.main_quit (); return Gdk.EVENT_PROPAGATE; });
    ventana.key_press_event.connect (evento => {
        if (evento.keyval != Gdk.Key.Escape)
            return Gdk.EVENT_PROPAGATE;
        Gtk.main_quit ();
        return Gdk.EVENT_STOP;
    });
    ventana.show_all ();
    int x, y, ancho, alto;
    var pantalla = ventana.get_display ();
    pantalla.get_default_seat ().get_pointer ().get_position (null, out x, out y);
    var area = pantalla.get_monitor_at_point (x, y).get_workarea ();
    ventana.get_size (out ancho, out alto);
    ventana.move (int.max (area.x, int.min (x - ancho / 2, area.x + area.width - ancho)),
                  int.max (area.y, y - alto - 10));
    ventana.present ();
    Gtk.main ();
}

private void generar_iconos (string destino) throws Error {
    if (DirUtils.create_with_parents (destino, 0755) != 0)
        throw new IOError.FAILED ("No se pudo preparar la carpeta de iconos.");
    var superficie = new Cairo.ImageSurface (Cairo.Format.ARGB32, 16, 16);
    var cr = new Cairo.Context (superficie);
    cr.set_source_rgb (27.0 / 255, 27.0 / 255, 27.0 / 255);
    cr.set_line_width (1.5);
    cr.set_line_cap (Cairo.LineCap.ROUND);
    cr.set_line_join (Cairo.LineJoin.ROUND);
    cr.move_to (3.5, 10.5);
    cr.line_to (8, 6);
    cr.line_to (12.5, 10.5);
    cr.stroke ();
    if (superficie.write_to_png (Path.build_filename (destino, "flecha.png")) != Cairo.Status.SUCCESS)
        throw new IOError.FAILED ("No se pudo guardar la flecha de la bandeja.");

    superficie = new Cairo.ImageSurface (Cairo.Format.ARGB32, 6, 40);
    cr = new Cairo.Context (superficie);
    cr.set_source_rgba (0, 0, 0, 0.18);
    cr.rectangle (0, 8, 1, 24);
    cr.fill ();
    if (superficie.write_to_png (Path.build_filename (destino, "franja.png")) != Cairo.Status.SUCCESS)
        throw new IOError.FAILED ("No se pudo guardar la franja del escritorio.");
}

private void indicador_fijo (string directorio, bool es_bandeja) {
    string imagen = Path.build_filename (directorio, es_bandeja ? "flecha.png" : "franja.png");
    string programa = Path.build_filename (directorio, es_bandeja ? "win11_herramientas_nativo" : "win11_ventanas_nativo");
    string accion = es_bandeja ? "bandeja" : "desktop";
    string texto = es_bandeja ? "Mostrar iconos ocultos" : "Mostrar escritorio";
    stdout.printf ("<img>%s</img><click>%s %s</click><tool>%s</tool>\n",
                   imagen, Shell.quote (programa), accion, texto);
}

private int main (string[] args) {
    if (args.length < 2)
        return 2;
    try {
        switch (args[1]) {
            case "copiar-ruta":
                if (args.length > 2)
                    enviar_rutas (args[2:args.length]);
                break;
            case "anclar-carpeta":
                if (args.length > 2)
                    anclar_carpetas (args[2:args.length]);
                break;
            case "iconos":
                generar_iconos (args.length > 2 ? args[2] :
                                Path.build_filename (Environment.get_home_dir (), ".local/share/xfce-win11"));
                break;
            case "indicador-bandeja":
            case "indicador-escritorio":
                indicador_fijo (Path.get_dirname (Filename.canonicalize (args[0])), args[1] == "indicador-bandeja");
                break;
            case "bandeja":
                if (args.length > 3 || (args.length == 3 && args[2] != "--hide"))
                    return 2;
                if (!Gtk.init_check (ref args))
                    return 1;
                bandeja (args.length > 2 && args[2] == "--hide");
                break;
            case "energia":
            case "captura":
                if (!Gtk.init_check (ref args))
                    return 1;
                if (args[1] == "energia")
                    menu_energia ();
                else
                    capturar ();
                break;
            default:
                return 2;
        }
        return 0;
    } catch (Error e) {
        printerr ("%s\n", e.message);
        return 1;
    }
}

}
