#!/usr/bin/env bash
set -euo pipefail

if (( EUID != 0 )); then
    printf '%s\n' 'Ejecuta este script con sudo desde una terminal local.' >&2
    exit 1
fi

units=(apt-daily.service apt-daily-upgrade.service)
override_name=90-prioridad-disco.conf
configuration=$'[Service]\nIOSchedulingClass=best-effort\nIOSchedulingPriority=7'

for unit in "${units[@]}"; do
    target="/etc/systemd/system/$unit.d/$override_name"
    if [[ -e "$target" || -L "$target" ]]; then
        if [[ -L "$target" ]] || ! cmp -s "$target" <(printf '%s\n' "$configuration"); then
            printf 'Ya existe una configuración distinta en %s.\n' "$target" >&2
            exit 1
        fi
    fi
done

for unit in "${units[@]}"; do
    target="/etc/systemd/system/$unit.d/$override_name"
    if [[ ! -e "$target" ]]; then
        printf '%s\n' "$configuration" | install -D -m 0644 /dev/stdin "$target"
    fi
done

systemctl daemon-reload
for unit in "${units[@]}"; do
    test "$(systemctl show "$unit" --property=IOSchedulingPriority --value)" = 7
done
systemctl show "${units[@]}" -p Id -p IOSchedulingClass -p IOSchedulingPriority
systemctl list-timers --no-pager apt-daily.timer apt-daily-upgrade.timer
