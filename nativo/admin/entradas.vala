namespace Win11Admin {

private string referencia (string carpeta, string nombre) {
    string ruta = Regex.escape_string (unir (carpeta, nombre));
    return "(?:\"" + ruta + "\"|'" + ruta + "'|" + ruta + ")(?![\\w.])";
}

internal string comando (string carpeta, string binario) {
    string ruta = unir (carpeta, binario);
    return Regex.match_simple ("^[a-zA-Z0-9._/+-]+$", ruta) ? ruta : Shell.quote (ruta);
}

internal string convertir (string entrada, string carpeta) throws Error {
    const string PYTHON = "(?:(?:/usr/bin/)?python3(?:[ \\t]+-B)?[ \\t]+)";
    string OCULTO = "env[ \\t]+WIN11_INICIO_OCULTO=1[ \\t]+";
    string ctrl = comando (carpeta, "win11_control_nativo");
    string tools = comando (carpeta, "win11_herramientas_nativo");
    string[,] cambios = {
        { OCULTO + PYTHON, "win11_inicio.py", ctrl + " inicio --oculto" },
        { OCULTO + PYTHON, "win11_ajustes_rapidos.py", ctrl + " rapidos --oculto" },
        { PYTHON, "win11_inicio.py", ctrl + " inicio" },
        { PYTHON, "win11_ajustes_rapidos.py", ctrl + " rapidos" },
        { PYTHON, "win11_bandeja.py", tools + " bandeja" },
        { PYTHON, "win11_energia.py", tools + " energia" },
        { PYTHON, "win11_captura.py", tools + " captura" },
        { PYTHON, "win11_acciones_archivos.py", tools },
        { PYTHON, "win11_tareas.py", comando (carpeta, "win11_tareas_nativo") },
        { PYTHON, "win11_ventanas.py", comando (carpeta, "win11_ventanas_nativo") },
        { "(?:bash[ \\t]+)?", "win11_inicio.sh", ctrl },
        { "(?:bash[ \\t]+)?", "win11_estado.sh", comando (carpeta, "win11_estado_nativo") },
        { "(?:bash[ \\t]+)?", "win11_idioma.sh", comando (carpeta, "win11_idioma_nativo") }
    };
    string salida = entrada;
    for (int i = 0; i < cambios.length[0]; i++) {
        var patron = new Regex (cambios[i,0] + referencia (carpeta, cambios[i,1]));
        salida = patron.replace_literal (salida, -1, 0, cambios[i,2]);
    }
    string[,] indicadores = { { "flecha.png", "bandeja", "Mostrar iconos ocultos" },
                              { "franja.png", "escritorio", "Mostrar escritorio" } };
    for (int i = 0; i < indicadores.length[0]; i++) {
        var patron = new Regex ("^Command=echo \"<img>" + Regex.escape_string (unir (carpeta, indicadores[i,0])) +
                                "</img><click>[^\n]+</click><tool>" + indicadores[i,2] + "</tool>\"$",
                                RegexCompileFlags.MULTILINE);
        salida = patron.replace_literal (salida, -1, 0, "Command=" + tools + " indicador-" + indicadores[i,1]);
    }
    return salida;
}

internal string corregir_rutas (string contenido, Contexto ctx) throws Error {
    string[,] rutas = { { "/home/labpc/.local/share/xfce-win11", ctx.helpers },
                        { "/home/labpc/.local/share", ctx.data },
                        { "/home/labpc/.config", ctx.config },
                        { "/home/labpc", ctx.casa } };
    var regex = new Regex ("/home/labpc(?:/\\.local/share(?:/xfce-win11)?|/\\.config)?(?![A-Za-z0-9_.-])");
    var ajustado = new StringBuilder ();
    int anterior = 0;
    MatchInfo m;
    if (regex.match (contenido, 0, out m)) {
        do {
            int inicio, fin;
            m.fetch_pos (0, out inicio, out fin);
            ajustado.append (contenido.substring (anterior, inicio - anterior));
            string clave = m.fetch (0);
            string reemplazo = clave;
            for (int i = 0; i < rutas.length[0]; i++) {
                if (rutas[i,0] == clave) {
                    reemplazo = rutas[i,1];
                    break;
                }
            }
            ajustado.append (reemplazo);
            anterior = fin;
        } while (m.next ());
    }
    ajustado.append (contenido.substring (anterior));
    return convertir (ajustado.str, ctx.helpers);
}

internal void corregir_archivo (string archivo, Contexto ctx, bool rutas_antiguas) throws Error {
    if (enlace (archivo))
        return;
    string previo = texto (archivo);
    string nuevo = rutas_antiguas ? corregir_rutas (previo, ctx) : convertir (previo, ctx.helpers);
    if (nuevo != previo)
        escribir (archivo, nuevo);
}

internal GenericArray<string> configuraciones_sesion (Contexto ctx) throws Error {
    var resultado = new GenericArray<string> ();
    string panel = unir (ctx.config, "xfce4/panel");
    if (FileUtils.test (panel, FileTest.IS_DIR)) {
        var lista = Dir.open (panel);
        unowned string? nombre;
        while ((nombre = lista.read_name ()) != null) {
            var ruta = unir (panel, nombre);
            if (nombre.has_prefix ("launcher-") && FileUtils.test (ruta, FileTest.IS_DIR) && !enlace (ruta)) {
                var lanzadores = Dir.open (ruta);
                unowned string? lanzador;
                while ((lanzador = lanzadores.read_name ()) != null) {
                    if (lanzador.has_suffix (".desktop"))
                        resultado.add (unir (ruta, lanzador));
                }
            }
        }
    }
    for (int i = 46; i <= 49; i++)
        resultado.add (unir (panel, "genmon-%d.rc".printf (i)));
    foreach (var ini in AUTOARRANQUE)
        resultado.add (unir (ctx.config, "autostart/" + ini));
    resultado.add (unir (ctx.config, "Thunar/uca.xml"));
    foreach (var app in new string[] { "win11-tareas.desktop", "xfce4-taskmanager.desktop" })
        resultado.add (unir (ctx.data, "applications/" + app));
    return resultado;
}

}
