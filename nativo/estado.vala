private const string NM = "org.freedesktop.NetworkManager";
private const string SALIDA_AUDIO = "@DEFAULT_AUDIO_SINK@";

private struct Indicador {
    public string icono;
    public string texto;

    public Indicador (string icono, string texto) {
        this.icono = icono;
        this.texto = texto;
    }
}

private async string? consultar (string[] comando) {
    try {
        var proceso = Win11Gio.crear (comando, SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE);
        var cancelar = new Cancellable ();
        uint limite = 0;
        limite = Timeout.add (2000, () => {
            limite = 0;
            cancelar.cancel ();
            proceso.force_exit ();
            return Source.REMOVE;
        });
        try {
            string? salida;
            yield proceso.communicate_utf8_async (null, cancelar, out salida, null);
            return proceso.get_successful () ? salida : null;
        } finally {
            if (limite != 0)
                Source.remove (limite);
        }
    } catch (Error e) {
        return null;
    }
}

private async Variant propiedad (DBusConnection bus, string ruta, string interfaz, string nombre) throws Error {
    var valor = yield bus.call (NM, ruta, "org.freedesktop.DBus.Properties", "Get",
                               new Variant ("(ss)", interfaz, nombre), new VariantType ("(v)"),
                               DBusCallFlags.NONE, 600);
    return valor.get_child_value (0).get_variant ();
}

private async int senal_wifi (string dispositivo, bool varias) {
    if (!varias && Variant.is_object_path (dispositivo) && dispositivo != "/") {
        try {
            var bus = yield Bus.get (BusType.SYSTEM);
            var valor = yield propiedad (bus, dispositivo, NM + ".Device.Wireless", "ActiveAccessPoint");
            var punto = valor.get_string ();
            if (punto == "/")
                return 0;
            var intensidad = yield propiedad (bus, punto, NM + ".AccessPoint", "Strength");
            return intensidad.get_byte ();
        } catch (Error e) {
            // Conserva la consulta de Genmon si NetworkManager no expone el punto de acceso.
        }
    }
    string lista = (yield consultar ({ "nmcli", "-t", "-f", "IN-USE,SIGNAL", "dev", "wifi", "list",
                                      "--rescan", "no" })) ?? "";
    foreach (string linea in lista.split ("\n")) {
        if (linea.has_prefix ("*:"))
            return int.parse (linea.substring (2));
    }
    return 0;
}

private async Indicador? leer_red () {
    var salida = yield consultar ({ "nmcli", "-t", "-e", "no", "-f", "DBUS-PATH,TYPE,STATE,CONNECTION", "dev" });
    if (salida == null)
        return null;
    string ruta = "";
    string nombre = "";
    int wifi_conectadas = 0;
    // nmcli conserva su orden de preferencia si hay Ethernet y Wi-Fi simultáneos.
    foreach (string linea in salida.split ("\n")) {
        string[] campos = linea.split (":", 4);
        if (campos.length != 4 || campos[2] != "connected")
            continue;
        if (campos[1] == "wifi") {
            if (wifi_conectadas == 0) {
                ruta = campos[0];
                nombre = campos[3];
            }
            wifi_conectadas++;
        } else if (campos[1] == "ethernet" && wifi_conectadas == 0) {
            return Indicador ("network-wired-symbolic", "Ethernet: " + campos[3]);
        }
    }
    if (wifi_conectadas == 0)
        return Indicador ("network-offline-symbolic", "Sin conexión");

    int intensidad = yield senal_wifi (ruta, wifi_conectadas > 1);
    string nivel = intensidad >= 75 ? "excellent" : intensidad >= 50 ? "good" : intensidad >= 25 ? "ok" : "weak";
    return Indicador ("network-wireless-signal-" + nivel + "-symbolic", "%s (%d%%)".printf (nombre, intensidad));
}

private async Indicador leer_volumen () {
    const string silenciado = "audio-volume-muted-symbolic";
    var salida = yield consultar ({ "wpctl", "get-volume", SALIDA_AUDIO });
    if (salida == null || salida.strip () == "")
        return Indicador (silenciado, "No se detecta ninguna salida de audio");

    string nodo = (yield consultar ({ "wpctl", "inspect", SALIDA_AUDIO })) ?? "";
    if ("node.name = \"auto_null\"" in nodo)
        return Indicador (silenciado, "No se detecta ninguna salida de audio");

    double volumen = 0.0;
    foreach (string campo in salida.strip ().split_set (" \t\n\r")) {
        if (double.try_parse (campo, out volumen))
            break;
    }
    int porcentaje = 0;
    if (volumen.is_finite () && volumen > 0 && volumen <= int.MAX / 100.0)
        porcentaje = (int) Math.rint (volumen * 100);
    if ("MUTED" in salida || porcentaje == 0)
        return Indicador (silenciado, "Silenciado");
    string nivel = porcentaje >= 66 ? "high" : porcentaje >= 33 ? "medium" : "low";
    return Indicador ("audio-volume-" + nivel + "-symbolic", "Volumen: %d%%".printf (porcentaje));
}

private const int TAM = 16;
private const int HUECO = 8;

private void dibujar (string ruta, string[] nombres) throws Error {
    string[] vacio = {};
    unowned string[] argumentos = vacio;
    if (!Gtk.init_check (ref argumentos))
        throw new IOError.FAILED ("No se pudo abrir la pantalla de GTK.");

    var tema = Gtk.IconTheme.get_default ();
    Gdk.RGBA color = {};
    color.parse ("#1b1b1b");
    int ancho = TAM * nombres.length + HUECO * (nombres.length - 1);
    var lienzo = new Gdk.Pixbuf (Gdk.Colorspace.RGB, true, 8, ancho, TAM);
    lienzo.fill (0);
    for (int i = 0; i < nombres.length; i++) {
        var info = tema.lookup_icon (nombres[i], TAM, Gtk.IconLookupFlags.FORCE_SIZE);
        if (info == null)
            continue;
        var icono = info.load_symbolic (color);
        int x = i * (TAM + HUECO);
        icono.composite (lienzo, x, 0, TAM, TAM, x, 0, 1, 1, Gdk.InterpType.BILINEAR, 255);
    }
    var buffer = new MemoryOutputStream.resizable ();
    lienzo.save_to_streamv (buffer, "png", null, null);
    unowned uint8[] png = buffer.get_data ();
    FileUtils.set_contents_full (ruta, (string) png, (ssize_t) buffer.get_data_size (),
                                FileSetContentsFlags.CONSISTENT, 0644);
}

private async bool imprimir (string directorio) {
    var red = yield leer_red ();
    if (red == null)
        return false;
    var audio = yield leer_volumen ();
    string runtime = Environment.get_variable ("XDG_RUNTIME_DIR") ?? "";
    string cache = Path.build_filename (runtime != "" ? runtime : "/tmp", "win11-estado");
    string imagen = Path.build_filename (cache, red.icono + "+" + audio.icono + ".png");
    try {
        Posix.Stat datos;
        if (Posix.stat (imagen, out datos) != 0 || datos.st_size == 0) {
            if (DirUtils.create_with_parents (cache, 0755) != 0)
                throw new IOError.FAILED ("No se pudo preparar la caché de iconos.");
            dibujar (imagen, { red.icono, audio.icono });
        }
    } catch (Error e) {
        return false;
    }
    string control = Path.build_filename (directorio, "win11_control_nativo");
    stdout.printf ("<img>%s</img>\n<click>%s rapidos</click>\n<tool>%s\n%s</tool>\n",
                   imagen, Shell.quote (control), red.texto, audio.texto);
    return true;
}

private int main (string[] args) {
    if (args.length > 2 && args[1] == "--audio") {
        try {
            string[] comando = { "wpctl" };
            for (int i = 2; i < args.length; i++)
                comando += args[i];
            Win11Gio.crear (comando, SubprocessFlags.NONE).wait_check ();
            Win11Gio.crear ({ "xfce4-panel", "--plugin-event=genmon-46:refresh:bool:true" },
                                 SubprocessFlags.NONE).wait_check ();
            return 0;
        } catch (Error e) {
            printerr ("%s\n", e.message);
            return 1;
        }
    }
    if (args.length > 2)
        return 2;
    var loop = new MainLoop ();
    bool hecho = false;
    string directorio = args.length == 2 ? args[1] : Path.get_dirname (Filename.canonicalize (args[0]));
    imprimir.begin (directorio, (_objeto, resultado) => {
        hecho = imprimir.end (resultado);
        loop.quit ();
    });
    loop.run ();
    return hecho ? 0 : 1;
}
