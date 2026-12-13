"""Prepara e instala el perfil de escritorio en la cuenta del usuario."""

import argparse
from copy import deepcopy
import os
from pathlib import Path
import posixpath
import shutil
from shlex import quote
import subprocess
import sys
import tarfile
import tempfile
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parent
CHANNELS = Path("xfce4/xfconf/xfce-perchannel-xml")
WALLPAPER = Path("Imágenes/1056771.jpg")
ASSETS = (
    ".themes/Win11-Light",
    ".local/share/icons/Win11",
)
PLUGIN_DIR = Path("/usr/share/xfce4/panel/plugins")
WINDOW_ACTIONS = {
    "<Super>d": "desktop", "<Super>Left": "left", "<Super>Right": "right",
    "<Super>Up": "up", "<Super>Down": "down",
}
TAP_WIN = ("-t", "500", "-e", "Super_L=Control_L|Escape")
CENTERED_MENU = "xfce4-popup-whiskermenu --center"
START_FAVORITES = (
    "xfce4-file-manager.desktop", "xfce4-web-browser.desktop",
    "org.xfce.mousepad.desktop", "org.xfce.ristretto.desktop",
    "xfce-settings-manager.desktop", "xfce4-terminal-emulator.desktop",
    "xfce4-taskmanager.desktop", "xfce4-screenshooter.desktop",
)
START_SETTINGS = {
    "menu-width": ("int", "660"),
    "menu-height": ("int", "510"),
    "menu-opacity": ("int", "100"),
    "view-mode": ("int", "0"),
    "default-category": ("int", "0"),
    "launcher-icon-size": ("int", "2"),
    "launcher-show-name": ("bool", "true"),
    "launcher-show-description": ("bool", "false"),
    "position-profile-alternate": ("bool", "true"),
    "position-search-alternate": ("bool", "false"),
    "position-commands-alternate": ("bool", "false"),
    "position-categories-alternate": ("bool", "false"),
    "hover-switch-category": ("bool", "false"),
    "show-command-settings": ("bool", "false"),
    "show-command-lockscreen": ("bool", "false"),
    "show-command-logout": ("bool", "false"),
    "show-command-menueditor": ("bool", "false"),
    "show-command-shutdown": ("bool", "true"),
    "confirm-session-command": ("bool", "true"),
    "show-button-icon": ("bool", "false"),
    "show-button-title": ("bool", "true"),
    "button-title": ("string", "​"),
}
START_LAUNCHER = """[Desktop Entry]
Type=Application
Name=Inicio
Icon=start-here-symbolic
Exec=xfce4-popup-whiskermenu --center
StartupNotify=false
"""
NETWORK_LAUNCHER = """[Desktop Entry]
Type=Application
Name=Conexiones de red
Icon=network-wireless-symbolic
Exec=nm-connection-editor
StartupNotify=true
"""


def xdg(name, default):
    value = Path(os.environ.get(name, ""))
    return value if value.is_absolute() else Path.home() / default


def unpack(stage):
    def select(member, target):
        name = member.name
        if not any(name == p or name.startswith(p + "/") for p in ASSETS) and name not in {
            str(WALLPAPER),
            str(Path(".config") / CHANNELS / "xfce4-panel.xml"),
        }:
            return None
        if member.issym() and member.linkname == "/home/ypikdov/.local/share/icons/Win11/preferences/32":
            member = member.replace(linkname=posixpath.relpath(
                ".local/share/icons/Win11/preferences/32", posixpath.dirname(name)
            ))
        return tarfile.data_filter(member, target)

    with tarfile.open(ROOT / "respaldo_escritorio_win11.tar.gz", "r:gz") as archive:
        archive.extractall(stage, filter=select)


def child(parent, name):
    for element in parent.findall("property"):
        if element.get("name") == name:
            return element
    return ET.SubElement(parent, "property", name=name, type="empty")


def setting(parent, name, kind, value):
    element = child(parent, name)
    element.clear()
    element.attrib.update(name=name, type=kind, value=value)
    return element


def remove(parent, *names):
    for element in list(parent):
        if element.get("name") in names:
            parent.remove(element)


def load_channel(config, name):
    path = config / CHANNELS / f"{name}.xml"
    if path.exists():
        return ET.parse(path).getroot()
    return ET.Element("channel", name=name, version="1.0")


def write_channel(path, channel):
    ET.indent(channel, space="  ")
    ET.ElementTree(channel).write(path, encoding="UTF-8", xml_declaration=True)


def configure_panel(panel, launchers, whisker, tray_launcher):
    panels = child(panel, "panels")
    for entry in list(panels):
        if entry.get("value") == "2" or entry.get("name") == "panel-2":
            panels.remove(entry)

    bottom = child(panels, "panel-1")
    setting(bottom, "position", "string", "p=10;x=0;y=0")
    setting(bottom, "autohide-behavior", "uint", "0")
    ids = child(bottom, "plugin-ids")
    ids.clear()
    ids.attrib.update(name="plugin-ids", type="array")
    plugins = child(panel, "plugins")
    has_network_launcher = shutil.which("nm-connection-editor") is not None
    before_launchers = [34, 30, 39, 40, 41] if has_network_launcher else [34, 30]
    after_launchers = [3, 42] if has_network_launcher else [3]
    order = [*before_launchers, 19, *([36] if whisker else []), 4, 1, 2, *after_launchers, 43]
    # Equilibra el ancho adicional de los controles de estado a la derecha.
    for spacer_id in (*before_launchers, *after_launchers):
        spacer = setting(plugins, f"plugin-{spacer_id}", "string", "separator")
        setting(spacer, "style", "uint", "0")
        setting(spacer, "expand", "bool", "true")
    if (PLUGIN_DIR / "xkb.desktop").is_file():
        order.append(37)
        keyboard = setting(plugins, "plugin-37", "string", "xkb")
        setting(keyboard, "display-type", "uint", "2")
        setting(keyboard, "display-name", "uint", "1")
    if has_network_launcher:
        order.append(38)
        network = setting(plugins, "plugin-38", "string", "launcher")
        items = child(network, "items")
        items.attrib.update(type="array")
        ET.SubElement(items, "value", type="string", value="red.desktop")
        path = launchers / "launcher-38" / "red.desktop"
        path.parent.mkdir(parents=True)
        path.write_text(NETWORK_LAUNCHER, encoding="utf-8")
    for plugin_id, plugin in ((33, "pulseaudio"), (20, "notification-plugin")):
        if (PLUGIN_DIR / f"{plugin}.desktop").is_file():
            order.append(plugin_id)
            setting(plugins, f"plugin-{plugin_id}", "string", plugin)
    order += [8, 31]
    for plugin_id in order:
        ET.SubElement(ids, "value", type="int", value=str(plugin_id))
    panels.insert(1, ET.Element("value", type="int", value="2"))
    overflow = child(panels, "panel-2")
    for name, kind, value in (
        ("output-name", "string", "Automatic"),
        ("position", "string", "p=0;x=0;y=0"),
        ("position-locked", "bool", "true"),
        ("size", "uint", "48"),
        ("length", "double", "1"),
        ("length-adjust", "bool", "true"),
        ("enable-struts", "bool", "false"),
        ("autohide-behavior", "uint", "2"),
    ):
        setting(overflow, name, kind, value)
    overflow_ids = (44, 6, 45)
    items = ET.SubElement(overflow, "property", name="plugin-ids", type="array")
    for plugin_id in overflow_ids:
        ET.SubElement(items, "value", type="int", value=str(plugin_id))
    for spacer_id in (44, 45):
        spacer = setting(plugins, f"plugin-{spacer_id}", "string", "separator")
        setting(spacer, "style", "uint", "0")
    arrow = setting(plugins, "plugin-43", "string", "launcher")
    items = ET.SubElement(arrow, "property", name="items", type="array")
    ET.SubElement(items, "value", type="string", value="bandeja.desktop")
    path = launchers / "launcher-43" / "bandeja.desktop"
    path.parent.mkdir(parents=True)
    path.write_text(
        "[Desktop Entry]\nType=Application\nName=Iconos secundarios\n"
        "Icon=pan-up-symbolic\nStartupNotify=false\n"
        f"Exec={tray_launcher}\n", encoding="utf-8"
    )
    included = {f"plugin-{plugin_id}" for plugin_id in (*order, *overflow_ids)}
    for entry in list(plugins):
        if entry.get("name") not in included:
            plugins.remove(entry)

    start = child(plugins, "plugin-19")
    if whisker:
        remove(start, "recent")
        for name, (kind, text) in START_SETTINGS.items():
            setting(start, name, kind, text)
        favorites = child(start, "favorites")
        favorites.attrib.update(type="array")
        favorites[:] = [ET.Element("value", type="string", value=name) for name in START_FAVORITES]
        launcher = setting(plugins, "plugin-36", "string", "launcher")
        items = child(launcher, "items")
        items.attrib.update(type="array")
        ET.SubElement(items, "value", type="string", value="inicio.desktop")
        path = launchers / "launcher-36" / "inicio.desktop"
        path.parent.mkdir(parents=True)
        path.write_text(START_LAUNCHER, encoding="utf-8")
    else:
        start = setting(plugins, "plugin-19", "string", "applicationsmenu")
        setting(start, "show-button-title", "bool", "false")
        setting(start, "button-icon", "string", "start-here-symbolic")

    setting(child(plugins, "plugin-8"), "digital-time-font", "string", "Sans 10")
    setting(child(plugins, "plugin-8"), "digital-date-font", "string", "Sans 9")
    setting(child(plugins, "plugin-30"), "style", "uint", "0")
    tray = child(plugins, "plugin-6")
    remove(tray, "known-items", "known-legacy-items", "hidden-items", "hidden-legacy-items")
    setting(tray, "hide-new-items", "bool", "false")
    setting(tray, "square-icons", "bool", "true")
    setting(tray, "single-row", "bool", "true")
    setting(tray, "icon-size", "int", "21")

    for plugin_id, label, icon, command in (
        (4, "Explorador de archivos", "system-file-manager", "thunar"),
        (1, "Navegador web", "web-browser", "exo-open --launch WebBrowser"),
    ):
        items = child(child(plugins, f"plugin-{plugin_id}"), "items")
        items[:] = [ET.Element("value", type="string", value="win11.desktop")]
        path = launchers / f"launcher-{plugin_id}" / "win11.desktop"
        path.parent.mkdir(parents=True)
        path.write_text(
            f"[Desktop Entry]\nType=Application\nName={label}\n"
            f"Icon={icon}\nExec={command}\nStartupNotify=true\n", encoding="utf-8"
        )


def configure_shortcuts(channel, menu, clipman, helper):
    shortcuts = {
        "<Primary>Escape": menu,
        "<Super>s": "xfce4-appfinder",
        "<Super>e": "thunar",
        "<Super>r": "xfce4-appfinder --collapsed",
        "<Super>i": "xfce4-settings-manager",
        "<Super>p": "xfce4-display-settings --minimal",
        "<Super>l": "xflock4",
        "<Super><Shift>s": "xfce4-screenshooter -r",
        "<Primary><Shift>Escape": "xfce4-taskmanager",
    }
    if clipman:
        shortcuts["<Super>v"] = "xfce4-popup-clipman"

    window_keys = {
        "<Super><Primary>Left": "left_workspace_key",
        "<Super><Primary>Right": "right_workspace_key",
    }
    shortcuts.update({key: f"/usr/bin/python3 -B {quote(str(helper))} {action}"
                      for key, action in WINDOW_ACTIONS.items()})
    defaults = Path("/etc/xdg") / CHANNELS / "xfce4-keyboard-shortcuts.xml"
    if defaults.is_file():
        default_channel = ET.parse(defaults).getroot()
        for name in ("commands", "xfwm4"):
            custom = child(child(channel, name), "custom")
            if child(custom, "override").get("value") != "true":
                default_group = child(child(default_channel, name), "default")
                custom[:] = [deepcopy(binding) for binding in default_group]
    commands = child(child(channel, "commands"), "custom")
    windows = child(child(channel, "xfwm4"), "custom")
    remove(commands, "<Super>", "Super_L", "Super_R", *window_keys)
    remove(windows, *shortcuts)
    for group, bindings in ((commands, shortcuts), (windows, window_keys)):
        setting(group, "override", "bool", "true")
        for key, command in bindings.items():
            setting(group, key, "string", command)


def configure_wallpaper(channel, displays, wallpaper):
    backdrop = child(channel, "backdrop")
    screen = child(backdrop, "screen0")
    profile = child(displays, "ActiveProfile").get("value", "Default")
    for output in child(displays, profile).findall("property"):
        if (name := output.get("name")) and name[0].isalnum():
            child(screen, f"monitor{name}")
    child(screen, "monitor0")
    for screen in backdrop.findall("property"):
        if not screen.get("name", "").startswith("screen"):
            continue
        for monitor in screen.findall("property"):
            if not monitor.get("name", "").startswith("monitor"):
                continue
            child(monitor, "workspace0")
            for target in [monitor, *(
                workspace for workspace in monitor.findall("property")
                if workspace.get("name", "").startswith("workspace")
            )]:
                setting(target, "last-image", "string", str(wallpaper))
                setting(target, "image-style", "int", "5")
                setting(target, "backdrop-cycle-enable", "bool", "false")


def prepare(stage, config, data):
    unpack(stage)
    wallpaper = data / "xfce-win11/fondo.jpg"
    panel = ET.parse(stage / ".config" / CHANNELS / "xfce4-panel.xml").getroot()
    whisker = bool(shutil.which("xfce4-popup-whiskermenu")) and (
        PLUGIN_DIR / "whiskermenu.desktop"
    ).is_file()
    menu = CENTERED_MENU if whisker else "xfce4-popup-applicationsmenu"
    clipman = bool(shutil.which("xfce4-clipman") and shutil.which("xfce4-popup-clipman"))
    if not whisker:
        print("Inicio usará el menú de aplicaciones de XFCE. Whisker no está instalado.")
    if not clipman:
        print("Clipman no está instalado. Se omitirá el atajo Win+V.")

    launcher_dir = stage / "panel"
    overflow_helper = data / "xfce-win11/win11_bandeja.py"
    overflow_command = f"/usr/bin/python3 -B {desktop_argument(str(overflow_helper))}"
    configure_panel(panel, launcher_dir, whisker, overflow_command)
    xsettings = load_channel(config, "xsettings")
    setting(child(xsettings, "Net"), "ThemeName", "string", "Win11-Light")
    setting(child(xsettings, "Net"), "IconThemeName", "string", "Win11")
    wm = load_channel(config, "xfwm4")
    general = child(wm, "general")
    setting(general, "theme", "string", "Win11-Light")
    setting(general, "button_layout", "string", "O|HMC")
    for key, value in {
        "tile_on_move": "true", "wrap_windows": "false", "wrap_workspaces": "false",
        "scroll_workspaces": "false", "cycle_preview": "false", "show_dock_shadow": "false",
    }.items():
        setting(general, key, "bool", value)
    desktop = load_channel(config, "xfce4-desktop")
    configure_wallpaper(desktop, load_channel(config, "displays"), wallpaper)
    shortcuts = load_channel(config, "xfce4-keyboard-shortcuts")
    helper = data / "xfce-win11/win11_ventanas.py"
    configure_shortcuts(shortcuts, menu, clipman, helper)
    files = {
        stage / ASSETS[0]: Path.home() / ASSETS[0],
        stage / ASSETS[1]: data / "icons/Win11",
        stage / WALLPAPER: wallpaper,
        ROOT / helper.name: helper,
        ROOT / overflow_helper.name: overflow_helper,
        launcher_dir: config / "xfce4/panel",
        ROOT / "panel-win11.css": config / "gtk-3.0/panel-win11.css",
    }
    for channel in (panel, xsettings, wm, desktop, shortcuts):
        name = f"{channel.get('name')}.xml"
        write_channel(stage / name, channel)
        files[stage / name] = config / CHANNELS / name

    user_css = config / "gtk-3.0/gtk.css"
    css = user_css.read_text(encoding="utf-8") if user_css.exists() else ""
    import_line = '@import url("panel-win11.css");'
    if import_line not in css.splitlines():
        (stage / "gtk.css").write_text(f"{import_line}\n{css}", encoding="utf-8")
        files[stage / "gtk.css"] = user_css
    if clipman:
        (stage / "win11-clipman.desktop").write_text(
            "[Desktop Entry]\nType=Application\nName=Clipman\nExec=xfce4-clipman\n"
            "TryExec=xfce4-clipman\nOnlyShowIn=XFCE;\n", encoding="utf-8"
        )
        files[stage / "win11-clipman.desktop"] = (
            config / "autostart/xfce4-clipman-plugin-autostart.desktop"
        )
    overflow_autostart = stage / "xfce-win11-bandeja.desktop"
    overflow_autostart.write_text(
        "[Desktop Entry]\nType=Application\nName=Plegar bandeja secundaria\nOnlyShowIn=XFCE;\n"
        f"Exec={overflow_command} --hide\n", encoding="utf-8"
    )
    files[overflow_autostart] = config / "autostart" / overflow_autostart.name
    xcape = find_xcape(data)
    if xcape:
        files[stage_tap_autostart(stage, xcape)] = config / "autostart/xfce-win11-tecla.desktop"
    else:
        print("Win sola requiere xcape. Ctrl+Esc y las combinaciones quedan disponibles.")
    return files


def find_xcape(data):
    bundled = data / "xfce-win11/xcape"
    return shutil.which("xcape") or (str(bundled) if os.access(bundled, os.X_OK) else None)


def desktop_argument(value):
    # Desktop Entry Exec usa comillas dobles y no interpreta argumentos de shell.
    escaped = value.replace("\\", "\\\\").replace('"', '\\"').replace("$", "\\$").replace("`", "\\`")
    return f'"{escaped}"'


def stage_tap_autostart(stage, xcape):
    path = stage / "xfce-win11-tecla.desktop"
    # Desktop Entry Exec uses double quotes for executable paths and special characters.
    binary = desktop_argument(xcape)
    path.write_text(
        '[Desktop Entry]\nType=Application\nName=Tecla Inicio\nOnlyShowIn=XFCE;\n'
        f'Exec={binary} -t 500 -e "Super_L=Control_L|Escape"\n', encoding="utf-8"
    )
    return path


def exists(path):
    return path.exists() or path.is_symlink()


def install(files, backup_root):
    backup_root.mkdir(parents=True, exist_ok=True)
    backup = Path(tempfile.mkdtemp(prefix="perfil-anterior-", dir=backup_root))
    print(f"Copia de la configuración anterior en {backup}", flush=True)
    installed = []
    try:
        for index, (source, target) in enumerate(files.items()):
            target.parent.mkdir(parents=True, exist_ok=True)
            with tempfile.TemporaryDirectory(prefix=".win11-", dir=target.parent) as tmp:
                staged = Path(tmp) / "nuevo"
                if source.is_dir():
                    shutil.copytree(source, staged, symlinks=True)
                else:
                    shutil.copy2(source, staged)
                saved = backup / str(index) / target.name
                with (backup / "rutas.txt").open("a", encoding="utf-8") as manifest:
                    print(f"{saved.relative_to(backup)} -> {target}", file=manifest)
                had_original = exists(target)
                if had_original:
                    saved.parent.mkdir()
                    shutil.move(target, saved)
                installed.append((target, saved, had_original))
                staged.rename(target)
    except (OSError, KeyboardInterrupt):
        for target, saved, had_original in reversed(installed):
            if exists(target):
                shutil.move(target, backup / f"instalado-{saved.parent.name}")
            if had_original:
                shutil.move(saved, target)
        raise
    return backup


def main():
    parser = argparse.ArgumentParser(description="Instala un perfil XFCE inspirado en Windows.")
    parser.add_argument("--simular", action="store_true", help="prepara el perfil sin tocar la cuenta")
    args = parser.parse_args()
    if not hasattr(tarfile, "data_filter"):
        parser.error("Se necesita Python con tarfile.data_filter (3.12 o una versión con el parche).")
    if os.geteuid() == 0:
        parser.error("Ejecuta el restaurador con tu cuenta normal.")
    if not args.simular:
        status = subprocess.run(
            ["pgrep", "-u", str(os.getuid()), "-x", "xfce4-session|xfconfd"], check=False
        ).returncode
        if status != 1:
            parser.error("Cierra la sesión gráfica de XFCE y ejecuta desde una consola de texto.")

    config = xdg("XDG_CONFIG_HOME", ".config")
    data = xdg("XDG_DATA_HOME", ".local/share")
    with tempfile.TemporaryDirectory(prefix="perfil-win11-") as tmp:
        files = prepare(Path(tmp), config, data)
        if args.simular:
            print("Archivos que se instalarían:")
            for target in files.values():
                print(f"  {target}")
            return
        icon_cache = shutil.which("gtk-update-icon-cache")
        if icon_cache:
            result = subprocess.run([icon_cache, "-q", "-f", str(Path(tmp) / ASSETS[1])])
            if result.returncode:
                print("Se instalarán los iconos sin caché nueva.", file=sys.stderr)
        install(files, xdg("XDG_STATE_HOME", ".local/state") / "xfce-win11")
    print("Perfil instalado. Puedes volver a iniciar sesión en XFCE.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, tarfile.TarError, ET.ParseError) as error:
        sys.exit(f"No se pudo instalar el perfil. {error}")
