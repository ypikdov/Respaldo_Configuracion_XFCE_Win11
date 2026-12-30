using Gtk;

private const string CSS = """
#rapidos { background: transparent; }
#marco {
    margin: 16px; background: #f3f3f3; border: 1px solid rgba(0,0,0,0.10);
    border-radius: 8px; box-shadow: 0 8px 16px rgba(0,0,0,0.18);
}
#marco * { font-family: "Inter"; color: #1b1b1b; }
#cuerpo { padding: 24px 24px 20px 24px; }
.tile {
    min-width: 96px; min-height: 48px; padding: 0; border-radius: 4px; box-shadow: none;
    background: #fbfbfb; border: 1px solid #e5e5e5;
}
.tile:hover { background: #f6f6f6; }
.tile.activo, .tile.activo:hover { background: #0067c0; border-color: #0067c0; }
.tile.activo image { color: #ffffff; }
.tile.izq { border-radius: 4px 0 0 4px; min-width: 60px; }
.tile.der { border-radius: 0 4px 4px 0; min-width: 35px; border-left-color: rgba(255,255,255,0.35); }
.nombre { font-size: 8pt; margin-top: 6px; }
.icono {
    background: transparent; border: 0; box-shadow: none; border-radius: 4px;
    padding: 6px; min-width: 0; min-height: 0;
}
.icono:hover { background: rgba(0,0,0,0.05); }
#pie {
    background: #eaeaea; border-top: 1px solid rgba(0,0,0,0.08);
    border-radius: 0 0 8px 8px; padding: 0 16px; min-height: 47px;
}
.dato { font-size: 8.5pt; }
scale { padding: 0 6px; }
#marco scale:disabled, #marco .icono:disabled { opacity: 0.4; }
#marco scale.horizontal trough { min-height: 4px; padding: 0; margin: 0; border-radius: 2px; background: #8a8a8a; border: 0; box-shadow: none; }
#marco scale.horizontal highlight { min-height: 4px; background: #0067c0; border-radius: 2px; border: 0; box-shadow: none; }
#marco scale.horizontal slider {
    background: #0067c0; border: 5px solid #ffffff; box-shadow: 0 0 0 1px rgba(0,0,0,0.12);
    min-width: 20px; min-height: 20px; border-radius: 50%; margin: -13px 0;
}
""";

private const string SALIDA_AUDIO = "@DEFAULT_AUDIO_SINK@";
private const string REFRESCAR = "--plugin-event=genmon-46:refresh:bool:true";

private enum TipoAccion { WIFI, AVION, NO_MOLESTAR, SILENCIO, VOLUMEN }

private class Accion {
    public TipoAccion tipo;
    public int nivel;

    public Accion (TipoAccion tipo, int nivel = 0) {
        this.tipo = tipo;
        this.nivel = nivel;
    }
}

private async string? ejecutar (string[] comando) {
    try {
        var lanzador = new SubprocessLauncher (SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE);
        lanzador.setenv ("LC_ALL", "C.UTF-8", true);
        var proceso = Win11Gio.lanzar (lanzador, comando);
        var cancelar = new Cancellable ();
        bool agotado = false;
        uint limite = Timeout.add_seconds (3, () => {
            agotado = true;
            cancelar.cancel ();
            proceso.force_exit ();
            return Source.REMOVE;
        });
        try {
            string? salida;
            yield proceso.communicate_utf8_async (null, cancelar, out salida, null);
            return proceso.get_successful () ? salida : null;
        } finally {
            if (!agotado)
                Source.remove (limite);
        }
    } catch (Error e) {
        return null;
    }
}

private async double volumen_actual () {
    var campos = ((yield ejecutar ({ "wpctl", "get-volume", SALIDA_AUDIO })) ?? "").strip ().split (" ");
    double volumen = 0;
    return campos.length >= 2 && double.try_parse (campos[1], out volumen) ? volumen : -1;
}

// PipeWire 1.4.2 no publica el volumen de una salida que aún no ha sonado, y WirePlumber
// guarda entonces el 100 % sobre el valor del usuario. Un instante de silencio lo evita.
private async void activar_salida () {
    string ruta = Path.build_filename (Environment.get_user_runtime_dir (), "win11-silencio.raw");
    try {
        FileUtils.set_data (ruta, new uint8[48000]);
    } catch (FileError e) {
        warning ("%s", e.message);
        return;
    }
    yield ejecutar ({ "pw-cat", "--playback", "--raw", "--rate", "48000", "--channels", "2",
                      "--format", "s16", ruta });
    FileUtils.unlink (ruta);
}

private class Rapidos : Gtk.Window {
    private const int ANCHO = 360;
    private const int HUECO = 12;
    private const int SOMBRA = 16;

    private Button wifi;
    private Button redes;
    private Button avion;
    private Button no_molestar;
    private Button mute;
    private Image icono_wifi;
    private Image icono_mute;
    private Scale barra;
    private Label nombre_wifi;
    private Label dato;

    private bool wifi_on;
    private bool modo_avion;
    private bool dnd;
    private bool silencio;
    private bool sin_salida = true;
    private bool actualizando;
    private int64 oculto_en;

    private Queue<Accion> acciones = new Queue<Accion> ();
    private bool ocupado;
    private bool leer_pendiente;
    private uint volumen_pendiente;
    private uint refresco_pendiente;
    private uint revision_audio;

    public Rapidos () {
        Object (title: "Ajustes rápidos", decorated: false, skip_taskbar_hint: true,
                skip_pager_hint: true, resizable: false, type_hint: Gdk.WindowTypeHint.DIALOG);
        name = "rapidos";
        set_keep_above (true);
        var visual = get_screen ().get_rgba_visual ();
        if (visual != null)
            set_visual (visual);
        set_app_paintable (true);

        var marco = new Box (Orientation.VERTICAL, 0);
        marco.name = "marco";
        marco.set_size_request (ANCHO, -1);
        add (marco);
        var cuerpo = new Box (Orientation.VERTICAL, 24);
        cuerpo.name = "cuerpo";
        marco.pack_start (cuerpo, true, true, 0);

        var rejilla = new Grid ();
        rejilla.column_spacing = 12;
        rejilla.column_homogeneous = true;
        cuerpo.pack_start (rejilla, false, false, 0);

        var grupo_wifi = new Box (Orientation.HORIZONTAL, 0);
        icono_wifi = imagen ("network-wireless-signal-excellent-symbolic");
        wifi = boton (icono_wifi, "tile", () => encolar (TipoAccion.WIFI));
        wifi.get_style_context ().add_class ("izq");
        redes = boton (imagen ("go-next-symbolic"), "tile", () => lanzar ("nm-connection-editor"));
        redes.get_style_context ().add_class ("der");
        redes.tooltip_text = "Administrar conexiones";
        grupo_wifi.pack_start (wifi, true, true, 0);
        grupo_wifi.pack_start (redes, false, false, 0);
        nombre_wifi = nombre ("Wi-Fi");
        rejilla.attach (grupo_wifi, 0, 0);
        rejilla.attach (nombre_wifi, 0, 1);

        avion = boton (imagen ("airplane-mode-symbolic"), "tile", () => encolar (TipoAccion.AVION));
        no_molestar = boton (imagen ("notifications-disabled-symbolic"), "tile",
                             () => encolar (TipoAccion.NO_MOLESTAR));
        rejilla.attach (avion, 1, 0);
        rejilla.attach (nombre ("Modo avión"), 1, 1);
        rejilla.attach (no_molestar, 2, 0);
        rejilla.attach (nombre ("No molestar"), 2, 1);

        var fila = new Box (Orientation.HORIZONTAL, 4);
        icono_mute = imagen ("audio-volume-high-symbolic");
        mute = boton (icono_mute, "icono", alternar_silencio);
        mute.tooltip_text = "Silenciar";
        fila.pack_start (mute, false, false, 0);
        barra = new Scale.with_range (Orientation.HORIZONTAL, 0, 100, 1);
        barra.draw_value = false;
        barra.value_changed.connect (cambiar_volumen);
        fila.pack_start (barra, true, true, 0);
        var sonido = boton (imagen ("go-next-symbolic"), "icono", () => lanzar ("pavucontrol"));
        sonido.tooltip_text = "Más opciones de sonido";
        fila.pack_start (sonido, false, false, 0);
        cuerpo.pack_start (fila, false, false, 0);

        var pie = new Box (Orientation.HORIZONTAL, 4);
        pie.name = "pie";
        dato = new Label (" ");
        dato.xalign = 0;
        dato.get_style_context ().add_class ("dato");
        pie.pack_start (dato, true, true, 0);
        var ajustes = boton (imagen ("emblem-system-symbolic"), "icono",
                             () => lanzar ("xfce4-settings-manager"));
        ajustes.tooltip_text = "Todas las configuraciones";
        pie.pack_end (ajustes, false, false, 0);
        marco.pack_start (pie, false, false, 0);

        wifi.sensitive = avion.sensitive = no_molestar.sensitive = false;
        barra.sensitive = mute.sensitive = false;
        focus_out_event.connect (() => {
            ocultar ();
            return Gdk.EVENT_PROPAGATE;
        });
        key_press_event.connect ((evento) => {
            if (evento.keyval != Gdk.Key.Escape)
                return Gdk.EVENT_PROPAGATE;
            ocultar ();
            return Gdk.EVENT_STOP;
        });
        delete_event.connect (() => {
            ocultar ();
            return Gdk.EVENT_STOP;
        });
    }

    private static Image imagen (string icono) {
        var widget = new Image.from_icon_name (icono, IconSize.MENU);
        widget.pixel_size = 16;
        return widget;
    }

    private static Button boton (Image icono, string clase, owned SourceFuncNoReturn accion) {
        var widget = new Button ();
        widget.get_style_context ().add_class (clase);
        widget.add (icono);
        widget.clicked.connect (() => accion ());
        return widget;
    }

    private delegate void SourceFuncNoReturn ();

    private static Label nombre (string texto) {
        var widget = new Label (texto);
        widget.get_style_context ().add_class ("nombre");
        widget.ellipsize = Pango.EllipsizeMode.END;
        widget.max_width_chars = 12;
        return widget;
    }

    private static void activo (Button boton, bool valor) {
        var contexto = boton.get_style_context ();
        if (valor)
            contexto.add_class ("activo");
        else
            contexto.remove_class ("activo");
    }

    private async void leer_estado () {
        uint revision = revision_audio;
        var radios = ((yield ejecutar ({ "nmcli", "-t", "radio", "all" })) ?? "").strip ().split (":");
        string dispositivos = (yield ejecutar ({ "nmcli", "-t", "-e", "no", "-f", "TYPE,STATE,CONNECTION", "dev" })) ?? "";
        string notific = (yield ejecutar ({ "xfconf-query", "-c", "xfce4-notifyd", "-p", "/do-not-disturb" })) ?? "";
        string audio = (yield ejecutar ({ "wpctl", "get-volume", SALIDA_AUDIO })) ?? "";
        string nodo = audio == "" ? "" : ((yield ejecutar ({ "wpctl", "inspect", SALIDA_AUDIO })) ?? "");

        string red = "";
        foreach (string linea in dispositivos.split ("\n")) {
            string[] campos = linea.split (":", 3);
            if (campos.length == 3 && campos[1] == "connected" && campos[0] in new string[] { "wifi", "ethernet" }) {
                red = campos[2];
                break;
            }
        }
        wifi_on = radios.length == 4 && radios[1] == "enabled";
        modo_avion = radios.length == 4 && radios[1] == "disabled" && radios[3] == "disabled";
        dnd = notific.strip () == "true";
        activo (wifi, wifi_on);
        activo (redes, wifi_on);
        activo (avion, modo_avion);
        activo (no_molestar, dnd);
        icono_wifi.set_from_icon_name (wifi_on ? "network-wireless-signal-excellent-symbolic"
                                             : "network-wireless-offline-symbolic", IconSize.MENU);
        nombre_wifi.label = wifi_on ? (red != "" ? red : "Wi-Fi") : "Desactivado";
        wifi.sensitive = avion.sensitive = no_molestar.sensitive = true;

        if (revision != revision_audio || volumen_pendiente != 0)
            return;

        var campos_audio = audio.strip ().split (" ");
        double volumen = 0;
        bool valido = campos_audio.length >= 2 && double.try_parse (campos_audio[1], out volumen)
                      && volumen.is_finite () && volumen >= 0 && volumen <= int.MAX / 100.0;
        sin_salida = !valido || "node.name = \"auto_null\"" in nodo;
        silencio = "[MUTED]" in audio;
        int nivel = valido ? (int) Math.rint (volumen * 100) : 0;
        barra.sensitive = mute.sensitive = !sin_salida;
        actualizando = true;
        barra.set_value (nivel);
        actualizando = false;
        mostrar_volumen (nivel);
    }

    private void mostrar_volumen (int nivel) {
        icono_mute.set_from_icon_name (silencio || sin_salida ? "audio-volume-muted-symbolic"
                                                           : "audio-volume-high-symbolic", IconSize.MENU);
        dato.label = sin_salida ? "No se detecta ninguna salida de audio"
                               : "Volumen %d %%%s".printf (nivel, silencio ? " (silenciado)" : "");
    }

    private void encolar (TipoAccion tipo, int nivel = 0) {
        var ultima = acciones.peek_tail ();
        if (tipo == TipoAccion.VOLUMEN && ultima != null && ultima.tipo == TipoAccion.VOLUMEN)
            ultima.nivel = nivel;
        else
            acciones.push_tail (new Accion (tipo, nivel));
        procesar.begin ();
    }

    private async void procesar () {
        if (ocupado)
            return;
        ocupado = true;
        while (leer_pendiente || !acciones.is_empty ()) {
            var accion = acciones.pop_head ();
            if (accion == null) {
                leer_pendiente = false;
                yield leer_estado ();
                continue;
            }
            switch (accion.tipo) {
                case TipoAccion.WIFI:
                    var radio = yield ejecutar ({ "nmcli", "radio", "wifi" });
                    if (radio != null)
                        yield ejecutar ({ "nmcli", "radio", "wifi", radio.strip () == "enabled" ? "off" : "on" });
                    break;
                case TipoAccion.AVION:
                    if ((yield ejecutar ({ "nmcli", "radio", "all", modo_avion ? "on" : "off" })) != null) {
                        wifi_on = modo_avion;
                        modo_avion = !modo_avion;
                    }
                    break;
                case TipoAccion.NO_MOLESTAR:
                    if ((yield ejecutar ({ "xfconf-query", "-c", "xfce4-notifyd", "-p", "/do-not-disturb",
                                           "-n", "-t", "bool", "-s", dnd ? "false" : "true" })) != null)
                        dnd = !dnd;
                    break;
                case TipoAccion.SILENCIO:
                    if ((yield ejecutar ({ "wpctl", "set-mute", SALIDA_AUDIO, "toggle" })) != null)
                        silencio = !silencio;
                    programar_refresco ();
                    break;
                case TipoAccion.VOLUMEN:
                    yield aplicar_volumen (accion.nivel);
                    continue;
            }
            leer_pendiente = true;
        }
        ocupado = false;
    }

    public async void preparar_audio () {
        // Al entrar en la sesión, WirePlumber puede tardar en crear la salida.
        for (int intento = 0; intento < 20; intento++) {
            if ((yield volumen_actual ()) >= 0) {
                yield activar_salida ();
                programar_refresco ();
                return;
            }
            Timeout.add_seconds (1, preparar_audio.callback);
            yield;
        }
    }

    private async void aplicar_volumen (int nivel) {
        if ((yield ejecutar ({ "wpctl", "set-volume", SALIDA_AUDIO, "%d%%".printf (nivel) })) == null) {
            leer_pendiente = true;
            return;
        }
        double volumen = yield volumen_actual ();
        if (volumen >= 0 && (volumen * 100 - nivel).abs () > 1)
            yield activar_salida ();
        if (silencio && nivel > 0) {
            if ((yield ejecutar ({ "wpctl", "set-mute", SALIDA_AUDIO, "0" })) != null)
                silencio = false;
            else
                leer_pendiente = true;
        }
        mostrar_volumen ((int) barra.get_value ());
        programar_refresco ();
    }

    private void cambiar_volumen () {
        if (actualizando || sin_salida)
            return;
        revision_audio++;
        dato.label = "Volumen %d %%".printf ((int) barra.get_value ());
        if (volumen_pendiente == 0)
            volumen_pendiente = Timeout.add (40, () => {
                volumen_pendiente = 0;
                encolar (TipoAccion.VOLUMEN, (int) barra.get_value ());
                return Source.REMOVE;
            });
    }

    private void alternar_silencio () {
        if (volumen_pendiente != 0) {
            Source.remove (volumen_pendiente);
            volumen_pendiente = 0;
            encolar (TipoAccion.VOLUMEN, (int) barra.get_value ());
        }
        revision_audio++;
        encolar (TipoAccion.SILENCIO);
    }

    private void programar_refresco () {
        if (refresco_pendiente != 0)
            Source.remove (refresco_pendiente);
        refresco_pendiente = Timeout.add (250, () => {
            refresco_pendiente = 0;
            iniciar ({ "xfce4-panel", REFRESCAR });
            return Source.REMOVE;
        });
    }

    private static void iniciar (string[] comando) {
        try {
            Win11Gio.crear (comando, SubprocessFlags.NONE);
        } catch (Error e) {
            warning ("%s", e.message);
        }
    }

    private void lanzar (string comando) {
        ocultar ();
        iniciar ({ comando });
    }

    public bool mostrar () {
        show_all ();
        var pantalla = get_display ();
        var monitor = pantalla.get_primary_monitor () ?? pantalla.get_monitor (0);
        if (monitor != null) {
            var area = monitor.get_workarea ();
            int ancho, alto;
            get_size (out ancho, out alto);
            move (area.x + area.width - HUECO - ancho + SOMBRA,
                  area.y + area.height - HUECO - alto + SOMBRA);
        }
        var ventana = get_window ();
        if (ventana is Gdk.X11.Window)
            present_with_time (Gdk.X11.get_server_time ((Gdk.X11.Window) ventana));
        else
            present ();
        leer_pendiente = true;
        procesar.begin ();
        return Source.REMOVE;
    }

    private void ocultar () {
        if (visible) {
            oculto_en = get_monotonic_time ();
            hide ();
        }
    }

    public bool alternar () {
        if (visible)
            ocultar ();
        else if (get_monotonic_time () - oculto_en > 350000)
            mostrar ();
        return Source.CONTINUE;
    }
}

private int main (string[] argumentos) {
    if (!Gtk.init_check (ref argumentos))
        return 1;
    var proveedor = new CssProvider ();
    try {
        proveedor.load_from_data (CSS);
    } catch (Error e) {
        printerr ("%s\n", e.message);
        return 1;
    }
    var pantalla = Gdk.Screen.get_default ();
    if (pantalla == null)
        return 1;
    StyleContext.add_provider_for_screen (pantalla, proveedor, STYLE_PROVIDER_PRIORITY_APPLICATION);
    var rapidos = new Rapidos ();
    Unix.signal_add (Posix.Signal.USR1, rapidos.alternar);
    rapidos.preparar_audio.begin ();
    if (Environment.get_variable ("WIN11_INICIO_OCULTO") != "1")
        Idle.add (rapidos.mostrar);
    Gtk.main ();
    return 0;
}
