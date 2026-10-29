#!/usr/bin/env python3
"""Reject recovered original MP3s in source, Git index, or a ZIP/APK artifact.

Fingerprints are public metadata, not assets. This is an accidental-inclusion
check, not a DRM system: deliberate transcoding or bypassing Git hooks can evade it.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import zipfile

ROOT = Path(__file__).resolve().parents[1]
FINGERPRINTS = ROOT/'mods/iconic_elements/scripts/private_audio_fingerprints.gd'

def fingerprints():
    return set(re.findall(r'"([0-9a-f]{64})"', (FINGERPRINTS.read_text() + (FINGERPRINTS.parent/'private_audio_bundle.gd').read_text() + (FINGERPRINTS.parent/'prepared_audio_fingerprints.gd').read_text())))

def inspect(data, name, forbidden):
    if hashlib.sha256(data).hexdigest() in forbidden:
        return [name]
    # Reject the opt-in transport bundle too, even if renamed. Source contains
    # the format string but is not a JSON object with embedded clip payloads.
    if b'iconic-elements-private-audio-v1' in data:
        try:
            obj = json.loads(data)
            if isinstance(obj, dict) and obj.get('format') == 'iconic-elements-private-audio-v1':
                return [name]
        except (ValueError, UnicodeDecodeError):
            pass
    return []

def check_index(root=ROOT):
    bad=[]; forbidden=fingerprints()
    names=subprocess.check_output(['git','ls-files','-z'],cwd=root).split(b'\0')
    for raw in names:
        if not raw: continue
        name=raw.decode()
        # Read staged blobs, not just the working tree (staged deletions/replacements matter).
        p=subprocess.run(['git','show',':'+name],cwd=root,capture_output=True)
        if p.returncode==0: bad+=inspect(p.stdout,name,forbidden)
    return bad

def check_source(root=ROOT):
    forbidden=fingerprints(); bad=[]
    for p in root.rglob('*'):
        rel=p.relative_to(root)
        if any(n in {'.git','.godot','target','build'} for n in rel.parts):continue
        if p.is_file() and p.stat().st_size <= 32_000_000:
            bad+=inspect(p.read_bytes(),str(rel),forbidden)
    return bad


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--index',action='store_true'); parser.add_argument('--artifact',type=Path)
    args=parser.parse_args();bad=[];forbidden=fingerprints()
    # Scan all modest source files; do not depend on original private files being present.
    if args.index:bad+=check_index()
    elif args.artifact:
        with zipfile.ZipFile(args.artifact) as z:
            for info in z.infolist():
                if info.file_size<=32_000_000:bad+=inspect(z.read(info),info.filename,forbidden)
    else:
        bad+=check_source()
    if bad:raise SystemExit('PRIVATE ORIGINAL AUDIO REJECTED: '+', '.join(bad))
    print('PRIVATE AUDIO BOUNDARY PASS')

if __name__=='__main__':main()
