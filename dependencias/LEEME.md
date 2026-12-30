# Dependencias y programas del equipo

Para Debian 13 (trixie) en un equipo amd64. Ejecuta estos comandos desde la
carpeta del proyecto.

    dependencias/instalar.sh --simular
    sudo dependencias/instalar.sh

Con `--solo-perfil` se instala únicamente lo que necesita el perfil de XFCE.
Los paquetes que ya están instalados se conservan. APT puede actualizarlos si
hay una versión nueva.

| Archivo | Contenido |
| --- | --- |
| `perfil.txt` | Paquetes que usa el perfil de XFCE y su compilación |
| `programas.txt` | Aplicaciones y herramientas de Debian |
| `externos.txt` | Claude Desktop y Visual Studio Code, desde los repositorios de sus fabricantes |
| `descargas.txt` | GitHub Desktop y PI-Desktop, con su suma SHA-256 |
| `fuentes/` | Repositorios de los fabricantes y sus claves públicas |
| `todos-los-paquetes.tsv` | Todos los paquetes instalados y su versión, para consulta |

## Programas que se instalan a mano

No se distribuyen como paquetes de Debian. Las versiones son las del equipo de
origen.

| Programa | Versión | Página oficial |
| --- | --- | --- |
| Android Studio | 262.10968.63 | <https://developer.android.com/studio> |
| Android SDK (adb y fastboot) | Desde Android Studio | <https://developer.android.com/tools/releases/platform-tools> |
| Antigravity IDE | 2.10.0 | <https://antigravity.google/download> |
| Claude Code | 2.1.358 | <https://code.claude.com/docs/en/setup> |
| uv | 0.13.14 | <https://docs.astral.sh/uv/getting-started/installation/> |
| MTKClient | Repositorio Git | <https://github.com/bkerler/mtkclient> |

## Después de instalar

    make
    ./.build/xfce-win11 instalar
    sudo ./.build/xfce-win11 optimizar-arranque

El instalador no configura las carpetas compartidas de Samba ni sus
contraseñas.
