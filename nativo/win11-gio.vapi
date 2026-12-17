// Vala 0.56 omite los calificadores const de argv en estos enlaces de GIO.
namespace Win11Gio {
    // GLib conserva la propiedad del vector; los consumidores solo lo leen.
    [CCode (cname = "(gchar **) g_get_system_config_dirs", cheader_filename = "glib.h",
            array_length = false, array_null_terminated = true)]
    public static unowned string[] directorios_configuracion ();

    [CCode (cname = "g_subprocess_newv", cheader_filename = "gio/gio.h")]
    public static GLib.Subprocess crear (
        [CCode (array_length = false, array_null_terminated = true, type = "const gchar * const *")] string[] args,
        GLib.SubprocessFlags flags) throws GLib.Error;

    [CCode (cname = "g_subprocess_launcher_spawnv", cheader_filename = "gio/gio.h")]
    public static GLib.Subprocess lanzar (GLib.SubprocessLauncher lanzador,
        [CCode (array_length = false, array_null_terminated = true, type = "const gchar * const *")] string[] args)
        throws GLib.Error;
}
