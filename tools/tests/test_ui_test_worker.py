import json, os, subprocess, sys, tempfile, time, unittest
from pathlib import Path
TOOLS=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(TOOLS))
import ui_test_catalog as catalog
WORKER=TOOLS/'ui_test_worker.py'
FAKE='''#!/usr/bin/env python3
import json,os,sys,time
from pathlib import Path
if '--version' in sys.argv:print('4.7.2.worker-test');raise SystemExit(0)
record={'pid':os.getpid(),'data':os.environ['XDG_DATA_HOME'],'config':os.environ['XDG_CONFIG_HOME'],'cache':os.environ['XDG_CACHE_HOME'],'captures':os.environ['PARITY_PCM_DIR'],'args':sys.argv}
with open(os.environ['FAKE_RECORD'],'a') as f:f.write(json.dumps(record)+'\\n')
if os.environ.get('FAKE_HOLD')=='1':
 while True:time.sleep(.1)
if any('progress_restart_write' in a for a in sys.argv):
 Path(record['data'],'restart-sentinel').write_text('retained');print('TD PROGRESS WRITE: PASS (0 failures)')
elif any('progress_restart_read' in a for a in sys.argv):
 if not Path(record['data'],'restart-sentinel').exists():print('ERROR: restart data missing')
 print('TD PROGRESS RESTART: PASS (0 failures)')
else:print('MENU ACTION BUTTON: 1 checks; 0 failures')
if os.environ.get('FAKE_ERROR')=='1':print('ERROR: failure after completion marker')
'''
class WorkerTests(unittest.TestCase):
 def setUp(self):
  self.temp=tempfile.TemporaryDirectory(prefix='fq-testing-worker-');self.root=Path(self.temp.name)
  self.engine=self.root/'fake-godot';self.engine.write_text(FAKE);self.engine.chmod(0o755)
  self.env=os.environ.copy();self.env['FAKE_RECORD']=str(self.root/'children.jsonl')
  self.env['PARITY_PCM_DIR']=str(self.root/'older-captures/pcm')
  self.env['XDG_DATA_HOME']=str(self.root/'host-data');Path(self.env['XDG_DATA_HOME']).mkdir();(Path(self.env['XDG_DATA_HOME'])/'personal-sentinel').write_text('preserve')
 def tearDown(self):self.temp.cleanup()
 def command(self,output,*checks,visible=False):
  return [sys.executable,str(WORKER),'--godot',str(self.engine),'--output',str(output),'--checks',*checks,*([] if visible else ['--headless'])]
 def invoke(self,output,*checks,visible=False):
  return subprocess.run(self.command(output,*checks,visible=visible),env=self.env,capture_output=True,text=True,timeout=30)
 def records(self):return [json.loads(line) for line in (self.root/'children.jsonl').read_text().splitlines()]
 def test_complete_catalogue_matches_live_runner_registries(self):
  actual=set()
  for runner,module in [('tcg','run_tcg_contract_checks'),('td','run_td_contract_checks'),('ui','run_ui_contract_checks')]:
   code=f'import json;import {module} as m;print(json.dumps(list('+('m.runner.CHECKS' if runner in ('td','ui') else 'm.CHECKS')+')))'
   names=json.loads(subprocess.check_output([sys.executable,'-c',code],cwd=TOOLS,text=True))
   actual.update(f'{runner}:{name}' for name in names)
  self.assertEqual(actual,{entry['id'] for entry in catalog.catalogue()['entries']})
 def test_all_retained_ui_scenes_are_catalogued_and_window_prerequisite_is_enforced(self):
  cat=catalog.catalogue();scenes={arg for e in cat['entries'] for stage in e['stages'] for arg in stage if arg.endswith('.tscn')}
  for path in TOOLS.glob('verify_ui*.tscn'):self.assertIn(path.relative_to(catalog.ROOT).as_posix(),scenes)
  for index,selector in enumerate(('ui:ui41_render','tcg:elements_s25_rendered','tcg:empire_rendered')):
   with self.subTest(selector=selector):
    result=self.invoke(self.root/f'headless-render-{index}',selector)
    self.assertEqual(result.returncode,2);self.assertIn('requires a visible window',result.stderr);self.assertFalse((self.root/'children.jsonl').exists())
 def test_playlist_order_restart_isolation_and_host_preservation(self):
  output=self.root/'run';result=self.invoke(output,'tcg:menu_action_button','td:progress_restart')
  self.assertEqual(result.returncode,0,result.stderr)
  report=json.loads((output/'playlist.json').read_text());self.assertEqual(report['status'],'pass')
  self.assertEqual([r['id'] for r in report['entries']],['tcg:menu_action_button','td:progress_restart'])
  records=self.records();self.assertEqual(len(records),3);self.assertNotEqual(records[0]['data'],records[1]['data']);self.assertEqual(records[1]['data'],records[2]['data'])
  for record in records:
   for key in ('data','config','cache','captures'):self.assertTrue(Path(record[key]).is_relative_to(output))
  self.assertEqual((Path(self.env['XDG_DATA_HOME'])/'personal-sentinel').read_text(),'preserve')
 def test_visible_mode_retains_dummy_audio_and_strict_postmarker_failure(self):
  output=self.root/'run';self.env['FAKE_ERROR']='1';result=self.invoke(output,'tcg:menu_action_button',visible=True)
  self.assertEqual(result.returncode,1)
  report=json.loads((output/'playlist.json').read_text());self.assertEqual(report['status'],'fail')
  child=report['entries'][0]['report'];self.assertTrue(child['visible']);self.assertEqual(child['audio'],'Dummy')
  self.assertTrue(child['checks'][0]['completion_marker']);self.assertFalse(child['checks'][0]['pass'])
  args=self.records()[0]['args'];self.assertNotIn('--headless',args);self.assertIn('--audio-driver',args)
 def test_unknown_selection_and_existing_evidence_fail_without_execution(self):
  output=self.root/'unknown';self.assertEqual(self.invoke(output,'tcg:../../not-a-selector').returncode,2);self.assertFalse(output.exists())
  existing=self.root/'existing';existing.mkdir();sentinel=existing/'keep';sentinel.write_text('retain')
  self.assertEqual(self.invoke(existing,'tcg:menu_action_button').returncode,2);self.assertEqual(sentinel.read_text(),'retain');self.assertFalse((self.root/'children.jsonl').exists())
 def test_source_output_is_rejected(self):
  result=self.invoke(catalog.ROOT/'build/forbidden-testing-evidence','tcg:menu_action_button')
  self.assertEqual(result.returncode,2);self.assertIn('outside the source checkout',result.stderr)
 def test_immediate_cancel_retains_report_without_starting_fixture(self):
  output=self.root/'run';Path(str(output)+'.stop').write_text('cancel')
  self.assertEqual(self.invoke(output,'tcg:menu_action_button').returncode,130)
  self.assertEqual(json.loads((output/'playlist.json').read_text())['status'],'cancelled');self.assertFalse((self.root/'children.jsonl').exists())
 def test_active_cancel_terminates_owned_child_group(self):
  output=self.root/'run';self.env['FAKE_HOLD']='1';process=subprocess.Popen(self.command(output,'tcg:menu_action_button'),env=self.env,stdout=subprocess.DEVNULL,stderr=subprocess.PIPE,text=True)
  deadline=time.monotonic()+15
  while not (self.root/'children.jsonl').exists() and time.monotonic()<deadline:time.sleep(.05)
  self.assertTrue((self.root/'children.jsonl').exists());pid=self.records()[0]['pid'];Path(str(output)+'.stop').write_text('cancel')
  self.assertEqual(process.wait(timeout=10),130);process.stderr.close()
  report=json.loads((output/'playlist.json').read_text());self.assertEqual(report['status'],'cancelled');self.assertEqual(report['entries'][0]['status'],'cancelled')
  stat=Path(f'/proc/{pid}/stat')
  if stat.exists():self.assertEqual(stat.read_text().split()[2],'Z','fixture must not remain active')
if __name__=='__main__':unittest.main()
