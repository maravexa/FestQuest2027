#!/usr/bin/env python3
"""Prepare and verify full Mini3D Empire acceptance artifacts; never perform exports.

prepare instruments an explicitly supplied plain, isolated full-product source copy.
It refuses Git checkouts, records every fixture/boot transformation and prints the
import/export commands for the export owner. verify accepts two existing Linux
artifacts: an unmodified launcher product and its separately instrumented sibling.
Their production .gdc sets/bytes and packaged provenance must match before tests.
All engine processes use newly created disposable XDG/profile directories.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time

from empire_export_pack import Pack, PackError
from smoke_tcg_export import X11

ROOT = Path(__file__).resolve().parents[1]
FIXTURE_ROOT = "empire_export_validation"
BOOT_NAME = "empire_product_export_boot.tscn"
PRESET = "Icons Mini 3D — Linux"
MANIFEST = "shared/persistence/recovery-build.json"
ASSET_MANIFEST = "shared/data/asset_manifest.json"
CODEC = "empire_icon/scripts/persistence/ei_world_codec.gd"
HELPER = "shared/persistence/recovery_build_identity.gd"
ERRORS = re.compile(r"SCRIPT ERROR:|(?:^|\s)ERROR:|^\s*FAIL\b|ObjectDB instances.*leaked at exit|Leaked instance:", re.M)
PROVENANCE = r"^EMPIRE PRODUCT PROVENANCE: PASS \(0 failures; compiled export\)$"
FIXTURES = ("verify_empire_recovery", "verify_empire_restart", "verify_empire_session", "verify_empire_session_restart", "verify_empire_save_performance")
CASES = {
    "provenance": [(None, r"^EMPIRE PRODUCT PROVENANCE: PASS \(0 failures\)$")],
    "launch": [(None, r"^EMPIRE PRODUCT LAUNCH: PASS \(0 failures\)$")],
    "world-restart": [("--ei-restart=" + stage, rf"^EMPIRE RESTART: PASS \[{stage}\] \([0-9]+ checks, 0 failures\)$") for stage in ("seed", "continue", "compare")],
    "session-restart": [("--ei-session-restart=" + stage, rf"^EMPIRE SESSION RESTART: PASS \[{stage}\] \(0 failures\)$") for stage in ("seed", "terminal", "settle", "verify")],
    "save-performance": [("--ei-save-performance=profile", r"^EMPIRE SAVE PERFORMANCE: PASS \[profile\] \(0 failures\)$")],
}


def sha(path: Path) -> str:
    result = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""): result.update(block)
    return result.hexdigest()


def write_json(path: Path, value: object) -> None:
    path.write_text(json.dumps(value, indent=2, sort_keys=True) + "\n")


def script_sources(project: Path) -> dict[str, str]:
    result = {}
    for folder, children, names in os.walk(project):
        children[:] = sorted(name for name in children if name not in {".git", ".godot", "build", "target", "__pycache__", FIXTURE_ROOT})
        for name in sorted(names):
            path = Path(folder) / name
            if path.suffix == ".gd" and not path.is_symlink(): result[path.relative_to(project).as_posix()] = sha(path)
    return result


def plain_project(project: Path) -> None:
    if not (project / "project.godot").is_file(): raise ValueError("Supply a prepared full Godot source copy")
    if (project / ".git").exists(): raise ValueError("Refusing to instrument a Git checkout/worktree; first make a plain isolated full-product copy")
    for relative in ("empire_icon/assets", "ff27/assets/characters", "ff27/assets/terrain"):
        if not (project / relative).is_dir(): raise ValueError("Prepared Mini3D source is missing required 3D root: " + relative)
    config = (project / "export_presets.cfg").read_text()
    sections = re.findall(r"^\[preset\.(\d+)\]\n(.*?)(?=^\[preset\.\d+\]|\Z)", config, re.M | re.S)
    selected = [body for _number, body in sections if f'name="{PRESET}"' in body]
    if len(selected) != 1: raise ValueError("Prepared source must retain the existing Mini3D Linux preset")
    section = selected[0]
    match = re.search(r'^custom_features="([^"]*)"$', section, re.M)
    features = set(match[1].split(",")) if match else set()
    if not {"icons_mini", "season_s25"} <= features or features & {"mini_2d", "tcg_only"}:
        raise ValueError("Expected full S25 Mini3D features, without Mini2D/TCG stripping")
    if not re.search(r"^script_export_mode=2$", section, re.M): raise ValueError("Acceptance requires the existing compiled-script export mode")


def environment(base: Path) -> dict[str, str]:
    env = os.environ.copy()
    for key, name in (("XDG_DATA_HOME", "data"), ("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache")):
        directory = base / name
        directory.mkdir(parents=True, exist_ok=False)
        env[key] = str(directory)
    env["TCG_CONTRACT_USER_ROOT"] = str(base / "data")
    env["LIBGL_ALWAYS_SOFTWARE"] = "1"
    return env


def prepare(args) -> int:
    project, output = args.project.resolve(), args.output.resolve()
    plain_project(project)
    if output.exists() or project == output or project in output.parents: raise ValueError("Preparation evidence must be a new directory outside the prepared project")
    target = project / FIXTURE_ROOT
    if target.exists(): raise ValueError("Existing diagnostic fixture root is preserved; use a fresh plain copy")
    original = (project / "project.godot").read_bytes()
    text = original.decode()
    if not re.search(r'^run/main_scene.icons_mini="res://icons_mini/scenes/mini_main.tscn"$', text, re.M):
        raise ValueError("Prepared project must still have its normal Mini3D launcher boot")
    sources = script_sources(project)
    copies = {}
    pending = {}
    for name in FIXTURES:
        for suffix in (".gd", ".tscn"):
            source = project / "tools" / (name + suffix)
            pending[source.name] = (source, source.read_text().replace("res://tools/", "res://" + FIXTURE_ROOT + "/").encode())
    for name in ("empire_product_export_boot.gd", "empire_product_export_probe.gd", BOOT_NAME):
        source = ROOT / "tools/fixtures" / name
        pending[name] = (source, source.read_text().replace("res://tools/fixtures/", "res://" + FIXTURE_ROOT + "/").encode())
    boot = "res://" + FIXTURE_ROOT + "/" + BOOT_NAME
    transformed, count = re.subn(r'^(run/main_scene(?:\.icons_mini)?)="[^\n]*"$', lambda match: match[1] + "=" + json.dumps(boot), text, flags=re.M)
    if count != 2: raise ValueError("Expected exactly the normal and Mini3D main-scene settings")
    output.mkdir(parents=True)
    (output / "project.godot.original").write_bytes(original)
    target.mkdir()
    for name, (source, payload) in pending.items():
        destination = target / name
        destination.write_bytes(payload)
        copies[name] = {"input": str(source), "input_sha256": sha(source), "copy_sha256": sha(destination)}
    (project / "project.godot").write_text(transformed)
    if script_sources(project) != sources: raise ValueError("Production source changed during instrumentation")
    artifacts = output / "artifacts"
    artifacts.mkdir()
    editor = environment(output / "editor")
    prefixes = ["env"] + [key + "=" + editor[key] for key in ("XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME", "TCG_CONTRACT_USER_ROOT")]
    plan = {"schema": 1, "project": str(project), "preset": PRESET, "fixture_root": FIXTURE_ROOT,
            "normal_boot": "res://icons_mini/scenes/mini_main.tscn", "diagnostic_boot": boot,
            "project_before_sha256": hashlib.sha256(original).hexdigest(), "project_after_sha256": sha(project / "project.godot"),
            "production_sources": sources, "preset_sha256": sha(project / "export_presets.cfg"), "fixtures": copies,
            "scope": "Only diagnostic fixtures and two boot settings changed; no production scripts, resources or export preset changed",
            "commands": {"import": prefixes + [str(args.godot), "--headless", "--editor", "--path", str(project), "--import", "--quit", "--", "--no-mods"],
                         "export": prefixes + [str(args.godot), "--headless", "--path", str(project), "--export-release", PRESET, str(artifacts / "EmpireProductDiagnostic.x86_64")]}}
    write_json(output / "plan.json", plan)
    print("Diagnostic preparation ready: " + str(output / "plan.json"))
    print("No import or export was executed. Export owner runs the recorded commands.")
    return 0


def check_plan(plan_path: Path) -> tuple[dict, Path]:
    plan = json.loads(plan_path.read_text())
    project = Path(plan["project"])
    plain_project(project)
    if sha(project / "project.godot") != plan["project_after_sha256"] or sha(project / "export_presets.cfg") != plan["preset_sha256"]:
        raise ValueError("Prepared boot or preset differs from recorded diagnostic transformations")
    if script_sources(project) != plan["production_sources"]: raise ValueError("Production source changed after diagnostic preparation")
    for name, row in plan["fixtures"].items():
        if sha(project / FIXTURE_ROOT / name) != row["copy_sha256"]: raise ValueError("Diagnostic fixture changed after preparation: " + name)
    return plan, project


def _json_entry(pack: Pack, path: str) -> dict:
    value = json.loads(pack.read_bytes(path).rstrip(b"\0"))
    if not isinstance(value, dict): raise ValueError("Expected packaged JSON object: " + path)
    return value


def _provenance(envelope: dict) -> dict:
    record = envelope.get("record")
    if set(envelope) != {"record", "checksum"} or not isinstance(record, dict) or set(record) != {"schema", "sources", "native"} or record["schema"] != 1:
        raise ValueError("Invalid packaged provenance schema")
    sources, native = record["sources"], record["native"]
    if not isinstance(sources, dict) or not 1 <= len(sources) <= 512 or not isinstance(native, dict) or len(native) > 3:
        raise ValueError("Invalid packaged provenance source/native maps")
    for path, value in sources.items():
        if not isinstance(path, str) or not path.startswith("res://") or not path.endswith(".gd") or ".." in path or "\\" in path or not isinstance(value, str) or not re.fullmatch("[0-9a-f]{64}", value):
            raise ValueError("Invalid packaged provenance source entry")
    allowed = {"iconic_elements_native.linux.x86_64.so", "iconic_elements_native.windows.x86_64.dll", "libiconic_elements_native.android.arm64.so"}
    for name, value in native.items():
        if name not in allowed or not isinstance(value, dict) or set(value) != {"sha256", "rules_revision"} or not isinstance(value["rules_revision"], str) or not value["rules_revision"] or not isinstance(value["sha256"], str) or not re.fullmatch("[0-9a-f]{64}", value["sha256"]):
            raise ValueError("Invalid packaged provenance native entry")
    canonical = json.dumps(record, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode()
    if envelope["checksum"] != hashlib.sha256(canonical).hexdigest(): raise ValueError("Invalid packaged provenance checksum")
    return record


def _resolve(pack: Pack, source: str) -> bool:
    path = source.removeprefix("res://")
    if path in pack.entries: return True
    for suffix in (".remap", ".import"):
        if path + suffix not in pack.entries: continue
        text = pack.read_bytes(path + suffix).decode().rstrip("\0")
        destinations = re.findall(r'^path(?:\.[^=]+)?="res://([^"\n]+)"$', text, re.M)
        if destinations and all(destination in pack.entries for destination in destinations): return True
    return False


def inspect_pair(production: Path, diagnostic: Path, project: Path) -> dict:
    if production == diagnostic: raise ValueError("Normal and diagnostic artifacts must be separate files")
    with Pack(production) as normal, Pack(diagnostic) as test:
        pinned = tuple(int(part) for part in (project / ".godot-version").read_text().strip().split("."))
        if normal.engine_version != pinned or test.engine_version != pinned:
            raise ValueError("Pack engine versions differ from the prepared project's pinned Godot")
        normal_scripts = {path for path in normal.entries if path.endswith(".gdc")}
        diagnostic_scripts = {path for path in test.entries if path.endswith(".gdc") and not path.startswith(FIXTURE_ROOT + "/")}
        if any(path.startswith(FIXTURE_ROOT + "/") for path in normal.entries): raise ValueError("Normal artifact contains diagnostic instrumentation")
        if normal_scripts != diagnostic_scripts: raise ValueError("Production compiled-script sets differ between artifacts")
        hashes = {}
        for path in sorted(normal_scripts):
            value = normal.sha256(path)
            if value != test.sha256(path): raise ValueError("Production compiled script differs: " + path)
            hashes[path] = value
        required = [CODEC[:-3] + ".gdc", "empire_icon/scripts/world/ei_world.gdc", "empire_icon/scripts/persistence/ei_session_coordinator.gdc", HELPER[:-3] + ".gdc"]
        if not all(path in normal.entries for path in required): raise ValueError("Missing required production Empire compiled owners")
        if any(path.endswith(".gd") for path in normal.entries) or any(path.startswith("tools/") for path in normal.entries):
            raise ValueError("Normal product unexpectedly includes raw GDScript or tool fixtures")
        if FIXTURE_ROOT + "/empire_product_export_boot.gdc" not in test.entries: raise ValueError("Diagnostic artifact omitted its included fixture boot")
        normal_manifest, diagnostic_manifest = _json_entry(normal, MANIFEST), _json_entry(test, MANIFEST)
        if normal_manifest != diagnostic_manifest: raise ValueError("Normal and diagnostic provenance envelopes differ")
        record = _provenance(normal_manifest)
        sources = record.get("sources", {})
        for path, expected in sources.items():
            relative = path.removeprefix("res://")
            if not path.startswith("res://") or ".." in relative or sha(project / relative) != expected:
                raise ValueError("Packaged pre-strip source fingerprint differs: " + path)
        declared = re.search(r"^const RULES_SOURCES := (\[[^\n]+\])$", (project / CODEC).read_text(), re.M)
        required_sources = json.loads(declared[1]) if declared else []
        if not required_sources or not set(required_sources + ["res://" + HELPER]) <= set(sources): raise ValueError("Incomplete packaged Empire provenance")
        for pack in (normal, test):
            manifest = _json_entry(pack, ASSET_MANIFEST)
            advertised = manifest.get("images", []) + manifest.get("models", [])
            missing = [path for path in advertised if not _resolve(pack, path)]
            if missing: raise ValueError("Asset manifest advertises absent imports: " + str(missing[:12]))
            if not _resolve(pack, "res://icons_mini/scenes/mini_main.tscn") or not _resolve(pack, "res://empire_icon/scenes/ei_main.tscn"):
                raise ValueError("Full product omitted launcher/Empire scene")
        external = {}
        for name, metadata in record.get("native", {}).items():
            relative = Path("mods/iconic_elements/native/bin") / name
            for artifact in (production, diagnostic):
                if sha(artifact.parent / relative) != metadata["sha256"]: raise ValueError("External native payload differs from provenance: " + str(artifact.parent / relative))
            external[str(relative)] = metadata["sha256"]
        return {"production_gdc_count": len(hashes), "production_gdc_sha256": hashes,
                "provenance_checksum": normal_manifest["checksum"], "provenance_sources": len(sources),
                "external_native": external, "asset_manifest_references_resolve": True}


class Run:
    def __init__(self, output: Path, timeout: float):
        self.output, self.timeout = output, timeout
        self.tooling = {str(Path(__file__).with_name(name)): sha(Path(__file__).with_name(name)) for name in
                        ("verify_empire_product_export.py", "empire_export_pack.py", "smoke_tcg_export.py")}
        self.report = {"pass": False, "stages": [], "coverage": {"normal": "Unmodified Mini3D launcher startup/native-close, fresh profile", "diagnostic": "Separate full product: compiled provenance, real launcher/Play/resume, actual-world three-process continuation, FixtureWorld four-process terminal receipts, six-faction save profiling with fixture-owned packet-path assertions"},
                       "tooling_sha256": self.tooling,
                       "limits": "Linux package acceptance only; no physical device/touch/audio, Android runtime, performance or power-loss guarantee"}

    def save(self): write_json(self.output / "results.json", self.report)

    def stage(self, label: str, command: list[str], env: dict, markers: list[str]) -> bool:
        log = self.output / (label + ".log")
        started = time.monotonic()
        timed_out = False
        with log.open("w") as stream:
            try: code = subprocess.run(command, cwd=self.output, env=env, stdout=stream, stderr=subprocess.STDOUT, timeout=self.timeout).returncode
            except subprocess.TimeoutExpired: code, timed_out = 124, True
        text = log.read_text(errors="replace")
        errors = [line for line in text.splitlines() if ERRORS.search(line)]
        passed = code == 0 and not errors and all(re.search(marker, text, re.M) for marker in markers)
        self.report["stages"].append({"stage": label, "pass": bool(passed), "returncode": code, "timed_out": timed_out, "errors": errors, "markers": markers, "command": command, "seconds": round(time.monotonic()-started, 3), "log": log.name, "log_sha256": sha(log)})
        self.save()
        print(label, "PASS" if passed else "FAIL", flush=True)
        return bool(passed)

    def normal(self, executable: Path, display: str) -> bool:
        if not display: raise ValueError("Normal launcher acceptance needs an X11 display; provide --display or DISPLAY")
        env = environment(self.output / "normal-profile")
        env["DISPLAY"] = display
        command = [str(executable), "--display-driver", "x11", "--audio-driver", "Dummy", "--rendering-method", "gl_compatibility", "--verbose", "--", "--no-mods"]
        log = self.output / "normal-launcher.log"
        x11 = X11(display)
        code, close_sent, loaded = None, False, False
        started = time.monotonic()
        with log.open("w") as stream:
            try:
                with subprocess.Popen(command, cwd=self.output, env=env, stdout=stream, stderr=subprocess.STDOUT) as process:
                    deadline = time.monotonic() + self.timeout
                    try:
                        while process.poll() is None and time.monotonic() < deadline:
                            text = log.read_text(errors="replace")
                            loaded = "Completed load for: 'res://icons_mini/scenes/mini_main.tscn'" in text
                            window = x11.window_for_pid(process.pid)
                            # Let deferred profile creation/render helpers finish before native close.
                            if loaded and window is not None and time.monotonic()-started >= 3.0:
                                x11.request_close(window)
                                close_sent = True
                                break
                            time.sleep(0.1)
                        code = process.wait(timeout=max(0.1, deadline-time.monotonic()))
                    except subprocess.TimeoutExpired:
                        process.kill(); process.wait(); code = 124
                    finally:
                        if process.poll() is None:
                            process.kill(); process.wait()
            finally: x11.close()
        text = log.read_text(errors="replace")
        errors = [line for line in text.splitlines() if ERRORS.search(line)]
        passed = code == 0 and loaded and close_sent and not errors
        self.report["stages"].append({"stage": "normal-launcher", "pass": passed, "returncode": code, "normal_scene_loaded": loaded, "native_close_sent": close_sent, "display": display, "errors": errors, "command": command, "log": log.name, "log_sha256": sha(log), "seconds": round(time.monotonic()-started, 3)})
        self.save()
        print("normal-launcher", "PASS" if passed else "FAIL", flush=True)
        return passed


def run_cases(run: Run, executable: Path, project: Path | None, cases: list[str], source: bool = False) -> bool:
    for case in cases:
        env = environment(run.output / (case + "-profile"))
        for index, (argument, marker) in enumerate(CASES[case]):
            command = [str(executable), "--headless", "--audio-driver", "Dummy"]
            if source: command += ["--path", str(project)]
            command += ["--", "--no-mods", "--empire-product-case=" + case]
            if source: command += ["--icons-mini", "--seasons=s25", "--empire-product-source-check"]
            if argument: command.append(argument)
            provenance = r"^EMPIRE PRODUCT PROVENANCE: PASS \(0 failures; source probe\)$" if source else PROVENANCE
            markers = [provenance, marker]
            if case == "save-performance":
                # An older profile fixture can print its final PASS while using a
                # fallback. Require the frozen owner's explicit packet-path proof.
                markers += [r"^PASS production autosave selects guarded packet fast path$",
                            r"^PASS frame-loop autosave retains guarded packet fast path$",
                            r"^EMPIRE SAVE FRAME SAMPLES: "]
            if not run.stage(case + "-" + str(index + 1), command, env, markers): return False
    return True


def verify(args, source: bool = False) -> int:
    plan, project = check_plan(args.plan.resolve())
    output = args.output.resolve()
    if output.exists() or output == project or project in output.parents: raise ValueError("Acceptance output must be new and outside the prepared source")
    output.mkdir(parents=True)
    run = Run(output, args.timeout)
    run.report.update({"source_probe": source, "plan": str(args.plan.resolve()), "plan_sha256": sha(args.plan), "project": str(project)})
    try:
        if source:
            run.report["coverage"] = "Editor source probe only; does not establish compiled or normal-product acceptance"
            passed = run_cases(run, args.godot.resolve(), project, args.cases, True)
        else:
            production, diagnostic = args.production.resolve(), args.diagnostic.resolve()
            before = {str(path): sha(path) for path in (production, diagnostic)}
            run.report["artifacts_sha256"] = before
            run.report["pack_inspection"] = inspect_pair(production, diagnostic, project)
            for relative, expected in run.report["pack_inspection"]["external_native"].items():
                for artifact in (production, diagnostic): before[str(artifact.parent / relative)] = expected
            run.save()
            passed = run.normal(production, args.display) and run_cases(run, diagnostic, None, args.cases)
            changed = [path for path, expected in before.items() if sha(Path(path)) != expected]
            run.report["artifacts_changed_during_run"] = changed
            passed = passed and not changed
        check_plan(args.plan.resolve())
        run.report["production_sources_changed"] = False
        changed_tools = [path for path, expected in run.tooling.items() if sha(Path(path)) != expected]
        run.report["tooling_changed_during_run"] = changed_tools
        run.report["pass"] = bool(passed and not changed_tools)
        run.save()
        return 0 if run.report["pass"] else 1
    except (OSError, ValueError, PackError, RuntimeError) as error:
        run.report["error"] = str(error)
        run.save()
        print("FAIL", str(error), file=sys.stderr)
        return 1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    stage = commands.add_parser("prepare", help="Instrument a plain prepared full source copy; print commands, never export")
    stage.add_argument("--project", type=Path, required=True)
    stage.add_argument("--output", type=Path, required=True)
    stage.add_argument("--godot", type=Path, default=Path("godot"))
    for name in ("verify", "source-check"):
        command = commands.add_parser(name)
        command.add_argument("--plan", type=Path, required=True)
        command.add_argument("--output", type=Path, required=True)
        command.add_argument("--cases", nargs="+", choices=list(CASES), default=list(CASES))
        command.add_argument("--timeout", type=float, default=180)
        if name == "verify":
            command.add_argument("--production", type=Path, required=True)
            command.add_argument("--diagnostic", type=Path, required=True)
            command.add_argument("--display", default=os.environ.get("DISPLAY", ""))
        else: command.add_argument("--godot", type=Path, required=True)
    args = parser.parse_args()
    try:
        if getattr(args, "timeout", 1) <= 0: parser.error("Timeout must be positive")
        return prepare(args) if args.action == "prepare" else verify(args, args.action == "source-check")
    except (OSError, ValueError, PackError) as error:
        parser.error(str(error))
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
