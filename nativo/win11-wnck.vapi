// La VAPI de libwnck de Vala 0.56 no incluye WnckHandle.
namespace Wnck {
    [CCode (cname = "WnckHandle", cheader_filename = "libwnck/libwnck.h", type_id = "wnck_handle_get_type ()")]
    public class Handle : GLib.Object {
        [CCode (has_construct_function = false)]
        public Handle (Wnck.ClientType client_type);
        public unowned Wnck.Screen? get_default_screen ();
        public unowned Wnck.Window? get_window (ulong xid);
    }
}
