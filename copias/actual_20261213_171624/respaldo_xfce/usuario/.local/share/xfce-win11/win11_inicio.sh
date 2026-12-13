#!/usr/bin/env sh
# Abre o cierra el menú Inicio (o el panel indicado). Si no está residente, lo arranca.
# Uso: win11_inicio.sh            -> menú Inicio
#      win11_inicio.sh rapidos    -> ajustes rápidos
dir="$HOME/.local/share/xfce-win11"
script="win11_inicio.py"
[ "${1:-}" = "rapidos" ] && script="win11_ajustes_rapidos.py"
pkill -USR1 -u "$(id -u)" -f "$dir/$script" 2>/dev/null && exit 0
exec python3 -B "$dir/$script"
