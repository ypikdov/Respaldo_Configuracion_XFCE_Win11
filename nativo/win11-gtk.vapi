// Firmas de GTK 3 con los tipos devueltos o aceptados por su API C.
namespace Win11Gtk {
    [CCode (cname = "gtk_dialog_get_content_area", cheader_filename = "gtk/gtk.h")]
    public static unowned Gtk.Widget contenido (Gtk.Dialog dialogo);

    [CCode (cname = "gtk_menu_shell_append", cheader_filename = "gtk/gtk.h")]
    public static void agregar (Gtk.MenuShell menu, Gtk.Widget elemento);

    [CCode (cname = "gtk_menu_item_set_submenu", cheader_filename = "gtk/gtk.h")]
    public static void submenu (Gtk.MenuItem elemento, Gtk.Widget? menu);
}
