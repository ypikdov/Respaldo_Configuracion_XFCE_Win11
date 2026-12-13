#!/usr/bin/env bash
# Optimización del sistema para este equipo (disco duro mecánico de 5400 rpm, 13 GB de RAM).
# Ejecutar con:  sudo bash optimizar_sistema.sh
# Deshacer con:  sudo bash optimizar_sistema.sh --revertir
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Ejecuta con sudo: sudo bash $0"; exit 1; }

SYSCTL=/etc/sysctl.d/99-win11-rendimiento.conf
UDEV=/etc/udev/rules.d/60-win11-disco-bfq.rules
# Servicios que este equipo no usa (Samba se deja intacto a petición del usuario):
# módem 3G/4G, impresoras de red automáticas
# y la espera de red al arrancar (retrasa el inicio unos 6 s).
SERVICIOS="ModemManager cups-browsed NetworkManager-wait-online"

if [ "${1:-}" = "--revertir" ]; then
    rm -f "$SYSCTL" "$UDEV"
    sysctl --system >/dev/null
    udevadm control --reload && udevadm trigger --subsystem-match=block
    for s in $SERVICIOS; do systemctl enable "$s" 2>/dev/null || true; done
    systemctl start ModemManager cups-browsed 2>/dev/null || true
    echo "Revertido. (preload sigue instalado; quítalo con: apt remove preload)"
    exit 0
fi

# 1. Memoria: con 13 GB de RAM, usar menos la swap del disco lento
cat > "$SYSCTL" <<'EOF'
vm.swappiness = 10
vm.vfs_cache_pressure = 50
vm.dirty_background_ratio = 5
vm.dirty_ratio = 10
EOF
sysctl --system >/dev/null

# 2. Planificador BFQ: el escritorio responde mejor en discos mecánicos cuando hay mucha lectura/escritura
modprobe bfq 2>/dev/null || true
echo 'ACTION=="add|change", KERNEL=="sd[a-z]", ATTR{queue/rotational}=="1", ATTR{queue/scheduler}="bfq"' > "$UDEV"
udevadm control --reload && udevadm trigger --subsystem-match=block

# 3. Servicios innecesarios
for s in $SERVICIOS; do systemctl disable --now "$s" 2>/dev/null || true; done

# 4. preload: aprende qué apps abres y las precarga en RAM (abren más rápido en disco mecánico)
apt-get install -y preload

echo
echo "Listo. Planificador de disco: $(cat /sys/block/sda/queue/scheduler)"
echo "swappiness: $(cat /proc/sys/vm/swappiness)"
echo "Reinicia el equipo para notar el arranque más rápido."
