#!/usr/bin/env python3
"""Summarize completed or failed native startup observations without discarding slow runs."""
import json
from pathlib import Path
import re
import statistics
import sys

def parse_log(path: Path, code=None):
    lines=path.read_text().splitlines()
    metrics=None; playing=None; errors=[]
    for line in lines:
        if line.startswith('FQ_LOADING title_to_rochester first_visible_ms='):
            metrics={k:float(v) for k,v in re.findall(r'(\w+)=([\d.]+)',line)}
        elif line.startswith('FQ_LOADING first_play frames='):
            playing={k:float(v) for k,v in re.findall(r'(\w+)=([\d.]+)',line)}
        elif line.startswith(('FQ_LOADING FAIL','SCRIPT ERROR:')):
            errors.append(line)
    return {'log':str(path),'exit':code,'verified':bool(metrics) and code==0 and not errors,
            'loading':metrics,'first_play':playing,'failures':errors[:12],'failure_count':len(errors)}

def main():
    root=Path(sys.argv[1]).resolve()
    observations=[]
    for run in sorted(root.glob('run-*.log')):
        capture=next((row.split(': ',1)[1] for row in run.read_text().splitlines()
                      if row.startswith('Audit screenshots and counters: ')),None)
        code=int(run.with_suffix('.exit').read_text())
        path=(Path(capture)/'run.log').resolve() if capture else run
        if not path.is_relative_to(root) or not path.is_file():
            path=run
        observations.append(parse_log(path,code))
    def meta(name):
        p=root/name
        return p.read_text().strip() if p.is_file() else None
    measured=[o['loading'] for o in observations if o['loading']]
    keys=('map_ready_ms','reveal_ms','p95_ms','max_ms')
    result={'commit':meta('commit'),'tracked_checkout_clean':meta('worktree')=='',
            'renderer':meta('renderer'),'engine':meta('godot'),'platform':meta('platform'),
            'video_sha256':meta('video.sha256'),'observation_count':len(observations),
            'verified_count':sum(o['verified'] for o in observations),
            'median':{k:round(statistics.median(x[k] for x in measured if k in x),2)
                      for k in keys if any(k in x for x in measured)},
            'worst_observed_gap_ms':max((x['max_ms'] for x in measured if 'max_ms' in x),default=None),
            'observations':observations}
    wire=json.dumps(result,indent=2)+'\n'
    (root/'summary.json').write_text(wire)
    print(wire,end='')
    return 0 if observations and all(o['verified'] for o in observations) else 1

if __name__=='__main__':
    raise SystemExit(main())
