private const string BUS = "org.xfce.Win11Bar";

private bool coincide_display (string ruta) {
    string? pantalla = Environment.get_variable ("DISPLAY");
    if (pantalla == null)
        return true;
    try {
        uint8[] bytes;
        FileUtils.get_data (ruta + "/environ", out bytes);
        int inicio = 0;
        for (int i = 0; i < bytes.length; i++) {
            if (bytes[i] != 0)
                continue;
            unowned string variable = (string) (&bytes[inicio]);
            if (variable.has_prefix ("DISPLAY="))
                return variable.substring (8).split (".", 2)[0] == pantalla.split (".", 2)[0];
            inicio = i + 1;
        }
    } catch (FileError e) {
        return false;
    }
    return false;
}

private int residente (string binario, string compatibilidad) throws Error {
    var dir = Dir.open ("/proc");
    unowned string? nombre;
    while ((nombre = dir.read_name ()) != null) {
        int pid;
        if (!int.try_parse (nombre, out pid) || pid <= 0)
            continue;
        string ruta = "/proc/" + nombre;
        Posix.Stat info;
        if (Posix.stat (ruta, out info) != 0 || info.st_uid != Posix.getuid ())
            continue;
        try {
            uint8[] cmd;
            FileUtils.get_data (ruta + "/cmdline", out cmd);
            if (cmd.length == 0)
                continue;
            unowned string argv0 = (string) cmd;
            bool identificado = argv0 == binario || argv0 == compatibilidad;
            if (!identificado && Path.get_basename (argv0).has_prefix ("python")) {
                int pos = argv0.length + 1;
                while (pos < cmd.length) {
                    unowned string campo = (string) (&cmd[pos]);
                    if (campo == compatibilidad) {
                        identificado = true;
                        break;
                    }
                    pos += campo.length + 1;
                }
            }
            if (identificado && coincide_display (ruta))
                return pid;
        } catch (FileError e) {
            continue;
        }
    }
    return 0;
}

private bool restringido () {
    string? runtime = Environment.get_variable ("XDG_RUNTIME_DIR");
    string? bus = Environment.get_variable ("DBUS_SESSION_BUS_ADDRESS");
    if (runtime == null || bus == null || !bus.has_prefix ("unix:path=" + Path.build_filename (runtime, "bus")))
        return false;
    try {
        string contenido;
        FileUtils.get_contents ("/proc/self/status", out contenido);
        foreach (var linea in contenido.split ("\n")) {
            if (linea.has_prefix ("NoNewPrivs:"))
                return linea.substring ("NoNewPrivs:".length).strip () == "1";
        }
    } catch (Error e) {
        return false;
    }
    return false;
}

private void abrir (string[] comando, bool oculto) throws Error {
    string[] entorno = { "env", oculto ? "WIN11_INICIO_OCULTO=1" : "WIN11_INICIO_OCULTO=0" };
    if (restringido ()) {
        string[] servicio = { "systemd-run", "--user", "--quiet", "--collect",
                              "--property=Type=exec", "--property=ExitType=cgroup" };
        foreach (var clave in new string[] { "DISPLAY", "XAUTHORITY", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME" }) {
            var valor = Environment.get_variable (clave);
            if (valor != null)
                servicio += "--setenv=%s=%s".printf (clave, valor);
        }
        servicio += "--";
        foreach (var arg in entorno)
            servicio += arg;
        entorno = servicio;
    }
    foreach (var arg in comando)
        entorno += arg;
    var proceso = new Subprocess.newv (entorno, SubprocessFlags.NONE);
    if (restringido ())
        proceso.wait_check ();
}

private int main (string[] args) {
    string carpeta = Path.get_dirname (Filename.canonicalize (args[0]));
    string accion = args.length > 1 ? args[1] : "inicio";
    bool oculto = args.length > 2 && args[2] == "--oculto";
    try {
        if (accion == "quick-links" || (accion.length == 1 && accion[0] >= '1' && accion[0] <= '9')) {
            var bus = Bus.get_sync (BusType.SESSION);
            bus.call_sync (BUS, "/org/xfce/Win11Bar", BUS, "Shortcut", new Variant ("(s)", accion),
                           null, DBusCallFlags.NONE, 2500);
            return 0;
        }
        if (accion != "inicio" && accion != "rapidos")
            return 2;
        string nombre = accion == "inicio" ? "win11_inicio" : "win11_ajustes_rapidos";
        string binario = Path.build_filename (carpeta, nombre + "_nativo");
        string compatibilidad = Path.build_filename (carpeta, nombre + ".py");
        int pid = residente (binario, compatibilidad);
        if (pid != 0 && (oculto || Posix.kill (pid, Posix.Signal.USR1) == 0))
            return 0;
        if (!FileUtils.test (binario, FileTest.IS_EXECUTABLE))
            throw new IOError.NOT_FOUND ("No se encontró el componente nativo %s.", binario);
        abrir ({ binario }, oculto);
        return 0;
    } catch (Error e) {
        printerr ("%s\n", e.message);
        return 1;
    }
}
