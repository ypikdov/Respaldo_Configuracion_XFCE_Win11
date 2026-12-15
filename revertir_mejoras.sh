#!/usr/bin/env bash
# Devuelve los valores que había antes de mejoras_win11.sh (respaldo en copias/antes_mejoras_20261213_162546)
set -euo pipefail
cd "$(dirname -- "${BASH_SOURCE[0]}")"
s() { xfconf-query -c "$1" -p "$2" -s "$3"; }
s xsettings /Gtk/FontName "Sans 10"
s xsettings /Xft/Antialias -1
s xsettings /Xft/Hinting -1
s xsettings /Xft/HintStyle hintnone
s xsettings /Xft/RGBA none
s xsettings /Gtk/CursorThemeName ""
s xsettings /Gtk/CursorThemeSize 0
s xfwm4 /general/title_font "Sans Bold 9"
s xfwm4 /general/title_alignment center
s xfwm4 /general/button_layout "O|HMC"
s xfwm4 /general/use_compositing false
s xfwm4 /general/show_popup_shadow false
s xfwm4 /general/shadow_opacity 50
s xfwm4 /general/shadow_delta_y -3
s xfwm4 /general/placement_ratio 20
while read -r f; do rm -f "$f"; done < iconos_agregados.txt 2>/dev/null || true
s xfce4-panel /plugins/plugin-8/digital-time-format "%l:%M %p"
s xfce4-panel /plugins/plugin-8/digital-date-format "%d/%m/%Y"
s xfce4-panel /plugins/plugin-8/digital-time-font "Sans 10"
s xfce4-panel /plugins/plugin-8/digital-date-font "Sans 9"
cp "copias/antes_mejoras_20261213_162546/gtk-3.0/panel-win11.css" "$HOME/.config/gtk-3.0/panel-win11.css"
cp "copias/antes_mejoras_20261213_162546/gtk-3.0/panel-win11.css" panel-win11.css
systemctl --user unmask localsearch-3.service 2>/dev/null || true
while read -r f; do rm -f "$f"; done < autostart_desactivados.txt 2>/dev/null || true
xfconf-query -c xfce4-panel -p /plugins/plugin-2/show-handle -r 2>/dev/null || true
for k in command-shutdown category-show-name; do xfconf-query -c xfce4-panel -p /plugins/plugin-19/$k -r 2>/dev/null || true; done
s xfce4-panel /plugins/plugin-19/confirm-session-command true
s xfce4-panel /plugins/plugin-19/position-categories-horizontal false
s xfce4-panel /plugins/plugin-19/menu-height 510
xfconf-query -c xfce4-panel -p /panels/panel-1/plugin-ids --force-array $(for i in 34 30 39 40 41 19 36 4 1 2 3 42 43 37 38 33 20 8 31; do echo -t int -s $i; done)
xfconf-query -c xfce4-panel -p /panels/panel-2/plugin-ids --force-array $(for i in 44 6 45; do echo -t int -s $i; done)
xfconf-query -c xfce4-panel -p /plugins/plugin-37/display-scale -r 2>/dev/null || true
xfconf-query -c xfce4-panel -p /plugins/plugin-46 -r 2>/dev/null || true
rm -f "$HOME/.config/xfce4/panel/genmon-46.rc" "$HOME/.config/xfce4/panel/genmon-47.rc" "$HOME/.config/xfce4/panel/genmon-48.rc"
for i in 47 48 49; do xfconf-query -c xfce4-panel -p /plugins/plugin-$i -r 2>/dev/null || true; done
rm -f "$HOME/.config/xfce4/panel/genmon-49.rc"
s xfce4-panel /panels/panel-2/size 48
xfconf-query -c xfce4-panel -p /panels/panel-2/icon-size -r 2>/dev/null || true
s xfce4-panel /plugins/plugin-6/icon-size 21
gsettings set org.gnome.nm-applet show-applet true
for k in XF86AudioRaiseVolume XF86AudioLowerVolume XF86AudioMute; do xfconf-query -c xfce4-keyboard-shortcuts -p /commands/custom/$k -r 2>/dev/null || true; done
cp copias/antes_bandeja3_170406/win11_bandeja.py "$HOME/.local/share/xfce-win11/win11_bandeja.py"
pkill -f win11_inicio.py 2>/dev/null || true
pkill -f win11_ajustes_rapidos.py 2>/dev/null || true
rm -f "$HOME/.config/autostart/xfce-win11-inicio.desktop" "$HOME/.config/autostart/xfce-win11-ajustes_rapidos.desktop"
sed -i "s|^Exec=.*|Exec=xfce4-popup-whiskermenu --center|" "$HOME"/.config/xfce4/panel/launcher-36/*.desktop
xfconf-query -c xfce4-keyboard-shortcuts -p '/commands/custom/<Primary>Escape' -s "xfce4-popup-whiskermenu --center"
pkill -u "$(id -u)" -f "xfce-win11/win11_tareas.py" 2>/dev/null || true
rm -f "$HOME/.local/share/applications/xfce4-taskmanager.desktop" "$HOME/.local/share/applications/win11-tareas.desktop" "$HOME/.local/share/xfce-win11/win11_tareas.py"
xfconf-query -c xfce4-keyboard-shortcuts -p '/commands/custom/<Primary><Shift>Escape' -s xfce4-taskmanager
cp copias/antes_tareas_183118/win11_barra.py "$HOME/.local/share/xfce-win11/win11_barra.py"
for k in /last-toolbar-items /misc-window-title-style /misc-date-style /misc-date-custom-style /misc-small-toolbar-icons; do xfconf-query -c thunar -p $k -r 2>/dev/null || true; done
xfconf-query -c thunar -p /last-menubar-visible -s true 2>/dev/null || true
sed -i '/explorador-win11.css/d' "$HOME/.config/gtk-3.0/gtk.css"; rm -f "$HOME/.config/gtk-3.0/explorador-win11.css"
cp copias/antes_explorador_183631/index.theme "$HOME/.local/share/icons/Win11/index.theme"; gtk-update-icon-cache -f "$HOME/.local/share/icons/Win11" >/dev/null 2>&1 || true
thunar -q 2>/dev/null || true
k=xfce4-keyboard-shortcuts
xfconf-query -c $k -p '/xfwm4/custom/<Super>Left' -r 2>/dev/null || true
xfconf-query -c $k -p '/xfwm4/custom/<Super>Right' -r 2>/dev/null || true
xfconf-query -c $k -p '/xfwm4/custom/<Super>KP_Left' -n -t string -s tile_left_key 2>/dev/null || true
xfconf-query -c $k -p '/xfwm4/custom/<Super>KP_Right' -n -t string -s tile_right_key 2>/dev/null || true
xfconf-query -c $k -p '/commands/custom/<Super>Left' -n -t string -s "/usr/bin/python3 -B $HOME/.local/share/xfce-win11/win11_ventanas.py left" 2>/dev/null || true
xfconf-query -c $k -p '/commands/custom/<Super>Right' -n -t string -s "/usr/bin/python3 -B $HOME/.local/share/xfce-win11/win11_ventanas.py right" 2>/dev/null || true
xfconf-query -c xfce4-keyboard-shortcuts -p '/commands/custom/<Super><Shift>s' -s "xfce4-screenshooter -r" 2>/dev/null || true
rm -f "$HOME/.local/share/xfce-win11/win11_captura.py"
cp copias/antes_terminal_185052/uca.xml "$HOME/.config/Thunar/uca.xml"; thunar -q 2>/dev/null || true
xfce4-panel -r
echo "Restaurado."
