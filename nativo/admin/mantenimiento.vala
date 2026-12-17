namespace Win11Admin {

private const string ESTADO_SISTEMA = "/var/lib/xfce-win11";
private const string PERFIL_APT = "[Service]\nIOSchedulingClass=best-effort\nIOSchedulingPriority=7\n";
private const string RUTA_SYSCTL = "/etc/sysctl.d/99-win11-rendimiento.conf";
private const string RUTA_UDEV = "/etc/udev/rules.d/60-win11-disco-bfq.rules";
private const string RUTA_AUDIO = "/etc/modprobe.d/win11-audio.conf";
private const string PERFIL_SYSCTL = "vm.swappiness = 10\nvm.vfs_cache_pressure = 50\nvm.dirty_background_ratio = 5\nvm.dirty_ratio = 10\n";
private const string PERFIL_UDEV = "ACTION==\"add|change\", KERNEL==\"sd[a-z]\", ATTR{queue/rotational}==\"1\", ATTR{queue/scheduler}=\"bfq\"\n";
private const string PERFIL_AUDIO = "options snd_hda_intel power_save=0 power_save_controller=N\n";
private const string[] UNIDADES_APT = { "apt-daily.service", "apt-daily-upgrade.service" };
private const string[] SERVICIOS = { "ModemManager", "cups-browsed", "NetworkManager-wait-online" };
private const string[] AUDIO_STOP = { "wireplumber.service", "pipewire-pulse.service", "pipewire.service",
                                     "pipewire-pulse.socket", "pipewire.socket" };
private const string[] AUDIO_START = { "pipewire.socket", "pipewire-pulse.socket", "pipewire.service",
                                      "wireplumber.service", "pipewire-pulse.service" };

private void requerir_root () throws Error {
    if (Posix.geteuid () != 0)
        throw new Fallo.CONFIGURACION ("Esta operación de mantenimiento requiere sudo. Puedes comprobar el plan con --simular.");
}

private void comprobar_destino (string ruta, string contenido) throws Error {
    if (existe (ruta) && (enlace (ruta) || !FileUtils.test (ruta, FileTest.IS_REGULAR) || texto (ruta) != contenido))
        throw new Fallo.CONFIGURACION ("Ya existe una configuración distinta en %s.", ruta);
}

private void aplicar_recarga () throws Error {
    ejecutar ({ "sysctl", "--system" });
    ejecutar ({ "udevadm", "control", "--reload" });
    ejecutar ({ "udevadm", "trigger", "--subsystem-match=block" });
}

internal void prioridad_apt (bool simular, bool revertir_apt) throws Error {
    foreach (var unidad in UNIDADES_APT) {
        string ruta = "/etc/systemd/system/%s.d/90-prioridad-disco.conf".printf (unidad);
        comprobar_destino (ruta, PERFIL_APT);
        stdout.printf ("%s %s\n", revertir_apt ? "Retirar" : "Configurar prioridad 7 en", ruta);
    }
    if (simular)
        return;
    requerir_root ();
    string etapa = DirUtils.make_tmp ("win11-apt-XXXXXX");
    try {
        var trx = new Transaccion (ESTADO_SISTEMA, "antes-apt-");
        string origen = unir (etapa, "override");
        escribir (origen, PERFIL_APT);
        foreach (var unidad in UNIDADES_APT) {
            string ruta = "/etc/systemd/system/%s.d/90-prioridad-disco.conf".printf (unidad);
            if (revertir_apt ? existe (ruta) : !existe (ruta))
                trx.agregar (revertir_apt ? null : origen, ruta);
        }
        try {
            trx.preparar ();
            trx.aplicar ();
            ejecutar ({ "systemctl", "daemon-reload" });
            foreach (var unidad in UNIDADES_APT) {
                if (!revertir_apt && salida ({ "systemctl", "show", unidad, "--property=IOSchedulingPriority", "--value" }).strip () != "7")
                    throw new Fallo.CONFIGURACION ("systemd no aplicó la prioridad solicitada a %s.", unidad);
            }
        } catch (Error e) {
            trx.deshacer ();
            intentar ({ "systemctl", "daemon-reload" });
            throw e;
        } finally {
            trx.terminar ();
        }
        stdout.printf ("Copia anterior: %s\n", trx.copia);
        ejecutar ({ "systemctl", "show", UNIDADES_APT[0], UNIDADES_APT[1],
                    "-p", "Id", "-p", "IOSchedulingClass", "-p", "IOSchedulingPriority" });
    } finally {
        limpiar (etapa);
    }
}

private string estado_servicios () {
    var tabla = new StringBuilder ();
    foreach (var servicio in SERVICIOS) {
        bool habilitado = intentar ({ "systemctl", "is-enabled", "--quiet", servicio });
        bool activo = intentar ({ "systemctl", "is-active", "--quiet", servicio });
        tabla.append_printf ("%s %d %d\n", servicio, habilitado ? 1 : 0, activo ? 1 : 0);
    }
    return tabla.str;
}

private void reponer_servicios (string datos) {
    foreach (var linea in datos.split ("\n")) {
        var partes = palabras (linea);
        if (partes.length != 3 || !(partes[0] in SERVICIOS))
            continue;
        intentar ({ "systemctl", partes[1] == "1" ? "enable" : "disable", partes[0] });
        intentar ({ "systemctl", partes[2] == "1" ? "start" : "stop", partes[0] });
    }
}

internal void optimizar (bool simular, bool revertir_sistema) throws Error {
    comprobar_destino (RUTA_SYSCTL, PERFIL_SYSCTL);
    comprobar_destino (RUTA_UDEV, PERFIL_UDEV);
    string servicios = unir (ESTADO_SISTEMA, "servicios-antes.tsv");
    stdout.printf ("%s %s y %s\n", revertir_sistema ? "Retirar" : "Configurar", RUTA_SYSCTL, RUTA_UDEV);
    if (revertir_sistema)
        stdout.printf ("Recuperar el estado de los servicios si existe %s.\n", servicios);
    else
        stdout.printf ("Configurar BFQ, memoria y servicios. Instalar preload con APT.\n");
    if (simular)
        return;
    requerir_root ();
    string etapa = DirUtils.make_tmp ("win11-sistema-XXXXXX");
    try {
        string sysctl = unir (etapa, "sysctl"), udev = unir (etapa, "udev");
        escribir (sysctl, PERFIL_SYSCTL);
        escribir (udev, PERFIL_UDEV);
        string estado_anterior = estado_servicios ();
        var trx = new Transaccion (ESTADO_SISTEMA, "antes-sistema-");
        trx.agregar (revertir_sistema ? null : sysctl, RUTA_SYSCTL);
        trx.agregar (revertir_sistema ? null : udev, RUTA_UDEV);
        try {
            trx.preparar ();
            trx.aplicar ();
            if (!revertir_sistema)
                intentar ({ "modprobe", "bfq" });
            aplicar_recarga ();
            if (revertir_sistema) {
                if (FileUtils.test (servicios, FileTest.IS_REGULAR) && !enlace (servicios))
                    reponer_servicios (texto (servicios));
            } else {
                if (!existe (servicios))
                    escribir (servicios, estado_anterior, 0600);
                foreach (var servicio in SERVICIOS)
                    intentar ({ "systemctl", "disable", "--now", servicio });
                ejecutar ({ "apt-get", "install", "-y", "preload" });
            }
        } catch (Error e) {
            trx.deshacer ();
            try {
                aplicar_recarga ();
            } catch (Error f) {
                printerr ("%s\n", f.message);
            }
            reponer_servicios (estado_anterior);
            throw e;
        } finally {
            trx.terminar ();
        }
        stdout.printf ("Copia anterior: %s\n", trx.copia);
    } finally {
        limpiar (etapa);
    }
}

private void audio_usuario (string usuario, uint uid, string accion, string[] servicios) throws Error {
    string[] args = { "sudo", "-u", usuario, "env", "XDG_RUNTIME_DIR=/run/user/%u".printf (uid),
                      "systemctl", "--user", accion };
    foreach (var servicio in servicios)
        args += servicio;
    ejecutar (args);
}

internal void reparar_audio (bool simular, bool revertir_audio) throws Error {
    comprobar_destino (RUTA_AUDIO, PERFIL_AUDIO);
    if (revertir_audio) {
        stdout.printf ("Retirar %s. El valor de arranque se recupera al reiniciar.\n", RUTA_AUDIO);
        if (!simular) {
            requerir_root ();
            if (existe (RUTA_AUDIO)) {
                var trx = new Transaccion (ESTADO_SISTEMA, "antes-audio-");
                trx.agregar (null, RUTA_AUDIO);
                try {
                    trx.preparar ();
                    trx.aplicar ();
                } catch (Error e) {
                    trx.deshacer ();
                    throw e;
                } finally {
                    trx.terminar ();
                }
                stdout.printf ("Copia anterior: %s\n", trx.copia);
            }
        }
        return;
    }
    var dispositivo = Posix.realpath ("/sys/class/sound/card0/device");
    string pci = dispositivo == null ? "" : Path.get_basename (dispositivo);
    string driver = "/sys/bus/pci/drivers/snd_hda_intel";
    if (!Regex.match_simple ("^[0-9a-f]{4}:[0-9a-f]{2}:[0-9a-f]{2}\\.[0-7]$", pci) ||
        !existe (unir (driver, pci)))
        throw new Fallo.CONFIGURACION ("La tarjeta 0 no corresponde a un dispositivo Intel HDA compatible.");
    stdout.printf ("Reiniciar el dispositivo Intel HDA %s y los servicios de audio de la sesión.\n", pci);
    if (simular)
        return;
    requerir_root ();
    string? usuario = env ("SUDO_USER");
    if (usuario == null || usuario == "root")
        throw new Fallo.CONFIGURACION ("Ejecuta sudo desde tu cuenta habitual.");
    unowned var cuenta = Posix.getpwnam (usuario);
    if (cuenta == null || cuenta.pw_uid == 0)
        throw new Fallo.CONFIGURACION ("No se pudo identificar la cuenta de audio.");
    uint uid = (uint) cuenta.pw_uid;
    string ahorro = "/sys/module/snd_hda_intel/parameters/power_save";
    string anterior = texto (ahorro);
    string etapa = DirUtils.make_tmp ("win11-audio-XXXXXX");
    try {
        string origen = unir (etapa, "audio.conf");
        escribir (origen, PERFIL_AUDIO);
        var trx = new Transaccion (ESTADO_SISTEMA, "antes-audio-");
        if (!existe (RUTA_AUDIO))
            trx.agregar (origen, RUTA_AUDIO);
        bool suspendido = false;
        bool desvinculado = false;
        try {
            trx.preparar ();
            trx.aplicar ();
            sysfs (ahorro, "0\n");
            suspendido = true;
            audio_usuario (usuario, uid, "stop", AUDIO_STOP);
            Thread.usleep (1000000);
            sysfs (unir (driver, "unbind"), pci + "\n");
            desvinculado = true;
            Thread.usleep (2000000);
            sysfs (unir (driver, "bind"), pci + "\n");
            desvinculado = false;
            audio_usuario (usuario, uid, "start", AUDIO_START);
            suspendido = false;
        } catch (Error e) {
            trx.deshacer ();
            try {
                if (desvinculado)
                    sysfs (unir (driver, "bind"), pci + "\n");
                sysfs (ahorro, anterior);
                if (suspendido)
                    audio_usuario (usuario, uid, "start", AUDIO_START);
            } catch (Error f) {
                printerr ("No se pudo recuperar automáticamente el audio: %s\n", f.message);
            }
            throw e;
        } finally {
            trx.terminar ();
        }
        stdout.printf ("Audio reiniciado. Copia anterior: %s\n", trx.copia);
    } finally {
        limpiar (etapa);
    }
}

private void sysfs (string ruta, string valor) throws Error {
    int fd = Posix.open (ruta, Posix.O_WRONLY | Posix.O_CLOEXEC | Posix.O_NOFOLLOW);
    if (fd < 0)
        throw new Fallo.ARCHIVO ("No se pudo abrir %s.", ruta);
    try {
        if (Posix.write (fd, valor.data, valor.length) != valor.length)
            throw new Fallo.ARCHIVO ("No se pudo actualizar %s.", ruta);
    } finally {
        Posix.close (fd);
    }
}

}
