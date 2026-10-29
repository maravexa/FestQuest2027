#!/usr/bin/env python3
"""Create the separate opt-in mobile bundle outside the source tree; never export it."""
import argparse
import base64
import json
from pathlib import Path
from run_private_elements_audio import ROOT, validate_bundle

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--bundle', required=True, type=Path)
    parser.add_argument('--output', required=True, type=Path)
    args = parser.parse_args()
    root = validate_bundle(args.bundle)
    output = args.output.resolve()
    if output == ROOT or ROOT in output.parents:
        parser.error('The private output must remain outside the checkout')
    value = {'format': 'iconic-elements-private-audio-v1', 'clips': {
        p.stem: base64.b64encode(p.read_bytes()).decode('ascii')
        for p in sorted(root.glob('*.mp3'))}}
    if len(value['clips']) != 33:
        parser.error('Expected exactly 33 MP3 files')
    data = json.dumps(value, separators=(',', ':')).encode()
    if len(data) > 1500000:
        parser.error('Bundle exceeds importer limit')
    with output.open('xb') as stream:
        stream.write(data)
    print(f'Private bundle: {output} ({len(data)} bytes); do not commit or publicly distribute')
if __name__ == '__main__':
    main()
