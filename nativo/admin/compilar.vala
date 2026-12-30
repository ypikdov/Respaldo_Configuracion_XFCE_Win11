namespace Win11Admin {

private void construir (string fuentes, string etapa, string binario, string[] paquetes,
                        string[] opciones, string[] archivos) throws Error {
    string[] args = { "valac", "--directory", etapa, "--target-glib=2.76", "--vapidir", fuentes,
                      "--pkg", "gio-2.0", "--pkg", "win11-gio", "-X", "-O2", "-o", unir (etapa, binario) };
    foreach (var paquete in paquetes) {
        args += "--pkg";
        args += paquete;
    }
    foreach (var opcion in opciones)
        args += opcion;
    foreach (var archivo in archivos)
        args += unir (fuentes, archivo + ".vala");
    ejecutar (args);
}

internal void compilar (Contexto ctx, string destino) throws Error {
    string fuentes = unir (ctx.proyecto, "nativo");
    if (Environment.find_program_in_path ("valac") == null)
        throw new Fallo.COMANDO ("No se encontró valac. Instala las dependencias indicadas en LEEME.txt.");
    directorio (destino);
    string etapa = temporal_en (destino, ".compilar-win11-");
    try {
        construir (fuentes, etapa, "win11_ajustes_rapidos_nativo", { "gtk+-3.0", "gdk-x11-3.0", "posix" },
                   { "-X", "-lm" }, { "ajustes_rapidos" });
        construir (fuentes, etapa, "win11_ventanas_nativo", { "gtk+-3.0", "gdk-x11-3.0", "libwnck-3.0", "win11-gtk", "win11-wnck" },
                   { "-X", "-DWNCK_I_KNOW_THIS_IS_UNSTABLE" }, { "ventanas" });
        construir (fuentes, etapa, "win11_inicio_nativo", { "gtk+-3.0", "gdk-x11-3.0", "libwnck-3.0", "win11-gtk", "win11-wnck", "gio-unix-2.0", "posix" },
                   { "-X", "-lm", "-X", "-DWNCK_I_KNOW_THIS_IS_UNSTABLE" },
                   { "escritorio", "inicio", "barra", "anclados", "energia_icono" });
        construir (fuentes, etapa, "win11_estado_nativo", { "gtk+-3.0", "posix" }, { "-X", "-lm" }, { "estado" });
        construir (fuentes, etapa, "win11_idioma_nativo", { "x11" }, {}, { "idioma" });
        construir (fuentes, etapa, "win11_control_nativo", { "posix" }, {}, { "control" });
        construir (fuentes, etapa, "win11_herramientas_nativo", { "win11-xinput", "gtk+-3.0", "gdk-x11-3.0", "x11", "posix" },
                   { "-X", "-lXi", "-X", "-lm" }, { "herramientas", "bandeja", "energia_icono" });
        construir (fuentes, etapa, "win11_tareas_nativo", { "gtk+-3.0", "libwnck-3.0", "win11-gtk", "win11-wnck", "gio-unix-2.0", "posix" },
                   { "-X", "-DWNCK_I_KNOW_THIS_IS_UNSTABLE" }, { "tareas", "muestreo" });
        foreach (var nombre in BINARIOS)
            mover (unir (etapa, nombre), unir (destino, nombre));
    } finally {
        limpiar (etapa);
    }
}

}
