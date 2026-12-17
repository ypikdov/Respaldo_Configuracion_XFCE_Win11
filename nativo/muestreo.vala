namespace Win11Tareas {

internal string leer (string archivo) {
    try {
        string texto;
        FileUtils.get_contents (archivo, out texto);
        return texto.make_valid ();
    } catch (FileError e) {
        return "";
    }
}

internal string[] campos (string texto, int limite = 0) {
    string[] salida = {};
    if (limite > 0) {
        try {
            return new Regex ("[ \\t]+").split_full (texto.strip (), -1, 0, 0, limite);
        } catch (RegexError e) {
            return {};
        }
    }
    foreach (string palabra in texto.split_set (" \t\n\r")) {
        if (palabra != "")
            salida += palabra;
    }
    return salida;
}

internal class Proceso {
    public int pid;
    public int padre;
    public string nombre;
    public string usuario;
    public string cmd;
    public string ejecutable;
    public string estado;
    public bool propio;
    public int hilos;
    public uint64 inicio;
    public uint64 cpu_total;
    public uint64 disco_total;
    public bool io_disponible;
    public double cpu;
    public double disco;
    public uint64 memoria;

    public static string[] estadisticas (string base_proc, out string nombre) {
        string texto = leer (base_proc + "/stat");
        int abre = texto.index_of_char ('(');
        int cierra = texto.last_index_of_char (')');
        nombre = "?";
        if (abre < 0 || cierra <= abre || cierra + 1 >= texto.length)
            return {};
        nombre = texto.substring (abre + 1, cierra - abre - 1);
        return campos (texto.substring (cierra + 1));
    }

    public bool sigue_activo () {
        string nombre;
        var cifras = estadisticas ("/proc/%d".printf (pid), out nombre);
        return cifras.length > 19 && uint64.parse (cifras[19]) == inicio;
    }
}

internal class Historial {
    public double[] valores = new double[60];

    public void muestra (double valor) {
        for (int i = 0; i < valores.length - 1; i++)
            valores[i] = valores[i + 1];
        valores[valores.length - 1] = valor;
    }
}

internal class Red {
    public uint64 enviados;
    public uint64 recibidos;
    public double envio;
    public double recepcion;
}

internal class Muestra {
    public HashTable<int, Proceso> procesos = new HashTable<int, Proceso> (direct_hash, direct_equal);
    public GenericArray<Proceso> lista = new GenericArray<Proceso> ();
    public HashTable<string, Red> redes = new HashTable<string, Red> (str_hash, str_equal);
    private HashTable<uint, string> usuarios = new HashTable<uint, string> (direct_hash, direct_equal);
    private HashTable<string, Historial> graficas = new HashTable<string, Historial> (str_hash, str_equal);
    public uint64 mem_total;
    public uint64 mem_libre;
    public uint64 mem_cache;
    public uint64 mem_compartida;
    public uint64 swap_total;
    public uint64 swap_libre;
    public double cpu;
    public double disco_pct;
    public double lectura;
    public double escritura;
    public double mhz;
    public double velocidad_base;
    public int logicos;
    public int nucleos;
    public int sockets;
    public int hilos;
    public bool virtualizacion;
    public string modelo = "";
    public string disco_real = "";
    public string modelo_disco = "";
    public bool rotacional = true;
    public double tiempo_activo;
    private uint64 total_cpu;
    private uint64 idle_cpu;
    private uint64 readdisk;
    private uint64 writedisk;
    private uint64 busydisk;
    private int64 momento;
    private uint64 pagina;

    public Muestra () {
        pagina = (uint64) Posix.sysconf (Posix._SC_PAGESIZE);
        logicos = (int) get_num_processors ();
        string info = leer ("/proc/cpuinfo");
        var conjunto = new HashTable<string, bool> (str_hash, str_equal);
        var fisicos = new HashTable<string, bool> (str_hash, str_equal);
        foreach (string bloque in info.split ("\n\n")) {
            string fisico = "", nucleo = "";
            foreach (string linea in bloque.split ("\n")) {
                var par = linea.split (":", 2);
                if (par.length != 2)
                    continue;
                string clave = par[0].strip (), valor = par[1].strip ();
                switch (clave) {
                    case "model name": if (modelo == "") modelo = valor; break;
                    case "physical id": fisico = valor; break;
                    case "core id": nucleo = valor; break;
                    case "flags": virtualizacion |= "vmx" in valor.split (" ") || "svm" in valor.split (" "); break;
                }
            }
            if (fisico != "")
                fisicos.insert (fisico, true);
            if (nucleo != "")
                conjunto.insert (fisico + ":" + nucleo, true);
        }
        nucleos = conjunto.size () == 0 ? logicos : (int) conjunto.size ();
        sockets = int.max (1, (int) fisicos.size ());
        seleccionar_disco ();
        actualizar ();
    }

    private void seleccionar_disco () {
        try {
            Posix.Stat raiz;
            if (Posix.stat ("/", out raiz) == 0) {
                uint64 dev = raiz.st_dev;
                uint64 mayor = ((dev >> 8) & 0xfff) | ((dev >> 32) & 0xfffff000);
                uint64 menor = (dev & 0xff) | ((dev >> 12) & 0xffffff00);
                string enlace = ("/sys/dev/block/%" + uint64.FORMAT + ":%" + uint64.FORMAT).printf (mayor, menor);
                string? ruta = Posix.realpath (enlace);
                if (ruta != null) {
                    if (FileUtils.test (Path.build_filename (ruta, "partition"), FileTest.EXISTS))
                        ruta = Path.get_dirname (ruta);
                    disco_real = Path.get_basename (ruta);
                }
            }
            if (disco_real == "") {
                var dispositivos = Dir.open ("/sys/block");
                unowned string? n;
                while ((n = dispositivos.read_name ()) != null) {
                    if (!n.has_prefix ("loop") && !n.has_prefix ("ram") && !n.has_prefix ("zram")) {
                        disco_real = n;
                        break;
                    }
                }
            }
        } catch (FileError e) {
            return;
        }
        if (disco_real != "") {
            string raiz = "/sys/block/" + disco_real;
            modelo_disco = leer (raiz + "/device/model").strip ();
            rotacional = leer (raiz + "/queue/rotational").strip () != "0";
        }
    }

    private string usuario (uint uid) {
        if (!usuarios.contains (uid)) {
            unowned var cuenta = Posix.getpwuid (uid);
            usuarios.insert (uid, cuenta == null ? uid.to_string () : cuenta.pw_name);
        }
        return usuarios.lookup (uid);
    }

    private static uint64 delta (uint64 nuevo, uint64 viejo) {
        return nuevo >= viejo ? nuevo - viejo : 0;
    }

    private Proceso? leer_proceso (int pid, uint64 ticks, double intervalo) {
        string ruta = "/proc/%d".printf (pid);
        string nombre;
        string[] numeros = Proceso.estadisticas (ruta, out nombre);
        if (numeros.length <= 19)
            return null;
        var p = new Proceso ();
        p.pid = pid;
        p.nombre = nombre;
        p.padre = int.parse (numeros[1]);
        p.hilos = int.parse (numeros[17]);
        p.inicio = uint64.parse (numeros[19]);
        p.estado = numeros[0];
        p.cpu_total = uint64.parse (numeros[11]) + uint64.parse (numeros[12]);
        p.usuario = "";
        foreach (string linea in leer (ruta + "/status").split ("\n")) {
            if (linea.has_prefix ("Uid:")) {
                var cifras = campos (linea);
                if (cifras.length > 1) {
                    uint id = (uint) uint64.parse (cifras[1]);
                    p.usuario = usuario (id);
                    p.propio = id == Posix.getuid ();
                }
                break;
            }
        }
        try {
            uint8[] bytes;
            FileUtils.get_data (ruta + "/cmdline", out bytes);
            int primer_nulo = -1;
            for (int i = 0; i < bytes.length; i++) {
                if (bytes[i] == 0) {
                    if (primer_nulo < 0)
                        primer_nulo = i;
                    bytes[i] = 32;
                }
            }
            p.cmd = ((string) bytes).make_valid ().strip ();
            if (primer_nulo > 0)
                p.ejecutable = ((string) bytes).substring (0, primer_nulo).make_valid ();
        } catch (FileError e) {
            p.cmd = "";
        }
        p.ejecutable = p.ejecutable ?? "";
        var mem = campos (leer (ruta + "/statm"));
        if (mem.length >= 3)
            p.memoria = delta (uint64.parse (mem[1]), uint64.parse (mem[2])) * pagina;
        string io = leer (ruta + "/io");
        if (io != "") {
            foreach (string linea in io.split ("\n")) {
                if (linea.has_prefix ("read_bytes:") || linea.has_prefix ("write_bytes:"))
                    p.disco_total += uint64.parse (linea.split (":", 2)[1].strip ());
            }
            p.io_disponible = true;
        }
        var previo = procesos.lookup (pid);
        if (previo != null && previo.inicio == p.inicio) {
            if (ticks != 0)
                p.cpu = 100.0 * delta (p.cpu_total, previo.cpu_total) / ticks;
            if (p.io_disponible && previo.io_disponible)
                p.disco = delta (p.disco_total, previo.disco_total) / intervalo;
        }
        return p;
    }

    public Historial historial (string clave) {
        var historia = graficas.lookup (clave);
        if (historia == null) {
            historia = new Historial ();
            graficas.insert (clave, historia);
        }
        return historia;
    }

    public double mem_pct () {
        return mem_total == 0 ? 0 : (mem_total - mem_libre) * 100.0 / mem_total;
    }

    public void actualizar () {
        int64 ahora = get_monotonic_time ();
        double intervalo = double.max (0.2, (ahora - momento) / 1e6);
        momento = ahora;
        string agregado = leer ("/proc/stat").split ("\n", 2)[0];
        var cifras = campos (agregado);
        uint64 suma = 0, inactivo = 0;
        for (int i = 1; i < int.min (9, cifras.length); i++) {
            uint64 valor = uint64.parse (cifras[i]);
            suma += valor;
            if (i == 4 || i == 5)
                inactivo += valor;
        }
        uint64 ticks = delta (suma, total_cpu);
        cpu = ticks == 0 || total_cpu == 0 ? 0 : 100.0 * delta (ticks, delta (inactivo, idle_cpu)) / ticks;
        total_cpu = suma;
        idle_cpu = inactivo;
        var nueva = new HashTable<int, Proceso> (direct_hash, direct_equal);
        lista.length = 0;
        hilos = 0;
        try {
            var archivos = Dir.open ("/proc");
            unowned string? entrada;
            while ((entrada = archivos.read_name ()) != null) {
                int pid;
                if (!int.try_parse (entrada, out pid) || pid <= 0)
                    continue;
                var p = leer_proceso (pid, ticks, intervalo);
                if (p != null) {
                    nueva.insert (pid, p);
                    lista.add (p);
                    hilos += p.hilos;
                }
            }
        } catch (FileError e) {
            warning ("%s", e.message);
        }
        procesos = (owned) nueva;
        uint64 cache = 0, buffers = 0;
        foreach (string linea in leer ("/proc/meminfo").split ("\n")) {
            var par = campos (linea);
            if (par.length < 2)
                continue;
            uint64 n = uint64.parse (par[1]) * 1024;
            switch (par[0]) {
                case "MemTotal:": mem_total = n; break;
                case "MemAvailable:": mem_libre = n; break;
                case "Cached:": cache = n; break;
                case "Buffers:": buffers = n; break;
                case "Shmem:": mem_compartida = n; break;
                case "SwapTotal:": swap_total = n; break;
                case "SwapFree:": swap_libre = n; break;
            }
        }
        mem_cache = cache + buffers;
        string[] uptime = campos (leer ("/proc/uptime"));
        tiempo_activo = uptime.length > 0 ? double.parse (uptime[0]) : 0;
        string frecuencia = leer ("/sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq").strip ();
        mhz = double.parse (frecuencia) / 1000;
        if (mhz == 0) {
            foreach (string linea in leer ("/proc/cpuinfo").split ("\n")) {
                if (linea.has_prefix ("cpu MHz")) {
                    mhz = double.parse (linea.split (":", 2)[1].strip ());
                    break;
                }
            }
        }
        velocidad_base = double.parse (leer ("/sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq")) / 1000;
        if (disco_real != "") {
            var disco = campos (leer ("/sys/block/" + disco_real + "/stat"));
            if (disco.length >= 10) {
                uint64 r = uint64.parse (disco[2]), w = uint64.parse (disco[6]), b = uint64.parse (disco[9]);
                if (readdisk != 0 || writedisk != 0) {
                    lectura = delta (r, readdisk) * 512.0 / intervalo;
                    escritura = delta (w, writedisk) * 512.0 / intervalo;
                    disco_pct = double.min (100, delta (b, busydisk) / (10.0 * intervalo));
                }
                readdisk = r;
                writedisk = w;
                busydisk = b;
            }
        }
        var red_nueva = new HashTable<string, Red> (str_hash, str_equal);
        foreach (string linea in leer ("/proc/net/dev").split ("\n")) {
            var par = linea.split (":", 2);
            if (par.length != 2 || par[0].strip () == "lo")
                continue;
            var datos = campos (par[1]);
            if (datos.length < 9)
                continue;
            string nic = par[0].strip ();
            var red = new Red ();
            red.recibidos = uint64.parse (datos[0]);
            red.enviados = uint64.parse (datos[8]);
            var vieja = redes.lookup (nic);
            if (vieja != null) {
                red.envio = delta (red.enviados, vieja.enviados) / intervalo;
                red.recepcion = delta (red.recibidos, vieja.recibidos) / intervalo;
            }
            red_nueva.insert (nic, red);
            historial ("red:" + nic).muestra ((red.envio + red.recepcion) * 8);
        }
        redes = (owned) red_nueva;
        historial ("cpu").muestra (cpu);
        historial ("mem").muestra (mem_pct ());
        historial ("disco").muestra (disco_pct);
    }
}

}
