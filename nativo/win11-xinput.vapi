namespace EntradaX {
    [CCode (cname = "XIEventMask", cheader_filename = "X11/extensions/XInput2.h", has_type_id = false)]
    public struct MascaraXInput {
        public int deviceid;
        public int mask_len;
        public uint8* mask;
    }

    [CCode (cname = "XIRawEvent", cheader_filename = "X11/extensions/XInput2.h", has_type_id = false)]
    public struct EventoXInput {
        public int detail;
    }

    [CCode (cname = "XIQueryVersion", cheader_filename = "X11/extensions/XInput2.h")]
    public static int version_xinput (X.Display display, ref int major, ref int minor);
    [CCode (cname = "XISelectEvents", cheader_filename = "X11/extensions/XInput2.h")]
    public static int seleccionar_xinput (X.Display display, X.Window raiz, ref MascaraXInput mascara, int cantidad);
}
