#!/usr/bin/env python3
"""Export a bounded native recovery fixture; run prepare/recover in a real stripped Linux template.

This is not full-product or Android acceptance. It uses real production identity/backend code,
Constants and native library, with a tiny fixture exporter instead of importing the entire game.
All project/output/user data lives in the requested new disposable directory.
"""
from __future__ import annotations
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import recovery_build_manifest as manifest

SCRIPT = '''extends Node
const Identity = preload("res://shared/persistence/recovery_build_identity.gd")
const Backend = preload("res://mods/iconic_elements/scripts/backend.gd")
const LIBRARY = "iconic_elements_native.linux.x86_64.so"
const SOURCES = ["res://mods/iconic_elements/scripts/backend.gd"]
var failures := 0
func check(ok: bool, label: String) -> void:
 print(("ok " if ok else "FAIL ") + label)
 if not ok: failures += 1
func _ready() -> void:
 check(not OS.has_feature("editor"), "running actual exported template")
 check(not FileAccess.file_exists(SOURCES[0]) and ResourceLoader.exists(SOURCES[0]), "production backend source is stripped and remapped")
 var packaged: Dictionary = Identity.packaged_manifest()
 check(not packaged.is_empty(), "packaged provenance validates")
 var all_sources: Array = packaged.get("sources", {}).keys()
 check(not all_sources.is_empty() and Identity.source_hashes(all_sources) == packaged.sources, "every packaged consumer resolves its complete pre-strip source provenance")
 var source_id: String = Identity.source_identity(SOURCES)
 check(not source_id.is_empty(), "compiled runtime resolves pre-strip source identity")
 var native_hash: String = Identity.native_hash(LIBRARY, Backend.RULES_REVISION)
 check(not native_hash.is_empty(), "exported native identity is available")
 var backend := Backend.new()
 check(backend.is_available(), "real exported Original native backend loads")
 if failures > 0:
  finish()
  return
 var path := "user://recovery-fixture.json"
 if "--recover" in OS.get_cmdline_user_args():
  var saved: Dictionary = Identity._canonical(JSON.parse_string(FileAccess.get_file_as_string(path)))
  check(saved.source_id == source_id and saved.native_hash == native_hash, "new process binds same compiled/native provenance")
  var response: Dictionary = {}
  for command: Dictionary in saved.commands:
   response = backend.request(command)
   check(response.get("ok", false), "saved native command accepted")
  check(Identity.checksum(response) == saved.result_digest, "fresh native replay reconstructs exact last response")
  var next: Dictionary = backend.request({"cmd":"ai"})
  check(next.get("ok",false) and Identity.checksum(next) == saved.next_digest, "next AI/random response matches uninterrupted native engine")
 else:
  var deck: Array = []
  for i in 30: deck.append(1002)
  var start := {"cmd":"start","decks":[deck,deck],"marks":[6,1],"seed":77331,"starting_side":0}
  var response: Dictionary = backend.request(start)
  check(response.get("ok",false), "native seeded start accepted")
  var cast := {"cmd":"action","type":"cast","side":0,"source_uid":int(response.state.players[0].hand[0].uid),"target_uid":0}
  check(backend.request(cast).get("ok",false), "native pillar play accepted")
  var end := {"cmd":"action","type":"end_turn","side":0,"discard_uid":0}
  response = backend.request(end)
  check(response.get("ok",false), "native randomized turn accepted")
  var next: Dictionary = backend.request({"cmd":"ai"})
  var saved := {"source_id":source_id,"native_hash":native_hash,"commands":[start,cast,end],"result_digest":Identity.checksum(response),"next_digest":Identity.checksum(next)}
  var file := FileAccess.open(path,FileAccess.WRITE)
  file.store_string(JSON.stringify(saved)); file.flush()
  check(file.get_error()==OK,"recovery journal saved for next exported process")
  file.close()
 finish()
func finish() -> void:
 print("PACKAGED NATIVE RECOVERY: %d failures" % failures)
 get_tree().quit(0 if failures == 0 else 1)
'''
PLUGIN = '''@tool
extends EditorPlugin
var exporter
func _enter_tree() -> void:
 exporter=preload("res://addons/fixture/export.gd").new()
 add_export_plugin(exporter)
func _exit_tree() -> void:
 remove_export_plugin(exporter)
'''
EXPORTER = '''@tool
extends EditorExportPlugin
func _get_name() -> String: return "RecoveryFixtureExporter"
func _export_begin(_features:PackedStringArray,_debug:bool,_path:String,_flags:int)->void:
 var root="res://mods/iconic_elements/native/bin/"
 add_file(root+"iconic_elements.gdextension",FileAccess.get_file_as_bytes(root+"iconic_elements.gdextension"),false)
 add_shared_object(root+"iconic_elements_native.linux.x86_64.so",PackedStringArray(["linux","x86_64"]),"mods/iconic_elements/native/bin")
 add_file("res://shared/persistence/recovery-build.json",FileAccess.get_file_as_bytes("res://shared/persistence/recovery-build.json"),false)
'''


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--project', type=Path, required=True, help='Source or prepared source project')
    parser.add_argument('--output', type=Path, required=True, help='New disposable evidence directory')
    parser.add_argument('--godot', type=Path, required=True)
    parser.add_argument('--template', type=Path, required=True)
    args = parser.parse_args()
    source, output = args.project.resolve(), args.output.resolve()
    if output.exists() or output == source or source in output.parents:
        parser.error('Output must be new and outside source')
    output.mkdir(parents=True)
    fixture = output / 'project'
    fixture.mkdir()
    # Preserve the actual source/native provenance, not fixture-generated rule identifiers.
    provenance = manifest.generate(source, ['linux'])
    paths = [manifest.HELPER, manifest.ELEMENTS / 'scripts/backend.gd', Path('shared/util/runtime_work_metrics.gd')]
    paths += list(path.relative_to(source) for path in (source / 'autoloads/constants').glob('*.gd'))
    paths += [manifest.ELEMENTS / 'native/bin' / name for name in [manifest.NATIVE_LIBRARIES['linux'], 'iconic_elements.gdextension']]
    for path in paths:
        (fixture / path).parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source / path, fixture / path)
    (fixture / manifest.MANIFEST).write_text(json.dumps(provenance, sort_keys=True))
    (fixture / manifest.ELEMENTS / 'native/.gdignore').touch()
    (fixture / 'main.gd').write_text(SCRIPT)
    (fixture / 'main.tscn').write_text('[gd_scene load_steps=2 format=3]\n[ext_resource type="Script" path="res://main.gd" id="1"]\n[node name="RecoveryFixture" type="Node"]\nscript=ExtResource("1")\n')
    (fixture / 'project.godot').write_text('config_version=5\n[application]\nconfig/name="RecoveryExportFixture"\nrun/main_scene="res://main.tscn"\n[autoload]\nConstants="*res://autoloads/constants/constants.gd"\n[editor_plugins]\nenabled=PackedStringArray("res://addons/fixture/plugin.cfg")\n[rendering]\nrenderer/rendering_method="gl_compatibility"\n')
    plugin = fixture / 'addons/fixture'
    plugin.mkdir(parents=True)
    (plugin / 'plugin.cfg').write_text('[plugin]\nname="Recovery fixture"\ndescription="Local test"\nauthor="FestQuest"\nversion="1"\nscript="plugin.gd"\n')
    (plugin / 'plugin.gd').write_text(PLUGIN)
    (plugin / 'export.gd').write_text(EXPORTER)
    (fixture / 'export_presets.cfg').write_text('[preset.0]\nname="Recovery Fixture"\nplatform="Linux"\nrunnable=true\nexport_filter="all_resources"\ninclude_filter="*.json"\nexclude_filter=""\nscript_export_mode=2\n[preset.0.options]\ncustom_template/release=' + json.dumps(str(args.template.resolve())) + '\nbinary_format/embed_pck=true\nbinary_format/architecture="x86_64"\n')
    environment = os.environ.copy()
    for key, name in [('XDG_DATA_HOME','data'),('XDG_CONFIG_HOME','config'),('XDG_CACHE_HOME','cache')]:
        folder=output/name; folder.mkdir(); environment[key]=str(folder)
    results=[]
    binary=output/'RecoveryFixture.x86_64'
    commands=[('import',[str(args.godot),'--headless','--editor','--path',str(fixture),'--quit']),
              ('export',[str(args.godot),'--headless','--path',str(fixture),'--export-release','Recovery Fixture',str(binary)]),
              ('prepare',[str(binary),'--headless']),('recover',[str(binary),'--headless','--','--recover'])]
    for label,command in commands:
        log=output/(label+'.log')
        with log.open('w') as stream:
            result=subprocess.run(command,cwd=output,env=environment,stdout=stream,stderr=subprocess.STDOUT,timeout=180)
        text=log.read_text()
        good=result.returncode==0 and not re.search(r'SCRIPT ERROR:|^ERROR:|^FAIL ',text,re.M)
        if label in ['prepare','recover']: good=good and 'PACKAGED NATIVE RECOVERY: 0 failures' in text
        results.append({'stage':label,'returncode':result.returncode,'passed':good,'log':str(log)})
        print(label, 'PASS' if good else 'FAIL', flush=True)
        if not good: break
    report={'scope':'minimal real stripped Linux template/native fixture; not full product or Android QA','source':str(source),'provenance_checksum':provenance['checksum'],'stages':results}
    (output/'report.json').write_text(json.dumps(report,indent=2)+'\n')
    return 0 if len(results)==4 and all(item['passed'] for item in results) else 1

if __name__=='__main__':
    raise SystemExit(main())
