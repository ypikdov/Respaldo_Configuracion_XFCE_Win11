#!/usr/bin/env bash
# Idioma de la interfaz arriba y distribución del teclado abajo.
locale_ui=${LANGUAGE%%:*}
locale_ui=${locale_ui:-${LC_MESSAGES:-${LANG:-C}}}
locale_ui=${locale_ui%%[_.@-]*}
case "${locale_ui,,}" in
    es) idioma=ESP; idioma_nombre="Español" ;;
    en) idioma=ING; idioma_nombre="Inglés" ;;
    fr) idioma=FRA; idioma_nombre="Francés" ;;
    pt) idioma=POR; idioma_nombre="Portugués" ;;
    c|posix) idioma="—"; idioma_nombre="Sin traducción seleccionada" ;;
    *) idioma=${locale_ui^^}; idioma_nombre=$idioma ;;
esac

capa="" variante=""
while read -r clave valor; do
    case "$clave" in
        layout:) capa=${valor%%,*} ;;
        variant:) variante=${valor%%,*} ;;
    esac
done < <(setxkbmap -query 2>/dev/null)
case "$capa" in
    us) region=US; teclado="Inglés (Estados Unidos)" ;;
    gb) region=UK; teclado="Inglés (Reino Unido)" ;;
    es) region=ES; teclado="Español (España)" ;;
    latam) region=LAA; teclado="Español (Latinoamérica)" ;;
    *) region=${capa^^}; region=${region:-—}; teclado=${capa:-"Sin distribución detectada"} ;;
esac
echo "<txt><span font='Inter 8.5' line_height='0.9'>$idioma
$region</span></txt>"
echo "<click>xfce4-keyboard-settings</click>"
echo "<tool>Idioma del sistema: $idioma_nombre
Distribución del teclado: $teclado${variante:+ ($variante)}</tool>"
