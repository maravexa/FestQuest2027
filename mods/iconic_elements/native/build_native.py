#!/usr/bin/env python3
"""Build the optional native Original engine and write its explicit-load GDExtension descriptor."""
from __future__ import annotations
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import re

HERE = Path(__file__).resolve().parent
ANDROID_API = 24


def build_version() -> str:
    constants = HERE.parents[2] / "autoloads/constants/constants.gd"
    match = re.search(r'^const BUILD_VERSION: String = "([^"]+)"', constants.read_text(), re.M)
    if not match:
        raise SystemExit(f"Cannot read BUILD_VERSION from {constants}")
    version = match.group(1)
    manifest_version = json.loads((HERE.parent / "mod.json").read_text()).get("version")
    if manifest_version != version:
        raise SystemExit(f"Iconic Elements mod version {manifest_version!r} does not match build {version!r}")
    return version


def build_environment() -> dict[str, str]:
    environment = os.environ.copy()
    environment["ICONIC_ELEMENTS_PYTHON"] = sys.executable
    # Noninteractive shells can omit rustup even when its cross targets are installed.
    rustup_bin = Path.home() / ".cargo/bin"
    if shutil.which("rustup") is None and (rustup_bin / "rustup").is_file():
        environment["PATH"] = str(rustup_bin) + os.pathsep + environment.get("PATH", "")
    return environment


def android_linker(triple: str) -> Path:
    candidates = [Path(value) for key in ("ANDROID_NDK_HOME", "ANDROID_NDK_ROOT")
                  if (value := os.environ.get(key))]
    sdk = os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT") or str(Path.home() / "Android/Sdk")
    if sdk:
        ndk_root = Path(sdk) / "ndk"
        if ndk_root.is_dir():
            candidates.extend(sorted((path for path in ndk_root.iterdir() if path.is_dir()), reverse=True))
    for ndk in candidates:
        for prebuilt in sorted((ndk / "toolchains/llvm/prebuilt").glob("*")):
            linker = prebuilt / "bin" / f"{triple}{ANDROID_API}-clang"
            if linker.is_file():
                return linker
    raise SystemExit("Android NDK clang was not found. Set ANDROID_NDK_HOME or install an SDK side-by-side NDK.")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", help="Rust target triple; the matching Rust/linker toolchain must already be installed")
    parser.add_argument("--debug", action="store_true")
    parser.add_argument("--s25-development", action="store_true", help="Compile partial S25 native programs for isolated development tests; not a playable season")
    parser.add_argument("--jobs", type=int, default=2)
    parser.add_argument("--test", action="store_true", help="Run wrapper fixtures and the original upstream unit tests before building")
    args = parser.parse_args()
    rules_revision = build_version()
    build_env = build_environment()
    subprocess.run([sys.executable, str(HERE / "verify_vendor.py")], check=True)
    triple = args.target or next(line.split(": ", 1)[1] for line in subprocess.check_output(["rustc", "-vV"], text=True, env=build_env).splitlines() if line.startswith("host: "))
    if "android" in triple:
        platform, suffix, source_name = "android", "so", "libiconic_elements_native.so"
    elif "linux" in triple:
        platform, suffix, source_name = "linux", "so", "libiconic_elements_native.so"
    elif "windows" in triple:
        platform, suffix, source_name = "windows", "dll", "iconic_elements_native.dll"
    elif "apple-darwin" in triple:
        platform, suffix, source_name = "macos", "dylib", "libiconic_elements_native.dylib"
    else:
        parser.error(f"Unsupported native target: {triple}")
    arch = "arm64" if triple.startswith("aarch64") else "x86_64" if triple.startswith("x86_64") else None
    if arch is None:
        parser.error(f"Unsupported architecture: {triple}")
    manifest = HERE / "Cargo.toml"
    common = ["--manifest-path", str(manifest), "--locked", "-j", str(args.jobs)]
    feature_args = ["--features", "iconic-s25-development"] if args.s25_development else []
    target = ["--target", args.target] if args.target else []
    mode = [] if args.debug else ["--release"]
    build_env["ICONIC_ELEMENTS_RULES_REVISION"] = rules_revision
    if platform == "android":
        linker = android_linker(triple)
        env_triple = triple.upper().replace("-", "_")
        build_env[f"CARGO_TARGET_{env_triple}_LINKER"] = str(linker)
        build_env[f"CC_{triple.replace('-', '_')}"] = str(linker)
    if args.test:
        subprocess.run(["cargo", "test", *common, *feature_args, *mode], check=True, cwd=HERE, env=build_env)
        subprocess.run(["cargo", "test", *common, "-p", "etg", *mode], check=True, cwd=HERE, env=build_env)
    subprocess.run(["cargo", "build", *common, *feature_args, *mode, *target], check=True, cwd=HERE, env=build_env)
    source = HERE / "target"
    if args.target:
        source /= args.target
    source = source / ("debug" if args.debug else "release") / source_name
    destination = HERE / "bin"
    destination.mkdir(exist_ok=True)
    prefix = "lib" if platform == "android" else ""
    library_name = f"{prefix}iconic_elements_native.{platform}.{arch}.{suffix}"
    temporary_library = destination / (".install-" + library_name)
    shutil.copy2(source, temporary_library)
    os.replace(temporary_library, destination / library_name)

    installed_library = destination / library_name
    artifact_info = {
        "target": triple,
        "profile": "debug" if args.debug else "release",
        "rules_revision": rules_revision,
        "s25_development": args.s25_development,
        "sha256": hashlib.sha256(installed_library.read_bytes()).hexdigest(),
    }
    lines = ['[configuration]', 'entry_symbol = "gdext_rust_init"', 'compatibility_minimum = "4.4"', 'reloadable = false', '', '[libraries]']
    artifacts = sorted(destination.glob("iconic_elements_native.*.*.*"))
    artifacts.extend(sorted(destination.glob("libiconic_elements_native.*.*.*")))
    for artifact in artifacts:
        normalized_name = artifact.name.removeprefix("lib")
        _, target_platform, target_arch, _ = normalized_name.split(".")
        for configuration in ("debug", "release"):
            lines.append(f'{target_platform}.{configuration}.{target_arch} = "res://mods/iconic_elements/native/bin/{artifact.name}"')
    (destination / "iconic_elements.gdextension").write_text("\n".join(lines) + "\n")
    libraries = [artifact.name for artifact in artifacts]
    build_info_path = destination / "build-info.json"
    try:
        previous_info = json.loads(build_info_path.read_text()) if build_info_path.is_file() else {}
    except json.JSONDecodeError:
        previous_info = {}
    artifact_metadata = previous_info.get("artifacts", {}) if isinstance(previous_info.get("artifacts", {}), dict) else {}
    artifact_metadata[library_name] = artifact_info
    build_info_path.write_text(json.dumps({"target":triple,"profile":"debug" if args.debug else "release","upstream":"1a86d6f81e020d781ad7c203cede320cced1ca64","rules_revision":rules_revision,"godot-rust":"0.5.5","api":"4.4","library":library_name,"libraries":libraries,"artifacts":artifact_metadata}, indent=2, sort_keys=True) + "\n")
    print(f"Built {destination / library_name}")
    print("Explicit loader: res://mods/iconic_elements/native/bin/iconic_elements.gdextension")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
