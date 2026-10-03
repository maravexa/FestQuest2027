#!/usr/bin/env python3
"""Record source revision/version and hashes after a successful custom-template build."""
from __future__ import annotations
import argparse
import hashlib
import json
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]

def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()

def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--kind", choices=["native", "web"], required=True)
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--output", type=Path, default=ROOT / "build/templates")
    parser.add_argument("--version", required=True, help="Godot source tag, e.g. 4.7.2-stable")
    parser.add_argument("--threads", choices=["yes", "no"], default="yes")
    args = parser.parse_args()
    source = args.source.resolve()
    revision = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=source, text=True).strip()
    tagged = subprocess.check_output(["git", "rev-parse", f"{args.version}^{{commit}}"], cwd=source, text=True).strip()
    if revision != tagged:
        parser.error("engine source HEAD does not match the requested release tag")
    changed = subprocess.check_output(["git", "status", "--porcelain", "--untracked-files=normal"],
                                      cwd=source, text=True)
    if changed:
        parser.error("engine source has uncommitted changes; cannot attest to an unchanged release tag")
    if args.kind == "native":
        names = ["godot.linuxbsd.template_release.x86_64", "godot.windows.template_release.x86_64.exe",
                 "godot.windows.template_release.x86_64.console.exe"]
        reported = subprocess.check_output([str(args.output.resolve() / names[0]), "--version"], text=True).strip()
        if not reported.startswith(args.version.replace("-stable", ".stable") + "."):
            parser.error(f"built Linux template has the wrong engine version: {reported}")
        builder = ROOT / "tools/build_no3d_templates.sh"
    else:
        suffix = "_nothreads" if args.threads == "no" else ""
        names = [f"web{suffix}_release_no3d.zip"]
        reported = args.version
        builder = ROOT / "tools/build_web_template.sh"
    manifest = {"schema": 1, "kind": args.kind, "godot_version": args.version.removesuffix("-stable"),
                "source_tag": args.version, "source_revision": revision, "reported_version": reported,
                "disable_3d": True, "builder_sha256": digest(builder),
                "templates": {name: digest(args.output / name) for name in names}}
    if args.kind == "web":
        manifest["threads"] = args.threads == "yes"
    args.output.mkdir(parents=True, exist_ok=True)
    destination = args.output / f"{args.kind}-manifest.json"
    destination.write_text(json.dumps(manifest, indent=2) + "\n")
    print(destination)

if __name__ == "__main__":
    main()
