#!/bin/bash
# Instala las dependencias del perfil y los programas del equipo en Debian 13.
set -euo pipefail

carpeta=$(cd -- "$(dirname -- "$0")" && pwd)
simular=0
perfil=0

ayuda() {
    cat <<'FIN'
Uso: sudo dependencias/instalar.sh [--simular] [--solo-perfil]

  --simular      Muestra lo que se instalaría, sin sudo y sin cambios
  --solo-perfil  Instala solo lo que necesita el perfil de XFCE
FIN
}

fallar() {
    echo "$*" >&2
    exit 1
}

for opcion in "$@"; do
    case $opcion in
        --simular) simular=1 ;;
        --solo-perfil) perfil=1 ;;
        -h|--help) ayuda; exit 0 ;;
        *) ayuda >&2; fallar "Opción desconocida: $opcion" ;;
    esac
done

leer() {
    sed -e 's/#.*//' -e '/^[[:space:]]*$/d' "$carpeta/$1"
}

instalado() {
    [ "$(dpkg-query -W -f '${db:Status-Status}' "$1" 2>/dev/null)" = installed ]
}

# shellcheck disable=SC1091
. /etc/os-release
[ "${ID:-}" = debian ] && [ "${VERSION_CODENAME:-}" = trixie ] ||
    fallar "Este instalador está preparado para Debian 13 (trixie)."
[ "$(dpkg --print-architecture)" = amd64 ] || fallar "Este instalador requiere un equipo amd64."

mapfile -t paquetes < <(leer perfil.txt; [ "$perfil" = 1 ] || leer programas.txt)
externos=()
descargas=()
if [ "$perfil" = 0 ]; then
    mapfile -t externos < <(leer externos.txt)
    mapfile -t descargas < <(leer descargas.txt)
fi

if [ "$simular" = 1 ]; then
    faltan=()
    for paquete in "${paquetes[@]}" "${externos[@]}"; do
        instalado "$paquete" || faltan+=("$paquete")
    done
    for linea in "${descargas[@]}"; do
        instalado "${linea%% *}" || faltan+=("${linea%% *}")
    done
    echo "Paquetes en las listas: $((${#paquetes[@]} + ${#externos[@]} + ${#descargas[@]}))"
    echo "Faltan ${#faltan[@]}: ${faltan[*]:-ninguno}"
    exit 0
fi

[ "$(id -u)" = 0 ] || fallar "Ejecuta este instalador con sudo. Puedes consultar el plan con --simular."
export DEBIAN_FRONTEND=noninteractive

apt-get update
apt-get install -y ca-certificates curl "${paquetes[@]}"

if [ "$perfil" = 0 ]; then
    for clave in "$carpeta"/fuentes/*.gpg "$carpeta"/fuentes/*.asc; do
        destino=/usr/share/keyrings/$(basename "$clave")
        [ -e "$destino" ] || install -m 644 "$clave" "$destino"
    done
    for fuente in "$carpeta"/fuentes/*.sources "$carpeta"/fuentes/*.list; do
        destino=/etc/apt/sources.list.d/$(basename "$fuente")
        [ -e "$destino" ] || install -m 644 "$fuente" "$destino"
    done
    apt-get update
    apt-get install -y "${externos[@]}"

    temporal=$(mktemp -d)
    trap 'rm -rf "$temporal"' EXIT
    chmod 755 "$temporal"
    for linea in "${descargas[@]}"; do
        read -r nombre suma direccion <<<"$linea"
        if instalado "$nombre"; then
            continue
        fi
        curl -fL --retry 3 -o "$temporal/$nombre.deb" "$direccion"
        echo "$suma  $temporal/$nombre.deb" | sha256sum -c - ||
            fallar "La descarga de $nombre no coincide con su suma. No se instaló."
        apt-get install -y "$temporal/$nombre.deb"
    done
fi

echo "Instalación terminada. Los programas que se instalan a mano están en dependencias/LEEME.md."
