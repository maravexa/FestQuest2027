#!/usr/bin/env python3
"""Boot a packaged Linux TCG build on an isolated X11 display and close its window.

Requires Xvfb, libX11 and software OpenGL. Sends WM_DELETE_WINDOW to the game's
own window after the TCG scene/menu audio load, exercising production shutdown.
This is startup/window-close coverage, not packaged gameplay or persistence.
"""
from __future__ import annotations
import argparse
import ctypes as c
import ctypes.util
import hashlib
import json
import os
from pathlib import Path
import re
import select
import shutil
import subprocess
import sys
import tempfile
import time

ERROR = re.compile(r"SCRIPT ERROR:|(?:^|\s)ERROR:|ObjectDB instances.*leaked at exit|Leaked instance:", re.M)


class ClientData(c.Union):
    _fields_ = [("bytes", c.c_char * 20), ("shorts", c.c_short * 10), ("longs", c.c_long * 5)]


class ClientMessage(c.Structure):
    _fields_ = [("type", c.c_int), ("serial", c.c_ulong), ("send_event", c.c_int),
                ("display", c.c_void_p), ("window", c.c_ulong), ("message_type", c.c_ulong),
                ("format", c.c_int), ("data", ClientData)]


class XEvent(c.Union):
    _fields_ = [("client", ClientMessage), ("padding", c.c_long * 24)]


class X11:
    """The small Xlib surface needed for PID discovery and a standard close event."""
    def __init__(self, display_name: str):
        self.lib = c.CDLL(ctypes.util.find_library("X11"))
        functions = {
            "XOpenDisplay": ([c.c_char_p], c.c_void_p),
            "XDefaultRootWindow": ([c.c_void_p], c.c_ulong),
            "XInternAtom": ([c.c_void_p, c.c_char_p, c.c_int], c.c_ulong),
            "XQueryTree": ([c.c_void_p, c.c_ulong, c.POINTER(c.c_ulong), c.POINTER(c.c_ulong), c.POINTER(c.POINTER(c.c_ulong)), c.POINTER(c.c_uint)], c.c_int),
            "XGetWindowProperty": ([c.c_void_p, c.c_ulong, c.c_ulong, c.c_long, c.c_long, c.c_int, c.c_ulong, c.POINTER(c.c_ulong), c.POINTER(c.c_int), c.POINTER(c.c_ulong), c.POINTER(c.c_ulong), c.POINTER(c.POINTER(c.c_ubyte))], c.c_int),
            "XSendEvent": ([c.c_void_p, c.c_ulong, c.c_int, c.c_long, c.POINTER(XEvent)], c.c_int),
            "XFlush": ([c.c_void_p], c.c_int),
            "XFree": ([c.c_void_p], c.c_int),
            "XCloseDisplay": ([c.c_void_p], c.c_int),
        }
        for name, (arguments, result) in functions.items():
            function = getattr(self.lib, name)
            function.argtypes, function.restype = arguments, result
        self.display = self.lib.XOpenDisplay(display_name.encode())
        if not self.display:
            raise RuntimeError("Cannot connect to disposable Xvfb display")
        # Xvfb has no window manager to seed ICCCM atoms. Godot asks for an existing
        # WM_DELETE_WINDOW atom during initialization, so create it before launch.
        for atom in (b"WM_PROTOCOLS", b"WM_DELETE_WINDOW", b"_NET_WM_PID"):
            self.lib.XInternAtom(self.display, atom, 0)
        self.lib.XFlush(self.display)

    def window_for_pid(self, pid: int) -> int | None:
        root, parent, count = c.c_ulong(), c.c_ulong(), c.c_uint()
        children = c.POINTER(c.c_ulong)()
        if not self.lib.XQueryTree(self.display, self.lib.XDefaultRootWindow(self.display), c.byref(root), c.byref(parent), c.byref(children), c.byref(count)):
            return None
        try:
            for index in range(count.value):
                window = children[index]
                actual_type, actual_format, items, remaining = c.c_ulong(), c.c_int(), c.c_ulong(), c.c_ulong()
                data = c.POINTER(c.c_ubyte)()
                atom = self.lib.XInternAtom(self.display, b"_NET_WM_PID", 0)
                status = self.lib.XGetWindowProperty(self.display, window, atom, 0, 1, 0, 0,
                    c.byref(actual_type), c.byref(actual_format), c.byref(items), c.byref(remaining), c.byref(data))
                try:
                    if status == 0 and items.value == 1 and actual_format.value == 32 and c.cast(data, c.POINTER(c.c_ulong))[0] == pid:
                        return int(window)
                finally:
                    if data:
                        self.lib.XFree(data)
        finally:
            if children:
                self.lib.XFree(children)
        return None

    def request_close(self, window: int) -> None:
        event = XEvent()
        event.client.type = 33  # ClientMessage, as defined by X11/X.h.
        event.client.send_event = 1
        event.client.display = self.display
        event.client.window = window
        event.client.message_type = self.lib.XInternAtom(self.display, b"WM_PROTOCOLS", 0)
        event.client.format = 32
        event.client.data.longs[0] = self.lib.XInternAtom(self.display, b"WM_DELETE_WINDOW", 0)
        if not self.lib.XSendEvent(self.display, window, 0, 0, c.byref(event)):
            raise RuntimeError("X11 refused the native window-close event")
        self.lib.XFlush(self.display)

    def close(self) -> None:
        self.lib.XCloseDisplay(self.display)


def digest(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--executable", type=Path, required=True)
    parser.add_argument("--output", type=Path, help="New evidence directory")
    parser.add_argument("--timeout", type=float, default=90)
    args = parser.parse_args()
    executable = args.executable.resolve()
    if not sys.platform.startswith("linux") or not executable.is_file() or not os.access(executable, os.X_OK):
        parser.error("Supply an executable Linux export on a Linux host")
    if not shutil.which("Xvfb") or not ctypes.util.find_library("X11"):
        parser.error("Install Xvfb and libX11 for the native window-close smoke")
    if args.timeout <= 0:
        parser.error("--timeout must be positive")
    output = args.output.resolve() if args.output else Path(tempfile.mkdtemp(prefix="festquest-tcg-export-smoke-"))
    if args.output:
        output.mkdir(parents=True, exist_ok=False)
    env = os.environ.copy()
    for key, folder in (("XDG_DATA_HOME", "data"), ("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache"), ("HOME", "home")):
        directory = output / "profile" / folder
        directory.mkdir(parents=True)
        env[key] = str(directory)
    env["TCG_CONTRACT_USER_ROOT"] = str(output / "profile/data")
    env["LIBGL_ALWAYS_SOFTWARE"] = "1"
    packed = executable.with_suffix(".pck")
    files = [executable] + ([packed] if packed.is_file() else [])
    baseline = {str(p): digest(p) for p in files}
    command = [str(executable), "--display-driver", "x11", "--audio-driver", "Dummy",
               "--rendering-method", "gl_compatibility", "--verbose", "--", "--no-mods"]
    log = output / "output.log"
    started = time.monotonic()
    code, failure, window = None, None, None
    timed_out, scene_seen, menu_audio_seen, close_sent = False, False, False, False
    display_name = None
    with (output / "xvfb.log").open("w") as server_log, log.open("w") as stream:
        with subprocess.Popen(["Xvfb", "-displayfd", "1", "-screen", "0", "1280x720x24", "-nolisten", "tcp"],
                              stdout=subprocess.PIPE, stderr=server_log, text=True, env=env) as server:
            x11 = None
            try:
                if not select.select([server.stdout], [], [], min(args.timeout, 15))[0]:
                    raise RuntimeError("Xvfb did not report a display")
                number = server.stdout.readline().strip()
                if not number.isdigit():
                    raise RuntimeError("Xvfb failed to allocate a display")
                display_name = ":" + number
                env["DISPLAY"] = display_name
                x11 = X11(display_name)
                with subprocess.Popen(command, cwd=output, env=env, stdout=stream, stderr=subprocess.STDOUT) as process:
                    try:
                        deadline = started + args.timeout
                        while process.poll() is None and time.monotonic() < deadline:
                            text = log.read_text(errors="replace")
                            scene_seen = "Completed load for: 'res://icons_tcg/scenes/tcg_main.tscn'" in text
                            menu_audio_seen = "Loading resource: res://assets/audio/music/menu_theme.ogg" in text
                            window = x11.window_for_pid(process.pid)
                            if window is not None and scene_seen and menu_audio_seen:
                                # These loads reach TCGMainController._ready/AudioMgr.play_music.
                                # X11 delivers the queued close through the normal event loop.
                                x11.request_close(window)
                                close_sent = True
                                break
                            time.sleep(0.1)
                        remaining = deadline - time.monotonic()
                        if remaining <= 0:
                            raise subprocess.TimeoutExpired(command, args.timeout)
                        code = process.wait(timeout=remaining)
                    except subprocess.TimeoutExpired:
                        timed_out = True
                        process.kill()
                        process.wait()
                    finally:
                        if process.poll() is None:
                            process.kill()
                            process.wait()
            except (OSError, RuntimeError) as error:
                failure = str(error)
            finally:
                if x11 is not None:
                    x11.close()
                server.terminate()
                try:
                    server.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    server.kill()
                    server.wait()
    text = log.read_text(errors="replace")
    errors = [line for line in text.splitlines() if ERROR.search(line)]
    engine_banner = re.search(r"^Godot Engine v[^\n]+", text, re.M)
    renderer = next((line for line in text.splitlines() if "OpenGL API" in line), None)
    changed = any(digest(p) != baseline[str(p)] for p in files)
    passed = code == 0 and not timed_out and failure is None and engine_banner is not None and renderer is not None \
        and scene_seen and menu_audio_seen and close_sent and not errors and not changed
    report = {"pass": passed, "returncode": code, "timed_out": timed_out, "failure": failure, "errors": errors,
              "engine": engine_banner[0] if engine_banner else None, "renderer": renderer, "command": command,
              "display": display_name, "window": window, "tcg_scene_loaded": scene_seen,
              "menu_audio_loaded": menu_audio_seen, "native_close_sent": close_sent,
              "seconds": round(time.monotonic() - started, 2), "log": log.name, "log_sha256": digest(log),
              "artifact_sha256": baseline, "artifact_changed_during_run": changed,
              "profile": "new disposable home and XDG directories; no personal data copied",
              "coverage": "Packaged Linux X11/software-OpenGL startup, TCG menu/audio load and production native window-close shutdown",
              "limits": "No packaged gameplay/persistence assertions, visual-quality or audible-output check, or other-platform certification"}
    (output / "results.json").write_text(json.dumps(report, indent=2) + "\n")
    print(f"Evidence: {output}\n{'PASS' if passed else 'FAIL'} exported startup/close: exit={code}, errors={len(errors)}, timeout={timed_out}, close={close_sent}", flush=True)
    return 0 if passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
