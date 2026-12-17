namespace Win11Admin {

internal const string PANEL = "xfce4-panel";
internal const string PANELS = "/panels";
internal const string IDS_PANEL = "/panels/panel-1/plugin-ids";

internal Xml.Doc* xml_leer (string archivo) throws Error {
    var doc = Xml.Parser.read_file (archivo, null, (int) (Xml.ParserOption.NONET | Xml.ParserOption.NOWARNING));
    if (doc == null)
        throw new Fallo.ARCHIVO ("No se pudo leer el XML: %s", archivo);
    return doc;
}

internal Xml.Node* hijo (Xml.Node* padre, string nombre, string? propiedad = null, string? valor = null) {
    if (padre == null)
        return null;
    for (var n = padre->children; n != null; n = n->next) {
        if (n->type == Xml.ElementType.ELEMENT_NODE && n->name == nombre &&
            (propiedad == null || n->get_prop (propiedad) == valor))
            return n;
    }
    return null;
}

[CCode (cname = "xmlSaveFormatFileEnc", cheader_filename = "libxml/tree.h")]
private extern int guardar_xml (string ruta, Xml.Doc* doc, string codificacion, int formato);

internal void xml_escribir (Xml.Doc* doc, string ruta) throws Error {
    if (guardar_xml (ruta, doc, "UTF-8", 1) < 0)
        throw new Fallo.ARCHIVO ("No se pudo escribir el XML: %s", ruta);
}

internal class Ajustes {
    public HashTable<string, Variant> valores = new HashTable<string, Variant> (str_hash, str_equal);

    public void importar (Variant diccionario) {
        for (size_t i = 0; i < diccionario.n_children (); i++) {
            var par = diccionario.get_child_value (i);
            valores.insert (par.get_child_value (0).get_string (), par.get_child_value (1).get_variant ());
        }
    }

    public Variant exportar () {
        var datos = new VariantBuilder (new VariantType ("a{sv}"));
        foreach (unowned string clave in valores.get_keys ())
            datos.add ("{sv}", clave, valores.lookup (clave));
        return datos.end ();
    }
}

private Variant? propiedad_xml (Xml.Node* nodo) throws Error {
    var tipo = nodo->get_prop ("type") ?? "";
    var valor = nodo->get_prop ("value") ?? "";
    switch (tipo) {
        case "string": return new Variant.string (valor);
        case "bool": return new Variant.boolean (valor == "true");
        case "int": return new Variant.int32 (int.parse (valor));
        case "uint": return new Variant.uint32 ((uint32) uint64.parse (valor));
        case "double": return new Variant.double (double.parse (valor));
        case "array":
            var lista = new VariantBuilder (new VariantType ("av"));
            for (var n = nodo->children; n != null; n = n->next) {
                if (n->type == Xml.ElementType.ELEMENT_NODE && n->name == "value") {
                    var item = propiedad_xml (n);
                    if (item == null)
                        throw new Fallo.ARCHIVO ("Tipo desconocido en un arreglo de XFConf.");
                    lista.add_value (new Variant.variant (item));
                }
            }
            return lista.end ();
        case "empty": case "": return null;
        default: throw new Fallo.ARCHIVO ("Tipo de XFConf no admitido: %s", tipo);
    }
}

private void leer_propiedades (Xml.Node* raiz, string prefijo, Ajustes ajustes) throws Error {
    for (var n = raiz->children; n != null; n = n->next) {
        if (n->type != Xml.ElementType.ELEMENT_NODE || n->name != "property")
            continue;
        string? nombre = n->get_prop ("name");
        if (nombre == null || nombre == "")
            throw new Fallo.ARCHIVO ("Una propiedad de XFConf no tiene nombre.");
        string ruta = prefijo + "/" + nombre;
        var dato = propiedad_xml (n);
        if (dato != null)
            ajustes.valores.insert (ruta, dato);
        leer_propiedades (n, ruta, ajustes);
    }
}

internal Ajustes cargar_canal (string archivo) throws Error {
    var doc = xml_leer (archivo);
    try {
        var raiz = doc->get_root_element ();
        if (raiz == null || raiz->name != "channel")
            throw new Fallo.ARCHIVO ("El archivo no es un canal de XFConf: %s", archivo);
        var resultado = new Ajustes ();
        leer_propiedades (raiz, "", resultado);
        return resultado;
    } finally {
        delete doc;
    }
}

internal class SesionXFCE {
    private Contexto ctx;
    private const string DESTINO = "org.xfce.Xfconf";
    private DBusConnection? bus;
    public bool hay_panel;
    public bool hay_sesion;

    public SesionXFCE (Contexto ctx) throws Error {
        this.ctx = ctx;
        revisar_procesos ();
        if (hay_sesion && (!hay_panel || ctx.display == null))
            throw new Fallo.SESION ("XFCE está activo. Ejecuta la operación en esa sesión gráfica o con la sesión cerrada.");
        if (hay_panel)
            bus = Bus.get_sync (BusType.SESSION);
    }

    private static string? proc_variable (uint8[] bytes, string clave) {
        string patron = clave + "=";
        int desde = 0;
        for (int i = 0; i < bytes.length; i++) {
            if (bytes[i] == 0) {
                unowned string campo = (string) (&bytes[desde]);
                if (campo.has_prefix (patron))
                    return campo.substring (patron.length);
                desde = i + 1;
            }
        }
        return null;
    }

    private void revisar_procesos () throws Error {
        hay_panel = hay_sesion = false;
        var procesos = Dir.open ("/proc");
        unowned string? proceso;
        while ((proceso = procesos.read_name ()) != null) {
            int pid;
            if (!int.try_parse (proceso, out pid) || pid <= 0)
                continue;
            string raiz = "/proc/" + proceso;
            Posix.Stat datos;
            if (Posix.stat (raiz, out datos) != 0 || datos.st_uid != Posix.getuid ())
                continue;
            try {
                string nombre = texto (unir (raiz, "comm")).strip ();
                if (nombre != PANEL && nombre != "xfce4-session" && nombre != "xfconfd")
                    continue;
                uint8[] info;
                FileUtils.get_data (unir (raiz, "environ"), out info);
                var home = proc_variable (info, "HOME");
                string? config = proc_variable (info, "XDG_CONFIG_HOME");
                if (config == null || !Path.is_absolute (config)) {
                    if (home == null)
                        continue;
                    config = unir (home, ".config");
                }
                if (Filename.canonicalize (config) != ctx.config)
                    continue;
                hay_sesion = true;
                if (nombre == PANEL) {
                    string? display = proc_variable (info, "DISPLAY");
                    if (display != null && ctx.display != null &&
                        display.split (".", 2)[0] == ctx.display.split (".", 2)[0])
                        hay_panel = true;
                }
            } catch (Error e) {
                continue;
            }
        }
    }

    private Variant llamar (string metodo, Variant args) throws Error {
        if (bus == null)
            throw new Fallo.SESION ("No está disponible el bus de XFConf.");
        return bus.call_sync (DESTINO, "/org/xfce/Xfconf", DESTINO, metodo, args, null, DBusCallFlags.NONE, 5000);
    }

    public Ajustes todos (string canal) throws Error {
        var ajustes = new Ajustes ();
        ajustes.importar (llamar ("GetAllProperties", new Variant ("(ss)", canal, "/")).get_child_value (0));
        return ajustes;
    }

    public void poner (string canal, string clave, Variant? valor) throws Error {
        if (valor == null)
            llamar ("ResetProperty", new Variant ("(ssb)", canal, clave, false));
        else
            llamar ("SetProperty", new Variant ("(ssv)", canal, clave, valor));
    }

    private void esperar_panel (bool visible) throws Error {
        for (int intento = 0; intento < 70; intento++) {
            revisar_procesos ();
            if (hay_panel == visible)
                return;
            Thread.usleep (100000);
        }
        throw new Fallo.SESION (visible ? "El panel de XFCE no volvió a iniciarse." : "El panel de XFCE no se cerró.");
    }

    public void cerrar_panel () throws Error {
        if (hay_panel) {
            ejecutar ({ PANEL, "--quit" });
            esperar_panel (false);
        }
    }

    private bool servicio_usuario () {
        string? runtime = env ("XDG_RUNTIME_DIR");
        string? address = env ("DBUS_SESSION_BUS_ADDRESS");
        if (runtime == null || address == null || !address.has_prefix ("unix:path=" + unir (runtime, "bus")))
            return false;
        try {
            foreach (var linea in texto ("/proc/self/status").split ("\n")) {
                if (linea.has_prefix ("NoNewPrivs:"))
                    return linea.substring ("NoNewPrivs:".length).strip () == "1";
            }
        } catch (Error e) {
            return false;
        }
        return false;
    }

    private void lanzar (string[] args) throws Error {
        if (!servicio_usuario ()) {
            var proceso = new SubprocessLauncher (SubprocessFlags.NONE);
            proceso.setenv ("WIN11_INICIO_OCULTO", "1", true);
            int stdout_fd = Posix.open (unir (ctx.estado, "sesion-vala.log"),
                                        Posix.O_CREAT | Posix.O_WRONLY | Posix.O_APPEND | Posix.O_NOFOLLOW, 0600);
            if (stdout_fd >= 0)
                proceso.take_stdout_fd (stdout_fd);
            int stderr_fd = Posix.open (unir (ctx.estado, "sesion-vala.err"),
                                        Posix.O_CREAT | Posix.O_WRONLY | Posix.O_APPEND | Posix.O_NOFOLLOW, 0600);
            if (stderr_fd >= 0)
                proceso.take_stderr_fd (stderr_fd);
            Win11Gio.lanzar (proceso, args);
            return;
        }
        string[] opciones = { "systemd-run", "--user", "--quiet", "--collect", "--property=Type=exec",
                              "--property=ExitType=cgroup", "--setenv=WIN11_INICIO_OCULTO=1" };
        foreach (var clave in new string[] { "DISPLAY", "XAUTHORITY", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME" }) {
            var dato = env (clave);
            if (dato != null)
                opciones += "--setenv=%s=%s".printf (clave, dato);
        }
        opciones += "--";
        foreach (var arg in args)
            opciones += arg;
        ejecutar (opciones);
    }

    public void abrir_panel () throws Error {
        revisar_procesos ();
        if (!hay_panel) {
            lanzar ({ PANEL });
            esperar_panel (true);
        }
    }

    public void actualizar_residentes () throws Error {
        var procesos = Dir.open ("/proc");
        unowned string? nombre;
        var detener = new GenericArray<string> ();
        bool hay_xcape = false;
        bool hay_clipman = false;
        while ((nombre = procesos.read_name ()) != null) {
            int pid;
            if (!int.try_parse (nombre, out pid) || pid <= 0)
                continue;
            string ruta = "/proc/" + nombre;
            Posix.Stat info;
            if (Posix.stat (ruta, out info) != 0 || info.st_uid != Posix.getuid ())
                continue;
            try {
                uint8[] entorno, args;
                FileUtils.get_data (unir (ruta, "environ"), out entorno);
                var display = proc_variable (entorno, "DISPLAY");
                if (display == null || display.split (".", 2)[0] != ctx.display.split (".", 2)[0])
                    continue;
                FileUtils.get_data (unir (ruta, "cmdline"), out args);
                if (args.length == 0)
                    continue;
                unowned string entrada = (string) args;
                hay_xcape |= Path.get_basename (entrada) == "xcape";
                hay_clipman |= Path.get_basename (entrada) == "xfce4-clipman";
                foreach (var binario in RESIDENTES) {
                    string viejo = unir (ctx.helpers, binario.substring (0, binario.length - "_nativo".length) + ".py");
                    if (entrada == unir (ctx.helpers, binario) || entrada == viejo ||
                        (Path.get_basename (entrada).has_prefix ("python") &&
                         contiene_argumento (args, viejo))) {
                        if (Posix.kill (pid, Posix.Signal.TERM) == 0)
                            detener.add (ruta);
                        break;
                    }
                }
            } catch (Error e) {
                continue;
            }
        }
        foreach (var proceso in detener) {
            for (int i = 0; i < 30 && proceso_en_marcha (proceso); i++)
                Thread.usleep (100000);
            if (proceso_en_marcha (proceso))
                throw new Fallo.SESION ("Un proceso residente del perfil no terminó.");
        }
        foreach (var binario in RESIDENTES)
            lanzar ({ unir (ctx.helpers, binario) });
        if (FileUtils.test (unir (ctx.helpers, "barra-activa"), FileTest.IS_REGULAR)) {
            bool lista = false;
            for (int i = 0; i < 40 && !lista; i++) {
                var respuesta = bus.call_sync ("org.freedesktop.DBus", "/org/freedesktop/DBus",
                    "org.freedesktop.DBus", "NameHasOwner", new Variant ("(s)", "org.xfce.Win11Bar"),
                    new VariantType ("(b)"), DBusCallFlags.NONE, 1000);
                lista = respuesta.get_child_value (0).get_boolean ();
                if (!lista)
                    Thread.usleep (100000);
            }
            if (!lista)
                throw new Fallo.SESION ("Inicio no publicó sus atajos en el bus de sesión.");
        }
        string xcape = unir (ctx.helpers, "xcape");
        if (!hay_xcape && FileUtils.test (xcape, FileTest.IS_EXECUTABLE))
            lanzar ({ xcape, "-t", "500", "-e", "Super_L=Control_L|Escape" });
        if (!hay_clipman && Environment.find_program_in_path ("xfce4-clipman") != null)
            lanzar ({ "xfce4-clipman" });
        intentar ({ unir (ctx.helpers, "win11_herramientas_nativo"), "bandeja", "--hide" });
        intentar ({ "xfdesktop", "--reload" });
    }

    private static bool proceso_en_marcha (string ruta) {
        try {
            uint8[] args;
            FileUtils.get_data (unir (ruta, "cmdline"), out args);
            return args.length > 0;
        } catch (Error e) {
            return false;
        }
    }

    private static bool contiene_argumento (uint8[] datos, string buscado) {
        for (int i = 0; i < datos.length;) {
            unowned string argumento = (string) (&datos[i]);
            if (argumento == buscado)
                return true;
            i += argumento.length + 1;
        }
        return false;
    }
}

private class PropiedadReemplazada {
    public string canal;
    public string propiedad;
    public Variant? antes;
    public Variant? despues;

    public PropiedadReemplazada (string canal, string propiedad, Variant? antes, Variant? despues) {
        this.canal = canal;
        this.propiedad = propiedad;
        this.antes = antes;
        this.despues = despues;
    }
}

internal class CambiosXFCE {
    private SesionXFCE sesion;
    private GenericArray<PropiedadReemplazada> cambios = new GenericArray<PropiedadReemplazada> ();
    private uint aplicados;
    private HashTable<string, Ajustes> previos = new HashTable<string, Ajustes> (str_hash, str_equal);

    public CambiosXFCE (SesionXFCE sesion) {
        this.sesion = sesion;
    }

    private void guardar_cambio (string canal, string propiedad, Variant? previo, Variant? nuevo) {
        if (previo == nuevo || (previo != null && nuevo != null && previo.equal (nuevo)))
            return;
        cambios.add (new PropiedadReemplazada (canal, propiedad, previo, nuevo));
    }

    public void planificar (string canal, Ajustes original, Ajustes perfil, bool restaurar) {
        previos.insert (canal, original);
        if (restaurar) {
            foreach (unowned string clave in original.valores.get_keys ()) {
                if (perfil.valores.contains (clave))
                    continue;
                if (canal == PANEL || (canal == "xfce4-keyboard-shortcuts" &&
                    (clave.has_prefix ("/commands/custom/") || clave.has_prefix ("/xfwm4/custom/"))))
                    guardar_cambio (canal, clave, original.valores.lookup (clave), null);
            }
        }
        var keys = perfil.valores.get_keys ();
        keys.sort ((a, b) => strcmp (a, b));
        foreach (unowned string clave in keys) {
            if (clave != PANELS && !clave.has_suffix ("/plugin-ids"))
                guardar_cambio (canal, clave, original.valores.lookup (clave), perfil.valores.lookup (clave));
        }
        foreach (unowned string clave in keys) {
            if (clave.has_suffix ("/plugin-ids"))
                guardar_cambio (canal, clave, original.valores.lookup (clave), perfil.valores.lookup (clave));
        }
        if (perfil.valores.contains (PANELS))
            guardar_cambio (canal, PANELS, original.valores.lookup (PANELS), perfil.valores.lookup (PANELS));
    }

    public void respaldar (string carpeta) throws Error {
        foreach (unowned string canal in previos.get_keys ())
            escribir (unir (carpeta, canal + ".gvariant"), previos.lookup (canal).exportar ().print (true), 0600);
    }

    public void aplicar () throws Error {
        foreach (var cambio in cambios) {
            aplicados++;
            sesion.poner (cambio.canal, cambio.propiedad, cambio.despues);
        }
    }

    public void deshacer () {
        while (aplicados > 0) {
            var cambio = cambios.get (--aplicados);
            try {
                sesion.poner (cambio.canal, cambio.propiedad, cambio.antes);
            } catch (Error e) {
                printerr ("Error al reponer %s %s: %s\n", cambio.canal, cambio.propiedad, e.message);
            }
        }
    }
}

}
