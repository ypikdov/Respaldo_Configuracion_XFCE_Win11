# Dependencias y programas del equipo

Para Debian 13 (trixie) en un equipo amd64. Ejecuta estos comandos desde la
carpeta del proyecto.

    sudo dependencias/instalar.sh

Aparece un menú con todos los grupos marcados. Desmarca con la barra
espaciadora lo que no quieras. También puedes indicarlo sin menú:

    dependencias/instalar.sh --lista
    dependencias/instalar.sh --simular
    sudo dependencias/instalar.sh --todo
    sudo dependencias/instalar.sh --elegir escritorio,python,c,vscode

Los paquetes que ya están instalados se conservan. APT puede actualizarlos si
hay una versión nueva. Desmarcar un grupo no desinstala nada.

| Archivo | Contenido |
| --- | --- |
| `grupos.txt` | Grupos del menú y sus paquetes de Debian |
| `descargas.txt` | GitHub Desktop y PI-Desktop, con su suma SHA-256 |
| `android-studio.txt` | Android Studio 2026.2.3 Patch 1, con su suma SHA-256 |
| `fuentes/` | Repositorio de Visual Studio Code y su clave pública |
| `todos-los-paquetes.tsv` | Todos los paquetes instalados y su versión, para consulta |

Android Studio se instala en `~/.local/opt/android-studio`. El instalador
pregunta antes de descargarlo, porque Google exige aceptar sus
[términos](https://developer.android.com/studio). Al abrirlo por primera vez,
descarga el SDK de Android, que incluye adb y fastboot.

## Programas que no se instalan

El instalador deja fuera los programas que no son esenciales: Claude Desktop,
Claude Code, ChatGPT, Antigravity IDE, uv y MTKClient. Algunos
aparecen en `todos-los-paquetes.tsv` porque esa lista describe el equipo de
origen.

## Después de instalar

    make
    ./.build/xfce-win11 instalar
    sudo ./.build/xfce-win11 optimizar-arranque

El instalador no configura las carpetas compartidas de Samba ni sus
contraseñas.
