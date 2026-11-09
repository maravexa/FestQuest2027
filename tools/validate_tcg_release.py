#!/usr/bin/env python3
"""Validate a prepared TCG source snapshot and optionally export review artifacts.

No release is published. Godot/editor checks use disposable Linux XDG profiles.
The default requires an empty import cache; --allow-existing-import-cache explicitly
records a local incremental run instead of claiming a clean import.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import zipfile

from pck_contents import read_pck

ROOT = Path(__file__).resolve().parents[1]
ERROR = re.compile(r"SCRIPT ERROR:|(?:^|\s)ERROR:|^\s*FAIL\b|ObjectDB instances leaked at exit|Leaked instance:", re.M)
PRESETS = {
    "linux": ("Icons TCG — Linux", "IconsTCG.x86_64"),
    "windows": ("Icons TCG — Windows", "IconsTCG.exe"),
}
TEMPLATES = {
    "native": ("godot.linuxbsd.template_release.x86_64", "godot.windows.template_release.x86_64.exe",
               "godot.windows.template_release.x86_64.console.exe"),
    "web": ("web_release_no3d.zip",),
}


def digest(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def source_manifest(project: Path) -> dict[str, str]:
    excluded = {".git", ".godot", "archive", "proposed_docs", "scratchpad", "node_modules", ".venv", "__pycache__"}
    result = {}
    for directory, children, names in os.walk(project):
        children[:] = sorted(name for name in children if name not in excluded
                             and not (Path(directory) == project and name == "build"))
        for name in sorted(names):
            path = Path(directory) / name
            if not path.is_symlink() and path.suffix not in {".import", ".uid", ".pyc"}:
                result[path.relative_to(project).as_posix()] = digest(path)
    return result


def check_iconic_elements_artifact(executable: Path, destination: Path, target: str) -> dict:
    entries = {path for path, _size in read_pck(executable)}
    required = {
        "shared/persistence/recovery-build.json",
        "mods/iconic_elements/mod.json",
        "mods/iconic_elements/scripts/backend.gdc",
        "mods/iconic_elements/native/bin/iconic_elements.gdextension",
    }
    missing = sorted(required - entries)
    if missing:
        raise ValueError(f"{target} export omitted Iconic Elements pack files: {missing}")
    suffix = "so" if target == "linux" else "dll"
    library_name = f"iconic_elements_native.{target}.x86_64.{suffix}"
    library = destination / "mods/iconic_elements/native/bin" / library_name
    if not library.is_file() or library.stat().st_size == 0:
        raise ValueError(f"{target} export omitted native Iconic Elements engine: {library}")
    return {"pack_entries": sorted(required), "native_library": library.relative_to(destination).as_posix(),
            "native_sha256": digest(library)}


def check_templates(project: Path, targets: list[str], version: str, engine: str) -> dict:
    result = {}
    kinds = (["native"] if any(t in targets for t in PRESETS) else []) + (["web"] if "web" in targets else [])
    for kind in kinds:
        folder = project / "build/templates"
        manifest = json.loads((folder / f"{kind}-manifest.json").read_text())
        if manifest.get("schema") != 1 or manifest.get("kind") != kind or manifest.get("godot_version") != version:
            raise ValueError(f"{kind} template manifest does not match pinned Godot {version}")
        if not manifest.get("disable_3d") or (kind == "web" and not manifest.get("threads")):
            raise ValueError(f"{kind} template features do not match the TCG presets")
        revision = manifest.get("source_revision", "")
        engine_revision = engine.rsplit(".", 1)[-1]
        if not re.fullmatch(r"[a-f0-9]{40}", revision) or not re.fullmatch(r"[a-f0-9]{7,40}", engine_revision) or not revision.startswith(engine_revision):
            raise ValueError(f"{kind} template source revision differs from the editor: {engine}")
        builder = project / "tools" / ("build_no3d_templates.sh" if kind == "native" else "build_web_template.sh")
        if manifest.get("builder_sha256") != digest(builder):
            raise ValueError(f"{kind} templates were built with a different builder; rebuild them")
        for name in TEMPLATES[kind]:
            if manifest.get("templates", {}).get(name) != digest(folder / name):
                raise ValueError(f"Custom template hash mismatch: {name}")
        result[kind] = manifest
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", type=Path, default=ROOT)
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--output", type=Path, help="New output directory (default: a new temporary directory)")
    parser.add_argument("--exports", nargs="+", choices=["linux", "windows", "web"], default=[])
    parser.add_argument("--allow-existing-import-cache", action="store_true")
    parser.add_argument("--timeout", type=float, default=900, help="Seconds per import/export step")
    parser.add_argument("--check-timeout", type=float, default=180, help="Seconds per focused contract check")
    args = parser.parse_args()
    args.exports = list(dict.fromkeys(args.exports))
    project = args.project.resolve()
    if not sys.platform.startswith("linux"):
        parser.error("Disposable profile isolation currently supports Linux only")
    if args.timeout <= 0 or args.check_timeout <= 0:
        parser.error("Timeouts must be positive")
    executable = shutil.which(args.godot)
    if executable is None:
        parser.error(f"Godot executable not found: {args.godot}")
    executable = str(Path(executable).absolute())
    if not (project / "project.godot").is_file():
        parser.error("--project must contain project.godot")
    if re.search(r"^config/use_custom_user_dir\s*=\s*true\s*$", (project / "project.godot").read_text(), re.M):
        parser.error("Review custom project user-directory configuration before using XDG isolation")
    cache = project / ".godot"
    has_cache = cache.exists() and any(cache.iterdir())
    if has_cache and not args.allow_existing_import_cache:
        parser.error("Project already has an import cache; prepare a fresh snapshot or explicitly use --allow-existing-import-cache")
    output = args.output.resolve() if args.output else Path(tempfile.mkdtemp(prefix="festquest-tcg-release-"))
    if args.output:
        output.mkdir(parents=True, exist_ok=False)
    if output.is_relative_to(project) and not output.is_relative_to(project / "build"):
        parser.error("Output inside the source tree must be under build/ to avoid changing the source manifest")
    (project / "build").mkdir(exist_ok=True)
    (project / "build/.gdignore").touch()
    (output / "logs").mkdir()
    baseline = source_manifest(project)
    (output / "source-sha256.json").write_text(json.dumps(baseline, indent=2) + "\n")
    report = {"pass": False, "project": str(project), "import": "incremental" if has_cache else "clean",
              "profile": "disposable XDG directories; no personal profile copied", "exports": args.exports,
              "steps": [], "artifacts": {}, "limits": ["Artifacts are not published", "Windows/Web runtime and device certification are separate checks"]}
    print(f"Evidence: {output}", flush=True)

    def run(name: str, command: list[str], timeout: float, marker: str | None = None, extra_env: dict | None = None) -> None:
        env = os.environ.copy()
        profile = output / "profiles" / name
        for key, folder in (("XDG_DATA_HOME", "data"), ("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache")):
            directory = profile / folder
            directory.mkdir(parents=True)
            env[key] = str(directory)
        env["TCG_CONTRACT_USER_ROOT"] = str(profile / "data")
        env.update(extra_env or {})
        log = output / "logs" / f"{name}.log"
        started = time.monotonic()
        timed_out = False
        with log.open("w") as stream:
            with subprocess.Popen(command, cwd=project, env=env, stdout=stream, stderr=subprocess.STDOUT,
                                  start_new_session=True) as process:
                try:
                    code = process.wait(timeout=timeout)
                except subprocess.TimeoutExpired:
                    timed_out = True
                    code = None
                    # An export shell can own a Godot child; retire the entire timed-out step.
                    os.killpg(process.pid, signal.SIGKILL)
                    process.wait()
        text = log.read_text(errors="replace")
        errors = [line for line in text.splitlines() if ERROR.search(line)]
        complete = marker is None or re.search(marker, text, re.M) is not None
        passed = code == 0 and not timed_out and not errors and complete
        report["steps"].append({"name": name, "pass": passed, "returncode": code, "timed_out": timed_out,
                                "completion_marker": complete, "errors": errors, "command": command,
                                "seconds": round(time.monotonic() - started, 2), "log": str(log.relative_to(output)),
                                "sha256": digest(log)})
        print(f"{'PASS' if passed else 'FAIL'} {name}: exit={code}, errors={len(errors)}, completion={complete}", flush=True)
        if not passed:
            raise ValueError(f"{name} failed; see {log}")

    try:
        version = (project / ".godot-version").read_text().strip()
        engine = subprocess.check_output([executable, "--version"], text=True, timeout=15).strip()
        if not re.fullmatch(r"\d+\.\d+\.\d+", version) or not engine.startswith(version + ".stable."):
            raise ValueError(f"Expected pinned Godot {version}.stable; got {engine}")
        report["engine"] = engine
        report["templates"] = check_templates(project, args.exports, version, engine)
        run("import", [executable, "--headless", "--path", str(project), "--editor", "--import", "--", "--no-mods"], args.timeout)
        run("documentation", [sys.executable, str(project / "tools/verify_tcg_docs.py")], args.timeout, r"^TCG_DOCS: PASS ")
        contracts = output / "contracts"
        run("contracts", [sys.executable, str(project / "tools/run_tcg_contract_checks.py"), "--godot", executable,
                          "--timeout", str(args.check_timeout), "--output", str(contracts)], args.check_timeout * 30)
        contract_results = json.loads((contracts / "results.json").read_text())
        if not contract_results.get("pass") or not contract_results.get("checks"):
            raise ValueError("Focused contract gate did not complete successfully")
        report["contract_checks"] = len(contract_results["checks"])
        artifacts = output / "artifacts"
        for target in args.exports:
            destination = artifacts / target
            destination.mkdir(parents=True)
            if target == "web":
                # Reuse the product's packaging/size/header checks with the selected editor.
                launcher_dir = output / "engine-bin"
                launcher_dir.mkdir(exist_ok=True)
                (launcher_dir / "godot").symlink_to(executable)
                run("export-web", ["bash", str(project / "tools/build_web.sh")], args.timeout,
                    extra_env={"PATH": str(launcher_dir) + os.pathsep + os.environ.get("PATH", "")})
                shutil.copytree(project / "build/iconstcg_web_dist", destination, dirs_exist_ok=True)
            else:
                preset, filename = PRESETS[target]
                run(f"export-{target}", [executable, "--headless", "--path", str(project), "--export-release",
                                        preset, str(destination / filename)], args.timeout)
                if not (destination / filename).is_file() or not (destination / filename).stat().st_size:
                    raise ValueError(f"Export did not create {filename}")
                native_mod = check_iconic_elements_artifact(destination / filename, destination, target)
            files = {p.relative_to(destination).as_posix(): digest(p) for p in sorted(destination.rglob("*")) if p.is_file()}
            if not files:
                raise ValueError(f"Empty export artifact: {target}")
            package = artifacts / f"IconsTCG-{target}.zip"
            with zipfile.ZipFile(package, "w", zipfile.ZIP_DEFLATED) as archive:
                for relative in files:
                    archive.write(destination / relative, relative)
            report["artifacts"][target] = {"files": files, "package": str(package.relative_to(output)), "sha256": digest(package)}
            if target != "web":
                report["artifacts"][target]["iconic_elements"] = native_mod
        report["pass"] = True
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        report["failure"] = str(error)
        print(f"FAIL: {error}", file=sys.stderr, flush=True)
    finally:
        after = source_manifest(project)
        changed = sorted(path for path in baseline.keys() | after.keys() if baseline.get(path) != after.get(path))
        report["sources_changed_during_run"] = changed
        if changed:
            report["pass"] = False
            print(f"FAIL: {len(changed)} source files changed during validation", file=sys.stderr, flush=True)
        (output / "results.json").write_text(json.dumps(report, indent=2) + "\n")
    return 0 if report["pass"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
