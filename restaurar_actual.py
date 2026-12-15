"""Restaura únicamente los componentes de escritorio del último respaldo XFCE."""

import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import signal
import subprocess
import sys
import tarfile
import tempfile
import time
import xml.etree.ElementTree as ET

from restaurar_perfil import CHANNELS, ROOT, TAP_WIN, exists, install, xdg
from win11_sesion import check_session_launcher, start

ARCHIVE = "respaldo_xfce.tar.gz"
SOURCE_HOME = "/home/labpc"
DESIGN_CHANNELS = (
    "xsettings", "xfwm4", "xfce4-desktop", "xfce4-keyboard-shortcuts",
    "xfce4-notifyd", "xfce4-panel", "thunar",
)
THUNAR_DESIGN = {"last-view", "last-side-pane", "last-separator-position", "misc-folders-first"}
SPANISH_LAUNCHERS = (
    "android-studio", "antigravity-ide", "chatgpt", "com.anthropic.Claude",
    "com.microsoft.VSCode", "debian-reference-common", "libreoffice-calc",
    "libreoffice-draw", "libreoffice-impress", "libreoffice-math",
    "libreoffice-writer", "mtkclient", "pi-desktop",
)
PANEL_IDS = "/panels/panel-1/plugin-ids"
PANEL_LIST = "/panels"
AUTOSTART = (
    "xfce-win11-inicio.desktop", "xfce-win11-ajustes_rapidos.desktop",
    "xfce-win11-bandeja.desktop", "xfce-win11-tecla.desktop",
    "xfce4-clipman-plugin-autostart.desktop",
)


def latest_backup():
    copies = [
        path for path in (ROOT / "copias").iterdir()
        if path.is_dir() and re.fullmatch(r"actual_\d{8}_\d{6}", path.name)
    ]
    if not copies:
        raise RuntimeError("No se encontró una copia de la configuración actual.")
    latest = max(copies)
    manifest = (latest / "SHA256SUMS").read_text(encoding="utf-8").splitlines()
    expected = [fl[0] for line in manifest if (fl := line.split()) and fl[1:] == [ARCHIVE]]
    with (latest / ARCHIVE).open("rb") as file:
        if expected != [hashlib.file_digest(file, "sha256").hexdigest()]:
            raise RuntimeError("La suma SHA-256 del respaldo no coincide.")
    return latest


def selected_paths(home, config, data):
    config_items = (
        Path("xfce4/panel"), Path("xfce4/desktop"), Path("xfce4/terminal/accels.scm"),
        Path("gtk-3.0/panel-win11.css"), Path("gtk-3.0/menus-win11.css"),
        Path("gtk-3.0/gtk.css"), Path("gtk-3.0/bookmarks"),
        Path("Thunar/uca.xml"),
        *(CHANNELS / f"{name}.xml" for name in DESIGN_CHANNELS),
        *(Path("autostart") / name for name in AUTOSTART),
    )
    data_items = (
        Path("icons/Win11"), Path("icons/Fluent-cursors"), Path("icons/Fluent-dark-cursors"),
        Path("applications/xfce-win11-terminal.desktop"),
        Path("applications/xfce4-web-browser.desktop"),
        *(Path("applications") / f"{name}.desktop" for name in SPANISH_LAUNCHERS),
    )
    return {
        **{PurePosixPath(".config") / item: config / item for item in config_items},
        **{PurePosixPath(".local/share") / item: data / item for item in data_items},
        PurePosixPath(".local/share/xfce-win11"): home / ".local/share/xfce-win11",
        PurePosixPath(".themes/Win11-Light"): home / ".themes/Win11-Light",
        PurePosixPath(".icons/default/index.theme"): home / ".icons/default/index.theme",
    }


def unpack(backup, stage, paths):
    selected = {PurePosixPath("usuario") / path for path in paths}

    def included(name):
        path = PurePosixPath(name)
        return (not path.is_absolute() and ".." not in path.parts
                and (path in selected or any(parent in selected for parent in path.parents)))

    def select(member, dest):
        if not included(member.name):
            return None
        if member.islnk() and not included(member.linkname):
            raise tarfile.FilterError(f"El enlace {member.name} apunta a un archivo ajeno al diseño.")
        return tarfile.data_filter(member, dest)

    with tarfile.open(backup / ARCHIVE, "r:gz") as archive:
        archive.extractall(stage, filter=select)
    return {stage / "usuario" / source: target for source, target in paths.items()
            if exists(stage / "usuario" / source)}


def prepare(backup, stage, home, config, data):
    fields = selected_paths(home, config, data)
    files = unpack(backup, stage, fields)
    by_target = {target: source for source, target in files.items()}
    panel_xml = config / CHANNELS / "xfce4-panel.xml"
    required = (
        panel_xml, config / "gtk-3.0/panel-win11.css", config / "xfce4/panel",
        home / ".themes/Win11-Light", data / "icons/Win11",
        home / ".local/share/xfce-win11",
    )
    if any(target not in by_target for target in required):
        raise RuntimeError("Faltan componentes del diseño en el respaldo.")

    helpers = by_target[home / ".local/share/xfce-win11"]
    for name in ("win11_inicio.py", "win11_inicio.sh", "win11_sesion.py"):
        shutil.copyfile(ROOT / name, helpers / name)
    (helpers / "win11_inicio.sh").chmod(0o755)

    replacements = {
        f"{SOURCE_HOME}/.local/share/xfce-win11": str(home / ".local/share/xfce-win11"),
        f"{SOURCE_HOME}/.local/share": str(data),
        f"{SOURCE_HOME}/.config": str(config),
        SOURCE_HOME: str(home),
    }
    pattern = re.compile("|".join(map(re.escape, replacements)))
    for source, target in files.items():
        if source.is_dir() and target == config / "xfce4/panel":
            candidates = source.rglob("*")
        elif source.is_dir() or source.is_symlink():
            continue
        else:
            candidates = (source,)
        for candidate in candidates:
            if candidate.is_file() and not candidate.is_symlink() and candidate.suffix in {
                ".xml", ".desktop", ".rc", ".yaml", ".scm", ".css",
            }:
                old = candidate.read_text(encoding="utf-8")
                new = pattern.sub(lambda match: replacements[match[0]], old)
                if old != new:
                    candidate.write_text(new, encoding="utf-8")

    user_css = config / "gtk-3.0/gtk.css"
    if user_css.is_file() and user_css in by_target:
        css = user_css.read_text(encoding="utf-8")
        imports = [f'@import url("{name}");'
                   for name in ("panel-win11.css", "menus-win11.css")
                   if config / "gtk-3.0" / name in by_target]
        missing = [line for line in imports if line not in css.splitlines()]
        if not missing:
            files.pop(by_target[user_css])
        else:
            by_target[user_css].write_text("\n".join(missing) + "\n" + css, encoding="utf-8")
    bookmarks = config / "gtk-3.0/bookmarks"
    if bookmarks in by_target and bookmarks.is_file():
        source = by_target[bookmarks]
        existing = {line.split(" ", 1)[0]: line
                    for line in bookmarks.read_text(encoding="utf-8").splitlines() if line.strip()}
        ordered = []
        for line in source.read_text(encoding="utf-8").splitlines():
            if line.strip():
                ordered.append(existing.pop(line.split(" ", 1)[0], line))
        source.write_text("\n".join([*ordered, *existing.values()]) + "\n", encoding="utf-8")
    actions = config / "Thunar/uca.xml"
    if actions in by_target and actions.is_file():
        from_backup = ET.parse(by_target[actions])
        current = ET.parse(actions)
        translation = from_backup.find("./action[name='Abrir terminal aquí']")
        if translation is not None:
            for action in current.findall("./action[name='Open Terminal Here']"):
                if action.findtext("command") == translation.findtext("command"):
                    action.find("name").text = translation.findtext("name")
                    description = action.find("description")
                    if description is not None and description.text == "Example for a custom action":
                        description.text = translation.findtext("description")
        for identifier in ("win11-copiar-ruta-1", "win11-anclar-carpeta-1"):
            query = f"./action[unique-id='{identifier}']"
            action = from_backup.find(query)
            if action is not None and current.find(query) is None:
                current.getroot().append(action)
        current.write(by_target[actions], encoding="utf-8", xml_declaration=True)
    for name in SPANISH_LAUNCHERS:
        target = data / "applications" / f"{name}.desktop"
        source = by_target.get(target)
        if source is None:
            continue
        default = target if target.is_file() else Path("/usr/share/applications") / target.name
        if not default.is_file():
            files.pop(source)
            continue
        from gi.repository import GLib

        flags = GLib.KeyFileFlags.KEEP_TRANSLATIONS | GLib.KeyFileFlags.KEEP_COMMENTS
        archived, current = GLib.KeyFile(), GLib.KeyFile()
        archived.load_from_file(str(source), flags)
        current.load_from_file(str(default), flags)
        group = "Desktop Entry"
        keys = set(current.get_keys(group)[0])
        for key in ("Name", "GenericName", "Comment"):
            localized = f"{key}[es]"
            if localized in archived.get_keys(group)[0]:
                if key not in keys:
                    current.set_string(group, key, archived.get_string(group, key))
                current.set_string(group, localized, archived.get_string(group, localized))
        source.write_text(current.to_data()[0], encoding="utf-8")
    thunar = config / CHANNELS / "thunar.xml"
    if thunar in by_target:
        source = by_target[thunar]
        profile = ET.parse(source).getroot()
        for item in tuple(profile):
            if item.get("name") not in THUNAR_DESIGN or item.get("type") not in {"string", "int", "bool"}:
                profile.remove(item)
        if thunar.is_file():
            current = ET.parse(thunar)
            root = current.getroot()
            for item in profile:
                old = root.find(f"./property[@name='{item.get('name')}']")
                if old is not None:
                    root.remove(old)
                root.append(item)
            current.write(source, encoding="utf-8", xml_declaration=True)
        else:
            ET.ElementTree(profile).write(source, encoding="utf-8", xml_declaration=True)
    channels = {
        target.stem: ET.parse(source).getroot()
        for source, target in files.items() if target.parent == config / CHANNELS
    }
    panel = channels["xfce4-panel"]
    for name in ("panel-1", "panel-2"):
        if panel.find(f"./property[@name='panels']/property[@name='{name}']") is None:
            raise RuntimeError(f"El respaldo no contiene {name}.")
    return files, channels


def matching_processes(config):
    result = subprocess.run(
        ["pgrep", "-u", str(os.getuid()), "-x", "xfce4-session|xfconfd|xfce4-panel"],
        capture_output=True, text=True, check=False,
    )
    if result.returncode not in (0, 1):
        raise RuntimeError("No se pudo comprobar el estado de XFCE.")
    processes = set()
    for value in result.stdout.split():
        proc = Path("/proc") / value
        try:
            environment = dict(item.split(b"=", 1) for item in
                               (proc / "environ").read_bytes().split(b"\0") if b"=" in item)
            user_home = Path(os.fsdecode(environment.get(b"HOME", b"")))
            xdg_config = Path(os.fsdecode(environment.get(b"XDG_CONFIG_HOME", b"")))
            location = xdg_config if xdg_config.is_absolute() else user_home / ".config"
            if location.resolve() == config.resolve():
                processes.add((proc / "comm").read_text().strip())
        except FileNotFoundError:
            continue
    return processes


def restore_files(files, backup):
    for index, target in reversed(tuple(enumerate(files.values()))):
        previous = backup / str(index) / target.name
        if exists(target):
            shutil.move(target, backup / f"intento-{index}")
        if exists(previous):
            shutil.move(previous, target)


def network_icon(visibility, live):
    if visibility not in {"true", "false"} or not shutil.which("gsettings"):
        return
    command = ["gsettings", "set", "org.gnome.nm-applet", "show-applet", visibility]
    if not live:
        if not shutil.which("dbus-run-session"):
            print("Se conservó la visibilidad actual del icono de red.", file=sys.stderr)
            return
        command = ["dbus-run-session", "--", *command]
    result = subprocess.run(command, capture_output=True, text=True, check=False)
    if result.returncode:
        print(f"No se pudo restablecer la visibilidad del icono de red: {result.stderr.strip()}",
              file=sys.stderr)


def change_channels(conf, snapshots, profiles, touched):
    for channel, profile in profiles.items():
        original = snapshots[channel]
        if channel == "xfce4-panel":
            for key in original.keys() - profile.keys():
                conf.reset(channel, key)
                touched.append((channel, key))
        if channel == "xfce4-keyboard-shortcuts":
            for key in original.keys() - profile.keys():
                if key.startswith(("/commands/custom/", "/xfwm4/custom/")):
                    conf.reset(channel, key)
                    touched.append((channel, key))
        order = [key for key in profile if key != PANEL_LIST]
        if PANEL_LIST in profile:
            order.append(PANEL_LIST)
        for key in order:
            if original.get(key) != profile[key]:
                conf.set(channel, key, profile[key])
                touched.append((channel, key))


def display_processes():
    current = os.fsencode(os.environ["DISPLAY"]).split(b".")[0]
    for proc in Path("/proc").iterdir():
        if not proc.name.isdigit():
            continue
        try:
            if proc.stat().st_uid != os.getuid():
                continue
            environment = (proc / "environ").read_bytes().split(b"\0")
            display = next((value.removeprefix(b"DISPLAY=").split(b".")[0]
                            for value in environment if value.startswith(b"DISPLAY=")), None)
            if display == current:
                yield proc, (proc / "cmdline").read_bytes().split(b"\0")
        except (FileNotFoundError, PermissionError, ProcessLookupError):
            continue


def start_design_helpers(home, state):
    helpers = home / ".local/share/xfce-win11"
    scripts = (helpers / "win11_inicio.py", helpers / "win11_ajustes_rapidos.py")
    existing = list(display_processes())
    for proc, args in existing:
        if Path(os.fsdecode(args[0])).name.startswith("python") and any(
            os.fsencode(path) in args[1:] for path in scripts
        ):
            try:
                os.kill(int(proc.name), signal.SIGTERM)
            except ProcessLookupError:
                pass
    active = {Path(os.fsdecode(args[0])).name for _, args in existing}
    with (state / "sesion.log").open("ab") as log:
        for script in scripts:
            start([sys.executable, "-B", str(script)], log, {"WIN11_INICIO_OCULTO": "1"})
        if "xcape" not in active and os.access(helpers / "xcape", os.X_OK):
            subprocess.run([str(helpers / "xcape"), *TAP_WIN], stdout=log, stderr=log, check=False)
        if "xfce4-clipman" not in active and shutil.which("xfce4-clipman"):
            subprocess.Popen(["xfce4-clipman"], stdout=log, stderr=log, start_new_session=True)
        subprocess.run([sys.executable, "-B", str(helpers / "win11_bandeja.py"), "--hide"],
                       stdout=log, stderr=log, check=False)


def apply_live(files, channels, config, home, state, visibility):
    from aplicar_en_sesion import GLib, Xfconf, properties

    conf = Xfconf()
    originals = {name: conf.all(name) for name in channels}
    profiles = {name: dict(properties(xml)) for name, xml in channels.items()}
    if "thunar" in profiles:
        profiles["thunar"] = {key: value for key, value in profiles["thunar"].items()
                              if key.lstrip("/") in THUNAR_DESIGN}
    if not originals.get("xfce4-panel", {}).get(PANEL_LIST):
        raise RuntimeError("No se pudo identificar el panel de la sesión actual.")
    if len(profiles["xfce4-panel"][PANEL_IDS].unpack()) < 1:
        raise RuntimeError("La lista de componentes de la barra está vacía.")
    check_session_launcher()
    assets = {source: target for source, target in files.items()
              if target.parent != config / CHANNELS}
    subprocess.run(["xfce4-panel", "--quit"], check=True)
    backup = None
    touched = []
    try:
        for _ in range(30):
            if "xfce4-panel" not in matching_processes(config):
                break
            time.sleep(0.1)
        else:
            raise RuntimeError("El panel de XFCE no se cerró.")
        backup = install(assets, state)
        for name, settings in originals.items():
            (backup / f"{name}.gvariant").write_text(
                GLib.Variant("a{sv}", settings).print_(True), encoding="utf-8"
            )
        change_channels(conf, originals, profiles, touched)
        if conf.all("xfce4-panel").get(PANEL_IDS) != profiles["xfce4-panel"][PANEL_IDS]:
            raise RuntimeError("XFCE no conservó el orden de la barra restaurada.")
    except (OSError, RuntimeError, GLib.Error, KeyboardInterrupt):
        for channel, key in reversed(touched):
            if key in originals[channel]:
                conf.set(channel, key, originals[channel][key])
            else:
                conf.reset(channel, key)
        if backup is not None:
            restore_files(assets, backup)
        raise
    finally:
        if "xfce4-panel" not in matching_processes(config):
            state.mkdir(parents=True, exist_ok=True)
            with (state / "sesion.log").open("ab") as log:
                start(["xfce4-panel"], log)
    for _ in range(30):
        if "xfce4-panel" in matching_processes(config):
            break
        time.sleep(0.1)
    else:
        raise RuntimeError("Se restauró la configuración. Reinicia la sesión para cargar el panel.")
    network_icon(visibility, live=True)
    subprocess.run(["xfdesktop", "--reload"], check=False)
    start_design_helpers(home, state)


def main():
    parser = argparse.ArgumentParser(description="Restaura el diseño de XFCE desde la última copia.")
    parser.add_argument("--simular", action="store_true", help="verifica la copia y muestra los destinos")
    args = parser.parse_args()
    if os.geteuid() == 0:
        parser.error("Ejecuta el restaurador con tu cuenta de XFCE, sin sudo.")
    if not hasattr(tarfile, "data_filter"):
        parser.error("Se necesita una versión de Python que incluya tarfile.data_filter.")
    home = Path.home()
    config = xdg("XDG_CONFIG_HOME", ".config")
    data = xdg("XDG_DATA_HOME", ".local/share")
    state = xdg("XDG_STATE_HOME", ".local/state") / "xfce-win11"
    snapshot = latest_backup()
    visibility = json.loads((snapshot / "estado_sistema.json").read_text(encoding="utf-8")).get(
        "app_red_visible"
    )
    print(f"Respaldo verificado: {snapshot.name}", flush=True)
    with tempfile.TemporaryDirectory(prefix="xfce-restaurar-") as tmp:
        files, channels = prepare(snapshot, Path(tmp), home, config, data)
        if args.simular:
            for target in files.values():
                print(target)
            return
        state.mkdir(parents=True, exist_ok=True)
        with (state / "restauracion.lock").open("a", encoding="utf-8") as lock:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError as error:
                raise RuntimeError("Ya hay una restauración en curso para esta cuenta.") from error
            processes = matching_processes(config)
            if "xfce4-panel" in processes and os.environ.get("DISPLAY"):
                apply_live(files, channels, config, home, state, visibility)
                print("Diseño de XFCE restaurado en esta sesión.")
            elif processes:
                raise RuntimeError("XFCE sigue activo. Ejecuta el restaurador en XFCE o con la sesión cerrada.")
            else:
                install(files, state)
                network_icon(visibility, live=False)
                print("Diseño de XFCE restaurado. Se mostrará al iniciar sesión.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, ValueError, ET.ParseError, tarfile.TarError,
            subprocess.CalledProcessError) as error:
        sys.exit(f"No se pudo restaurar el diseño de XFCE. {error}")
