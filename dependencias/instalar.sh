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

# Android Studio se instala en la carpeta personal, donde lo busca el lanzador del perfil.
usuario=${SUDO_USER:-$(id -un)}
casa=$(getent passwd "$usuario" | cut -d: -f6)
estudio=$casa/.local/opt/android-studio

instalar_android_studio() {
    local suma direccion respuesta='' lanzador=$casa/.local/share/applications/android-studio.desktop
    if [ -x "$estudio/bin/studio" ]; then
        return
    fi
    if [ "$usuario" = root ]; then
        echo "Android Studio: ejecuta el instalador con sudo desde tu cuenta para instalarlo."
        return
    fi
    if [ -e "$estudio" ]; then
        fallar "Ya existe $estudio, pero no contiene Android Studio. Revísalo antes de continuar."
    fi
    echo "Android Studio descarga 1,6 GB y ocupa 3,6 GB. Google exige aceptar sus términos:"
    echo "https://developer.android.com/studio"
    read -r -p "Escribe «acepto» para instalarlo: " respuesta || true
    if [ "$respuesta" != acepto ]; then
        echo "Android Studio no se instaló."
        return
    fi
    read -r suma direccion < <(leer android-studio.txt)
    curl -fL --retry 3 -o "$temporal/android-studio.tar.gz" "$direccion" ||
        fallar "No se pudo descargar Android Studio. Consulta https://developer.android.com/studio"
    echo "$suma  $temporal/android-studio.tar.gz" | sha256sum -c - ||
        fallar "La descarga de Android Studio no coincide con su suma. No se instaló."
    chmod 644 "$temporal/android-studio.tar.gz"
    # shellcheck disable=SC2016
    runuser -u "$usuario" -- sh -euc '
        mkdir -p "$1" "$(dirname "$4")"
        etapa=$(mktemp -d "$1/.android-studio-XXXXXX")
        trap "rm -rf \"$etapa\"" EXIT
        tar --no-same-owner -xzf "$2" -C "$etapa"
        mv "$etapa/android-studio" "$3"
        [ -e "$4" ] || printf "%s\n" "[Desktop Entry]" "Version=1.0" "Type=Application" \
            "Name=Android Studio" "Exec=env ANDROID_HOME=$5/Android/Sdk $3/bin/studio" \
            "TryExec=$3/bin/studio" "Icon=$3/bin/studio.svg" "Terminal=false" "StartupNotify=true" \
            "StartupWMClass=jetbrains-studio" "Categories=Development;IDE;" \
            "Comment=Entorno de desarrollo para aplicaciones Android" > "$4"
    ' sh "$(dirname "$estudio")" "$temporal/android-studio.tar.gz" "$estudio" "$lanzador" "$casa"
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
    if [ "$perfil" = 0 ] && [ ! -x "$estudio/bin/studio" ]; then
        faltan+=(android-studio)
    fi
    echo "Paquetes en las listas: $((${#paquetes[@]} + ${#externos[@]} + ${#descargas[@]}))"
    echo "Faltan ${#faltan[@]}: ${faltan[*]:-ninguno}"
    exit 0
fi

[ "$(id -u)" = 0 ] || fallar "Ejecuta este instalador con sudo. Puedes consultar el plan con --simular."
export DEBIAN_FRONTEND=noninteractive

apt-get update
apt-get install -y ca-certificates curl "${paquetes[@]}"

if [ "$perfil" = 0 ]; then
    for clave in "$carpeta"/fuentes/*.gpg; do
        destino=/usr/share/keyrings/$(basename "$clave")
        [ -e "$destino" ] || install -m 644 "$clave" "$destino"
    done
    for fuente in "$carpeta"/fuentes/*.sources; do
        destino=/etc/apt/sources.list.d/$(basename "$fuente")
        [ -e "$destino" ] || install -m 644 "$fuente" "$destino"
    done
    apt-get update
    apt-get install -y "${externos[@]}"

    temporal=$(mktemp -d -p /var/tmp)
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
    instalar_android_studio
fi

echo "Instalación terminada. Consulta también dependencias/LEEME.md."
