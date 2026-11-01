#!/usr/bin/env python3
"""Run focused TCG checks on Linux with disposable profiles and fail-closed logs."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time


ROOT = Path(__file__).resolve().parents[1]
# Each enabled check still receives empty, disposable user directories.
BUNDLED_MOD_CHECKS: set[str] = {"iconic_elements", "iconic_elements_rewards", "iconic_elements_catalogue", "iconic_elements_privacy", "iconic_elements_ui", "iconic_elements_editing", "iconic_elements_flow", "iconic_elements_collection", "iconic_elements_symbols", "iconic_elements_onboarding", "iconic_elements_interactions", "illustrated_log"}
BUNDLED_MOD_CHECKS.add("profile_lifecycle")
BUNDLED_MOD_CHECKS.add("mod_achievements")
BUNDLED_MOD_CHECKS.add("mod_presentation_api")
BUNDLED_MOD_CHECKS.add("iconic_elements_oracle")
BUNDLED_MOD_CHECKS.add("campaign_foresight")
BUNDLED_MOD_CHECKS.add("presentation_model")
BUNDLED_MOD_CHECKS.add("ruleset_host")
BUNDLED_MOD_CHECKS.add("iconic_elements_collection_layout")
BUNDLED_MOD_CHECKS.add("iconic_elements_refresh_work")
BUNDLED_MOD_CHECKS.add("card_browser_artwork")
BUNDLED_MOD_CHECKS.add("gameplay_device_actions")
# A zero exit alone cannot distinguish a complete GDScript check from an aborted section.
BUNDLED_MOD_CHECKS.add("iconic_elements_av")
BUNDLED_MOD_CHECKS.add("iconic_elements_resume")
BUNDLED_MOD_CHECKS.add("iconic_elements_ux29")
BUNDLED_MOD_CHECKS.add("iconic_elements_ui32")
BUNDLED_MOD_CHECKS.add("ui33")
CHECKS = {
    "currency_accounts": (["tools/verify_currency_accounts.tscn"], r"^CURRENCY ACCOUNTS: [0-9]+ checks; 0 failures$"),
    "campaign_foresight": (["mods/iconic_elements/tests/verify_campaign_foresight.tscn"], r"^CAMPAIGN FORESIGHT: [0-9]+ checks; 0 failures$"),
    "area33": (["tools/verify_area33.tscn"], r"^AREA33: [0-9]+ checks; 0 failures$"),
    "ui33": (["tools/verify_ui33.tscn"], r"^UI33: [0-9]+ checks; 0 failures$"),
    "iconic_elements_ui32": (["tools/verify_elements_ui32.tscn"], r"^ELEMENTS UI32: [0-9]+ checks; 0 failures$"),
    "iconic_elements_ux29": (["tools/verify_elements_ux29.tscn"], r"^ELEMENTS UX29: [0-9]+ checks; 0 failures$"),
    "iconic_elements_resume": (["mods/iconic_elements/tests/verify_resume_lifecycle.tscn"], r"^RESUME LIFECYCLE: [0-9]+ checks, 0 failures$"),
    "iconic_elements_av": (["mods/iconic_elements/tests/verify_semantic_av.tscn"], r"^SEMANTIC AV: PASS \([0-9]+ checks; 0 failures\)$"),
    "modpacks": (["tools/verify_modpacks.tscn"], r"^RESULT: PASS \([0-9]+ checks\)$"),
    "mod_extension_contracts": (["tools/verify_mod_extension_contracts.tscn"], r"^MOD EXTENSION CONTRACTS: PASS \(0 failures\)$"),
    "cross_game_settings_vfx": (["tools/verify_cross_game_settings_vfx.tscn"], r"^CROSS GAME SETTINGS VFX: PASS \(0 failures\)$"),
    "mini_game_slot_versions": (["tools/verify_mini_game_slot_versions.tscn"], r"^MINI GAME SLOT VERSIONS: PASS \(0 failures\)$"),
    "mini_game_progress_restart": ([["tools/verify_mini_game_progress_restart.tscn", "--", "--write"], ["tools/verify_mini_game_progress_restart.tscn"]], r"(?s)^MINI GAME PROGRESS WRITE: PASS \(0 failures\)$.*^MINI GAME PROGRESS RESTART: PASS \(0 failures\)$"),
    "asset_picker_virtualization": (["tools/verify_asset_picker_virtualization.tscn"], r"^ASSET PICKER VIRTUALIZATION: PASS \(0 failures\)$"),
    "arena_brawl_runtime": (["tools/verify_arena_brawl_runtime.tscn"], r"^ARENA BRAWL RUNTIME: PASS \(0 failures\)$"),
    "empire_runtime": (["tools/verify_empire_runtime.tscn"], r"^EMPIRE RUNTIME: PASS \(0 failures\)$"),
    "gameplay_device_actions": (["tools/verify_gameplay_device_actions.tscn"], r"^GAMEPLAY DEVICE ACTIONS: PASS \(0 failures; native=true\)$"),
    "mini_game_progress": (["tools/verify_mini_game_progress.tscn"], r"^MINI GAME PROGRESS: PASS \(0 failures\)$"),
    "runtime_work_budget": (["tools/verify_runtime_work_budget.tscn"], r"^RUNTIME WORK BUDGET: PASS \(0 failures\)$"),

    "card_browser_artwork": (["tools/verify_card_browser_artwork.tscn"], r"^CARD BROWSER ARTWORK: PASS \([0-9]+ checks; 0 failures\)$"),
	"mini_game_ui": (["tools/verify_mini_game_ui_descriptors.tscn"], r"^MINI GAME UI DESCRIPTORS: PASS \(0 failures\)$"),
	"minigame_rebinding": (["tools/verify_minigame_rebinding.tscn"], r"^MINIGAME REBINDING: PASS \(0 failures\)$"),
	"coin_flip": (["tools/verify_coin_flip_contract.tscn"], r"^COIN FLIP CONTRACT: PASS \(0 failures\)$"),
	"score_history": (["tools/verify_score_history.tscn"], r"^SCORE HISTORY: PASS \(0 failures\)$"),
    "iconic_elements_refresh_work": (["tools/verify_iconic_elements_refresh_work.tscn"], r"^ICONIC ELEMENTS REFRESH WORK: PASS \(0 failures\)$"),
    "ui_consistency": (["tools/verify_ui_consistency.tscn"], r"^UI CONSISTENCY: PASS \(0 failures\)$"),
    "faction_orbs": (["tools/verify_tcg_faction_orbs.tscn"], r"^TCG FACTION ORBS: PASS \([0-9]+ checks; 0 failures\)$"),
    "profile_bound_persistence": (["tools/verify_profile_bound_persistence.tscn"], r"^PROFILE-BOUND PERSISTENCE: PASS \([0-9]+ checks; 0 failures\)$"),
    "raise_dead_picker": (["tools/verify_raise_dead_picker.tscn"], r"^RAISE DEAD PICKER: PASS \(0 failures\)$"),
    "specialized_action_admission": (["tools/verify_tcg_specialized_action_admission.tscn"], r"^TCG SPECIALIZED ACTION ADMISSION: PASS \(0 failures\)$"),
    "specialized_action_transport": (["tools/verify_tcg_specialized_action_transport.tscn"], r"^TCG SPECIALIZED ACTION TRANSPORT: PASS \(0 failures\)$"),
    "asset_picker_filters": (["tools/verify_asset_picker_filters.tscn"], r"^ASSET PICKER FILTERS: PASS \(0 failures\)$"),
    "iconic_elements_collection_layout": (["mods/iconic_elements/tests/verify_collection_layout.tscn"], r"^ELEMENTS COLLECTION LAYOUT: PASS \(0 failures\)$"),
    "grave_action_transport": (["tools/verify_tcg_grave_action_transport.tscn"], r"^TCG GRAVE ACTION TRANSPORT: PASS \(0 failures\)$"),
    "graveyard_action_admission": (["tools/verify_tcg_graveyard_action_admission.tscn"], r"^TCG GRAVEYARD ACTION ADMISSION: PASS \(0 failures\)$"),
    "restless_bones_admission": (["tools/verify_tcg_restless_bones_admission.tscn"], r"^TCG RESTLESS BONES ADMISSION: PASS \(0 failures\)$"),
    "deck_profile_safety": (["tools/verify_deck_profile_safe_persistence.tscn"], r"^RESULT: PASS$"),
    "filter_chip_layout": (["tools/verify_filter_chip_layout.tscn"], r"^RESULT: PASS$"),
    "deck_xl": (["tools/verify_deckxl.tscn"], r"^RESULT: PASS$"),
    "deck_portrait": (["tools/verify_deck_portrait.tscn"], r"^Deck portrait verification: 0 failures$"),
    "deck_selection": (["tools/verify_deck_selection.tscn"], r"^RESULT: PASS$"),
    "deck_edit_session": (["tools/verify_player_deck_editing_session.tscn"], r"^RESULT: PASS$"),
    "ruleset_host": (["mods/iconic_elements/tests/verify_ruleset_host.tscn"], r"^Ruleset host: [0-9]+ checks, 0 failures$"),
    "presentation_lifecycle": (["tools/verify_presentation_lifecycle.tscn"], r"^PRESENTATION LIFECYCLE CHECKS PASSED$"),
    "particle_runtime_quality": (["tools/verify_particle_runtime_quality.tscn"], r"^PARTICLE RUNTIME QUALITY: PASS \(0 failures\)$"),
    "presentation_model": (["mods/iconic_elements/tests/verify_presentation_model.tscn"], r"^Presentation model checks: 0 failure\(s\)$"),
    "core_shop_restart": ([["tools/verify_core_shop_restart.tscn", "--", "--shop-transaction-phase=prepare"], ["tools/verify_core_shop_restart.tscn", "--", "--shop-transaction-phase=recover"]], r"^CORE SHOP RESTART: PASS$"),
    "core_shop_transactions": (["tools/verify_core_shop_transactions.tscn"], r"^CORE SHOP TRANSACTIONS: PASS \([0-9]+ checks; 0 failures\)$"),
    "dropdown": (["tools/verify_dropdown.tscn"], r"^Dropdown verification: 0 failures$"),
    "editor_dropdown": (["tools/verify_editor_dropdown_layout.tscn"], r"^Editor dropdown layout: 0 failures$"),
    "particle_editor": (["tools/verify_particle_editor.tscn"], r"^PARTICLE EDITOR: PASS \([0-9]+ checks; 0 failures\)$"),
    "mod_currencies": (["tools/verify_mod_currencies.tscn"], r"^MOD CURRENCIES: PASS$"),
    "iconic_elements_oracle": (["mods/iconic_elements/tests/verify_oracle.tscn"], r"^ICONIC ELEMENTS ORACLE: PASS \([0-9]+ checks; 0 failures\)$"),
    "mod_presentation_api": (["tools/verify_mod_presentation_api.tscn"], r"^MOD PRESENTATION API: PASS \([0-9]+ checks; 0 failures\)$"),
    "mod_achievements": (["tools/verify_mod_achievements.tscn"], r"^MOD ACHIEVEMENTS: PASS \([0-9]+ checks; 0 failures\)$"),
    "profile_lifecycle": (["tools/verify_profile_lifecycle.tscn"], r"^PROFILE LIFECYCLE: PASS \([0-9]+ checks; 0 failures\)$"),
    "illustrated_log": (["tools/verify_illustrated_combat_log.tscn"], r"^ILLUSTRATED COMBAT LOG: PASS \([0-9]+ checks; 0 failures\)$"),
    "iconic_elements_interactions": (["mods/iconic_elements/tests/verify_card_interactions.tscn"], r"^ICONIC ELEMENTS CARD INTERACTIONS: PASS \([0-9]+ checks; 0 failures\)$"),
    "iconic_elements_onboarding": (["mods/iconic_elements/tests/verify_onboarding.tscn"], r"^ICONIC ELEMENTS ONBOARDING: PASS \([0-9]+ checks; 0 failures\)$"),
    "iconic_elements_symbols": (["mods/iconic_elements/tests/verify_symbols.tscn"], r"^ICONIC ELEMENTS SYMBOLS: PASS \([0-9]+ checks; 0 failures\)$"),
    "iconic_elements_collection": (["mods/iconic_elements/tests/verify_collection.tscn"], r"^ICONIC ELEMENTS COLLECTION: PASS \([0-9]+ checks; 0 failures\)$"),
    "iconic_elements_flow": (["mods/iconic_elements/tests/verify_season_flow.tscn"], r"^ICONIC ELEMENTS SEASON FLOW: PASS \([0-9]+ checks; 0 failures\)$"),
    "iconic_elements_editing": (["mods/iconic_elements/tests/verify_customization.tscn"], r"^ICONIC ELEMENTS EDITING: PASS \([0-9]+ checks; 0 failures\)$"),
    "iconic_elements_ui": (["mods/iconic_elements/tests/verify_classic_presentation.tscn"], r"^ICONIC ELEMENTS CLASSIC UI: PASS \([0-9]+ checks; 0 failures\)$"),
    "iconic_elements_privacy": (["mods/iconic_elements/tests/verify_privacy.tscn"], r"^ICONIC ELEMENTS PRIVACY: PASS \([0-9]+ checks; 0 failures\)$"),
    "iconic_elements_catalogue": (["mods/iconic_elements/tests/verify_vanilla_catalog.tscn"], r"^ICONIC ELEMENTS ORIGINAL CATALOGUE: PASS \([0-9]+ checks; 0 failures\)$"),
    "iconic_elements_rewards": (["mods/iconic_elements/tests/verify_rewards.tscn"], r"^ICONIC ELEMENTS REWARDS: PASS \([0-9]+ checks; 0 failures\)$"),
    "iconic_elements": (["mods/iconic_elements/tests/verify.tscn"], r"^ICONIC ELEMENTS: PASS \([0-9]+ checks; [0-9]+ core cards; 0 failures\)$"),
    "menu_standards": (["tools/verify_menu_standards.tscn"], r"^MENU STANDARDS: PASS \(0 failures\)$"),
    "menu_layout": (["tools/verify_tcg_menu_layout.tscn"], r"^TCG MENU LAYOUT: PASS \(0 failures\)$"),
    "asset_manifest": (["tools/verify_tcg_asset_manifest.tscn"], r"^TCG ASSET MANIFEST: PASS \(0 failures\)$"),
    "audio": (["--script", "tools/verify_audio.gd"], r"^=== PASSED ===$"),
    "audio_lifecycle": (["tools/verify_audio_lifecycle.tscn"], r"^AUDIO LIFECYCLE: PASS \(0 failures\)$"),
    "reveal": (["tools/verify_tcg_private_reveal.tscn"], r"^TCG PRIVATE REVEAL: PASS \(0 failures\)$"),
    "outcomes": (["tools/verify_tcg_attack_outcomes.tscn"], r"^TCG ATTACK OUTCOMES: PASS \(0 failures\)$"),
    "specials": (["tools/verify_tcg_special_effects.tscn"], r"^TCG SPECIAL EFFECTS: PASS \(0 failures\)$"),
    "lessons": (["tools/verify_tcg_tutorial_contracts.tscn"], r"^TCG TUTORIAL CONTRACTS: PASS \(0 failures; 5/5 sections\)$"),
    "tournament": (["tools/verify_tcg_tournament_contracts.tscn"], r"^TCG TOURNAMENT CONTRACTS: PASS \(0 failures; 3/3 sections\)$"),
    "actions_rng": (["tools/verify_tcg_action_rng_contracts.tscn"], r"^TCG ACTION/RNG CONTRACTS: PASS \(0 failures; 2/2 sections\)$"),
    "presentation": (["tools/verify_tcg_presentation_persistence.tscn"], r"^TCG PRESENTATION/PERSISTENCE: PASS \(0 failures\)$"),
    "docs": (["tools/verify_tcg_doc_contracts.tscn"], r"^TCG DOC CONTRACTS: PASS \(0 failures; 6/6 sections\)$"),
    "ward": (["tools/verify_tcg_preview_ward_contract.tscn"], r"^TCG WARD PREVIEW CONTRACT: PASS \(0 failures\)$"),
    "rules": (["--script", "tools/verify_tcg_rules.gd"], r"^FAILURES: none$"),
    "canon": (["tools/verify_card_canon.tscn"], r"^RESULT: PASS$"),
    "undead": (["tools/verify_undead_rules.tscn"], r"^Undead failures: 0$"),
    "mending": (["tools/verify_mending_lifesteal.tscn"], r"^Mending/Lifesteal failures: 0$"),
    "parry": (["tools/verify_parry_counterattack.tscn"], r"^Parry counterattack verification: 0 failures$"),
    "sanguine": (["tools/verify_sanguine_cap.tscn"], r"^Sanguine/AI/UI failures: 0$"),
    "elements": (["--script", "tools/test_element_ticks.gd"], r"^ALL PASS \(failures=0\)$"),
    "bars": (["tools/verify_card_slot_bars.tscn"], r"^RESULT: PASS \([0-9]+ checks\)$"),
    "stance_preview": (["tools/verify_tcg_stance_preview.tscn"], r"^TCG STANCE PREVIEW: PASS \(0 failures\)$"),
    "aoe": (["tools/verify_aoe_targeting.tscn"], r"^RESULT: PASS$"),
    "lan": (["tools/verify_multiplayer_versions.tscn"], r"^MULTIPLAYER VERSIONS: PASS \(0 failures\)$"),
    "tutorial": (["tools/verify_tutorial.tscn"], r"^RESULT: PASS$"),
    "help": (["tools/verify_help_menu.tscn"], r"^RESULT: PASS$"),
}
ERROR_LINE = re.compile(r"(?:SCRIPT ERROR:|(?:^|\s)ERROR:|^\s*FAIL\b|^RESULT: FAIL)", re.MULTILINE)


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def source_manifest() -> dict[str, str]:
    """Record executable sources/configuration, excluding caches and audit artifacts."""
    extensions = {".gd", ".tres", ".tscn", ".godot", ".cfg", ".json", ".py", ".rs", ".toml", ".csv", ".patch"}
    excluded = {".git", ".godot", "archive", "proposed_docs", "scratchpad", "node_modules", ".venv"}
    result = {}
    for directory, children, names in os.walk(ROOT):
        children[:] = sorted(name for name in children if name not in excluded
                             and not (Path(directory) == ROOT and name == "build")
                             and not (Path(directory) == ROOT / "mods/iconic_elements/native" and name == "target"))
        for name in sorted(names):
            path = Path(directory) / name
            if (path.suffix in extensions or name == "Cargo.lock") and not path.is_symlink():
                result[path.relative_to(ROOT).as_posix()] = digest(path)
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot", help="Godot executable (project requires 4.7)")
    parser.add_argument("--checks", nargs="+", choices=CHECKS, default=list(CHECKS))
    parser.add_argument("--timeout", type=float, default=180, help="Maximum seconds per scene")
    parser.add_argument("--output", type=Path, help="New evidence directory; defaults to /tmp")
    args = parser.parse_args()
    if not sys.platform.startswith("linux"):
        parser.error("Profile isolation currently supports Linux XDG directories only")
    if args.timeout <= 0:
        parser.error("--timeout must be positive")
    executable = shutil.which(args.godot)
    if executable is None:
        parser.error(f"Godot executable not found: {args.godot}")
    # An absolute custom user path could bypass XDG isolation before any test code executes.
    project_text = (ROOT / "project.godot").read_text()
    if re.search(r"^config/use_custom_user_dir\s*=\s*true\s*$", project_text, re.MULTILINE):
        parser.error("Review custom project user-directory configuration before running this isolator")
    if args.output:
        output = args.output.resolve()
        output.mkdir(parents=True, exist_ok=False)
    else:
        output = Path(tempfile.mkdtemp(prefix="festquest-tcg-contracts-"))
    version = subprocess.check_output([executable, "--version"], text=True, timeout=15).strip()
    baseline = source_manifest()
    (output / "source-sha256.json").write_text(json.dumps(baseline, indent=2) + "\n")
    git_root = subprocess.run(["git", "rev-parse", "--show-toplevel"], cwd=ROOT,
                              capture_output=True, text=True, check=False)
    has_git = git_root.returncode == 0 and Path(git_root.stdout.strip()).resolve() == ROOT
    head = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip() if has_git else None
    status = subprocess.check_output(["git", "status", "--short"], cwd=ROOT, text=True) if has_git else \
        "Unavailable: source snapshot has no Git metadata; see source-sha256.json.\n"
    (output / "git-status.txt").write_text(status)
    report = {"engine": version, "head": head, "git_metadata_available": has_git,
              "project": str(ROOT), "mods": "bundled packs enabled only for: " + ", ".join(sorted(BUNDLED_MOD_CHECKS)) if BUNDLED_MOD_CHECKS else "disabled (--no-mods)",
              "profile": "new XDG directories per check; no real profile copied", "checks": []}
    print(f"Evidence: {output}\nEngine: {version}", flush=True)
    for name in args.checks:
        command_args, marker = CHECKS[name]
        work = output / name
        work.mkdir()
        env = os.environ.copy()
        for key, dirname in (("XDG_DATA_HOME", "data"), ("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache")):
            directory = work / dirname
            directory.mkdir()
            env[key] = str(directory)
        env["TCG_CONTRACT_USER_ROOT"] = str(work / "data")
        # A restart contract runs multiple processes against this one disposable profile.
        stages = command_args if command_args and isinstance(command_args[0], list) else [command_args]
        commands = [[executable, "--headless", "--path", str(ROOT), *stage, *([] if name in BUNDLED_MOD_CHECKS else ["--", "--no-mods"])]
                    for stage in stages]
        log = work / "output.log"
        start = time.monotonic()
        timed_out = False
        returncodes = []
        with log.open("w") as stream:
            for command in commands:
                try:
                    completed = subprocess.run(command, cwd=ROOT, env=env, stdout=stream,
                                               stderr=subprocess.STDOUT, timeout=args.timeout, check=False)
                    returncode = completed.returncode
                except subprocess.TimeoutExpired:
                    timed_out = True
                    returncode = None
                returncodes.append(returncode)
                if returncode != 0:
                    break
        text = log.read_text(errors="replace")
        errors = [line for line in text.splitlines() if ERROR_LINE.search(line)]
        marker_seen = re.search(marker, text, re.MULTILINE) is not None
        passed = returncode == 0 and marker_seen and not errors and not timed_out
        result = {"name": name, "pass": passed, "returncode": returncode, "timed_out": timed_out,
                  "completion_marker": marker_seen, "errors": errors, "seconds": round(time.monotonic() - start, 2),
                  "command": commands[0], "log": str(log.relative_to(output)), "sha256": digest(log)}
        if len(commands) > 1:
            result.update(commands=commands, stage_returncodes=returncodes)
        report["checks"].append(result)
        (output / "results.json").write_text(json.dumps(report, indent=2) + "\n")
        print(f"{'PASS' if passed else 'FAIL'} {name}: exit={returncode}, completion={marker_seen}, "
              f"errors={len(errors)}, timeout={timed_out} ({result['seconds']}s)", flush=True)
    after = source_manifest()
    changed = sorted(path for path in baseline.keys() | after.keys() if baseline.get(path) != after.get(path))
    report["sources_changed_during_run"] = changed
    report["pass"] = all(check["pass"] for check in report["checks"]) and not changed
    (output / "results.json").write_text(json.dumps(report, indent=2) + "\n")
    if changed:
        print(f"FAIL: {len(changed)} source files changed while checks ran; rerun on a stable tree", flush=True)
    return 0 if report["pass"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
