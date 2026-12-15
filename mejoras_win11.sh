#!/usr/bin/env bash
# Mejoras visuales sobre el perfil Win11 ya aplicado (se ejecuta dentro de la sesión XFCE).
# Para deshacer: bash revertir_mejoras.sh
set -euo pipefail
q() { xfconf-query -c "$1" -p "$2" -n -t "$3" -s "$4" 2>/dev/null || xfconf-query -c "$1" -p "$2" -s "$4"; }

# Fuentes: Inter (requiere fonts-inter) se parece a Segoe UI; suavizado como en Windows
q xsettings /Gtk/FontName string "Inter 9.5"
q xsettings /Xft/Antialias int 1
q xsettings /Xft/Hinting int 1
q xsettings /Xft/HintStyle string hintslight
q xsettings /Xft/RGBA string rgb
q xsettings /Gtk/CursorThemeName string Fluent-dark-cursors
q xsettings /Gtk/CursorThemeSize int 24

# Ventanas: título normal a la izquierda con icono, sombras suaves (compositor)
q xfwm4 /general/title_font string "Inter 9"
q xfwm4 /general/title_alignment string left
q xfwm4 /general/button_layout string "|HMC"
q xfwm4 /general/use_compositing bool true
q xfwm4 /general/show_frame_shadow bool true
q xfwm4 /general/show_popup_shadow bool true
q xfwm4 /general/shadow_opacity int 35
q xfwm4 /general/shadow_delta_y int 2
q xfwm4 /general/unredirect_overlays bool true
q xfwm4 /general/vblank_mode string auto
q xfwm4 /general/placement_ratio int 100
q xfwm4 /general/placement_mode string center

# Reloj: sin espacio inicial, fuente Lato
q xfce4-panel /plugins/plugin-8/digital-time-format string "%-I:%M %p"
q xfce4-panel /plugins/plugin-8/digital-date-format string "%-d/%m/%Y"
q xfce4-panel /plugins/plugin-8/digital-time-font string "Inter 9"
q xfce4-panel /plugins/plugin-8/digital-date-font string "Inter 9"

q xfce4-panel /plugins/plugin-2/show-handle bool false

# Menú Inicio: categorías en fila de iconos y botón de encendido con desplegable
mkdir -p "$HOME/.local/share/xfce-win11"
cp "$(dirname -- "${BASH_SOURCE[0]}")/win11_energia.py" "$HOME/.local/share/xfce-win11/"
q xfce4-panel /plugins/plugin-19/command-shutdown string "python3 -B $HOME/.local/share/xfce-win11/win11_energia.py"
q xfce4-panel /plugins/plugin-19/confirm-session-command bool false
q xfce4-panel /plugins/plugin-19/position-categories-horizontal bool true
q xfce4-panel /plugins/plugin-19/category-show-name bool false
q xfce4-panel /plugins/plugin-19/menu-height int 560

# Bandeja: red + volumen agrupados en un solo botón (Genmon) con panel de ajustes rápidos;
# el control de volumen original pasa a la bandeja auxiliar para conservar las teclas multimedia
d="$(dirname -- "${BASH_SOURCE[0]}")"
cp "$d/win11_estado.sh" "$d/win11_estado_icono.py" "$d/win11_ajustes_rapidos.py" "$HOME/.local/share/xfce-win11/"
printf 'Command=bash %s\nUseLabel=0\nText=\nUpdatePeriod=2000\nFont=Inter 9\n' "$HOME/.local/share/xfce-win11/win11_estado.sh" > "$HOME/.config/xfce4/panel/genmon-46.rc"
xfconf-query -c xfce4-panel -p /plugins/plugin-46 -n -t string -s genmon 2>/dev/null || true
# Flecha ^ fina y franja de Mostrar escritorio como en Windows 11 (idioma y campana pasan a la bandeja auxiliar)
D="$HOME/.local/share/xfce-win11"
cp "$d/win11_iconos_bandeja.py" "$D/" && python3 -B "$D/win11_iconos_bandeja.py" "$D"
printf 'Command=echo "<img>%s/flecha.png</img><click>/usr/bin/python3 -B %s/win11_bandeja.py</click><tool>Mostrar iconos ocultos</tool>"\nUseLabel=0\nText=\nUpdatePeriod=60000\nFont=Inter 9\n' "$D" "$D" > "$HOME/.config/xfce4/panel/genmon-47.rc"
printf 'Command=echo "<img>%s/franja.png</img><click>/usr/bin/python3 -B %s/win11_ventanas.py desktop</click><tool>Mostrar escritorio</tool>"\nUseLabel=0\nText=\nUpdatePeriod=60000\nFont=Inter 9\n' "$D" "$D" > "$HOME/.config/xfce4/panel/genmon-48.rc"
for i in 47 48 49; do xfconf-query -c xfce4-panel -p /plugins/plugin-$i -n -t string -s genmon 2>/dev/null || true; done
# Idioma "ENG/US" en la barra; bandeja de ocultos compacta (40 px, iconos de 16) que se abre y cierra con la flecha
cp "$d/win11_idioma.sh" "$d/win11_bandeja.py" "$D/"
printf 'Command=bash %s/win11_idioma.sh\nUseLabel=0\nText=\nUpdatePeriod=5000\nFont=Inter 8.5\n' "$D" > "$HOME/.config/xfce4/panel/genmon-49.rc"
q xfce4-panel /panels/panel-2/size uint 40
q xfce4-panel /panels/panel-2/icon-size uint 16
q xfce4-panel /plugins/plugin-6/icon-size int 16
# Red solo en el grupo de la barra (nm-applet sigue activo para contraseñas Wi-Fi) y teclas de volumen con wpctl
gsettings set org.gnome.nm-applet show-applet false
q xfce4-keyboard-shortcuts /commands/custom/XF86AudioRaiseVolume string "wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"
q xfce4-keyboard-shortcuts /commands/custom/XF86AudioLowerVolume string "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"
q xfce4-keyboard-shortcuts /commands/custom/XF86AudioMute string "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"
xfconf-query -c xfce4-panel -p /panels/panel-1/plugin-ids --force-array $(for i in 34 30 39 40 41 19 36 4 1 2 3 42 47 49 46 8 48; do echo -t int -s $i; done)
xfconf-query -c xfce4-panel -p /panels/panel-2/plugin-ids --force-array $(for i in 44 6 20 45; do echo -t int -s $i; done)



# Menú Inicio y ajustes rápidos propios (residentes, se abren al instante)
cp "$d/win11_inicio.py" "$d/win11_inicio.sh" "$d/win11_sesion.py" "$HOME/.local/share/xfce-win11/"
chmod +x "$HOME/.local/share/xfce-win11/win11_inicio.sh"
sed -i "s|^Exec=.*|Exec=$HOME/.local/share/xfce-win11/win11_inicio.sh|" "$HOME"/.config/xfce4/panel/launcher-36/*.desktop
xfconf-query -c xfce4-keyboard-shortcuts -p '/commands/custom/<Primary>Escape' -s "$HOME/.local/share/xfce-win11/win11_inicio.sh"
for n in inicio ajustes_rapidos; do
  printf '[Desktop Entry]\nType=Application\nName=Win11 %s\nExec=env WIN11_INICIO_OCULTO=1 python3 -B %s/win11_%s.py\nNoDisplay=true\n' "$n" "$HOME/.local/share/xfce-win11" "$n" > "$HOME/.config/autostart/xfce-win11-$n.desktop"
done

# CSS del panel con indicadores tipo "píldora"
dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cp "$dir/panel-win11.css" "$HOME/.config/gtk-3.0/panel-win11.css"
# Administrador de tareas estilo Windows 11 (Ctrl+Mayús+Esc)
mkdir -p "$HOME/.local/share/xfce-win11" "$HOME/.local/share/applications"
cp "$dir/win11_tareas.py" "$HOME/.local/share/xfce-win11/"
cat > "$HOME/.local/share/applications/win11-tareas.desktop" <<EOT
[Desktop Entry]
Type=Application
Name=Administrador de tareas
Comment=Procesos, rendimiento, aplicaciones de arranque y servicios
Exec=python3 -B $HOME/.local/share/xfce-win11/win11_tareas.py
Icon=utilities-system-monitor
Categories=System;Monitor;GTK;
StartupWMClass=win11-tareas
EOT
sed 's/^Name=.*/Name=Administrador de tareas/' "$HOME/.local/share/applications/win11-tareas.desktop" > "$HOME/.local/share/applications/xfce4-taskmanager.desktop"
echo NoDisplay=true >> "$HOME/.local/share/applications/win11-tareas.desktop"
cp "$dir/win11_barra.py" "$HOME/.local/share/xfce-win11/"
xfconf-query -c xfce4-keyboard-shortcuts -p '/commands/custom/<Primary><Shift>Escape' -s "python3 -B $HOME/.local/share/xfce-win11/win11_tareas.py"
# Explorador de archivos (Thunar) como el de Windows 11
t(){ xfconf-query -c thunar -p "$1" -s "$3" 2>/dev/null || xfconf-query -c thunar -p "$1" -n -t "$2" -s "$3"; }
t /last-menubar-visible bool false
t /last-toolbar-items string "back:1,forward:1,open-parent:1,reload:1,location-bar:1,search:1,view-switcher:1,menu:1,open-home:0,new-tab:0,new-window:0,toggle-split-view:0,undo:0,redo:0,zoom-out:0,zoom-in:0,zoom-reset:0,view-as-icons:0,view-as-detailed-list:0,view-as-compact-list:0"
t /misc-window-title-style string THUNAR_WINDOW_TITLE_STYLE_FOLDER_NAME_WITHOUT_THUNAR_SUFFIX
t /misc-date-style string THUNAR_DATE_STYLE_CUSTOM
t /misc-date-custom-style string "%d/%m/%Y %-I:%M %p"
t /misc-small-toolbar-icons bool true
cp "$dir/explorador-win11.css" "$HOME/.config/gtk-3.0/"
grep -q explorador-win11 "$HOME/.config/gtk-3.0/gtk.css" || echo '@import url("explorador-win11.css");' >> "$HOME/.config/gtk-3.0/gtk.css"
# Carpetas a color también en tamaños pequeños (16-24 px), como en Windows
T="$HOME/.local/share/icons/Win11/index.theme"
sed -i 's/,places\/16,places\/22,places\/24//; s/,places@2x\/16,places@2x\/22,places@2x\/24//' "$T"
sed -i '/^\[places\/scalable\]/,/^Type/ s/^MinSize=32/MinSize=16/' "$T"
gtk-update-icon-cache -f "$HOME/.local/share/icons/Win11" >/dev/null 2>&1 || true
thunar -q 2>/dev/null || true
# Win+← / Win+→ con el mosaico nativo de xfwm4 (respeta bordes y sombras de cada app: mitades exactas sin solaparse).
# xfwm4 guarda una sola tecla por acción, así que se quitan las variantes del teclado numérico.
k=xfce4-keyboard-shortcuts
xfconf-query -c $k -p '/commands/custom/<Super>Left' -r 2>/dev/null || true
xfconf-query -c $k -p '/commands/custom/<Super>Right' -r 2>/dev/null || true
xfconf-query -c $k -p '/xfwm4/custom/<Super>KP_Left' -r 2>/dev/null || true
xfconf-query -c $k -p '/xfwm4/custom/<Super>KP_Right' -r 2>/dev/null || true
q $k '/xfwm4/custom/<Super>Left' string tile_left_key
q $k '/xfwm4/custom/<Super>Right' string tile_right_key
# Win+Mayús+S: recorte guardado en Imágenes/Capturas de pantalla y copiado al portapapeles
cp "$dir/win11_captura.py" "$HOME/.local/share/xfce-win11/"
q xfce4-keyboard-shortcuts '/commands/custom/<Super><Shift>s' string "python3 -B $HOME/.local/share/xfce-win11/win11_captura.py"
# Clic derecho del explorador: "Abrir terminal aquí" en carpetas, fondo y archivos (abre en la carpeta del archivo)
mkdir -p "$HOME/.config/Thunar"; cp "$dir/thunar-uca.xml" "$HOME/.config/Thunar/uca.xml"; thunar -q 2>/dev/null || true
xfce4-panel -r
echo "Mejoras aplicadas."
