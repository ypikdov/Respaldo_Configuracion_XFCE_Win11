namespace Win11 {

private const string PIN_ID = "X-Xfce-Win11-DesktopId";
private const string PIN_ORDER = "X-Xfce-Win11-PinOrder";
private const string GRUPO_DESKTOP = "Desktop Entry";
private const string[] EJECUTABLES_COMPARTIDOS = {
    "env", "exo-open", "flatpak", "sh", "bash", "python", "python3", "wine"
};

internal class Anclado {
    public string clave;
    public DesktopAppInfo app;
    public uint64 orden;

    public Anclado (string archivo, DesktopAppInfo app) {
        clave = archivo.substring (0, archivo.length - ".desktop".length);
        this.app = app;
        string texto = app.get_string (PIN_ORDER) ?? "";
        if (texto != "" && texto[0] >= '0' && texto[0] <= '9' &&
            uint64.try_parse (texto, out orden))
            return;
        orden = clave == "thunar" ? 0 : (clave == "browser" ? 1 : 2);
    }
}

internal class Anclados : Object {
    public GenericArray<Anclado> ordenados { get; private set; }
    private HashTable<string, Anclado> por_clave = new HashTable<string, Anclado> (str_hash, str_equal);
    private HashTable<string, string> identidades = new HashTable<string, string> (str_hash, str_equal);
    private string directorio;
    private FileMonitor? monitor;
    private uint64 ultimo_orden;
    private string[] navegador;
    public signal void changed ();

    public Anclados (string directorio) {
        this.directorio = directorio;
        navegador = clases_navegador ();
        recargar ();
        vigilar ();
    }

    private static string sin_sufijo (string valor, string sufijo) {
        return valor.has_suffix (sufijo) ? valor.substring (0, valor.length - sufijo.length) : valor;
    }

    private static string[] clases_navegador () {
        string[] rutas = {
            Path.build_filename (Environment.get_user_config_dir (), "xfce4", "helpers.rc"),
            "/etc/xdg/xfce4/helpers.rc"
        };
        foreach (var ruta in rutas) {
            try {
                string contenido;
                FileUtils.get_contents (ruta, out contenido);
                foreach (var linea in contenido.split ("\n")) {
                    if (!linea.has_prefix ("WebBrowser="))
                        continue;
                    string nombre = linea.substring ("WebBrowser=".length).strip ().casefold ();
                    if (nombre != "" && nombre != "debian-sensible-browser")
                        return { nombre, sin_sufijo (nombre, "-browser") };
                    if (nombre != "")
                        return clases_navegador_debian ();
                }
            } catch (FileError e) {
                continue;
            }
        }
        return clases_navegador_debian ();
    }

    private static string[] clases_navegador_debian () {
        string ruta = Posix.realpath ("/etc/alternatives/x-www-browser") ?? "firefox";
        string nombre = Path.get_basename (ruta).casefold ();
        return nombre.has_prefix ("firefox") ? new string[] { "firefox", "firefox-esr", "navigator" }
                                             : new string[] { nombre, sin_sufijo (nombre, "-browser") };
    }

    internal static string[] claves_app (DesktopAppInfo app) {
        string clase = (app.get_startup_wm_class () ?? "").casefold ();
        string escritorio = sin_sufijo ((app.get_id () ?? "").casefold (), ".desktop");
        string ejecutable = Path.get_basename (app.get_executable () ?? "").casefold ();
        if (ejecutable in EJECUTABLES_COMPARTIDOS || ejecutable == ".")
            ejecutable = "";
        return { clase, escritorio, ejecutable };
    }

    private void vincular (string identidad, string clave) {
        if (identidad != "" && !identidades.contains (identidad))
            identidades.insert (identidad, clave);
    }

    private void recargar () {
        ordenados = new GenericArray<Anclado> ();
        por_clave.remove_all ();
        identidades.remove_all ();
        try {
            var archivos = Dir.open (directorio);
            unowned string? archivo;
            while ((archivo = archivos.read_name ()) != null) {
                if (!archivo.has_suffix (".desktop"))
                    continue;
                var app = new DesktopAppInfo.from_filename (Path.build_filename (directorio, archivo));
                if (app != null)
                    ordenados.add (new Anclado (archivo, app));
            }
        } catch (FileError e) {
            if (!(e is FileError.NOENT))
                warning ("No se pudieron leer los anclados: %s", e.message);
        }

        ordenados.sort_values ((a, b) => a.orden == b.orden ? strcmp (a.clave, b.clave) : (a.orden < b.orden ? -1 : 1));
        ultimo_orden = ordenados.length == 0 ? 2 : 0;
        foreach (var anclado in ordenados) {
            ultimo_orden = uint64.max (ultimo_orden, anclado.orden);
            por_clave.insert (anclado.clave, anclado);
            foreach (var identidad in claves_app (anclado.app))
                vincular (identidad, anclado.clave);
            vincular (anclado.clave.casefold (), anclado.clave);
        }
        if (por_clave.contains ("browser")) {
            foreach (var nombre in navegador)
                vincular (nombre, "browser");
        }
    }

    private void vigilar () {
        if (monitor != null || !FileUtils.test (directorio, FileTest.IS_DIR))
            return;
        try {
            monitor = File.new_for_path (directorio).monitor_directory (FileMonitorFlags.WATCH_MOVES);
            monitor.changed.connect ((_archivo, _otro, _evento) => {
                recargar ();
                changed ();
            });
        } catch (Error e) {
            warning ("No se pudo vigilar la carpeta de anclados: %s", e.message);
        }
    }

    public DesktopAppInfo? buscar (string clave) {
        var anclado = por_clave.lookup (clave);
        return anclado == null ? null : anclado.app;
    }

    public string grupo (string clase) {
        return identidades.lookup (clase) ?? clase;
    }

    public string? para_app (DesktopAppInfo app) {
        var id = app.get_id ();
        foreach (var pin in ordenados) {
            if (id != null && pin.app.get_string (PIN_ID) == id)
                return pin.clave;
        }
        foreach (var identidad in claves_app (app)) {
            if (identidades.contains (identidad))
                return identidades.lookup (identidad);
        }
        return null;
    }

    public void cambiar (DesktopAppInfo info, string? clave, string? clase) {
        recargar ();
        try {
            if (clave != null) {
                if (!por_clave.contains (clave))
                    return;
                var ruta = Path.build_filename (directorio, clave + ".desktop");
                File.new_for_path (ruta).delete ();
            } else {
                var id = info.get_id ();
                var origen = info.get_filename ();
                if (id == null || !id.has_suffix (".desktop") || Path.get_basename (id) != id
                    || origen == null || para_app (info) != null)
                    return;

                var datos = new KeyFile ();
                datos.load_from_file (origen, KeyFileFlags.KEEP_COMMENTS | KeyFileFlags.KEEP_TRANSLATIONS);
                datos.set_string (GRUPO_DESKTOP, PIN_ID, id);
                datos.set_string (GRUPO_DESKTOP, PIN_ORDER, (ultimo_orden + 1).to_string ());
                if (clase != null)
                    datos.set_string (GRUPO_DESKTOP, "StartupWMClass", clase);
                if (DirUtils.create_with_parents (directorio, 0755) != 0)
                    throw new FileError.FAILED ("No se pudo crear %s", directorio);
                var ruta = Path.build_filename (directorio, id);
                FileUtils.set_contents_full (ruta, datos.to_data (), -1, FileSetContentsFlags.CONSISTENT, 0600);
            }
        } catch (Error e) {
            warning ("No se pudo guardar el anclado: %s", e.message);
        }
        recargar ();
        vigilar ();
        changed ();
    }
}

}
