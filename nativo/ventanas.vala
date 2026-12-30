using Gtk;

private const string[] OPCIONES = {
    "Mitad izquierda", "Mitad derecha", "Arriba izquierda",
    "Arriba derecha", "Abajo izquierda", "Abajo derecha"
};

private int elegir_distribucion (Gdk.Rectangle area) {
    var dialogo = new Dialog ();
    dialogo.title = "Organizar ventana";
    dialogo.resizable = false;
    dialogo.set_keep_above (true);
    dialogo.skip_taskbar_hint = true;
    dialogo.skip_pager_hint = true;
    dialogo.type_hint = Gdk.WindowTypeHint.UTILITY;
    dialogo.move (area.x + int.max (0, (area.width - 322) / 2), area.y + 28);
    var rejilla = new Grid ();
    rejilla.column_homogeneous = true;
    rejilla.column_spacing = rejilla.row_spacing = 8;
    rejilla.margin = 12;
    ((Gtk.Box) Win11Gtk.contenido (dialogo)).pack_start (rejilla, true, true, 0);

    for (int indice = 0; indice < OPCIONES.length; indice++) {
        var boton = new Button.with_label ("%d  %s".printf (indice + 1, OPCIONES[indice]));
        boton.set_size_request (145, 42);
        int respuesta = indice + 1;
        boton.clicked.connect (() => dialogo.response (respuesta));
        rejilla.attach (boton, indice % 2, indice / 2);
    }

    dialogo.key_press_event.connect ((evento) => {
        uint tecla = evento.keyval;
        if (tecla >= Gdk.Key.@1 && tecla <= Gdk.Key.@6)
            dialogo.response ((int) (tecla - Gdk.Key.@0));
        else if (tecla >= Gdk.Key.KP_1 && tecla <= Gdk.Key.KP_6)
            dialogo.response ((int) (tecla - Gdk.Key.KP_0));
        else if (tecla == Gdk.Key.Escape)
            dialogo.response (ResponseType.CANCEL);
        else
            return Gdk.EVENT_PROPAGATE;
        return Gdk.EVENT_STOP;
    });
    dialogo.show_all ();
    int respuesta = dialogo.run ();
    dialogo.destroy ();
    return respuesta;
}

private void colocar (Wnck.Window ventana, Gdk.Rectangle area, int columna, int fila, int filas) {
    int mitad = area.width / 2;
    int alto = area.height / filas;
    var campos = Wnck.WindowMoveResizeMask.X | Wnck.WindowMoveResizeMask.Y
                 | Wnck.WindowMoveResizeMask.WIDTH | Wnck.WindowMoveResizeMask.HEIGHT;
    ventana.unmaximize ();
    ventana.set_geometry (Wnck.WindowGravity.STATIC, campos,
                          area.x + columna * mitad, area.y + fila * alto,
                          columna == 0 ? mitad : area.width - mitad,
                          fila < filas - 1 ? alto : area.height - fila * alto);
}

private int main (string[] argumentos) {
    if (!Gtk.init_check (ref argumentos) || !(Gdk.Display.get_default () is Gdk.X11.Display)) {
        printerr ("Se necesita una sesión X11.\n");
        return 1;
    }
    if (argumentos.length != 2)
        return 2;

    var gestor = new Wnck.Handle (Wnck.ClientType.APPLICATION);
    unowned var pantalla = gestor.get_default_screen ();
    if (pantalla == null)
        return 1;
    pantalla.force_update ();
    var display = Gdk.Display.get_default ();
    string accion = argumentos[1];
    if (accion == "desktop") {
        pantalla.toggle_showing_desktop (!pantalla.get_showing_desktop ());
        display.sync ();
        return 0;
    }

    if (accion == "minimize-all") {
        unowned var espacio = pantalla.get_active_workspace ();
        foreach (unowned var abierta in pantalla.get_windows ()) {
            var tipo = abierta.get_window_type ();
            if ((tipo == Wnck.WindowType.NORMAL || tipo == Wnck.WindowType.DIALOG)
                && !abierta.is_skip_tasklist () && !abierta.is_minimized ()
                && (espacio == null || abierta.is_on_workspace (espacio)))
                abierta.minimize ();
        }
        display.sync ();
        return 0;
    }

    unowned var ventana = pantalla.get_active_window ();
    if (ventana == null || ventana.get_window_type () == Wnck.WindowType.DESKTOP
        || ventana.get_window_type () == Wnck.WindowType.DOCK)
        return 0;

    switch (accion) {
        case "up":
            ventana.maximize ();
            break;
        case "down":
            if (ventana.is_maximized () || ventana.is_maximized_horizontally () || ventana.is_maximized_vertically ())
                ventana.unmaximize ();
            else
                ventana.minimize ();
            break;
        case "left":
        case "right":
        case "snap":
            int x, y, ancho, alto;
            ventana.get_geometry (out x, out y, out ancho, out alto);
            var monitor = display.get_monitor_at_point (x + ancho / 2, y + alto / 2);
            var area = monitor.get_workarea ();
            if (accion != "snap") {
                colocar (ventana, area, accion == "right" ? 1 : 0, 0, 1);
                break;
            }

            var acciones = ventana.get_actions ();
            if (!(Wnck.WindowActions.RESIZE in acciones && Wnck.WindowActions.MOVE in acciones))
                break;
            var xid = ventana.get_xid ();
            int eleccion = elegir_distribucion (area);
            ventana = gestor.get_window (xid);
            if (ventana != null && eleccion >= 1 && eleccion <= OPCIONES.length)
                colocar (ventana, area, (eleccion - 1) % 2, eleccion <= 4 ? 0 : 1, eleccion <= 2 ? 1 : 2);
            break;
        default:
            return 2;
    }
    display.sync ();
    return 0;
}
