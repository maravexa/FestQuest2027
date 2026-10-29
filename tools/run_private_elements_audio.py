#!/usr/bin/env python3
"""Launch an isolated, explicitly private editor development session; never export audio."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
ROOT=Path(__file__).resolve().parents[1]
def validate_bundle(root):
    root=root.resolve()
    if root==ROOT or ROOT in root.parents:raise ValueError('Private bundle must be outside the source checkout')
    source=(ROOT/'mods/iconic_elements/scripts/private_audio_fingerprints.gd').read_text()
    expected=dict(re.findall(r'"(\d+)": "([a-f0-9]{64})"',source))
    if len(expected)!=33:raise ValueError('Unexpected fingerprint inventory')
    for name,digest in expected.items():
        path=root/(name+'.mp3')
        if not path.is_file() or hashlib.sha256(path.read_bytes()).hexdigest()!=digest:
            raise ValueError('Missing or altered private clip '+name)
    return root

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--bundle',type=Path,required=True);p.add_argument('--godot',default=os.environ.get('GODOT_BIN','godot'))
    p.add_argument('--binary',type=Path,help='Explicit separately built private desktop executable')
    p.add_argument('--verify',action='store_true',help='Headless PCM and trigger diagnostics instead of interactive UI')
    a=p.parse_args();bundle=validate_bundle(a.bundle)
    subprocess.run(['python3',str(ROOT/'tools/check_private_elements_audio.py')],check=True)
    output=Path(tempfile.mkdtemp(prefix='iconic-private-av-'));env=os.environ.copy()
    for key,name in [('XDG_DATA_HOME','data'),('XDG_CONFIG_HOME','config'),('XDG_CACHE_HOME','cache')]:
        path=output/name;path.mkdir();env[key]=str(path)
    env['TCG_CONTRACT_USER_ROOT']=str(output/'data')
    probe=output/'probe';probe.mkdir()
    (probe/'project.godot').write_text('config_version=5\n[application]\nconfig/name="PrivateAudioIsolationProbe"\n')
    (probe/'probe.gd').write_text('extends SceneTree\nfunc _initialize():\n    if not OS.get_user_data_dir().begins_with(OS.get_environment("TCG_CONTRACT_USER_ROOT") + "/"):\n        quit(2)\n        return\n    print("PRIVATE PROFILE ISOLATION PASS")\n    quit(0)\n')
    subprocess.run([a.godot,'--headless','--path',str(probe),'--script',str(probe/'probe.gd')],env=env,check=True,timeout=30)
    env['ICONIC_PRIVATE_AUDIO']='1';env['ICONIC_PRIVATE_AUDIO_DIR']=str(bundle)
    if a.binary and a.verify:p.error('--verify uses the editor diagnostic scene, not an exported binary')
    cmd=[str(a.binary.resolve())] if a.binary else [a.godot,'--path',str(ROOT)]
    if a.verify:cmd+=['--headless','mods/iconic_elements/tests/verify_semantic_av.tscn']
    elif not a.binary:cmd+=['mods/iconic_elements/scenes/main_menu.tscn']
    print('PRIVATE DEVELOPMENT ONLY; original effects remain external. Profile/evidence: '+str(output),flush=True)
    result=subprocess.run(cmd,env=env,timeout=180 if a.verify else 3600)
    raise SystemExit(result.returncode)
if __name__=='__main__':main()
