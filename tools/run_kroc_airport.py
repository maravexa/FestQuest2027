#!/usr/bin/env python3
"""Run the KROC Godot slice in isolation, including from a sparse checkout."""

import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=shutil.which("godot") or "godot-native")
    parser.add_argument("--check", action="store_true", help="run the headless regression check")
    args = parser.parse_args()
    source = Path(__file__).resolve().parents[1]
    with tempfile.TemporaryDirectory(prefix="festquest-kroc-") as scratch:
        project = Path(scratch)
        module = Path("ff27/airports/kroc")
        shutil.copytree(source / module, project / module)
        (project / "tools").mkdir()
        check = Path("tools/verify_kroc_airport.gd")
        shutil.copyfile(source / check, project / check)
        (project / "project.godot").write_text(
            'config_version=5\n[application]\nconfig/name="FestQuest KROC"\n'
            'run/main_scene="res://ff27/airports/kroc/observatory.tscn"\n'
            '[display]\nwindow/size/viewport_width=1100\nwindow/size/viewport_height=680\n'
            'window/stretch/mode="canvas_items"\n[rendering]\nrenderer/rendering_method="gl_compatibility"\n'
        )
        env = os.environ.copy()
        for key in ("XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME"):
            env[key] = str(project / key.lower())
        command = [args.godot, "--path", scratch, "--log-file", str(project / "godot.log")]
        if args.check:
            command += ["--headless", "--script", f"res://{check.as_posix()}"]
        return subprocess.run(command, env=env, check=False).returncode


if __name__ == "__main__":
    raise SystemExit(main())
