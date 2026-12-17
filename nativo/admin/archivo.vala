namespace Win11Admin {

internal const string CONTENEDOR = "respaldo_xfce.tar.gz";

internal string buscar_copia (Contexto ctx, string? elegida) throws Error {
    if (elegida != null)
        return Filename.canonicalize (elegida);
    string raiz = unir (ctx.proyecto, "copias");
    var patron = new Regex ("^actual_[0-9]{8}_[0-9]{6}$");
    var sub = Dir.open (raiz);
    string ultima = "";
    unowned string? nombre;
    while ((nombre = sub.read_name ()) != null) {
        if (patron.match (nombre) && strcmp (nombre, ultima) > 0
            && FileUtils.test (unir (raiz, nombre), FileTest.IS_DIR))
            ultima = nombre;
    }
    if (ultima == "")
        throw new Fallo.CONFIGURACION ("No se encontró una copia de la configuración.");
    return unir (raiz, ultima);
}

private string verificar (string copia, int descriptor) throws Error {
    string esperado = "";
    foreach (string linea in texto (unir (copia, "SHA256SUMS")).split ("\n")) {
        var datos = palabras (linea);
        if (datos.length == 2 && datos[1] == CONTENEDOR) {
            if (esperado != "")
                throw new Fallo.ARCHIVO ("El manifiesto contiene sumas repetidas.");
            esperado = datos[0];
        }
    }
    var suma = new Checksum (ChecksumType.SHA256);
    uint8[] buffer = new uint8[65536];
    ssize_t longitud = 0;
    do {
        longitud = Posix.read (descriptor, buffer, buffer.length);
        if (longitud > 0)
            suma.update (buffer[:(int) longitud], (size_t) longitud);
        else if (longitud < 0 && Posix.errno != Posix.EINTR)
            throw new Fallo.ARCHIVO ("No se pudo leer el archivo del respaldo.");
    } while (longitud != 0);
    if (esperado != suma.get_string ())
        throw new Fallo.ARCHIVO ("La suma SHA-256 del respaldo no coincide.");
    if (Posix.lseek (descriptor, 0, Posix.SEEK_SET) != 0)
        throw new Fallo.ARCHIVO ("No se pudo releer el respaldo verificado.");
    return esperado;
}

internal class EnlaceArchivo {
    public string origen;
    public string destino;
    public bool duro;

    public EnlaceArchivo (string origen, string destino, bool duro) {
        this.origen = origen;
        this.destino = destino;
        this.duro = duro;
    }
}

private bool ruta_valida (string ruta) {
    if (Path.is_absolute (ruta) || ruta == "")
        return false;
    return !(".." in ruta.split ("/"));
}

private bool incluida (string ruta, GenericArray<Cambio> seleccion) {
    foreach (var elemento in seleccion) {
        if (ruta == elemento.origen || ruta.has_prefix (elemento.origen + "/"))
            return true;
    }
    return false;
}

private void leer_archivo (int fd, string etapa, GenericArray<Cambio> seleccion) throws Error {
    var paquete = new Archive.Read ();
    if (paquete.support_filter_gzip () != Archive.Result.OK || paquete.support_format_tar () != Archive.Result.OK
        || paquete.open_fd (fd, 65536) != Archive.Result.OK)
        throw new Fallo.ARCHIVO ("No se pudo abrir el contenedor de respaldo.");
    var enlaces = new GenericArray<EnlaceArchivo> ();
    unowned Archive.Entry entrada;
    Archive.Result resultado;
    while ((resultado = paquete.next_header (out entrada)) == Archive.Result.OK) {
        string nombre = entrada.pathname ();
        while (nombre.has_suffix ("/"))
            nombre = nombre.substring (0, nombre.length - 1);
        if (!incluida (nombre, seleccion))
            continue;
        if (!ruta_valida (nombre))
            throw new Fallo.ARCHIVO ("Ruta no válida dentro del respaldo: %s", nombre);
        string destino = unir (etapa, nombre);
        if (entrada.hardlink () != null) {
            string origen = entrada.hardlink ();
            if (!ruta_valida (origen) || !incluida (origen, seleccion))
                throw new Fallo.ARCHIVO ("El enlace duro apunta fuera del perfil seleccionado: %s", nombre);
            enlaces.add (new EnlaceArchivo (unir (etapa, origen), destino, true));
            continue;
        }
        switch (entrada.filetype ()) {
            case Archive.FileType.IFDIR:
                directorio (destino);
                break;
            case Archive.FileType.IFLNK:
                string? valor = entrada.symlink ();
                if (valor == null || Path.is_absolute (valor) ||
                    !Filename.canonicalize (valor, Path.get_dirname (destino)).has_prefix (etapa + "/usuario/"))
                    throw new Fallo.ARCHIVO ("El enlace simbólico apunta fuera del respaldo: %s", nombre);
                enlaces.add (new EnlaceArchivo (valor, destino, false));
                break;
            case Archive.FileType.IFREG:
                directorio (Path.get_dirname (destino));
                int salida = Posix.open (destino, Posix.O_WRONLY | Posix.O_CREAT | Posix.O_EXCL | Posix.O_NOFOLLOW,
                                         (Posix.mode_t) (((int) entrada.perm () & 0755) | 0600));
                if (salida < 0)
                    throw new Fallo.ARCHIVO ("No se pudo extraer %s: %s", nombre, Posix.strerror (Posix.errno));
                try {
                    if (paquete.read_data_into_fd (salida) != Archive.Result.OK)
                        throw new Fallo.ARCHIVO ("Entrada incompleta en el respaldo: %s", nombre);
                } finally {
                    Posix.close (salida);
                }
                break;
            default:
                throw new Fallo.ARCHIVO ("El respaldo contiene un tipo de archivo inesperado: %s", nombre);
        }
    }
    if (resultado != Archive.Result.EOF)
        throw new Fallo.ARCHIVO ("No se pudo leer el final del respaldo: %s", paquete.error_string () ?? "");
    // Se materializan después de los archivos normales para que no intervengan en su extracción.
    for (int hubo = 1; hubo != 0;) {
        hubo = 0;
        for (int i = (int) enlaces.length - 1; i >= 0; i--) {
            var e = enlaces.get (i);
            if (!e.duro || !FileUtils.test (e.origen, FileTest.IS_REGULAR) || enlace (e.origen))
                continue;
            directorio (Path.get_dirname (e.destino));
            if (Posix.link (e.origen, e.destino) != 0)
                throw new Fallo.ARCHIVO ("No se pudo extraer el enlace duro: %s", e.destino);
            enlaces.remove_index ((uint) i);
            hubo++;
        }
    }
    foreach (var e in enlaces) {
        if (e.duro)
            throw new Fallo.ARCHIVO ("No existe el destino del enlace duro: %s", e.origen);
        directorio (Path.get_dirname (e.destino));
    }
    foreach (var e in enlaces) {
        if (Posix.symlink (e.origen, e.destino) != 0)
            throw new Fallo.ARCHIVO ("No se pudo extraer el enlace: %s", e.destino);
    }
}

internal void extraer (string copia, string etapa, GenericArray<Cambio> seleccion) throws Error {
    int desc = Posix.open (unir (copia, CONTENEDOR), Posix.O_RDONLY | Posix.O_CLOEXEC | Posix.O_NOFOLLOW);
    if (desc < 0)
        throw new Fallo.ARCHIVO ("No se pudo abrir el respaldo %s", copia);
    try {
        verificar (copia, desc);
        stdout.printf ("Respaldo verificado: %s\n", Path.get_basename (copia));
        leer_archivo (desc, etapa, seleccion);
    } finally {
        Posix.close (desc);
    }
}

}
