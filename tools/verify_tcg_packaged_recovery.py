#!/usr/bin/env python3
"""Exercise production TCG recovery through a real stripped Linux product export.

Uses the existing Linux preset, production autoloads/codecs/coordinator/menu/battle,
and copies the focused checks to an included fixture directory in disposable source.
No source checkout, personal profiles or deployment destinations are modified.
"""
from __future__ import annotations
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import time
from pck_contents import read_pck

ROOT = Path(__file__).resolve().parents[1]
CASES = {
    'mod-hierarchy': ('verify_mod_hierarchy', None, r'^MOD HIERARCHY: [0-9]+ checks; 0 failures$'),
    'active-tournament': ('verify_tcg_tournament_recovery', [['--phase=admit'], ['--phase=play'], ['--phase=settle'], ['--phase=forfeit']], r'^TCG TOURNAMENT RECOVERY: PASS$'),
    'tournament-transactions': ('verify_tcg_tournament_transactions', None, r'^TCG TOURNAMENT TRANSACTIONS: [0-9]+ checks; 0 failures$'),
    'journal-export-cache': ('verify_tcg_journal_export_cache', None, r'^TCG JOURNAL EXPORT CACHE: PASS$'),
    'provider-lifecycle': ('verify_ruleset_host_lifecycle', None, r'^RULESET HOST LIFECYCLE: PASS \(0 failures\)$'),
    'snapshot-operations': ('verify_tcg_snapshot_operations', None, r'^TCG SNAPSHOT OPERATIONS: PASS$'),
    'event-rows': ('verify_tcg_event_rows', None, r'^TCG EVENT ROW CONTRACT: PASS$'),
    'precision': ('verify_tcg_journal_precision', ['--precision-read'], r'^TCG JOURNAL PRECISION: PASS \(0 failures\)$'),
    'tutorial': ('verify_tcg_tutorial_recovery', [['--finish'], ['--recover']], r'^TCG TUTORIAL RECOVERY: PASS \(0 failures\)$'),
    'live-journal': ('verify_tcg_live_journal_restart', ['--recover'], r'^TCG LIVE JOURNAL RESTART: PASS \(0 failures\)$'),
    'tournament': ('verify_tcg_tournament_checkpoint', ['--tournament-read'], r'^TCG TOURNAMENT CHECKPOINT: PASS \([0-9]+ checks; 0 failures\)$'),
    'campaign': ('verify_tcg_campaign_restart', ['--recover'], r'^TCG CAMPAIGN RESTART: PASS \(0 failures\)$'),
    'timer': ('verify_tcg_timer_restart', ['--timer-read'], r'^TCG TIMER RESTART: PASS \(0 failures\)$'),
    'checkpoint': ('verify_tcg_match_checkpoint', ['--checkpoint-read'], r'^TCG MATCH CHECKPOINT: PASS \(0 failures\)$'),
    'session': ('verify_tcg_session_recovery', None, r'^TCG SESSION RECOVERY: PASS \(0 failures\)$'),
    'journal': ('verify_tcg_command_journal', ['--journal-read'], r'^TCG COMMAND JOURNAL: PASS$'),
    'settlement': ('verify_tcg_settlement_restart', ['--recover'], r'^TCG SETTLEMENT RESTART: PASS \(0 failures\)$'),
}
ERRORS = re.compile(r'SCRIPT ERROR:|(?:^|\s)ERROR:|^FAIL\b|ObjectDB instances leaked at exit|Leaked instance:', re.M)
BOOT = '''extends Node
const Identity = preload("res://shared/persistence/recovery_build_identity.gd")
const Codec = preload("res://icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd")
func _ready() -> void:
 var codec_path := "res://icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd"
 if OS.has_feature("editor") or FileAccess.file_exists(codec_path) or not ResourceLoader.exists(codec_path) or Identity.packaged_manifest().is_empty() or Codec.rules_identity().is_empty():
  push_error("Exported TCG validation requires stripped code and valid packaged source provenance")
  get_tree().quit(2)
  return
 print("EXPORTED TCG VALIDATION: stripped code and packaged provenance verified")
 var cases := {"mod-hierarchy":"verify_mod_hierarchy", "active-tournament":"verify_tcg_tournament_recovery", "tournament-transactions":"verify_tcg_tournament_transactions", "journal-export-cache":"verify_tcg_journal_export_cache", "provider-lifecycle":"verify_ruleset_host_lifecycle", "snapshot-operations":"verify_tcg_snapshot_operations", "event-rows":"verify_tcg_event_rows", "precision":"verify_tcg_journal_precision", "tutorial":"verify_tcg_tutorial_recovery", "live-journal":"verify_tcg_live_journal_restart", "tournament":"verify_tcg_tournament_checkpoint", "campaign":"verify_tcg_campaign_restart", "timer":"verify_tcg_timer_restart", "checkpoint":"verify_tcg_match_checkpoint", "session":"verify_tcg_session_recovery", "journal":"verify_tcg_command_journal", "settlement":"verify_tcg_settlement_restart"}
 var selected := ""
 for argument in OS.get_cmdline_user_args():
  if argument.begins_with("--case="): selected = argument.trim_prefix("--case=")
 if not cases.has(selected):
  push_error("Choose a validation case")
  get_tree().quit(2)
  return
 get_tree().change_scene_to_file.call_deferred("res://recovery_validation/"+cases[selected]+".tscn")
'''


def sha(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            digest.update(block)
    return digest.hexdigest()


def configure(prepared: Path, template: Path) -> dict:
    checks = prepared / 'recovery_validation'
    checks.mkdir()
    copied = {}
    for name, _restart, _marker in CASES.values():
        for suffix in ['.gd', '.tscn']:
            source = prepared / 'tools' / (name + suffix)
            text = source.read_text().replace('res://tools/', 'res://recovery_validation/')
            destination = checks / source.name
            destination.write_text(text)
            copied[str(source.relative_to(prepared))] = {'source_sha256': sha(source), 'exported_fixture_sha256': sha(destination)}
    fixture = prepared / 'tools/fixtures/reviewed_lifecycle_provider.gd'
    destination = checks / 'fixtures' / fixture.name
    destination.parent.mkdir()
    destination.write_text(fixture.read_text().replace('res://tools/', 'res://recovery_validation/'))
    copied[str(fixture.relative_to(prepared))] = {'source_sha256': sha(fixture), 'exported_fixture_sha256': sha(destination)}
    # The reviewed template is production source and remains at its real plugin_api path.
    provider_template = prepared / 'plugin_api/templates/reviewed_ruleset_provider.gd'
    copied[str(provider_template.relative_to(prepared))] = {'source_sha256': sha(provider_template), 'exported_fixture_sha256': sha(provider_template)}
    (checks / 'boot.gd').write_text(BOOT)
    (checks / 'boot.tscn').write_text('[gd_scene load_steps=2 format=3]\n[ext_resource type="Script" path="res://recovery_validation/boot.gd" id="1"]\n[node name="ExportedTCGValidation" type="Node"]\nscript=ExtResource("1")\n')
    project = prepared / 'project.godot'
    text = project.read_text()
    text = re.sub(r'^(run/main_scene(?:\.tcg_only)?)="[^\n]*"$', lambda match: match[1] + '="res://recovery_validation/boot.tscn"', text, flags=re.M)
    project.write_text(text)
    presets = prepared / 'export_presets.cfg'
    text = presets.read_text()
    block = re.search(r'^\[preset\.(\d+)\]\n(?:(?!^\[).)*?^name="Icons TCG — Linux".*?(?=^\[preset\.\d+\]|\Z)', text, re.M | re.S)
    if block is None:
        raise ValueError('Missing Linux TCG preset')
    section = block.group(0)
    section, count = re.subn(r'^custom_template/release="[^\n]*"$', 'custom_template/release=' + json.dumps(str(template)), section, flags=re.M)
    if count != 1:
        raise ValueError('Expected one Linux template setting')
    text = text[:block.start()] + section + text[block.end():]
    presets.write_text(text)
    return copied


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', type=Path, default=ROOT)
    parser.add_argument('--output', type=Path, required=True, help='New disposable evidence directory outside source')
    parser.add_argument('--godot', type=Path, required=True)
    parser.add_argument('--template', type=Path, required=True)
    parser.add_argument('--cases', nargs='+', choices=list(CASES), default=list(CASES))
    parser.add_argument('--timeout', type=int, default=600)
    args = parser.parse_args()
    source, output = args.source.resolve(), args.output.resolve()
    if output.exists() or output == source or source in output.parents:
        parser.error('Output must be new and outside source')
    output.mkdir(parents=True)
    prepared = output / 'source'
    artifacts = output / 'artifacts'
    artifacts.mkdir()
    env = os.environ.copy()
    for key, name in [('XDG_DATA_HOME', 'editor-data'), ('XDG_CONFIG_HOME', 'editor-config'), ('XDG_CACHE_HOME', 'editor-cache')]:
        folder = output / name
        folder.mkdir()
        env[key] = str(folder)
    report = {'scope': 'production stripped Linux TCG export with test-only boot/check scenes; no deployment',
              'source': str(source), 'template': str(args.template.resolve()), 'template_sha256': sha(args.template), 'stages': []}
    def save_report():
        (output / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
    def run(label, command, environment=env, marker=None):
        log = output / (label + '.log')
        started = time.monotonic()
        with log.open('w') as stream:
            try:
                result = subprocess.run(command, cwd=artifacts, env=environment, stdout=stream, stderr=subprocess.STDOUT, timeout=args.timeout)
                code = result.returncode
            except subprocess.TimeoutExpired:
                code = 124
        text = log.read_text()
        passed = code == 0 and not ERRORS.search(text) and (marker is None or re.search(marker, text, re.M))
        report['stages'].append({'stage': label, 'command': command, 'returncode': code, 'passed': bool(passed), 'seconds': round(time.monotonic()-started,3), 'log': str(log)})
        save_report()
        print(label, 'PASS' if passed else 'FAIL', flush=True)
        return bool(passed)
    if not run('prepare', ['python3', str(source / 'tools/prepare_tcg_release_source.py'), '--source', str(source), '--output', str(prepared), '--native-targets', 'linux']): return 1
    report['fixture_transformations'] = configure(prepared, args.template.resolve())
    report['prepared_provenance'] = json.loads((prepared / 'shared/persistence/recovery-build.json').read_text())['checksum']
    if not run('import', [str(args.godot), '--headless', '--editor', '--path', str(prepared), '--quit']): return 1
    binary = artifacts / 'RecoveryValidation.x86_64'
    if not run('export', [str(args.godot), '--headless', '--path', str(prepared), '--export-release', 'Icons TCG — Linux', str(binary)]): return 1
    entries = {path for path, _size in read_pck(binary)}
    required = {'shared/persistence/recovery-build.json', 'icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gdc', 'icons_tcg/scripts/persistence/tcg_session_coordinator.gdc', 'recovery_validation/boot.gdc', 'recovery_validation/fixtures/reviewed_lifecycle_provider.gdc', 'plugin_api/templates/reviewed_ruleset_provider.gdc'}
    required.update({'shared/util/mod_hierarchy.gdc', 'mods/iconic_elements/scripts/mod_catalog_layers.gdc',
                     'icons_tcg/scripts/persistence/tcg_tournament_progress.gdc',
                     'plugin_api/templates/mods/example_elements_tuning/elements_overlay.json'})
    required.update('plugin_api/templates/mods/' + name + '/mod.json' for name in
                    ['example_overworld', 'example_minigame', 'example_tcg_tuning', 'example_elements_tuning'])
    if not required <= entries or 'icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd' in entries:
        report['pack_error'] = {'missing': sorted(required-entries), 'raw_codec_present': 'icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd' in entries}
        save_report(); return 1
    report['pack_checked'] = sorted(required)
    report['binary_sha256'] = sha(binary)
    for case in dict.fromkeys(args.cases):
        _name, restart, marker = CASES[case]
        case_env = env.copy()
        for key, dirname in [('XDG_DATA_HOME','data'),('XDG_CONFIG_HOME','config'),('XDG_CACHE_HOME','cache')]:
            directory=output/case/dirname; directory.mkdir(parents=True); case_env[key]=str(directory)
        case_env['TCG_CONTRACT_USER_ROOT']=str(output/case/'data')
        command=[str(binary),'--headless','--','--case='+case]+([] if case=='mod-hierarchy' else ['--no-mods'])
        if not run(case+'-write',command,case_env,marker): return 1
        if restart:
            phases = restart if isinstance(restart[0], list) else [restart]
            for index, arguments in enumerate(phases):
                suffix = '-read' if len(phases) == 1 else '-resume-' + str(index + 1)
                if not run(case+suffix, command+arguments, case_env, marker): return 1
    save_report()
    return 0

if __name__ == '__main__':
    raise SystemExit(main())
