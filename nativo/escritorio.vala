using Gtk;

namespace Win11 {

internal delegate void Accion ();

internal void aplicar_css (string css) throws Error {
    var proveedor = new CssProvider ();
    proveedor.load_from_data (css);
    StyleContext.add_provider_for_screen (Gdk.Screen.get_default (), proveedor, STYLE_PROVIDER_PRIORITY_APPLICATION);
}

internal void ejecutar (string[] comando) {
    try {
        new Subprocess.newv (comando, SubprocessFlags.NONE);
    } catch (Error e) {
        warning ("%s", e.message);
    }
}

internal void abrir_app (DesktopAppInfo app, Gdk.Display display) {
    try {
        app.launch (null, display.get_app_launch_context ());
    } catch (Error e) {
        warning ("No se pudo abrir %s: %s", app.get_name (), e.message);
    }
}

internal uint32 tiempo_x11 (Gdk.Window? ventana) {
    return (ventana is Gdk.X11.Window) ? Gdk.X11.get_server_time ((Gdk.X11.Window) ventana) : Gdk.CURRENT_TIME;
}

internal Label etiqueta (string texto, string? clase = null, float alineacion = 0, int ancho = -1) {
    var widget = new Label (texto);
    widget.xalign = alineacion;
    widget.ellipsize = Pango.EllipsizeMode.END;
    widget.max_width_chars = ancho;
    if (clase != null)
        widget.get_style_context ().add_class (clase);
    return widget;
}

private int main (string[] argumentos) {
    if (!Gtk.init_check (ref argumentos))
        return 1;
    string directorio = Path.get_dirname (argumentos[0]);
    try {
        var inicio = new Inicio ();
        if (FileUtils.test (Path.build_filename (directorio, "barra-activa"), FileTest.IS_REGULAR))
            inicio.barra = new Barra (directorio, () => { inicio.alternar (); });
        Unix.signal_add (Posix.Signal.USR1, inicio.alternar);
        if (Environment.get_variable ("WIN11_INICIO_OCULTO") != "1")
            Idle.add (inicio.mostrar);
        Gtk.main ();
        return 0;
    } catch (Error e) {
        printerr ("%s\n", e.message);
        return 1;
    }
}

}
