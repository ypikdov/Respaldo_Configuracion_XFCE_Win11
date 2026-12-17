namespace Win11Admin {

private Cambio seleccion (string archivado, string destino) {
    return new Cambio ("usuario/" + archivado, destino);
}

private GenericArray<Cambio> seleccionar (Contexto ctx) {
    var archivos = new GenericArray<Cambio> ();
    foreach (var nombre in new string[] {
        "xfce4/panel", "xfce4/desktop", "xfce4/terminal/accels.scm", "gtk-3.0/panel-win11.css",
        "gtk-3.0/menus-win11.css", "gtk-3.0/explorador-win11.css", "gtk-3.0/gtk.css",
        "gtk-3.0/bookmarks", "Thunar/uca.xml"
    })
        archivos.add (seleccion (".config/" + nombre, unir (ctx.config, nombre)));
    foreach (var canal in CANALES) {
        string nombre = RUTA_CANALES + "/" + canal + ".xml";
        archivos.add (seleccion (".config/" + nombre, unir (ctx.config, nombre)));
    }
    foreach (var entrada in AUTOARRANQUE)
        archivos.add (seleccion (".config/autostart/" + entrada, unir (ctx.config, "autostart/" + entrada)));
    foreach (var nombre in new string[] {
        "icons/Win11", "icons/Fluent-cursors", "icons/Fluent-dark-cursors",
        "applications/xfce-win11-terminal.desktop", "applications/xfce4-web-browser.desktop",
        "applications/win11-tareas.desktop", "applications/xfce4-taskmanager.desktop"
    })
        archivos.add (seleccion (".local/share/" + nombre, unir (ctx.data, nombre)));
    foreach (var nombre in LANZADORES_ES) {
        var ruta = "applications/" + nombre + ".desktop";
        archivos.add (seleccion (".local/share/" + ruta, unir (ctx.data, ruta)));
    }
    archivos.add (seleccion (".local/share/xfce-win11", ctx.helpers));
    archivos.add (seleccion (".themes/Win11-Light", unir (ctx.casa, ".themes/Win11-Light")));
    archivos.add (seleccion (".icons/default/index.theme", unir (ctx.casa, ".icons/default/index.theme")));
    return archivos;
}

private bool es_config (string archivo) {
    return archivo.has_suffix (".xml") || archivo.has_suffix (".desktop") || archivo.has_suffix (".rc") ||
           archivo.has_suffix (".css") || archivo.has_suffix (".scm") || archivo.has_suffix (".yaml");
}

private void adaptar_arbol (string arbol, Contexto ctx) throws Error {
    var lista = Dir.open (arbol);
    unowned string? nombre;
    while ((nombre = lista.read_name ()) != null) {
        string item = unir (arbol, nombre);
        if (enlace (item))
            continue;
        if (FileUtils.test (item, FileTest.IS_DIR))
            adaptar_arbol (item, ctx);
        else if (es_config (item))
            corregir_archivo (item, ctx, true);
    }
}

private HashTable<string, bool> entradas (string contenido) {
    var claves = new HashTable<string, bool> (str_hash, str_equal);
    foreach (var linea in contenido.split ("\n")) {
        if (linea.strip () != "")
            claves.insert (linea.split (" ", 2)[0], true);
    }
    return claves;
}

private void combinar_marcadores (Cambio c) throws Error {
    if (!FileUtils.test (c.destino, FileTest.IS_REGULAR))
        return;
    string existente = texto (c.destino);
    string respaldo = texto (c.origen);
    var vistas = entradas (existente);
    var agregado = new StringBuilder (existente);
    foreach (var linea in respaldo.split ("\n")) {
        if (linea.strip () == "")
            continue;
        string clave = linea.split (" ", 2)[0];
        if (!vistas.contains (clave)) {
            if (agregado.len > 0 && !agregado.str.has_suffix ("\n"))
                agregado.append_c ('\n');
            agregado.append (linea + "\n");
            vistas.insert (clave, true);
        }
    }
    escribir (c.origen, agregado.str);
}

private string? id_accion (Xml.Node* accion) {
    var id = hijo (accion, "unique-id");
    return id == null ? null : id->get_content ();
}

private void combinar_acciones (Cambio c, Contexto ctx) throws Error {
    if (!FileUtils.test (c.destino, FileTest.IS_REGULAR))
        return;
    var copia = xml_leer (c.origen);
    Xml.Doc* actual = null;
    try {
        actual = xml_leer (c.destino);
        var raiz = actual->get_root_element ();
        var acciones = copia->get_root_element ();
        if (raiz == null || acciones == null || raiz->name != "actions" || acciones->name != "actions")
            throw new Fallo.ARCHIVO ("El archivo de acciones de Thunar no es válido.");
        for (var n = acciones->children; n != null; n = n->next) {
            if (n->type != Xml.ElementType.ELEMENT_NODE || n->name != "action")
                continue;
            string? id = id_accion (n);
            if (id != "win11-copiar-ruta-1" && id != "win11-anclar-carpeta-1")
                continue;
            Xml.Node* previa = null;
            for (var item = raiz->children; item != null; item = item->next) {
                if (item->name == "action" && id_accion (item) == id) {
                    previa = item;
                    break;
                }
            }
            if (previa == null) {
                raiz->add_child (n->doc_copy (actual, 1));
            } else {
                var comando_previo = hijo (previa, "command");
                if (comando_previo != null)
                    comando_previo->set_content (Markup.escape_text (convertir (comando_previo->get_content (), ctx.helpers)));
            }
        }
        xml_escribir (actual, c.origen);
    } finally {
        if (actual != null)
            delete actual;
        delete copia;
    }
}

private void combinar_thunar (Cambio c) throws Error {
    var copia = xml_leer (c.origen);
    Xml.Doc* actual = null;
    try {
        var raiz = copia->get_root_element ();
        if (raiz == null)
            throw new Fallo.ARCHIVO ("El canal de Thunar no tiene contenido.");
        for (var n = raiz->children; n != null;) {
            var siguiente = n->next;
            if (n->type == Xml.ElementType.ELEMENT_NODE && !es_propiedad_thunar (n->get_prop ("name"))) {
                n->unlink ();
                delete n;
            }
            n = siguiente;
        }
        if (FileUtils.test (c.destino, FileTest.IS_REGULAR)) {
            actual = xml_leer (c.destino);
            var destino = actual->get_root_element ();
            if (destino == null)
                throw new Fallo.ARCHIVO ("El canal actual de Thunar no tiene contenido.");
            for (var n = raiz->children; n != null; n = n->next) {
                if (n->type != Xml.ElementType.ELEMENT_NODE)
                    continue;
                var anterior = hijo (destino, "property", "name", n->get_prop ("name"));
                if (anterior != null) {
                    anterior->unlink ();
                    delete anterior;
                }
                destino->add_child (n->doc_copy (actual, 1));
            }
            xml_escribir (actual, c.origen);
        } else {
            xml_escribir (copia, c.origen);
        }
    } finally {
        if (actual != null)
            delete actual;
        delete copia;
    }
}

private bool combinar_lanzador (Cambio c, Contexto ctx) throws Error {
    string base_nombre = Path.get_basename (c.destino);
    foreach (var app in LANZADORES_ES) {
        if (base_nombre != app + ".desktop" || Path.get_dirname (c.destino) != unir (ctx.data, "applications"))
            continue;
        string original = FileUtils.test (c.destino, FileTest.IS_REGULAR) ? c.destino : "/usr/share/applications/" + base_nombre;
        if (!FileUtils.test (original, FileTest.IS_REGULAR))
            return false;
        var actual = new KeyFile ();
        var archivo = new KeyFile ();
        var flags = KeyFileFlags.KEEP_COMMENTS | KeyFileFlags.KEEP_TRANSLATIONS;
        actual.load_from_file (original, flags);
        archivo.load_from_file (c.origen, flags);
        foreach (var clave in new string[] { "Name", "GenericName", "Comment" }) {
            string esp = clave + "[es]";
            if (archivo.has_key ("Desktop Entry", esp)) {
                if (!actual.has_key ("Desktop Entry", clave) && archivo.has_key ("Desktop Entry", clave))
                    actual.set_string ("Desktop Entry", clave, archivo.get_string ("Desktop Entry", clave));
                actual.set_string ("Desktop Entry", esp, archivo.get_string ("Desktop Entry", esp));
            }
        }
        escribir (c.origen, actual.to_data ());
        break;
    }
    return true;
}

private bool adaptar (Cambio c, Contexto ctx) throws Error {
    if (c.destino == unir (ctx.config, "xfce4/panel"))
        adaptar_arbol (c.origen, ctx);
    else if (es_config (c.origen) && !enlace (c.origen))
        corregir_archivo (c.origen, ctx, true);
    if (c.destino == unir (ctx.config, "gtk-3.0/gtk.css") && FileUtils.test (c.destino, FileTest.IS_REGULAR)) {
        string actual = texto (c.destino);
        string imports = "";
        foreach (var nombre in new string[] { "panel-win11.css", "menus-win11.css", "explorador-win11.css" }) {
            string linea = "@import url(\"%s\");".printf (nombre);
            if (FileUtils.test (unir (Path.get_dirname (c.origen), nombre), FileTest.IS_REGULAR) &&
                !(linea in actual.split ("\n")))
                imports += linea + "\n";
        }
        if (imports == "")
            return false;
        escribir (c.origen, imports + actual);
    } else if (c.destino == unir (ctx.config, "gtk-3.0/bookmarks")) {
        string desde = "file:///home/labpc";
        string hasta = File.new_for_path (ctx.casa).get_uri ();
        escribir (c.origen, texto (c.origen).replace (desde + "/", hasta + "/"));
        combinar_marcadores (c);
    } else if (c.destino == unir (ctx.config, "Thunar/uca.xml")) {
        combinar_acciones (c, ctx);
    } else if (c.destino == unir (ctx.config, RUTA_CANALES + "/thunar.xml")) {
        combinar_thunar (c);
    } else if (c.origen.has_suffix (".desktop") && !enlace (c.origen)) {
        return combinar_lanzador (c, ctx);
    }
    return true;
}

private GenericArray<Cambio> preparar_perfil (Contexto ctx, string copia, string etapa) throws Error {
    var seleccion = seleccionar (ctx);
    extraer (copia, etapa, seleccion);
    var cambios = new GenericArray<Cambio> ();
    foreach (var item in seleccion) {
        string fuente = unir (etapa, item.origen);
        if (existe (fuente)) {
            var c = new Cambio (fuente, item.destino);
            if (adaptar (c, ctx))
                cambios.add (c);
        }
    }
    foreach (var requerido in new string[] {
        unir (ctx.config, RUTA_CANALES + "/xfce4-panel.xml"), unir (ctx.config, "xfce4/panel"),
        unir (ctx.config, "gtk-3.0/panel-win11.css"), unir (ctx.casa, ".themes/Win11-Light"),
        unir (ctx.data, "icons/Win11"), ctx.helpers
    }) {
        bool encontrado = false;
        foreach (var c in cambios) {
            if (c.destino == requerido)
                encontrado = true;
        }
        if (!encontrado)
            throw new Fallo.ARCHIVO ("Falta un componente esencial en %s.", requerido);
    }
    return cambios;
}

private bool ruta_canal (Contexto ctx, string ruta) {
    return Path.get_dirname (ruta) == unir (ctx.config, RUTA_CANALES);
}

private string nombre_canal (string ruta) {
    var base_nombre = Path.get_basename (ruta);
    return base_nombre.substring (0, base_nombre.length - 4);
}

private void comprobar_panel (Ajustes perfil) throws Error {
    var lista = perfil.valores.lookup (PANELS);
    var ids = perfil.valores.lookup (IDS_PANEL);
    if (lista == null || ids == null || ids.n_children () == 0)
        throw new Fallo.ARCHIVO ("El respaldo no identifica el panel principal y sus complementos.");
}

private bool contiene_binarios (string carpeta) {
    foreach (var nombre in BINARIOS) {
        var binario = unir (carpeta, nombre);
        if (!FileUtils.test (binario, FileTest.IS_EXECUTABLE) || enlace (binario))
            return false;
    }
    return true;
}

private void preparar_ayudas (Contexto ctx, string etapa) throws Error {
    directorio (etapa);
    foreach (var anterior in LEGADOS)
        quitar (unir (etapa, anterior));

    if (contiene_binarios (etapa))
        return;
    if (contiene_binarios (ctx.helpers)) {
        foreach (var nombre in BINARIOS)
            copiar (unir (ctx.helpers, nombre), unir (etapa, nombre));
    } else {
        compilar (ctx, etapa);
    }
}

private void activar (Contexto ctx, SesionXFCE sesion, Transaccion trx, CambiosXFCE? ajustes,
                      Variant? panel_esperado = null) throws Error {
    bool vivo = sesion.hay_panel;
    try {
        if (vivo)
            sesion.cerrar_panel ();
        trx.preparar ();
        if (ajustes != null)
            ajustes.respaldar (trx.copia);
        trx.aplicar ();
        if (ajustes != null)
            ajustes.aplicar ();
        if (vivo && panel_esperado != null) {
            var ids = sesion.todos (PANEL).valores.lookup (IDS_PANEL);
            if (ids == null || !ids.equal (panel_esperado))
                throw new Fallo.SESION ("XFCE no conservó el orden de los complementos.");
        }
        if (vivo) {
            sesion.abrir_panel ();
            sesion.actualizar_residentes ();
        }
    } catch (Error e) {
        if (vivo && sesion.hay_panel) {
            try {
                sesion.cerrar_panel ();
            } catch (Error f) {
                printerr ("No se pudo cerrar el panel para revertir: %s\n", f.message);
            }
        }
        if (ajustes != null)
            ajustes.deshacer ();
        trx.deshacer ();
        if (vivo) {
            try {
                sesion.abrir_panel ();
                sesion.actualizar_residentes ();
            } catch (Error f) {
                printerr ("No se pudo recuperar el panel automáticamente: %s\n", f.message);
            }
        }
        throw e;
    } finally {
        trx.terminar ();
    }
    stdout.printf ("Copia anterior: %s\n", trx.copia);
}

internal void restaurar (Contexto ctx, string? elegida, bool simular) throws Error {
    Bloqueo? bloqueo = null;
    string copia = buscar_copia (ctx, elegida);
    string etapa = DirUtils.make_tmp ("win11-restaurar-XXXXXX");
    try {
        var lista = preparar_perfil (ctx, copia, etapa);
        var ajustes_panel = new Ajustes ();
        foreach (var item in lista) {
            if (ruta_canal (ctx, item.destino) && nombre_canal (item.destino) == PANEL)
                ajustes_panel = cargar_canal (item.origen);
        }
        comprobar_panel (ajustes_panel);
        if (simular) {
            foreach (var item in lista)
                stdout.printf ("%s\n", item.destino);
            return;
        }
        bloqueo = new Bloqueo (ctx);
        var sesion = new SesionXFCE (ctx);
        var transaccion = new Transaccion (ctx.estado);
        CambiosXFCE? ajustes = sesion.hay_panel ? new CambiosXFCE (sesion) : null;
        foreach (var item in lista) {
            if (item.destino == ctx.helpers)
                preparar_ayudas (ctx, item.origen);
            if (ajustes != null && ruta_canal (ctx, item.destino)) {
                string canal = nombre_canal (item.destino);
                var perfil = cargar_canal (item.origen);
                if (canal == "thunar") {
                    var limitado = new Ajustes ();
                    foreach (var clave in PROPIEDADES_THUNAR) {
                        var valor = perfil.valores.lookup ("/" + clave);
                        if (valor != null)
                            limitado.valores.insert ("/" + clave, valor);
                    }
                    perfil = limitado;
                }
                var previo = sesion.todos (canal);
                if (canal == PANEL && previo.valores.lookup (PANELS) == null)
                    throw new Fallo.SESION ("No se pudo identificar el panel que se está ejecutando.");
                ajustes.planificar (canal, previo, perfil, true);
            } else {
                transaccion.agregar (item.origen, item.destino);
            }
        }
        activar (ctx, sesion, transaccion, ajustes, ajustes_panel.valores.lookup (IDS_PANEL));
        if (sesion.hay_panel && FileUtils.test (unir (copia, "estado_sistema.json"), FileTest.IS_REGULAR)) {
            var patron = new Regex ("\"app_red_visible\"\\s*:\\s*\"?(true|false)\"?");
            string informe = texto (unir (copia, "estado_sistema.json"));
            MatchInfo m;
            if (patron.match (informe, 0, out m))
                intentar ({ "gsettings", "set", "org.gnome.nm-applet", "show-applet", m.fetch (1) });
        }
        stdout.printf ("Perfil restaurado.\n");
    } finally {
        if (bloqueo != null)
            bloqueo.liberar ();
        limpiar (etapa);
    }
}

internal void instalar (Contexto ctx, bool simular) throws Error {
    if (!FileUtils.test (unir (ctx.helpers, "barra-activa"), FileTest.IS_REGULAR)) {
        restaurar (ctx, null, simular);
        return;
    }
    var archivos = configuraciones_sesion (ctx);
    var sesion = new SesionXFCE (ctx);
    if (simular) {
        stdout.printf ("%s\n", ctx.helpers);
        foreach (var archivo in archivos) {
            if (FileUtils.test (archivo, FileTest.IS_REGULAR) && !enlace (archivo)) {
                string anterior = texto (archivo);
                if (convertir (anterior, ctx.helpers) != anterior)
                    stdout.printf ("%s\n", archivo);
            }
        }
        return;
    }
    string etapa = DirUtils.make_tmp ("win11-instalar-XXXXXX");
    Bloqueo? bloqueo = null;
    try {
        bloqueo = new Bloqueo (ctx);
        string helpers = unir (etapa, "ayudas");
        preparar_ayudas (ctx, helpers);
        var trx = new Transaccion (ctx.estado);
        foreach (var nombre in BINARIOS)
            trx.agregar (unir (helpers, nombre), unir (ctx.helpers, nombre));
        foreach (var nombre in LEGADOS) {
            string antiguo = unir (ctx.helpers, nombre);
            if (existe (antiguo))
                trx.agregar (null, antiguo);
        }
        uint indice = 0;
        foreach (var archivo in archivos) {
            if (!FileUtils.test (archivo, FileTest.IS_REGULAR) || enlace (archivo))
                continue;
            string anterior = texto (archivo);
            string nuevo = convertir (anterior, ctx.helpers);
            if (nuevo != anterior) {
                string fuente = unir (etapa, (indice++).to_string ());
                escribir (fuente, nuevo);
                trx.agregar (fuente, archivo);
            }
        }
        CambiosXFCE? ajustes = sesion.hay_panel ? new CambiosXFCE (sesion) : null;
        foreach (var canal in new string[] { PANEL, "xfce4-keyboard-shortcuts" }) {
            if (ajustes != null) {
                var actual = sesion.todos (canal);
                var perfil = new Ajustes ();
                foreach (unowned string clave in actual.valores.get_keys ()) {
                    var valor = actual.valores.lookup (clave);
                    if (valor.is_of_type (VariantType.STRING)) {
                        string previo = valor.get_string ();
                        string nuevo = convertir (previo, ctx.helpers);
                        if (nuevo != previo)
                            perfil.valores.insert (clave, new Variant.string (nuevo));
                    }
                }
                ajustes.planificar (canal, actual, perfil, false);
            } else {
                string archivo = unir (ctx.config, RUTA_CANALES + "/" + canal + ".xml");
                if (FileUtils.test (archivo, FileTest.IS_REGULAR) && !enlace (archivo)) {
                    string anterior = texto (archivo);
                    string nuevo = convertir (anterior, ctx.helpers);
                    if (nuevo != anterior) {
                        string fuente = unir (etapa, (indice++).to_string ());
                        escribir (fuente, nuevo);
                        trx.agregar (fuente, archivo);
                    }
                }
            }
        }
        activar (ctx, sesion, trx, ajustes);
        stdout.printf ("Componentes nativos del perfil instalados.\n");
    } finally {
        limpiar (etapa);
        if (bloqueo != null)
            bloqueo.liberar ();
    }
}

internal void revertir (Contexto ctx, string origen, bool simular) throws Error {
    string copia = Filename.canonicalize (origen);
    string[] lineas = texto (unir (copia, "rutas-v1.tsv")).split ("\n");
    if (lineas.length < 2 || lineas[0] != "XFCE-WIN11-VA1")
        throw new Fallo.ARCHIVO ("Se necesita un respaldo de instalación creado por el administrador en Vala.");
    var cambios = new GenericArray<Cambio> ();
    foreach (var linea in lineas[1:lineas.length]) {
        if (linea == "")
            continue;
        var datos = linea.split ("\t", 3);
        uint numero = 0;
        if (datos.length != 3 || !uint.try_parse (datos[0], out numero) || (datos[1] != "0" && datos[1] != "1"))
            throw new Fallo.ARCHIVO ("El manifiesto de reversión está dañado.");
        uint8[] bytes = Base64.decode (datos[2]);
        int longitud = bytes.length;
        bytes += 0;
        string ruta = (string) bytes;
        if (ruta.length != longitud || !ruta.validate () || Filename.canonicalize (ruta) != ruta ||
            !(ruta.has_prefix (ctx.config + "/") || ruta.has_prefix (ctx.data + "/") ||
              ruta == ctx.helpers || ruta.has_prefix (ctx.casa + "/.themes/") ||
              ruta.has_prefix (ctx.casa + "/.icons/")))
            throw new Fallo.ARCHIVO ("Destino no permitido por el manifiesto de reversión.");
        string? anterior = datos[1] == "1" ? unir (copia, numero.to_string ()) : null;
        if (anterior != null && !existe (anterior))
            throw new Fallo.ARCHIVO ("Falta la copia de %s.", ruta);
        cambios.add (new Cambio (anterior, ruta));
    }
    if (simular) {
        foreach (var c in cambios)
            stdout.printf ("%s\n", c.destino);
        return;
    }
    var bloqueo = new Bloqueo (ctx);
    try {
        var sesion = new SesionXFCE (ctx);
        var trx = new Transaccion (ctx.estado, "antes-de-revertir-");
        CambiosXFCE? ajustes = sesion.hay_panel ? new CambiosXFCE (sesion) : null;
        foreach (var canal in CANALES) {
            string archivo = unir (copia, canal + ".gvariant");
            if (!FileUtils.test (archivo, FileTest.IS_REGULAR))
                continue;
            if (ajustes == null)
                throw new Fallo.SESION ("Este respaldo incluye propiedades en vivo; abre la sesión XFCE para revertirlo.");
            var perfil = new Ajustes ();
            perfil.importar (Variant.parse (new VariantType ("a{sv}"), texto (archivo)));
            ajustes.planificar (canal, sesion.todos (canal), perfil, true);
        }
        foreach (var c in cambios)
            trx.agregar (c.origen, c.destino);
        activar (ctx, sesion, trx, ajustes);
        stdout.printf ("Configuración anterior recuperada.\n");
    } finally {
        bloqueo.liberar ();
    }
}

}
