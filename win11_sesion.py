"""Inicia los componentes del tema en el entorno de la sesión gráfica."""

import os
from pathlib import Path
import subprocess
import sys


def restricted():
    return any(line.split() == ["NoNewPrivs:", "1"]
               for line in Path("/proc/self/status").read_text().splitlines())


def service_command(command, environment=None, *, wait=False):
    options = ["systemd-run", "--user", "--quiet", "--collect",
               "--property=Type=exec", "--property=ExitType=cgroup"]
    if wait:
        options.append("--wait")
    for name in ("DISPLAY", "XAUTHORITY", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME"):
        if name in os.environ:
            options.append(f"--setenv={name}={os.environ[name]}")
    for name, value in (environment or {}).items():
        options.append(f"--setenv={name}={value}")
    return [*options, "--", *command]


def check_session_launcher():
    if restricted():
        probe = ["/usr/bin/grep", "-Eq", r"^NoNewPrivs:[[:space:]]+0$", "/proc/self/status"]
        result = subprocess.run(service_command(probe, wait=True), check=False)
        if result.returncode:
            raise RuntimeError("El gestor de usuario no pudo iniciar los componentes del tema. "
                               "Ejecuta la restauración desde la sesión gráfica de XFCE.")


def start(command, log, environment=None):
    if restricted():
        subprocess.run(service_command(command, environment), stdout=log, check=True)
    else:
        subprocess.Popen(command, env={**os.environ, **(environment or {})},
                         stdout=log, stderr=log, start_new_session=True)


if __name__ == "__main__":
    command = sys.argv[1:]
    if restricted():
        command = service_command(command)
    os.execvp(command[0], command)
