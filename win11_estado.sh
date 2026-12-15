#!/usr/bin/env bash
# Grupo de iconos red + volumen para la barra (complemento Genmon), al estilo Windows 11.
# Solo vuelve a dibujar la imagen cuando cambia el estado.
dir="$HOME/.local/share/xfce-win11"
if [[ ${1:-} == --audio ]]; then
    shift
    wpctl "$@" && xfce4-panel --plugin-event=genmon-46:refresh:bool:true
    exit $?
fi
cache="${XDG_RUNTIME_DIR:-/tmp}/win11-estado"
mkdir -p "$cache"

# Red
red="network-offline-symbolic"; texto_red="Sin conexión"
while IFS=: read -r tipo estado nombre; do
    [ "$estado" = "connected" ] || continue
    if [ "$tipo" = "wifi" ]; then
        senal=$(nmcli -t -f IN-USE,SIGNAL dev wifi list --rescan no 2>/dev/null | awk -F: '$1=="*"{print $2; exit}')
        senal=${senal:-0}
        if   [ "$senal" -ge 75 ]; then red="network-wireless-signal-excellent-symbolic"
        elif [ "$senal" -ge 50 ]; then red="network-wireless-signal-good-symbolic"
        elif [ "$senal" -ge 25 ]; then red="network-wireless-signal-ok-symbolic"
        else red="network-wireless-signal-weak-symbolic"; fi
        texto_red="$nombre ($senal%)"
        break
    elif [ "$tipo" = "ethernet" ]; then
        red="network-wired-symbolic"; texto_red="Ethernet: $nombre"; break
    fi
done < <(nmcli -t -f TYPE,STATE,CONNECTION dev 2>/dev/null)

# Volumen
v=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null)
pct=$(LC_ALL=C awk '{printf "%d", $2*100}' <<<"$v")
if [[ "$v" == *MUTED* ]] || [ "${pct:-0}" -eq 0 ]; then vol="audio-volume-muted-symbolic"; texto_vol="Silenciado"
elif [ "$pct" -ge 66 ]; then vol="audio-volume-high-symbolic"; texto_vol="Volumen: $pct%"
elif [ "$pct" -ge 33 ]; then vol="audio-volume-medium-symbolic"; texto_vol="Volumen: $pct%"
else vol="audio-volume-low-symbolic"; texto_vol="Volumen: $pct%"; fi

img="$cache/$red+$vol.png"
[ -s "$img" ] || python3 -B "$dir/win11_estado_icono.py" "$img" "$red" "$vol"

echo "<img>$img</img>"
echo "<click>$dir/win11_inicio.sh rapidos</click>"
echo "<tool>$texto_red
$texto_vol</tool>"
