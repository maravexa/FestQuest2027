#!/usr/bin/env python3
"""Kill an actual TD spin and recover its frozen batch through the production Campaign route."""
from pathlib import Path
import argparse,json,os,re,signal,subprocess,time
ROOT=Path(__file__).resolve().parents[1]
def main():
 parser=argparse.ArgumentParser(description=__doc__)
 parser.add_argument('--godot',required=True)
 parser.add_argument('--output',type=Path,required=True)
 args=parser.parse_args();out=args.output.resolve();out.mkdir(parents=True,exist_ok=False)
 source=(ROOT/'tools/verify_td_spoils_restart.gd').read_text()
 marker='\t\toverlay._run.clear()'
 assert source.count(marker)==1
 source=source.replace(marker,'\t\tprint("HARD CRASH READY")\n\t\tawait get_tree().create_timer(3600).timeout\n'+marker)
 (out/'crash.gd').write_text(source)
 (out/'crash.tscn').write_text('[gd_scene load_steps=2 format=3]\n[ext_resource type="Script" path="'+str(out/'crash.gd')+'" id="1"]\n[node name="HardCrash" type="Node"]\nscript = ExtResource("1")\n')
 env=os.environ.copy()
 for key,sub in [('XDG_DATA_HOME','data'),('XDG_CONFIG_HOME','config'),('XDG_CACHE_HOME','cache')]:
  (out/sub).mkdir();env[key]=str(out/sub)
 env['TCG_CONTRACT_USER_ROOT']=str(out/'data')
 base=[args.godot,'--headless','--path',str(ROOT)]
 command=base+[str(out/'crash.tscn'),'--','--cut=6','--phase=prepare','--no-mods']
 ready=False
 with (out/'crash.log').open('w') as log:
  process=subprocess.Popen(command,env=env,cwd=ROOT,stdout=log,stderr=subprocess.STDOUT,start_new_session=True)
  deadline=time.monotonic()+60
  while time.monotonic()<deadline and process.poll() is None:
   if 'HARD CRASH READY' in (out/'crash.log').read_text():ready=True;break
   time.sleep(.05)
  if process.poll() is None:os.killpg(process.pid,signal.SIGKILL)
  code=process.wait()
 recovery=None
 if ready and code==-signal.SIGKILL:
  with (out/'recover.log').open('w') as log:
   recovery=subprocess.run(base+['tools/verify_td_spoils_restart.tscn','--','--cut=6','--phase=recover','--no-mods'],env=env,cwd=ROOT,stdout=log,stderr=subprocess.STDOUT,timeout=60).returncode
 text=(out/'recover.log').read_text() if (out/'recover.log').exists() else ''
 passed=ready and code==-signal.SIGKILL and recovery==0 and 'TD SPOILS RESTART: PASS (0 failures)' in text and not re.search(r'^(?:SCRIPT ERROR:|ERROR:|FAIL\s)',text,re.M)
 (out/'results.json').write_text(json.dumps({'pass':passed,'engine':subprocess.check_output([args.godot,'--version'],text=True).strip(),'killed_returncode':code,'recover_returncode':recovery,'command':command,'profile':'disposable XDG directories only'},indent=2)+'\n')
 print('TD SPOILS HARD CRASH: '+('PASS' if passed else 'FAIL'))
 return 0 if passed else 1
if __name__=='__main__':raise SystemExit(main())
