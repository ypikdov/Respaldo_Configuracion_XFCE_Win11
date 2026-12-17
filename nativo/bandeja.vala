using EntradaX;

namespace Win11 {

private const string PANEL = "xfce4-panel";
private const string AUTO = "/panels/panel-2/autohide-behavior";
private const string POSICION = "/panels/panel-2/position";

[CCode (cname = "XGetEventData", cheader_filename = "X11/Xlib.h")]
private extern bool datos_evento (X.Display display, ref X.GenericEventCookie cookie);
[CCode (cname = "XFreeEventData", cheader_filename = "X11/Xlib.h")]
private extern void liberar_evento (X.Display display, ref X.GenericEventCookie cookie);
[CCode (cname = "XKeysymToKeycode", cheader_filename = "X11/Xlib.h")]
private extern uint8 codigo_tecla (X.Display display, ulong simbolo);
[CCode (cname = "XStringToKeysym", cheader_filename = "X11/Xlib.h")]
private extern ulong simbolo_tecla (string nombre);

private class EntradaX11 {
    private X.Display display;
    private X.Window raiz;
    private int opcode;
    private int escape;
    private const int TECLA = 13;
    private const int CLIC = 15;

    public EntradaX11 (string nombre) throws Error {
        var conexion = new X.Display (nombre);
        if (conexion == null)
            throw new IOError.FAILED ("No se pudo conectar con X11.");
        display = (owned) conexion;
        int inicio = 2, menor = 1;
        int evento, error;
        if (!display.query_extension ("XInputExtension", out opcode, out evento, out error)
            || version_xinput (display, ref inicio, ref menor) != 0)
            throw new IOError.NOT_SUPPORTED ("XInput2 no está disponible.");
        uint8 bits[2] = { 0, 0 };
        bits[TECLA / 8] |= (uint8) (1 << (TECLA % 8));
        bits[CLIC / 8] |= (uint8) (1 << (CLIC % 8));
        MascaraXInput mascara = {};
        mascara.deviceid = 1;
        mascara.mask_len = bits.length;
        mascara.mask = bits;
        raiz = display.default_root_window ();
        if (seleccionar_xinput (display, raiz, ref mascara, 1) != 0)
            throw new IOError.FAILED ("No se pudo activar el cierre por clic y Esc.");
        display.flush ();
        escape = codigo_tecla (display, simbolo_tecla ("Escape"));
    }

    public int descriptor () {
        return display.connection_number ();
    }

    public int siguiente () {
        while (display.pending () > 0) {
            X.Event evento = {};
            display.next_event (ref evento);
            if (evento.type != X.EventType.GenericEvent || evento.xcookie.extension != opcode
                || !datos_evento (display, ref evento.xcookie))
                continue;
            int detalle = ((EventoXInput*) evento.xcookie.data)->detail;
            int tipo = evento.xcookie.evtype;
            liberar_evento (display, ref evento.xcookie);
            if (tipo == TECLA && detalle == escape)
                return TECLA;
            if (tipo == CLIC && detalle >= 1 && detalle <= 3)
                return CLIC;
        }
        return 0;
    }

    public void puntero (out int x, out int y) {
        X.Window root, child;
        int cx, cy;
        uint estado;
        display.query_pointer (raiz, out root, out child, out x, out y, out cx, out cy, out estado);
    }
}

private class BandejaAuxiliar {
    private const string XFCONF = "org.xfce.Xfconf";
    private DBusProxy proxy;
    private Gdk.Display display;
    private Regex ventanas;
    private Regex ubicacion;
    private string marca;

    public BandejaAuxiliar () throws Error {
        display = Gdk.Display.get_default ();
        if (display == null)
            throw new IOError.FAILED ("La bandeja requiere una sesión gráfica.");
        proxy = new DBusProxy.for_bus_sync (BusType.SESSION, DBusProxyFlags.DO_NOT_LOAD_PROPERTIES,
                                           null, XFCONF, "/org/xfce/Xfconf", XFCONF);
        ventanas = new Regex ("^\\s*(0x[0-9a-f]+) \"xfce4-panel\":.*? (\\d+)x(\\d+)[+-]\\d+[+-]\\d+\\s+([+-]\\d+)([+-]\\d+)\\s*$",
                              RegexCompileFlags.MULTILINE);
        ubicacion = new Regex ("^p=0;x=(-?\\d+);y=(-?\\d+)$");
        marca = Path.build_filename (Environment.get_variable ("XDG_RUNTIME_DIR") ?? "/tmp", "win11-bandeja-cerrada");
    }

    private Variant leer (string clave) throws Error {
        return proxy.call_sync ("GetProperty", new Variant ("(ss)", PANEL, clave),
                                DBusCallFlags.NONE, 2000).get_child_value (0).get_variant ();
    }

    private void cambiar (string clave, Variant valor) throws Error {
        proxy.call_sync ("SetProperty", new Variant ("(ssv)", PANEL, clave, valor), DBusCallFlags.NONE, 2000);
    }

    private string arbol () throws Error {
        var comando = new Subprocess.newv ({"xwininfo", "-root", "-tree"},
                                          SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE);
        string? salida;
        comando.communicate_utf8 (null, null, out salida, null);
        return salida ?? "";
    }

    private void ocultar_franja (string posicion) throws Error {
        MatchInfo coordenadas = null;
        if (!(display is Gdk.X11.Display) || !ubicacion.match (posicion, 0, out coordenadas))
            return;
        int x = int.parse (coordenadas.fetch (1)), y = int.parse (coordenadas.fetch (2));
        for (int intento = 0; intento < 18; intento++) {
            string texto = arbol ();
            MatchInfo m;
            if (ventanas.match (texto, 0, out m)) {
                do {
                    int ancho = int.parse (m.fetch (2)), alto = int.parse (m.fetch (3));
                    int izq = int.parse (m.fetch (4)), arriba = int.parse (m.fetch (5));
                    if (ancho >= 10 && alto >= 1 && alto <= 5 && (y - (arriba + alto / 2)).abs () <= 3
                        && (x - (izq + ancho / 2)).abs () <= ancho) {
                        var conexion = new X.Display (display.get_name ());
                        if (conexion != null)
                            conexion.unmap_window ((X.Window) ulong.parse (m.fetch (1), 16));
                        return;
                    }
                } while (m.next ());
            }
            Thread.usleep (100000);
        }
    }

    private bool dentro (int x, int y, int ancla_x, int ancla_y) {
        try {
            string texto = arbol ();
            MatchInfo m;
            if (!ventanas.match (texto, 0, out m))
                return false;
            do {
                int ancho = int.parse (m.fetch (2)), alto = int.parse (m.fetch (3));
                int izq = int.parse (m.fetch (4)), arriba = int.parse (m.fetch (5));
                if (alto >= 37 && alto <= 55 && (arriba + alto / 2 - ancla_y).abs () <= 4
                    && izq <= ancla_x && ancla_x <= izq + ancho
                    && izq <= x && x < izq + ancho && arriba <= y && y < arriba + alto)
                    return true;
            } while (m.next ());
        } catch (Error e) {
            warning ("%s", e.message);
        }
        return false;
    }

    private bool esperar_cierre (EntradaX11 entrada, int x, int y) {
        var ciclo = new MainLoop ();
        bool cerrar = false;
        uint pendiente = 0;
        SourceFunc salir = () => {
            cerrar = true;
            ciclo.quit ();
            return Source.REMOVE;
        };
        ulong observador = proxy.g_signal.connect ((_remitente, nombre, parametros) => {
            if (nombre == "PropertyChanged" && parametros.get_child_value (0).get_string () == PANEL
                && parametros.get_child_value (1).get_string () == AUTO
                && parametros.get_child_value (2).get_variant ().get_uint32 () != 0)
                ciclo.quit ();
        });
        var canal = new IOChannel.unix_new (entrada.descriptor ());
        var fuente = canal.create_watch (IOCondition.IN | IOCondition.ERR | IOCondition.HUP);
        fuente.set_callback ((canal_evento, estado) => {
            if ((estado & (IOCondition.HUP | IOCondition.ERR)) != 0) {
                salir ();
                return Source.REMOVE;
            }
            int evento;
            while ((evento = entrada.siguiente ()) != 0) {
                if (evento == 13) {
                    salir ();
                    break;
                }
                int px, py;
                entrada.puntero (out px, out py);
                if (pendiente == 0 && !dentro (px, py, x, y))
                    pendiente = Timeout.add (60, () => {
                        pendiente = 0;
                        return salir ();
                    });
            }
            return Source.CONTINUE;
        });
        fuente.attach (null);
        ciclo.run ();
        fuente.destroy ();
        proxy.disconnect (observador);
        if (pendiente != 0)
            Source.remove (pendiente);
        return cerrar;
    }

    public void ejecutar (bool plegar) throws Error {
        uint estado = leer (AUTO).get_uint32 ();
        Posix.Stat info = {};
        if (!plegar && estado != 0 && Posix.stat (marca, out info) == 0
            && get_real_time () - ((int64) info.st_mtime * 1000000 + info.st_mtim.tv_nsec / 1000) < 1500000)
            return;
        if (plegar || estado == 0) {
            if (estado != 2)
                cambiar (AUTO, new Variant.uint32 (2));
            ocultar_franja (leer (POSICION).get_string ());
            return;
        }
        var entrada = new EntradaX11 (display.get_name ());
        int x, y;
        entrada.puntero (out x, out y);
        var area = display.get_monitor_at_point (x, y).get_workarea ();
        int barra = area.y + area.height;
        int centro = barra - 28;
        string posicion = "p=0;x=%d;y=%d".printf (x, centro);
        cambiar (POSICION, new Variant.string (posicion));
        cambiar (AUTO, new Variant.uint32 (0));
        if (esperar_cierre (entrada, x, centro) && leer (AUTO).get_uint32 () == 0
            && leer (POSICION).get_string () == posicion) {
            int px, py;
            entrada.puntero (out px, out py);
            if (py >= barra && (px - x).abs () <= 24)
                FileUtils.set_contents (marca, "");
            cambiar (AUTO, new Variant.uint32 (2));
            ocultar_franja (posicion);
        }
    }
}

internal void bandeja (bool plegar) throws Error {
    var controlador = new BandejaAuxiliar ();
    controlador.ejecutar (plegar);
}

}
