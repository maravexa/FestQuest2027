"""Source gate for the approved primitive directory; not a visual-quality substitute."""
from pathlib import Path
import re,sys,json
root=Path(__file__).resolve().parents[1]
errors=[]
for path in (root/'shared/ui/design').glob('*.gd'):
 text=path.read_text()
 if re.search(r'font_size["\']\s*,\s*(?:[0-9]|1[01])\s*\)',text):errors.append(str(path)+': text below12')
 if re.search(r'\bscale\s*=\s*Vector2\([^)]*,',text):errors.append(str(path)+': nonuniform UI scale')
registry=json.loads((root/'tools/ui36_screen_registry.json').read_text())
keys=set()
for family in registry['families']:
 key=(family['game'],family['family'])
 if key in keys:errors.append('Duplicate screen family: '+str(key))
 keys.add(key)
 for owner in family['source_owners']:
  if not (root/owner).is_file():errors.append('Missing registered owner: '+owner)
 if not family.get('visual_review_required'):errors.append('Missing visual review gate: '+str(key))
if len(keys)!=33:errors.append('Update the approved family inventory explicitly; expected 33')
print('\n'.join(errors) if errors else 'UI primitive source gate PASS; rendered acceptance still required')
sys.exit(bool(errors))
