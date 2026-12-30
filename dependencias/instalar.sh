#!/bin/bash
# Instala las dependencias del perfil y los programas del equipo en Debian 13.
set -euo pipefail

carpeta=$(cd -- "$(dirname -- "$0")" && pwd)
simular=0
elegidos=()

ayuda() {
    cat <<'FIN'
Uso: sudo dependencias/instalar.sh [OPCIONES]

Sin opciones muestra un menú para elegir qué se instala.

  --todo                 Instala todos los grupos
  --elegir GRUPO,GRUPO   Instala solo los grupos indicados
  --solo-perfil          Equivale a --elegir escritorio
  --lista                Muestra los grupos disponibles
  --simular              Muestra lo que falta, sin sudo y sin cambios
FIN
}

fallar() {
    echo "$*" >&2
    exit 1
}

leer() {
    sed -e 's/#.*//' -e '/^[[:space:]]*$/d' "$carpeta/$1"
}

paquetes_de() {
    leer grupos.txt | awk -v grupo="[$1]" '/^\[/ { dentro = ($1 == grupo); next } dentro { print $1 }'
}

elegido() {
    [[ " ${elegidos[*]} " == *" $1 "* ]]
}

mapfile -t grupos < <(leer grupos.txt | sed -n 's/^\[\([a-z-]*\)\].*/\1/p')
mapfile -t nombres < <(leer grupos.txt | sed -n 's/^\[[a-z-]*\] *//p')

while [ $# -gt 0 ]; do
    case $1 in
        --simular) simular=1 ;;
        --todo) elegidos=("${grupos[@]}") ;;
        --solo-perfil) elegidos=(escritorio) ;;
        --elegir)
            [ -n "${2:-}" ] || fallar "Indica los grupos después de --elegir."
            IFS=, read -r -a elegidos <<<"$2"
            shift
            ;;
        --lista)
            for i in "${!grupos[@]}"; do
                printf '%-16s %s\n' "${grupos[i]}" "${nombres[i]}"
            done
            exit 0
            ;;
        -h|--help) ayuda; exit 0 ;;
        *) ayuda >&2; fallar "Opción desconocida: $1" ;;
    esac
    shift
done
for grupo in "${elegidos[@]}"; do
    [[ " ${grupos[*]} " == *" $grupo "* ]] || fallar "No existe el grupo «$grupo». Consulta --lista."
done

elegir_en_menu() {
    local opciones=() respuesta i
    if [ ! -t 0 ] || ! command -v whiptail >/dev/null; then
        fallar "No se puede mostrar el menú. Usa --todo o --elegir; --lista muestra los grupos."
    fi
    for i in "${!grupos[@]}"; do
        opciones+=("${grupos[i]}" "${nombres[i]}" ON)
    done
    respuesta=$(whiptail --title "Instalar programas" --separate-output --ok-button Instalar \
        --cancel-button Cancelar --checklist \
        "Marca con la barra espaciadora lo que quieres instalar. Tab pasa a los botones." \
        22 76 13 "${opciones[@]}" 3>&1 1>&2 2>&3) || fallar "Instalación cancelada. No se cambió nada."
    [ -n "$respuesta" ] || fallar "No elegiste ningún grupo. No se cambió nada."
    mapfile -t elegidos <<<"$respuesta"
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

if [ "$simular" = 1 ]; then
    [ "${#elegidos[@]}" -gt 0 ] || elegidos=("${grupos[@]}")
else
    [ "$(id -u)" = 0 ] || fallar "Ejecuta este instalador con sudo. Puedes consultar el plan con --simular."
    [ "${#elegidos[@]}" -gt 0 ] || elegir_en_menu
fi

paquetes=()
descargas=()
for grupo in "${elegidos[@]}"; do
    # El paquete de Visual Studio Code se instala después de añadir su repositorio.
    [ "$grupo" = vscode ] || mapfile -t -O "${#paquetes[@]}" paquetes < <(paquetes_de "$grupo")
    mapfile -t -O "${#descargas[@]}" descargas < <(leer descargas.txt | awk -v grupo="$grupo" '$1 == grupo')
done

if [ "$simular" = 1 ]; then
    faltan=()
    revisar=("${paquetes[@]}")
    if elegido vscode; then
        revisar+=(code)
    fi
    for linea in "${descargas[@]}"; do
        revisar+=("${linea%% *}")
    done
    for paquete in "${revisar[@]}"; do
        instalado "$paquete" || faltan+=("$paquete")
    done
    if elegido android-studio && [ ! -x "$estudio/bin/studio" ]; then
        faltan+=(android-studio)
    fi
    echo "Grupos: ${elegidos[*]}"
    echo "Faltan ${#faltan[@]}: ${faltan[*]:-ninguno}"
    exit 0
fi

export DEBIAN_FRONTEND=noninteractive
temporal=$(mktemp -d -p /var/tmp)
trap 'rm -rf "$temporal"' EXIT
chmod 755 "$temporal"

apt-get update
apt-get install -y ca-certificates curl "${paquetes[@]}"

if elegido vscode; then
    [ -e /usr/share/keyrings/microsoft.gpg ] ||
        install -m 644 "$carpeta/fuentes/microsoft.gpg" /usr/share/keyrings/microsoft.gpg
    [ -e /etc/apt/sources.list.d/vscode.sources ] ||
        install -m 644 "$carpeta/fuentes/vscode.sources" /etc/apt/sources.list.d/vscode.sources
    apt-get update
    apt-get install -y code
fi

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

if elegido android-studio; then
    instalar_android_studio
fi

echo "Instalación terminada. Consulta también dependencias/LEEME.md."
