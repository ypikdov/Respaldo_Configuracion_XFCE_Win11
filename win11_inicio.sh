#!/usr/bin/env sh
# Abre o cierra el menú Inicio (o el panel indicado). Si no está residente, lo arranca.
# Uso: win11_inicio.sh            -> menú Inicio
#      win11_inicio.sh rapidos    -> ajustes rápidos
dir="$HOME/.local/share/xfce-win11"
case "${1:-}" in
    quick-links|[1-9])
        exec gdbus call --session --dest org.xfce.Win11Bar --object-path /org/xfce/Win11Bar \
            --method org.xfce.Win11Bar.Shortcut "$1" >/dev/null
        ;;
esac
script="win11_inicio.py"
[ "${1:-}" = "rapidos" ] && script="win11_ajustes_rapidos.py"
pkill -USR1 -u "$(id -u)" -f "$dir/$script" 2>/dev/null && exit 0
exec python3 -B "$dir/win11_sesion.py" python3 -B "$dir/$script"
