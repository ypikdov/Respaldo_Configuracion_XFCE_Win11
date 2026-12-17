private struct Teclado {
    public string distribucion;
    public string variante;
}

private bool leer_teclado (out Teclado teclado) {
    teclado = {};
    teclado.distribucion = "";
    teclado.variante = "";

    var display = new X.Display ();
    if (display == null)
        return false;
    var propiedad = display.intern_atom ("_XKB_RULES_NAMES", true);
    if (propiedad == 0)
        return false;

    X.Atom tipo;
    int formato;
    ulong longitud, restante;
    void* datos;
    int resultado = display.get_window_property (display.default_root_window (), propiedad, 0, 1024, false,
                                                 X.XA_STRING, out tipo, out formato, out longitud,
                                                 out restante, out datos);
    if (datos == null)
        return false;
    try {
        if (resultado != 0 || tipo != X.XA_STRING || formato != 8 || restante != 0)
            return false;
        uint8* origen = (uint8*) datos;
        // La propiedad guarda campos NUL: reglas, modelo, distribución, variante y opciones.
        for (ulong inicio = 0, campo = 0; inicio < longitud && campo < 4; campo++) {
            ulong fin = inicio;
            while (fin < longitud && origen[fin] != 0)
                fin++;
            if (campo == 2 || campo == 3) {
                string valor = ((string) (origen + inicio)).substring (0, (long) (fin - inicio));
                string primero = prefijo (valor, ",");
                if (campo == 2)
                    teclado.distribucion = primero;
                else
                    teclado.variante = primero;
            }
            inicio = fin + 1;
        }
        return true;
    } finally {
        X.free (datos);
    }
}

private string prefijo (string valor, string separadores) {
    string[] campos = valor.split_set (separadores, 2);
    return campos.length > 0 ? campos[0] : "";
}

private void leer_idioma (out string codigo, out string idioma) {
    string locale = prefijo (Environment.get_variable ("LANGUAGE") ?? "", ":");
    if (locale == "")
        locale = Environment.get_variable ("LC_MESSAGES") ?? "";
    if (locale == "")
        locale = Environment.get_variable ("LANG") ?? "";
    if (locale == "")
        locale = "C";
    locale = prefijo (locale, "_.@-");

    switch (locale.down ()) {
        case "es": codigo = "ESP"; idioma = "Español"; break;
        case "en": codigo = "ING"; idioma = "Inglés"; break;
        case "fr": codigo = "FRA"; idioma = "Francés"; break;
        case "pt": codigo = "POR"; idioma = "Portugués"; break;
        case "c":
        case "posix": codigo = "—"; idioma = "Sin traducción seleccionada"; break;
        default: codigo = locale.up (); idioma = codigo; break;
    }
}

private int main () {
    Teclado teclado;
    if (!leer_teclado (out teclado))
        return 1;

    string codigo, idioma;
    leer_idioma (out codigo, out idioma);
    string region, distribucion;
    switch (teclado.distribucion) {
        case "us": region = "US"; distribucion = "Inglés (Estados Unidos)"; break;
        case "gb": region = "UK"; distribucion = "Inglés (Reino Unido)"; break;
        case "es": region = "ES"; distribucion = "Español (España)"; break;
        case "latam": region = "LAA"; distribucion = "Español (Latinoamérica)"; break;
        case "": region = "—"; distribucion = "Sin distribución detectada"; break;
        default: region = teclado.distribucion.up (); distribucion = teclado.distribucion; break;
    }
    if (teclado.variante != "")
        distribucion += " (%s)".printf (teclado.variante);

    stdout.printf ("<txt><span font='Inter 8.5' line_height='0.9'>%s\n%s</span></txt>\n"
                   + "<click>xfce4-keyboard-settings</click>\n"
                   + "<tool>Idioma del sistema: %s\nDistribución del teclado: %s</tool>\n",
                   codigo, region, idioma, distribucion);
    return 0;
}
