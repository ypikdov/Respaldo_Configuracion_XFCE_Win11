#!/bin/bash
set -e

# Work from the repository root (directory of this script)
cd "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

SASSC_OPT=('-M' '-t' 'expanded')

_COLOR_VARIANTS=('' '-Light' '-Dark')
_SIZE_VARIANTS=('' '-compact')

if [[ -n "${COLOR_VARIANTS:-}" ]]; then
  IFS=', ' read -r -a _COLOR_VARIANTS <<< "${COLOR_VARIANTS:-}"
fi

if [[ -n "${SIZE_VARIANTS:-}" ]]; then
  IFS=', ' read -r -a _SIZE_VARIANTS <<< "${SIZE_VARIANTS:-}"
fi

#  Check command availability
function has_command() {
  command -v "$1" > /dev/null
}

SUDO=""
if [[ "$(id -u)" -ne 0 ]]; then
  SUDO="sudo"
fi

#  Install needed packages
if ! has_command sassc; then
  echo "sassc needs to be installed to generate the css."
  if has_command zypper; then
    $SUDO zypper -n install sassc
  elif has_command apt; then
    $SUDO apt install -y sassc
  elif has_command apt-get; then
    $SUDO apt-get install -y sassc
  elif has_command dnf; then
    $SUDO dnf install -y sassc
  elif has_command yum; then
    $SUDO yum install -y sassc
  elif has_command pacman; then
    $SUDO pacman -S --noconfirm sassc
  elif has_command xbps-install; then
    $SUDO xbps-install -y sassc
  fi
fi

if ! has_command sassc; then
  echo "ERROR: sassc is required but could not be installed automatically." >&2
  echo "Install it manually (e.g. 'sudo apt-get install sassc') and re-run." >&2
  exit 1
fi

echo "== Generating the CSS..."

cp -rf src/_sass/_tweaks.scss src/_sass/_tweaks-temp.scss
cp -rf src/gnome-shell/sass/_tweaks.scss src/gnome-shell/sass/_tweaks-temp.scss

if [[ "$(command -v gnome-shell)" ]]; then
  gnome-shell --version
  SHELL_VERSION="$(gnome-shell --version | cut -d ' ' -f 3 | cut -d . -f -1)"

  if [[ ! "${SHELL_VERSION:-}" =~ ^[0-9]+$ ]]; then
    echo "WARNING: could not parse gnome-shell version '${SHELL_VERSION:-}', keeping defaults."
    SHELL_VERSION="0"
  fi

  if [[ "${SHELL_VERSION:-0}" -ge "45" ]]; then
    sed -i "/\\$activities:/s/icon/default/" src/gnome-shell/sass/_tweaks-temp.scss
  fi
fi

for color in "${_COLOR_VARIANTS[@]}"; do
  for size in "${_SIZE_VARIANTS[@]}"; do
    sassc "${SASSC_OPT[@]}" "src/gtk/3.0/gtk$color$size."{scss,css}
    sassc "${SASSC_OPT[@]}" "src/gtk/4.0/gtk$color$size."{scss,css}
    sassc "${SASSC_OPT[@]}" "src/gnome-shell/shell-3-28/gnome-shell$color$size."{scss,css}
    sassc "${SASSC_OPT[@]}" "src/gnome-shell/shell-40-0/gnome-shell$color$size."{scss,css}
    sassc "${SASSC_OPT[@]}" "src/gnome-shell/shell-42-0/gnome-shell$color$size."{scss,css}
    sassc "${SASSC_OPT[@]}" "src/gnome-shell/shell-44-0/gnome-shell$color$size."{scss,css}
    sassc "${SASSC_OPT[@]}" "src/gnome-shell/shell-46-0/gnome-shell$color$size."{scss,css}
    sassc "${SASSC_OPT[@]}" "src/gnome-shell/shell-47-0/gnome-shell$color$size."{scss,css}
    sassc "${SASSC_OPT[@]}" "src/gnome-shell/shell-48-0/gnome-shell$color$size."{scss,css}
    sassc "${SASSC_OPT[@]}" "src/cinnamon/cinnamon$color$size."{scss,css}
  done
done

echo "== done!"
