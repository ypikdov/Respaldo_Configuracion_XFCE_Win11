namespace Win11Admin {

[CCode (cname = "flock", cheader_filename = "sys/file.h")]
private extern int flock (int fd, int op);
[CCode (cname = "LOCK_EX", cheader_filename = "sys/file.h")]
private extern const int LOCK_EX;
[CCode (cname = "LOCK_NB", cheader_filename = "sys/file.h")]
private extern const int LOCK_NB;

internal const string[] BINARIOS = {
    "win11_ajustes_rapidos_nativo", "win11_ventanas_nativo", "win11_inicio_nativo", "win11_estado_nativo",
    "win11_idioma_nativo", "win11_control_nativo", "win11_herramientas_nativo", "win11_tareas_nativo"
};
internal const string[] CANALES = {
    "xsettings", "xfwm4", "xfce4-desktop", "xfce4-keyboard-shortcuts", "xfce4-notifyd", "xfce4-panel", "thunar"
};
internal const string RUTA_CANALES = "xfce4/xfconf/xfce-perchannel-xml";
internal const string[] AUTOARRANQUE = {
    "xfce-win11-inicio.desktop", "xfce-win11-ajustes_rapidos.desktop", "xfce-win11-bandeja.desktop",
    "xfce-win11-tecla.desktop", "xfce4-clipman-plugin-autostart.desktop"
};
internal const string[] LANZADORES_ES = {
    "android-studio", "antigravity-ide", "chatgpt", "com.anthropic.Claude", "com.microsoft.VSCode",
    "debian-reference-common", "libreoffice-calc", "libreoffice-draw", "libreoffice-impress",
    "libreoffice-math", "libreoffice-writer", "mtkclient", "pi-desktop"
};
internal const string[] PROPIEDADES_THUNAR = {
    "last-view", "last-side-pane", "last-separator-position", "misc-folders-first"
};
internal const string[] RESIDENTES = { "win11_inicio_nativo", "win11_ajustes_rapidos_nativo" };
internal const string[] LEGADOS = {
    "win11_inicio.py", "win11_sesion.py", "win11_inicio.sh", "win11_barra.py", "win11_energia.py",
    "win11_ajustes_rapidos.py", "win11_estado.sh", "win11_estado_icono.py", "win11_idioma.sh",
    "win11_ventanas.py", "win11_bandeja.py", "win11_tareas.py", "win11_captura.py", "win11_acciones_archivos.py",
    "win11_iconos_bandeja.py", "win11_entradas_nativas.py"
};

internal errordomain Fallo {
    CONFIGURACION, ARCHIVO, SESION, COMANDO
}

internal string unir (string base_path, string nombre) {
    return Path.build_filename (base_path, nombre);
}

internal bool existe (string ruta) {
    Posix.Stat info;
    return Posix.lstat (ruta, out info) == 0;
}

internal bool enlace (string ruta) {
    return FileUtils.test (ruta, FileTest.IS_SYMLINK);
}

internal void directorio (string ruta, int modo = 0755) throws Error {
    if (DirUtils.create_with_parents (ruta, modo) != 0)
        throw new Fallo.ARCHIVO ("No se pudo crear %s: %s", ruta, Posix.strerror (Posix.errno));
}

internal string texto (string ruta) throws Error {
    string contenido;
    FileUtils.get_contents (ruta, out contenido);
    if (!contenido.validate ())
        throw new Fallo.ARCHIVO ("El archivo no contiene texto UTF-8 válido: %s", ruta);
    return contenido;
}

internal void escribir (string ruta, string contenido, int modo = 0644) throws Error {
    directorio (Path.get_dirname (ruta));
    FileUtils.set_contents_full (ruta, contenido, -1, FileSetContentsFlags.CONSISTENT, modo);
}

internal void copiar (string origen, string destino) throws Error {
    directorio (Path.get_dirname (destino));
    if (FileUtils.test (origen, FileTest.IS_DIR) && !enlace (origen)) {
        directorio (destino);
        var lista = Dir.open (origen);
        unowned string? nombre;
        while ((nombre = lista.read_name ()) != null)
            copiar (unir (origen, nombre), unir (destino, nombre));
    } else {
        File.new_for_path (origen).copy (File.new_for_path (destino), FileCopyFlags.NOFOLLOW_SYMLINKS |
                                        FileCopyFlags.ALL_METADATA | FileCopyFlags.OVERWRITE);
    }
}

internal void quitar (string ruta) throws Error {
    if (!existe (ruta))
        return;
    if (FileUtils.test (ruta, FileTest.IS_DIR) && !enlace (ruta)) {
        var lista = Dir.open (ruta);
        unowned string? nombre;
        while ((nombre = lista.read_name ()) != null)
            quitar (unir (ruta, nombre));
    }
    File.new_for_path (ruta).delete ();
}

internal void limpiar (string ruta) {
    try {
        quitar (ruta);
    } catch (Error e) {
        printerr ("No se pudo retirar %s: %s\n", ruta, e.message);
    }
}

internal void mover (string origen, string destino) throws Error {
    if (FileUtils.rename (origen, destino) != 0)
        throw new Fallo.ARCHIVO ("No se pudo mover %s a %s: %s", origen, destino, Posix.strerror (Posix.errno));
}

internal string temporal_en (string ruta, string prefijo) throws Error {
    directorio (ruta, 0700);
    string ejemplo = unir (ruta, prefijo + "XXXXXX");
    string? creado = DirUtils.mkdtemp ((owned) ejemplo);
    if (creado == null)
        throw new Fallo.ARCHIVO ("No se pudo preparar un directorio temporal en %s", ruta);
    return creado;
}

internal bool es_propiedad_thunar (string? nombre) {
    foreach (unowned string propiedad in PROPIEDADES_THUNAR) {
        if (propiedad == nombre)
            return true;
    }
    return false;
}

internal string[] palabras (string contenido) {
    string[] datos = {};
    foreach (var parte in contenido.split_set (" \t\r\n")) {
        if (parte != "")
            datos += parte;
    }
    return datos;
}

internal void ejecutar (string[] args) throws Error {
    Win11Gio.crear (args, SubprocessFlags.NONE).wait_check ();
}

internal bool intentar (string[] args) {
    try {
        ejecutar (args);
        return true;
    } catch (Error e) {
        return false;
    }
}

internal string salida (string[] args) throws Error {
    var p = Win11Gio.crear (args, SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_PIPE);
    string? datos, error;
    p.communicate_utf8 (null, null, out datos, out error);
    if (!p.get_successful ())
        throw new Fallo.COMANDO ("%s: %s", args[0], error ?? "falló la ejecución");
    return datos ?? "";
}

internal string? env (string clave) {
    string? valor = Environment.get_variable (clave);
    if (valor == "")
        return null;
    return valor;
}

internal class Contexto {
    public string proyecto;
    public string casa;
    public string config;
    public string data;
    public string estado;
    public string helpers;
    public string? display;

    public Contexto (string proyecto) {
        this.proyecto = Filename.canonicalize (proyecto);
        casa = Environment.get_home_dir ();
        config = xdg ("XDG_CONFIG_HOME", ".config");
        data = xdg ("XDG_DATA_HOME", ".local/share");
        estado = unir (xdg ("XDG_STATE_HOME", ".local/state"), "xfce-win11");
        helpers = unir (casa, ".local/share/xfce-win11");
        display = env ("DISPLAY");
    }

    private string xdg (string clave, string por_defecto) {
        var ruta = env (clave);
        return ruta != null && Path.is_absolute (ruta) ? ruta : unir (casa, por_defecto);
    }
}

internal class Bloqueo {
    private int fd = -1;

    public Bloqueo (Contexto ctx) throws Error {
        directorio (ctx.estado, 0700);
        fd = Posix.open (unir (ctx.estado, "restauracion.lock"),
                         Posix.O_CREAT | Posix.O_RDWR | Posix.O_CLOEXEC | Posix.O_NOFOLLOW, 0600);
        if (fd < 0 || flock (fd, LOCK_EX | LOCK_NB) != 0) {
            liberar ();
            throw new Fallo.CONFIGURACION ("No se pudo obtener el bloqueo del perfil XFCE.");
        }
    }

    public void liberar () {
        if (fd >= 0) {
            Posix.close (fd);
            fd = -1;
        }
    }

    ~Bloqueo () {
        liberar ();
    }
}

internal class Cambio {
    public string? origen;
    public string destino;
    public bool existia;
    public bool retirado;
    public bool aplicado;
    public string? etapa;

    public Cambio (string? origen, string destino) {
        this.origen = origen;
        this.destino = destino;
    }
}

internal class Transaccion {
    public GenericArray<Cambio> cambios = new GenericArray<Cambio> ();
    public string copia;

    public Transaccion (string estado, string prefijo = "perfil-anterior-") throws Error {
        copia = temporal_en (estado, prefijo);
    }

    public void agregar (string? origen, string destino) {
        cambios.add (new Cambio (origen, destino));
    }

    public void preparar () throws Error {
        var manifiesto = new StringBuilder ("XFCE-WIN11-VA1\n");
        for (uint i = 0; i < cambios.length; i++) {
            var c = cambios.get (i);
            directorio (Path.get_dirname (c.destino));
            c.etapa = temporal_en (Path.get_dirname (c.destino), ".win11-");
            c.existia = existe (c.destino);
            if (c.existia)
                copiar (c.destino, unir (copia, i.to_string ()));
            if (c.origen != null)
                copiar (c.origen, unir (c.etapa, "nuevo"));
            manifiesto.append_printf ("%u\t%d\t%s\n", i, c.existia ? 1 : 0, Base64.encode (c.destino.data));
        }
        escribir (unir (copia, "rutas-v1.tsv"), manifiesto.str, 0600);
    }

    public void aplicar () throws Error {
        foreach (var c in cambios) {
            if (c.existia) {
                mover (c.destino, unir (c.etapa, "anterior"));
                c.retirado = true;
            } else if (existe (c.destino)) {
                throw new Fallo.CONFIGURACION ("El destino apareció durante la preparación: %s", c.destino);
            }
            if (c.origen != null) {
                mover (unir (c.etapa, "nuevo"), c.destino);
                c.aplicado = true;
            }
        }
    }

    public void deshacer () {
        for (int i = (int) cambios.length - 1; i >= 0; i--) {
            var c = cambios.get (i);
            try {
                if (c.aplicado)
                    mover (c.destino, unir (c.etapa, "intento"));
                if (c.retirado) {
                    mover (unir (c.etapa, "anterior"), c.destino);
                    c.retirado = false;
                }
            } catch (Error e) {
                printerr ("Copia de recuperación en %s: %s\n", copia, e.message);
                c.etapa = null;
            }
        }
    }

    public void terminar () {
        foreach (var c in cambios) {
            if (c.etapa != null)
                limpiar (c.etapa);
        }
    }
}

}
