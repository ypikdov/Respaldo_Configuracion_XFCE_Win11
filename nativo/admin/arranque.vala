namespace Win11Admin {

private const string RUTA_GRUB = "/etc/default/grub";
private const string MENU_GRUB = "/boot/grub/grub.cfg";
private const int ESPERA_GRUB = 3;
private const int ESPERA_GRUB_DEBIAN = 5;
private const string[] SERVICIOS_DOMINIO = { "winbind.service", "samba-ad-dc.service" };
private const string[] TEMPORIZADORES = { "dpkg-db-backup.timer", "phpsessionclean.timer" };
// Sin Persistent, systemd no recupera al encender la ejecución perdida.
private const string[] PERFILES_TEMPORIZADOR = {
    "[Timer]\nPersistent=false\nOnBootSec=10min\n",
    "[Timer]\nPersistent=false\n"
};

private string ruta_temporizador (string unidad) {
    return "/etc/systemd/system/%s.d/90-win11-arranque.conf".printf (unidad);
}

private bool unidad_instalada (string unidad) {
    return existe (unir ("/usr/lib/systemd/system", unidad));
}

private bool equipo_en_dominio () throws Error {
    if (Environment.find_program_in_path ("testparm") == null)
        return false;
    string seguridad = salida ({ "testparm", "-s", "--parameter-name=security" }).strip ().up ();
    return seguridad == "ADS" || seguridad == "DOMAIN";
}

private string cambiar_espera (string contenido, int espera) throws Error {
    var lineas = contenido.split ("\n");
    int encontradas = 0;
    for (int i = 0; i < lineas.length; i++) {
        if (lineas[i].has_prefix ("GRUB_TIMEOUT=")) {
            lineas[i] = "GRUB_TIMEOUT=%d".printf (espera);
            encontradas++;
        }
    }
    if (encontradas != 1)
        throw new Fallo.CONFIGURACION ("Se esperaba una sola línea GRUB_TIMEOUT en %s.", RUTA_GRUB);
    return string.joinv ("\n", lineas);
}

private bool menu_actualizado (int espera) throws Error {
    return existe (MENU_GRUB) &&
        Regex.match_simple ("^\\s*set timeout=%d$".printf (espera), texto (MENU_GRUB), RegexCompileFlags.MULTILINE);
}

internal void optimizar_arranque (bool simular, bool revertir_arranque) throws Error {
    if (!simular)
        requerir_root ();
    int espera = revertir_arranque ? ESPERA_GRUB_DEBIAN : ESPERA_GRUB;
    string grub_anterior = texto (RUTA_GRUB);
    string grub_nuevo = cambiar_espera (grub_anterior, espera);
    bool cambia_grub = grub_nuevo != grub_anterior;
    stdout.printf ("Espera de GRUB: %s\n", cambia_grub ? "cambiar a %d s".printf (espera) : "ya es de %d s".printf (espera));

    string[] servicios = {};
    bool dominio = !revertir_arranque && equipo_en_dominio ();
    foreach (var servicio in SERVICIOS_DOMINIO) {
        if (!unidad_instalada (servicio))
            continue;
        bool habilitado = intentar ({ "systemctl", "is-enabled", "--quiet", servicio });
        if (dominio) {
            stdout.printf ("%s: conservar, el equipo pertenece a un dominio\n", servicio);
        } else if (habilitado == revertir_arranque) {
            stdout.printf ("%s: ya está %s\n", servicio, habilitado ? "activado" : "desactivado");
        } else {
            stdout.printf ("%s: %s en el arranque\n", servicio, revertir_arranque ? "activar" : "desactivar");
            servicios += servicio;
        }
    }

    int[] temporizadores = {};
    for (int i = 0; i < TEMPORIZADORES.length; i++) {
        string ruta = ruta_temporizador (TEMPORIZADORES[i]);
        comprobar_destino (ruta, PERFILES_TEMPORIZADOR[i]);
        if (!revertir_arranque && !unidad_instalada (TEMPORIZADORES[i]))
            continue;
        if (existe (ruta) != revertir_arranque) {
            stdout.printf ("%s: ya está %s\n", TEMPORIZADORES[i], revertir_arranque ? "como en Debian" : "retrasado");
        } else {
            stdout.printf ("%s: %s\n", TEMPORIZADORES[i], revertir_arranque ? "recuperar el horario de Debian" : "no ejecutar al encender");
            temporizadores += i;
        }
    }
    if (simular)
        return;

    bool regenerar = cambia_grub || !menu_actualizado (espera);
    if (!regenerar && servicios.length == 0 && temporizadores.length == 0) {
        stdout.printf ("No hay cambios pendientes.\n");
        return;
    }
    string etapa = DirUtils.make_tmp ("win11-arranque-XXXXXX");
    try {
        var trx = new Transaccion (ESTADO_SISTEMA, "antes-arranque-");
        if (cambia_grub) {
            string origen = unir (etapa, "grub");
            escribir (origen, grub_nuevo);
            trx.agregar (origen, RUTA_GRUB);
        }
        foreach (int i in temporizadores) {
            string origen = unir (etapa, TEMPORIZADORES[i]);
            escribir (origen, PERFILES_TEMPORIZADOR[i]);
            trx.agregar (revertir_arranque ? null : origen, ruta_temporizador (TEMPORIZADORES[i]));
        }
        try {
            trx.preparar ();
            trx.aplicar ();
            ejecutar ({ "systemctl", "daemon-reload" });
            foreach (var servicio in servicios)
                ejecutar ({ "systemctl", revertir_arranque ? "enable" : "disable", servicio });
            if (regenerar) {
                ejecutar ({ "update-grub" });
                if (!menu_actualizado (espera))
                    throw new Fallo.CONFIGURACION ("El menú de GRUB no recogió la espera de %d s.", espera);
            }
        } catch (Error e) {
            trx.deshacer ();
            intentar ({ "systemctl", "daemon-reload" });
            foreach (var servicio in servicios)
                intentar ({ "systemctl", revertir_arranque ? "disable" : "enable", servicio });
            if (regenerar && !intentar ({ "update-grub" }))
                printerr ("No se pudo regenerar el menú de GRUB. Ejecuta «sudo update-grub» antes de reiniciar.\n");
            throw e;
        } finally {
            trx.terminar ();
        }
        stdout.printf ("Cambios aplicados. Se notarán al reiniciar.\nCopia anterior: %s\n", trx.copia);
    } finally {
        limpiar (etapa);
    }
}

}
