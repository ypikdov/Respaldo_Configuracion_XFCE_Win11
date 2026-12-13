"""Aplica el perfil mediante el servicio de configuración de XFCE activo."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import xml.etree.ElementTree as ET

from gi.repository import Gio, GLib

from restaurar_perfil import (
    ASSETS, CHANNELS, TAP_WIN, WINDOW_ACTIONS, child, configure_wallpaper,
    find_xcape, install, load_channel, prepare, write_channel, xdg,
)

PANEL = "xfce4-panel"
SIGNATURES = {"string": "s", "bool": "b", "int": "i", "uint": "u", "double": "d"}


def value(element):
    kind = element.get("type")
    raw = element.get("value")
    if kind == "array":
        return GLib.Variant("av", [value(item) for item in element.findall("value")])
    if kind == "bool":
        raw = raw == "true"
    elif kind in ("int", "uint"):
        raw = int(raw)
    elif kind == "double":
        raw = float(raw)
    return GLib.Variant(SIGNATURES[kind], raw)


def properties(element, prefix=""):
    for prop in element.findall("property"):
        key = f"{prefix}/{prop.get('name')}"
        if prop.get("type") in (*SIGNATURES, "array"):
            yield key, value(prop)
        yield from properties(prop, key)


class Xfconf:
    def __init__(self):
        self.bus = Gio.bus_get_sync(Gio.BusType.SESSION)

    def call(self, method, signature, *args):
        return self.bus.call_sync(
            "org.xfce.Xfconf", "/org/xfce/Xfconf", "org.xfce.Xfconf", method,
            GLib.Variant(signature, args), None, Gio.DBusCallFlags.NONE, 5000, None,
        )

    def all(self, channel):
        items = self.call("GetAllProperties", "(ss)", channel, "/").get_child_value(0)
        result = {}
        for index in range(items.n_children()):
            pair = items.get_child_value(index)
            result[pair.get_child_value(0).get_string()] = pair.get_child_value(1).get_variant()
        return result

    def set(self, channel, key, setting):
        self.call("SetProperty", "(ssv)", channel, key, setting)

    def reset(self, channel, key):
        self.call("ResetProperty", "(ssb)", channel, key, False)


def panel_running():
    return subprocess.run(
        ["pgrep", "-u", str(os.getuid()), "-x", PANEL], stdout=subprocess.DEVNULL,
        check=False,
    ).returncode == 0


def start_panel(log):
    if not panel_running():
        with log.open("ab") as output:
            proc = subprocess.Popen([PANEL], stdout=output, stderr=output, start_new_session=True)
            time.sleep(2)
            if proc.poll() not in (None, 0) or not panel_running():
                raise RuntimeError(f"No se pudo iniciar el panel. Consulta {log}")


def wallpaper_outputs(desktop):
    display = subprocess.run(["xrandr", "--query"], capture_output=True, text=True, check=False)
    screen = child(child(desktop, "backdrop"), "screen0")
    for line in display.stdout.splitlines():
        fields = line.split()
        if len(fields) >= 2 and fields[1] == "connected":
            child(screen, f"monitor{fields[0]}")


def main():
    if os.geteuid() == 0:
        raise RuntimeError("Ejecuta el instalador con la cuenta de la sesión XFCE.")
    xfconf = Xfconf()
    if not xfconf.all(PANEL) or not panel_running():
        raise RuntimeError("Se necesita una sesión gráfica de XFCE con el panel activo.")

    config = xdg("XDG_CONFIG_HOME", ".config")
    data = xdg("XDG_DATA_HOME", ".local/share")
    state = xdg("XDG_STATE_HOME", ".local/state") / "xfce-win11"
    with tempfile.TemporaryDirectory(prefix="perfil-win11-") as tmp:
        stage = Path(tmp)
        files = prepare(stage, config, data)
        desktop = ET.parse(stage / "xfce4-desktop.xml").getroot()
        wallpaper_outputs(desktop)
        configure_wallpaper(desktop, load_channel(config, "displays"), data / "xfce-win11/fondo.jpg")
        write_channel(stage / "xfce4-desktop.xml", desktop)
        subprocess.run(["gtk-update-icon-cache", "-q", "-f", str(stage / ASSETS[1])], check=True)

        originals = {}
        updates = {}
        for source, target in files.items():
            if target.parent != config / CHANNELS:
                continue
            name = source.stem
            current = xfconf.all(name)
            originals[name] = current
            profile = dict(properties(ET.parse(source).getroot()))
            saved = dict(properties(load_channel(config, name)))
            if name == PANEL:
                updates[name] = profile
            else:
                updates[name] = {
                    key: proposed for key, proposed in profile.items()
                    if saved.get(key) != proposed and current.get(key) != proposed
                }
        # El indicador de paneles activos se actualiza después de sus complementos.
        panel_count = updates[PANEL].pop("/panels")
        updates[PANEL]["/panels"] = panel_count
        subprocess.run([PANEL, "--quit"], check=True)
        try:
            for _ in range(30):
                if not panel_running():
                    break
                time.sleep(0.1)
            else:
                raise RuntimeError("El panel no se cerró a tiempo.")
            backup = install({s: t for s, t in files.items() if t.parent != config / CHANNELS}, state)
            channel_backup = backup / "xfconf"
            channel_backup.mkdir()
            for name, original in originals.items():
                with (channel_backup / f"{name}.gvariant").open("w", encoding="utf-8") as output:
                    print(GLib.Variant("a{sv}", original).print_(True), file=output)
            modified = []
            try:
                keyboard = "xfce4-keyboard-shortcuts"
                obsolete = [
                    *(f"/commands/custom/{key}" for key in ("Super_L", "Super_R", "<Super>")),
                    *(f"/xfwm4/custom/{key}" for key in WINDOW_ACTIONS),
                ]
                for key in obsolete:
                    if key in originals[keyboard]:
                        xfconf.reset(keyboard, key)
                        modified.append((keyboard, key))
                for name, settings in updates.items():
                    for key, setting in settings.items():
                        xfconf.set(name, key, setting)
                        modified.append((name, key))
                for key in originals[PANEL].keys() - updates[PANEL].keys():
                    xfconf.reset(PANEL, key)
                    modified.append((PANEL, key))
            except (GLib.Error, KeyboardInterrupt):
                for name, key in reversed(modified):
                    if key in originals[name]:
                        xfconf.set(name, key, originals[name][key])
                    else:
                        xfconf.reset(name, key)
                raise
        finally:
            start_panel(state / "panel.log")

        for channel, key in (
            ("xsettings", "/Net/ThemeName"), ("xfwm4", "/general/theme"), (PANEL, "/panels")
        ):
            print(f"{channel} {key} = {xfconf.all(channel)[key].unpack()}")
        subprocess.run(["xfdesktop", "--reload"], check=False)
        xcape = find_xcape(data)
        if xcape and subprocess.run(
            ["pgrep", "-u", str(os.getuid()), "-x", "xcape"],
            stdout=subprocess.DEVNULL, check=False,
        ).returncode == 1:
            subprocess.run([xcape, *TAP_WIN], check=True)
        if (config / "autostart/xfce4-clipman-plugin-autostart.desktop").is_file():
            running = subprocess.run(
                ["pgrep", "-u", str(os.getuid()), "-x", "xfce4-clipman"],
                stdout=subprocess.DEVNULL, check=False,
            ).returncode
            if running == 1:
                subprocess.Popen(
                    ["xfce4-clipman"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                    start_new_session=True,
                )


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, GLib.Error, subprocess.CalledProcessError) as error:
        sys.exit(f"No se pudo aplicar el perfil. {error}")
