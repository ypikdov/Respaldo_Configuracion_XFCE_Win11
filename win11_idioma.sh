#!/usr/bin/env bash
# Indicador de idioma de entrada para la barra (Genmon), como el de Windows 11: "ENG" sobre "US".
capa=$(setxkbmap -query 2>/dev/null | awk '/^layout:/{print $2}' | cut -d, -f1)
variante=$(setxkbmap -query 2>/dev/null | awk '/^variant:/{print $2}' | cut -d, -f1)
case "$capa" in
    us) idioma=ENG; region=US; nombre="Inglés (Estados Unidos)" ;;
    gb) idioma=ENG; region=UK; nombre="Inglés (Reino Unido)" ;;
    es) idioma=ESP; region=ES; nombre="Español (España)" ;;
    latam) idioma=ESP; region=LAA; nombre="Español (Latinoamérica)" ;;
    *) idioma=$(tr '[:lower:]' '[:upper:]' <<<"${capa:-??}"); region=$(tr '[:lower:]' '[:upper:]' <<<"$variante"); nombre="$capa $variante" ;;
esac
echo "<txt><span font='Inter 8.5' line_height='0.9'>$idioma
$region</span></txt>"
echo "<click>xfce4-keyboard-settings</click>"
echo "<tool>$nombre
Distribución de teclado: $capa${variante:+ ($variante)}</tool>"
