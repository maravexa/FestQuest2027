#!/usr/bin/env python3
"""Check achievement provenance, preserved concepts and bounded 512px runtime assets."""
import hashlib
import json
from pathlib import Path
from PIL import Image
ROOT = Path(__file__).resolve().parents[1]
def sha(path):
 return hashlib.sha256(path.read_bytes()).hexdigest()
def main():
 manifest=json.loads((ROOT/'assets/achievements/PROVENANCE.json').read_text())
 assert manifest['version']==1
 images=manifest['images'];concepts=manifest['legacy_concept_art']
 assert len(images)==80 and len(concepts)==33
 assert len({a['id'] for a in images})==80
 assert len({a['runtime_sha256'] for a in images})==80
 total=0
 for a in images:
  p=ROOT/a['runtime_path'].removeprefix('res://')
  assert sha(p)==a['runtime_sha256'],p
  assert p.stat().st_size==a['runtime_bytes'] and 0<p.stat().st_size<=128*1024,p
  assert a['provider']=='built-in image_gen' and len(a['prompt'])>100 and len(a['source_sha256'])==64,a['id']
  with Image.open(p) as im:
   assert im.format=='WEBP' and im.size==(512,512) and im.mode=='RGB',p
  total+=p.stat().st_size
 for a in concepts:
  p=ROOT/a['archive_path'].removeprefix('res://')
  assert sha(p)==a['sha256'],p
  assert not (ROOT/a['original_path'].removeprefix('res://')).exists(),a
 assert total<=6*1024*1024,total
 print(f'ACHIEVEMENT ART: PASS (80 unique 512px assets, {total} runtime bytes, 33 original concepts preserved)')
if __name__=='__main__':main()
