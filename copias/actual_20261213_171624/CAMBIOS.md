# Respaldo actual de XFCE · 13/12/2026 17:16 Costa Rica

Esta copia corresponde a la cuenta `labpc` en el equipo actual. El respaldo
histórico y las copias anteriores se conservan en sus rutas originales.

## Novedades detectadas

- Barra y centrado. Conserva el orden actual, las píldoras de actividad y las
  dos correcciones en los separadores invisibles. Orden inferior capturado:
  34 (separator), 30 (separator), 39 (separator), 40 (separator), 41 (separator), 19 (whiskermenu), 36 (launcher), 4 (launcher), 1 (launcher), 2 (tasklist), 3 (separator), 42 (separator), 47 (genmon), 49 (genmon), 46 (genmon), 8 (clock), 48 (genmon).
- Inicio y bandeja. Guarda el menú Inicio propio, los ajustes rápidos, la
  bandeja auxiliar, la campana, el indicador de idioma, los iconos y los
  lanzadores. Los componentes Genmon y sus comandos quedan en la copia.
- Apariencia. Guarda la hoja CSS en uso, las variantes GTK instaladas, el
  tema de iconos Win11 modificado, los cursores Fluent y el fondo actual.
- Teclado y sesión. Guarda la configuración de XFCE Terminal, el acceso a la
  terminal en la carpeta personal y los atajos y entradas de inicio automático.
- Sistema. Incluye las reglas USB instaladas, la regla BFQ, la configuración
  de memoria y de precarga y un registro del estado real de los servicios.
  El estado de búsqueda local, la precarga de la cuenta y el ajuste del
  applet de red están en `estado_sistema.json`. La entrada experimental de
  GRUB queda como referencia. El respaldo no empaqueta su imagen initramfs
  ni cambia el arranque predeterminado.

## Comparaciones

Los canales que cambiaron desde `antes_mejoras_20261213_162546` son `xfce4-keyboard-shortcuts.xml`, `xfce4-notifyd.xml`, `xfce4-panel.xml`, `xfwm4.xml`, `xsettings.xml`.
Consulta `diferencias_xfconf.diff` para verlos por propiedad.

Frente al archivo histórico, esta selección tiene 281 entradas
nuevas, 108 entradas con contenido o destino distinto y
26798 entradas coincidentes. Los archivos históricos
fuera del alcance de esta selección siguen en el archivo original. Hay 11
entradas ausentes dentro de las carpetas comparadas. El inventario contiene
también esta lista.
El inventario comprimido contiene rutas, sumas SHA-256, enlaces y listas de diferencias.

## Contenido y recuperación

- `usuario/` contiene 27187 archivos o enlaces. Las rutas empiezan en el
  directorio personal y corresponden a la cuenta `/home/labpc`.
- `proyecto/` contiene los scripts, CSS y fuentes de esta carpeta.
- `sistema/` guarda los archivos administrativos como referencia para revisar
  por separado. Para conocer las unidades activas y sus dependencias utiliza
  `estado_sistema.json`.
- `SHA256SUMS` permite comprobar el archivo y los metadatos desde este directorio
  con `sha256sum -c SHA256SUMS`.

Para recuperar el escritorio, ejecuta `bash restaurar_respaldo.sh` desde
la raíz del proyecto. El restaurador lee la última copia, verifica su
integridad y guarda las preferencias anteriores antes de aplicar el diseño.
Los archivos de `sistema/` se conservan como referencia.

La sección `proyecto/` del archivo comprimido corresponde al momento de la
captura. Usa el restaurador actualizado de la carpeta principal.

Quedan fuera las contraseñas, las configuraciones de conexiones Wi-Fi, el
historial de portapapeles, los perfiles de aplicaciones, los documentos y
las cachés de sesión ajenos al tema.
