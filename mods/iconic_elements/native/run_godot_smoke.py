#!/usr/bin/env python3
"""Exercise the built extension in a minimal Godot project with disposable XDG profiles."""
from __future__ import annotations
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import json
import re

HERE = Path(__file__).resolve().parent


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN") or "godot",
                        help="Godot executable; defaults to GODOT_BIN, then godot on PATH")
    args = parser.parse_args()
    if not (HERE / "bin/iconic_elements.gdextension").is_file():
        parser.error("Build the native extension first with build_native.py")
    temporary = Path(tempfile.mkdtemp(prefix="iconic-elements-native-smoke-"))
    (temporary / "project.godot").write_text('config_version=5\n[application]\nconfig/name="IconicElementsNativeSmoke"\n[rendering]\nrenderer/rendering_method="gl_compatibility"\n')
    native = temporary / "mods/iconic_elements/native"
    native.mkdir(parents=True)
    shutil.copytree(HERE / "bin", native / "bin")
    shutil.copy2(HERE / "tests/native_smoke.gd", temporary / "smoke.gd")
    scripts = temporary / "mods/iconic_elements/scripts"
    scripts.mkdir(parents=True)
    rules_revision = json.loads((HERE / "bin/build-info.json").read_text())["rules_revision"]
    version_literal = json.dumps(rules_revision)
    backend = (HERE.parent / "scripts/backend.gd").read_text().replace("Constants.BUILD_VERSION", version_literal)
    (scripts / "backend.gd").write_text(backend)
    incompatible = backend.replace(f"const RULES_REVISION := {version_literal}", 'const RULES_REVISION := "fixture-incompatible"')
    (scripts / "backend_incompatible.gd").write_text(incompatible)
    metrics = temporary / "shared/util/runtime_work_metrics.gd"
    metrics.parent.mkdir(parents=True)
    shutil.copy2(HERE.parents[2] / "shared/util/runtime_work_metrics.gd", metrics)
    env = os.environ.copy()
    for key, directory in [("XDG_DATA_HOME", "data"), ("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache")]:
        env[key] = str(temporary / directory)
    try:
        result = subprocess.run([args.godot, "--headless", "--path", str(temporary), "--script", str(temporary / "smoke.gd")], env=env, capture_output=True, text=True, timeout=60)
        returncode = result.returncode
        output = result.stdout + result.stderr
    except subprocess.TimeoutExpired as error:
        returncode = None
        stdout = error.stdout or b""
        stderr = error.stderr or b""
        output = (stdout.decode(errors="replace") if isinstance(stdout, bytes) else stdout) \
            + (stderr.decode(errors="replace") if isinstance(stderr, bytes) else stderr) \
            + "\nICONIC_ELEMENTS_NATIVE_GODOT_SMOKE TIMEOUT\n"
    (temporary / "run.log").write_text(output)
    print(output, end="")
    print(f"Evidence: {temporary / 'run.log'}")
    errors = re.search(r"SCRIPT ERROR:|(?:^|\s)ERROR:|ObjectDB instances.*leaked at exit|Leaked instance:", output, re.M)
    return 0 if returncode == 0 and "ICONIC_ELEMENTS_NATIVE_GODOT_SMOKE PASS" in output and errors is None else 1


if __name__ == "__main__":
    raise SystemExit(main())
