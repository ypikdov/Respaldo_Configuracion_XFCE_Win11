namespace Win11Admin {

private void ayuda () {
    stdout.printf ("""Uso: xfce-win11 [--proyecto CARPETA] COMANDO [OPCIONES]

  instalar                 Instala o actualiza las entradas nativas del perfil
  compilar                 Compila los ocho componentes en la carpeta del perfil
  restaurar [--copia RUTA]  Verifica y aplica un respaldo de diseño
  revertir --copia RUTA    Recupera un respaldo creado por este administrador
  prioridad-apt            Ajusta la prioridad de disco de las tareas de APT
  optimizar-sistema        Aplica los ajustes de memoria, disco y servicios
  optimizar-arranque       Reduce las esperas al encender el equipo
  reparar-audio            Reinicia el audio Intel HDA compatible

  --simular                Muestra el plan sin aplicar cambios
  --revertir               Revierte una operación de mantenimiento del sistema
""");
}

private int main (string[] args) {
    string? accion = null;
    string? copia = null;
    string proyecto = Environment.get_current_dir ();
    bool simular = false, retroceder = false;
    try {
        for (int i = 1; i < args.length; i++) {
            switch (args[i]) {
                case "--help": case "-h": ayuda (); return 0;
                case "--simular": simular = true; break;
                case "--revertir": retroceder = true; break;
                case "--proyecto":
                    if (++i == args.length)
                        throw new Fallo.CONFIGURACION ("Falta el valor de --proyecto.");
                    proyecto = args[i];
                    break;
                case "--copia":
                    if (++i == args.length)
                        throw new Fallo.CONFIGURACION ("Falta el valor de --copia.");
                    copia = args[i];
                    break;
                default:
                    if (accion != null || args[i].has_prefix ("-"))
                        throw new Fallo.CONFIGURACION ("Opción desconocida: %s", args[i]);
                    accion = args[i];
                    break;
            }
        }
        if (accion == null) {
            ayuda ();
            return 0;
        }
        bool sistema = accion in new string[] { "prioridad-apt", "optimizar-sistema", "optimizar-arranque", "reparar-audio" };
        if (retroceder && !sistema)
            throw new Fallo.CONFIGURACION ("Usa «revertir --copia RUTA» para el perfil de XFCE.");
        if (copia != null && accion != "restaurar" && accion != "revertir")
            throw new Fallo.CONFIGURACION ("--copia se usa con restaurar o revertir.");
        if (!sistema && Posix.geteuid () == 0)
            throw new Fallo.CONFIGURACION ("Usa la cuenta del escritorio para administrar el perfil XFCE.");
        var ctx = new Contexto (proyecto);
        switch (accion) {
            case "instalar": instalar (ctx, simular); break;
            case "compilar":
                if (simular) {
                    foreach (var binario in BINARIOS)
                        stdout.printf ("%s\n", unir (ctx.helpers, binario));
                } else {
                    string etapa = DirUtils.make_tmp ("win11-compilar-XXXXXX");
                    Bloqueo? bloqueo = null;
                    try {
                        bloqueo = new Bloqueo (ctx);
                        compilar (ctx, etapa);
                        var trx = new Transaccion (ctx.estado, "antes-compilar-");
                        foreach (var binario in BINARIOS)
                            trx.agregar (unir (etapa, binario), unir (ctx.helpers, binario));
                        try {
                            trx.preparar ();
                            trx.aplicar ();
                        } catch (Error e) {
                            trx.deshacer ();
                            throw e;
                        } finally {
                            trx.terminar ();
                        }
                        stdout.printf ("Componentes compilados en %s\nCopia anterior: %s\n", ctx.helpers, trx.copia);
                    } finally {
                        limpiar (etapa);
                        if (bloqueo != null)
                            bloqueo.liberar ();
                    }
                }
                break;
            case "restaurar": restaurar (ctx, copia, simular); break;
            case "revertir":
                if (copia == null)
                    throw new Fallo.CONFIGURACION ("Indica el respaldo de reversión con --copia.");
                revertir (ctx, copia, simular);
                break;
            case "prioridad-apt": prioridad_apt (simular, retroceder); break;
            case "optimizar-sistema": optimizar (simular, retroceder); break;
            case "optimizar-arranque": optimizar_arranque (simular, retroceder); break;
            case "reparar-audio": reparar_audio (simular, retroceder); break;
            default: throw new Fallo.CONFIGURACION ("Comando desconocido: %s", accion);
        }
        return 0;
    } catch (Error e) {
        printerr ("%s\n", e.message);
        return 1;
    }
}

}
