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
BUNDLED_MOD_CHECKS.update({"elements_s25_flow", "elements_s25_rendered", "elements_s25_admission"})
BUNDLED_MOD_CHECKS.add("profile_lifecycle")
BUNDLED_MOD_CHECKS.add("mod_achievements")
BUNDLED_MOD_CHECKS.add("core_achievements_rendered")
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
BUNDLED_MOD_CHECKS.add("elements_customization_overlay")
BUNDLED_MOD_CHECKS.add("elements_recovery_performance")
BUNDLED_MOD_CHECKS.add("elements_chunk_cleanup")
BUNDLED_MOD_CHECKS.update({"elements_match_recovery", "elements_session_recovery", "elements_unsaved_admission"})
BUNDLED_MOD_CHECKS.add("android_feedback")
BUNDLED_MOD_CHECKS.add("android_bugs")
BUNDLED_MOD_CHECKS.add("elements_polish")
BUNDLED_MOD_CHECKS.add("card_inspection")
BUNDLED_MOD_CHECKS.add("android_round33")
BUNDLED_MOD_CHECKS.add("inspection_context")
BUNDLED_MOD_CHECKS.add("hover_modes")
BUNDLED_MOD_CHECKS.add("mod_hierarchy")
BUNDLED_MOD_CHECKS.add("cross_ruleset_conformance")
BUNDLED_MOD_CHECKS.add("action_ui_context")
BUNDLED_MOD_CHECKS.add("elements_season_pages")
BUNDLED_MOD_CHECKS.add("elements_inventory_upgrade")
BUNDLED_MOD_CHECKS.add("elements_navigation_performance")
BUNDLED_MOD_CHECKS.add("elements_s25_native")
BUNDLED_MOD_CHECKS.add("elements_s25_refinement")
BUNDLED_MOD_CHECKS.add("elements_extension")
BUNDLED_MOD_CHECKS.add("elements_oracle_extension")
BUNDLED_MOD_CHECKS.add("elements_s25_quanta")
BUNDLED_MOD_CHECKS.add("owned_ui_battles")
BUNDLED_MOD_CHECKS.add("mini_ui_round2")
CHECKS = {
    "core_achievements": (["tools/verify_core_achievements.tscn"], r"^CORE ACHIEVEMENTS: PASS \(0 failures\)$"),
    "core_achievements_restart": ([["tools/verify_core_achievements_restart.tscn"], ["tools/verify_core_achievements_restart.tscn", "--", "--recover"], ["tools/verify_core_achievements_restart.tscn", "--", "--verify"]], r"(?s)^CORE ACHIEVEMENTS RESTART PREPARE: PASS \(0 failures\)$.*^CORE ACHIEVEMENTS RESTART RECOVER: PASS \(0 failures\)$.*^CORE ACHIEVEMENTS RESTART VERIFY: PASS \(0 failures\)$"),
    "core_achievements_rendered": (["tools/verify_core_achievements_rendered.tscn"], r"^CORE ACHIEVEMENTS RENDERED: PASS \(0 failures\)$"),
    "shared_menu_adverse": (["tools/verify_shared_menu_adverse.tscn"], r"^SHARED MENU ADVERSE: PASS \(0 failures\)$"),
    "core_reward_policy": (["tools/verify_core_reward_policy.tscn"], r"^CORE REWARD POLICY: PASS \(0 failures\)$"),
    "shared_menu_routes": (["tools/verify_shared_menu_routes.tscn"], r"^SHARED MENU ROUTES: PASS \(0 failures\)$"),
    "leaf_views": (["tools/verify_leaf_views.tscn"], r"^LEAF VIEWS: PASS \(0 failures\)$"),
    "threaded_teardown": ([["--verbose", "tools/verify_threaded_teardown.tscn", "--", "--teardown-stage=loads"], ["--verbose", "tools/verify_threaded_teardown.tscn", "--", "--teardown-stage=routes"]], r"(?s)THREADED TEARDOWN: PASS \[loads\] \(0 failures\).*THREADED TEARDOWN: PASS \[routes\] \(0 failures\)"),
    "texture_dedup": (["tools/verify_texture_dedup.tscn"], r"^TEXTURE DEDUP: [0-9]+ checks; 0 failures$"),
    "mini_ui_round2": (["tools/verify_mini_ui_round2.tscn"], r"^MINI UI ROUND2: [0-9]+ checks; 0 failures$"),
    "owned_ui_battles": (["tools/verify_owned_ui_battles.tscn"], r"^OWNED UI BATTLES: PASS \(0 failures\)$"),
    "owned_ui_overlays": (["tools/verify_owned_ui_overlays.tscn"], r"^OWNED UI OVERLAYS: PASS \(0 failures\)$"),
    "campaign_arrow_gutters": (["tools/verify_campaign_arrow_gutters.tscn"], r"^CAMPAIGN ARROW GUTTERS: [0-9]+ checks; 0 failures$"),
    "elements_navigation_performance": (["tools/verify_elements_navigation_performance.tscn"], r"^ELEMENTS NAVIGATION PERFORMANCE: [0-9]+ checks; 0 failures$"),
    "elements_inventory_upgrade": (["tools/verify_elements_inventory_upgrade.tscn"], r"^ELEMENTS INVENTORY UPGRADE: [0-9]+ checks; 0 failures$"),
    "elements_shared_inventory": (["tools/verify_elements_shared_inventory.tscn"], r"^ELEMENTS SHARED INVENTORY: [0-9]+ checks; 0 failures$"),
    "elements_s25_quanta": (["tools/verify_elements_s25_quanta.tscn"], r"^ELEMENTS S25 QUANTA: [0-9]+ checks; 0 failures$"),
    "elements_oracle_extension": (["tools/verify_elements_oracle_extension.tscn"], r"^ELEMENTS ORACLE EXTENSION: [0-9]+ checks; 0 failures$"),
    "tcg_turn_checkpoint_policy": ([["tools/verify_tcg_turn_checkpoint_policy.tscn"], ["tools/verify_tcg_turn_checkpoint_policy.tscn", "--", "--recover"]], r"^TCG TURN CHECKPOINT POLICY: PASS \(0 failures\)$"),
    "tcg_turn_checkpoint_performance": ([["tools/verify_tcg_turn_checkpoint_performance.tscn", "--", "--autosave-only"], ["tools/verify_tcg_turn_checkpoint_performance.tscn", "--", "--autosave-only", "--recover"]], r"^TCG TURN CHECKPOINT PERFORMANCE: PASS \(0 failures\)$"),
    "elements_extension": (["tools/verify_elements_extension.tscn"], r"^ELEMENTS EXTENSION: [0-9]+ checks; 0 failures$"),
    "elements_s25_refinement": (["tools/verify_elements_s25_refinement.tscn"], r"^ELEMENTS S25 REFINEMENT: [0-9]+ checks; 0 failures$"),
    "elements_s25_transport": (["tools/verify_elements_s25_transport.tscn"], r"^ELEMENTS S25 TRANSPORT: [0-9]+ checks; 0 failures$"),
    "elements_s25_rendered": (["tools/verify_elements_s25_rendered.tscn"], r"^ELEMENTS S25 RENDERED: [0-9]+ checks; 0 failures$"),
    "elements_s25_admission": (["tools/verify_elements_s25_admission.tscn"], r"^ELEMENTS S25 ADMISSION: [0-9]+ checks; 0 failures$"),
    "elements_s25_flow": (["tools/verify_elements_s25_flow.tscn"], r"^ELEMENTS S25 FLOW: [0-9]+ checks; 0 failures$"),
    "elements_s25_account": (["tools/verify_elements_s25_account.tscn"], r"^ELEMENTS S25 ACCOUNT: [0-9]+ checks; 0 failures$"),
    "elements_s25_player": (["tools/verify_elements_s25_player.tscn"], r"^ELEMENTS S25 PLAYER: [0-9]+ checks; 0 failures$"),
    "elements_s25_restart": ([["tools/verify_elements_s25_restart.tscn", "--", "--s25-restart=prepare"], ["tools/verify_elements_s25_restart.tscn", "--", "--s25-restart=recover"], ["tools/verify_elements_s25_restart.tscn", "--", "--s25-restart=settle"], ["tools/verify_elements_s25_restart.tscn", "--", "--s25-restart=receipt"]], r"^ELEMENTS S25 RESTART: [0-9]+ checks; 0 failures$"),
    "elements_s25_session": (["tools/verify_elements_s25_session.tscn"], r"^ELEMENTS S25 SESSION: [0-9]+ checks; 0 failures$"),
    "elements_s25_match": (["tools/verify_elements_s25_match.tscn"], r"^ELEMENTS S25 MATCH: [0-9]+ checks; 0 failures$"),
    "elements_s25_collection": (["tools/verify_elements_s25_collection.tscn"], r"^ELEMENTS S25 COLLECTION: [0-9]+ checks; 0 failures$"),
    "elements_s25_runtime": (["tools/verify_elements_s25_runtime.tscn"], r"^ELEMENTS S25 RUNTIME: [0-9]+ checks; 0 failures$"),
    "tcg_tournament_transactions": (["tools/verify_tcg_tournament_transactions.tscn"], r"^TCG TOURNAMENT TRANSACTIONS: [0-9]+ checks; 0 failures$"),
    "tcg_tournament_recovery": ([["tools/verify_tcg_tournament_recovery.tscn", "--", "--phase=bracket"], ["tools/verify_tcg_tournament_recovery.tscn", "--", "--phase=admit"], ["tools/verify_tcg_tournament_recovery.tscn", "--", "--phase=play"], ["tools/verify_tcg_tournament_recovery.tscn", "--", "--phase=settle"], ["tools/verify_tcg_tournament_recovery.tscn", "--", "--phase=forfeit"]], r"(?s)(?:^TCG TOURNAMENT RECOVERY: PASS$.*){5}"),
    "tcg_tournament_progress": (["tools/verify_tcg_tournament_progress.tscn"], r"^TCG TOURNAMENT PROGRESS: PASS$"),
    "cross_ruleset_conformance": (["tools/verify_cross_ruleset_conformance.tscn"], r"^CROSS RULESET CONFORMANCE: [0-9]+ checks; 0 failures$"),
    "editor_data_roundtrip": (["tools/verify_editor35_data.tscn"], r"^EDITOR35 DATA: [0-9]+ checks; 0 failures$"),
    "mod_hierarchy": (["tools/verify_mod_hierarchy.tscn"], r"^MOD HIERARCHY: [0-9]+ checks; 0 failures$"),
    "tcg_save_transport": (["tools/verify_tcg_save_transport.tscn"], r"^TCG SAVE TRANSPORT: PASS$"),
    "session_json_writer": (["tools/verify_session_json_writer.tscn"], r"^SESSION JSON WRITER: PASS$"),
    "session_plain_data": (["tools/verify_session_plain_data.tscn"], r"^SESSION PLAIN DATA: PASS$"),
    "tcg_recovery_compatibility": (["tools/verify_tcg_recovery_compatibility.tscn"], r"^TCG RECOVERY COMPATIBILITY: PASS$"),
    "hover_modes": (["tools/verify_hover_modes.tscn"], r"^HOVER MODES: [0-9]+ checks; 0 failures$"),
    "android_round33": (["tools/verify_android_round33.tscn"], r"^ANDROID ROUND33: [0-9]+ checks; 0 failures$"),
    "card_inspection": (["tools/verify_card_inspection.tscn"], r"^CARD INSPECTION: [0-9]+ checks; 0 failures$"),
    "elements_polish": (["tools/verify_elements_polish.tscn"], r"^ELEMENTS POLISH: [0-9]+ checks; 0 failures$"),
    "android_bugs": (["tools/verify_android_bugs.tscn"], r"^ANDROID BUGS: [0-9]+ checks; 0 failures$"),
    "championship_rewards": ([["tools/verify_championship_rewards.tscn"], ["tools/verify_championship_rewards.tscn", "--", "--recover"]], r"^CHAMPIONSHIP REWARDS: PASS \([0-9]+ checks; 0 failures\)$"),
    "reward_batch_restart": ([["tools/verify_reward_batch_restart.tscn"], ["tools/verify_reward_batch_restart.tscn", "--", "--recover"]], r"^REWARD BATCH RESTART: PASS \(0 failures\)$"),
    "android_feedback": (["tools/verify_android_feedback.tscn"], r"^ANDROID FEEDBACK: [0-9]+ checks; 0 failures$"),
    "tcg_event_rows": (["tools/verify_tcg_event_rows.tscn"], r"^TCG EVENT ROW CONTRACT: PASS$"),
    "tcg_event_rows_performance": (["tools/bench_tcg_event_rows.tscn"], r"^TCG EVENT ROWS: PASS$"),
    "tcg_live_journal_autosave": ([["tools/verify_tcg_live_journal_performance.tscn", "--", "--autosave-only"], ["tools/verify_tcg_live_journal_performance.tscn", "--", "--autosave-only", "--recover"]], r"^TCG LIVE JOURNAL PERFORMANCE: PASS \(0 failures\)$"),
    "tcg_journal_state_equality": (["tools/verify_tcg_journal_state_equality.tscn"], r"^TCG JOURNAL STATE EQUALITY: PASS$"),
    "tcg_snapshot_operations": (["tools/verify_tcg_snapshot_operations.tscn"], r"^TCG SNAPSHOT OPERATIONS: PASS$"),
    "tcg_journal_export_cache": (["tools/verify_tcg_journal_export_cache.tscn"], r"^TCG JOURNAL EXPORT CACHE: PASS$"),
    "tcg_event_encoding": (["tools/bench_tcg_event_encoding.tscn"], r"^TCG EVENT ENCODING: PASS$"),
    "tcg_live_journal_timed": ([["tools/verify_tcg_live_journal_restart.tscn", "--", "--timed"], ["tools/verify_tcg_live_journal_restart.tscn", "--", "--timed", "--recover"]], r"^TCG LIVE JOURNAL RESTART: PASS \(0 failures\)$"),
    "tcg_journal_rollback": (["tools/verify_tcg_journal_rollback.tscn"], r"^TCG JOURNAL ROLLBACK: PASS$"),
    "tcg_journal_performance": (["tools/bench_tcg_command_journal.tscn"], r"^TCG JOURNAL PERFORMANCE: PASS$"),
    "tcg_journal_precision": ([["tools/verify_tcg_journal_precision.tscn"], ["tools/verify_tcg_journal_precision.tscn", "--", "--precision-read"]], r"^TCG JOURNAL PRECISION: PASS \(0 failures\)$"),
    "tcg_live_journal_performance": ([["tools/verify_tcg_live_journal_performance.tscn"], ["tools/verify_tcg_live_journal_performance.tscn", "--", "--recover"]], r"^TCG LIVE JOURNAL PERFORMANCE: PASS \(0 failures\)$"),
    "tcg_tutorial_recovery": ([["tools/verify_tcg_tutorial_recovery.tscn"], ["tools/verify_tcg_tutorial_recovery.tscn", "--", "--finish"], ["tools/verify_tcg_tutorial_recovery.tscn", "--", "--recover"]], r"^TCG TUTORIAL RECOVERY: PASS \(0 failures\)$"),
    "tcg_live_journal_restart": ([["tools/verify_tcg_live_journal_restart.tscn"], ["tools/verify_tcg_live_journal_restart.tscn", "--", "--recover"]], r"^TCG LIVE JOURNAL RESTART: PASS \(0 failures\)$"),
    "tcg_tournament_checkpoint": ([["tools/verify_tcg_tournament_checkpoint.tscn"], ["tools/verify_tcg_tournament_checkpoint.tscn", "--", "--tournament-read"]], r"^TCG TOURNAMENT CHECKPOINT: PASS \([0-9]+ checks; 0 failures\)$"),
    "tcg_engine_journal": ([["tools/verify_tcg_engine_journal.tscn"]], r"^TCG ENGINE JOURNAL: PASS$"),
    "elements_chunk_cleanup": ([["tools/verify_elements_chunk_cleanup.tscn"]], r"^ELEMENTS CHUNK CLEANUP: [0-9]+ checks; 0 failures$"),
    "tutorial_director_recovery": ([["tools/verify_tutorial_director_recovery.tscn"]], r"^TUTORIAL DIRECTOR RECOVERY: PASS \(0 failures\)$"),
    "elements_recovery_performance": ([["tools/verify_elements_recovery_performance.tscn"]], r"^ELEMENTS RECOVERY PERFORMANCE: [0-9]+ checks; 0 failures$"),
    "tcg_campaign_restart": ([["tools/verify_tcg_campaign_restart.tscn"], ["tools/verify_tcg_campaign_restart.tscn", "--", "--recover"]], r"^TCG CAMPAIGN RESTART: PASS \(0 failures\)$"),
    "card_skin_transactions": ([["tools/verify_card_skin_transactions.tscn"]], r"^CARD SKIN TRANSACTIONS: PASS$"),
    "tcg_timer_restart": ([["tools/verify_tcg_timer_restart.tscn"], ["tools/verify_tcg_timer_restart.tscn", "--", "--timer-read"]], r"^TCG TIMER RESTART: PASS \(0 failures\)$"),
    "async_session_writer": ([["tools/verify_async_session_writer.tscn"]], r"^ASYNC SESSION WRITER: PASS \(0 failures\)$"),
    "tcg_command_journal": ([["tools/verify_tcg_command_journal.tscn"], ["tools/verify_tcg_command_journal.tscn", "--", "--journal-read"]], r"^TCG COMMAND JOURNAL: PASS$"),
    "recovery_build_identity": ([["tools/verify_recovery_build_identity.tscn"]], r"^RECOVERY BUILD IDENTITY: [0-9]+ checks; 0 failures$"),
    "elements_customization_overlay": ([["tools/verify_elements_customization_overlay.tscn"]], r"^ELEMENTS CUSTOMIZATION OVERLAY: [0-9]+ checks; 0 failures$"),
    "tcg_settlement_restart": ([["tools/verify_tcg_settlement_restart.tscn"], ["tools/verify_tcg_settlement_restart.tscn", "--", "--recover"]], r"^TCG SETTLEMENT RESTART: PASS \(0 failures\)$"),
    "elements_unsaved_admission": ([["tools/verify_elements_unsaved_admission.tscn", "--", "--write"], ["tools/verify_elements_unsaved_admission.tscn"]], r"(?s)^ELEMENTS UNSAVED ADMISSION WRITE: PASS \(0 failures\)$.*^ELEMENTS UNSAVED ADMISSION RESTART: PASS \(0 failures\)$"),
    "tcg_match_checkpoint": ([["tools/verify_tcg_match_checkpoint.tscn"], ["tools/verify_tcg_match_checkpoint.tscn", "--", "--checkpoint-read"]], r"(?s)^TCG MATCH CHECKPOINT: PASS \(0 failures\)$.*^TCG MATCH CHECKPOINT: PASS \(0 failures\)$"),
    "elements_match_recovery": ([["mods/iconic_elements/tests/verify_match_recovery.tscn"], ["mods/iconic_elements/tests/verify_match_recovery.tscn", "--", "--recover"]], r"(?s)^ELEMENTS AUTHORITATIVE RECOVERY: [0-9]+ checks; 0 failures$.*^ELEMENTS AUTHORITATIVE RECOVERY: [0-9]+ checks; 0 failures$"),
    "elements_session_recovery": ([["tools/verify_elements_session_recovery.tscn", "--", "--write"], ["tools/verify_elements_session_recovery.tscn"]], r"(?s)^ELEMENTS SESSION WRITE: PASS \(0 failures\)$.*^ELEMENTS SESSION RESTART: PASS \(0 failures\)$"),

    "tcg_session_recovery": (["tools/verify_tcg_session_recovery.tscn"], r"^TCG SESSION RECOVERY: PASS \(0 failures\)$"),
    "active_session_store": ([["tools/verify_active_session_store.tscn", "--", "--write"], ["tools/verify_active_session_store.tscn"]], r"(?s)^ACTIVE SESSION WRITE: PASS \(0 failures\)$.*^ACTIVE SESSION RESTART: PASS \(0 failures\)$"),
    "minigame_pause_lifecycle": (["tools/verify_minigame_pause_lifecycle.tscn"], r"^MINIGAME PAUSE LIFECYCLE: PASS \(0 failures\)$"),
    "ability_hit_audio": (["tools/verify_ability_hit_audio.tscn"], r"^ABILITY HIT AUDIO: PASS \(0 failures\)$"),
    "inspection_context": (["tools/verify_inspection_context.tscn"], r"^INSPECTION CONTEXT: [0-9]+ checks; 0 failures$"),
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
    "ruleset_host_lifecycle": (["tools/verify_ruleset_host_lifecycle.tscn"], r"^RULESET HOST LIFECYCLE: PASS \(0 failures\)$"),
    "cross_game_settings_vfx": (["tools/verify_cross_game_settings_vfx.tscn"], r"^CROSS GAME SETTINGS VFX: PASS \(0 failures\)$"),
    "mini_game_slot_versions": (["tools/verify_mini_game_slot_versions.tscn"], r"^MINI GAME SLOT VERSIONS: PASS \(0 failures\)$"),
    "mini_game_progress_restart": ([["tools/verify_mini_game_progress_restart.tscn", "--", "--write"], ["tools/verify_mini_game_progress_restart.tscn"]], r"(?s)^MINI GAME PROGRESS WRITE: PASS \(0 failures\)$.*^MINI GAME PROGRESS RESTART: PASS \(0 failures\)$"),
    "asset_picker_virtualization": (["tools/verify_asset_picker_virtualization.tscn"], r"^ASSET PICKER VIRTUALIZATION: PASS \(0 failures\)$"),
    "brawl_rendered": (["tools/verify_brawl_rendered.tscn"], r"^BRAWL RENDERED: 0 failures$"),
    "brawl_slice": (["tools/verify_brawl_slice.tscn"], r"^BRAWL SLICE: [0-9]+ checks; 0 failures$"),
    "arena_coliseum": (["tools/verify_arena_coliseum.tscn"], r"^ARENA COLISEUM: PASS \(0 failures; [0-9]+ captures\)$"),
    "arena_sky_combat": (["tools/verify_arena_sky_combat.tscn"], r"^ARENA SKY COMBAT: PASS \([0-9]+ failures\)$"),
    "arena_presentation": (["tools/verify_arena_presentation.tscn"], r"^ARENA PRESENTATION: PASS \(0 failures; [0-9]+ captures\)$"),
    "arena_rendered": (["tools/verify_arena_rendered.tscn"], r"^ARENA RENDERED: PASS \(94 captures; 0 failures\)$"),
    "arena_quickplay_smoke": (["tools/verify_arena_quickplay_smoke.tscn"], r"^ARENA QUICKPLAY SMOKE: PASS \(0 failures\)$"),
    "arena_brawl_runtime": (["tools/verify_arena_brawl_runtime.tscn"], r"^ARENA BRAWL RUNTIME: PASS \(0 failures\)$"),
    "empire_rendered": (["tools/verify_empire_rendered.tscn"], r"^EMPIRE RENDERED: PASS \(0 failures\)$"),
    "empire_content_identity": (["tools/verify_empire_content_identity.tscn"], r"^EMPIRE CONTENT IDENTITY: PASS \(0 failures\)$"),
    "empire_content_packet": (["tools/verify_empire_content_packet.tscn"], r"^EMPIRE CONTENT PACKET: PASS \(0 failures\)$"),
    "empire_capture_packet": (["tools/verify_empire_capture_packet.tscn"], r"^EMPIRE CAPTURE PACKET: PASS \([0-9]+ checks, 0 failures\)$"),
    "empire_owned_writer": (["tools/verify_empire_owned_writer.tscn"], r"^EMPIRE OWNED WRITER: PASS \(0 failures\)$"),
    "empire_save_performance": (["tools/verify_empire_save_performance.tscn", "--", "--ei-save-performance=profile"], r"^EMPIRE SAVE PERFORMANCE: PASS \[profile\] \(0 failures\)$"),
    "empire_world_budget": (["tools/verify_empire_world_budget.tscn"], r"^EMPIRE WORLD BUDGET: PASS \(0 failures\)$"),
    "empire_runtime": (["tools/verify_empire_runtime.tscn"], r"^EMPIRE RUNTIME: PASS \(0 failures\)$"),
    "empire_recovery": (["tools/verify_empire_recovery.tscn"], r"^EMPIRE RECOVERY: PASS \([0-9]+ checks, 0 failures\)$"),
    "empire_restart": ([["tools/verify_empire_restart.tscn", "--", "--ei-restart=seed"], ["tools/verify_empire_restart.tscn", "--", "--ei-restart=continue"], ["tools/verify_empire_restart.tscn", "--", "--ei-restart=compare"]], r"(?s)^EMPIRE RESTART: PASS \[seed\] \([0-9]+ checks, 0 failures\)$.*^EMPIRE RESTART: PASS \[continue\] \([0-9]+ checks, 0 failures\)$.*^EMPIRE RESTART: PASS \[compare\] \([0-9]+ checks, 0 failures\)$"),
    "empire_session": (["tools/verify_empire_session.tscn"], r"^EMPIRE SESSION: PASS \(0 failures\)$"),
    "empire_presentation": (["tools/verify_empire_presentation.tscn"], r"^EMPIRE PRESENTATION: PASS \(0 failures\)$"),
    "empire_session_restart": ([["tools/verify_empire_session_restart.tscn", "--", "--ei-session-restart=seed"], ["tools/verify_empire_session_restart.tscn", "--", "--ei-session-restart=terminal"], ["tools/verify_empire_session_restart.tscn", "--", "--ei-session-restart=settle"], ["tools/verify_empire_session_restart.tscn", "--", "--ei-session-restart=verify"]], r"(?s)^EMPIRE SESSION RESTART: PASS \[seed\] \(0 failures\)$.*^EMPIRE SESSION RESTART: PASS \[terminal\] \(0 failures\)$.*^EMPIRE SESSION RESTART: PASS \[settle\] \(0 failures\)$.*^EMPIRE SESSION RESTART: PASS \[verify\] \(0 failures\)$"),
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
    "action_ui_context": (["tools/verify_action_ui_context.tscn"], r"^ACTION UI CONTEXT: [0-9]+ checks; 0 failures$"),
    "elements_season_pages": (["tools/verify_elements_season_pages.tscn"], r"^ELEMENTS SEASON PAGES: [0-9]+ checks; 0 failures$"),
    "elements_season_contract": (["tools/verify_elements_season_contract.tscn"], r"^ELEMENTS SEASON CONTRACT: [0-9]+ checks; 0 failures$"),
    "elements_s25_native": (["tools/verify_elements_s25_native.tscn"], r"^ELEMENTS S25 NATIVE: [0-9]+ checks; 0 failures$"),
    "elements_s25_inventory": (["tools/verify_elements_s25_inventory.tscn"], r"^ELEMENTS S25 INVENTORY: PASS$"),
    "testing_editor": (["tools/verify_testing_editor.tscn"], r"^TESTING EDITOR: [0-9]+ checks; 0 failures$"),
    "menu_action_button": (["tools/verify_menu_action_button.tscn"], r"^MENU ACTION BUTTON: [0-9]+ checks; 0 failures$"),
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
    "s25_balance_editor": (["tools/verify_tcg_balance_editor.tscn"], r"^TCG BALANCE EDITOR: PASS \(0 failures\)$"),
    "environments_rendered": (["tools/verify_tcg_environments_rendered.tscn"], r"^TCG ENVIRONMENTS RENDERED: [0-9]+ checks; 0 failures$"),
    "forward_rendered": (["tools/verify_tcg_forward_rendered.tscn"], r"^TCG FORWARD RENDERED: [0-9]+ checks; 0 failures$"),
    "forward_combat": (["tools/verify_tcg_forward_combat.tscn"], r"^TCG FORWARD COMBAT: [0-9]+ checks; 0 failures$"),
    "environments": (["tools/verify_tcg_environments.tscn"], r"^TCG ENVIRONMENTS: [0-9]+ checks; 0 failures$"),
    "s25_balance": (["tools/verify_tcg_s25_balance.tscn"], r"^TCG S25 BALANCE: PASS \(0 failures\)$"),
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
VISIBLE_ONLY_CHECKS: set[str] = {"core_achievements_rendered", "arena_rendered", "forward_rendered", "environments_rendered", "brawl_rendered", "elements_s25_rendered", "empire_rendered"}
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
    parser.add_argument("--checks", nargs="+", choices=CHECKS, default=[name for name in CHECKS if name not in VISIBLE_ONLY_CHECKS and name != "elements_s25_native"])
    parser.add_argument("--timeout", type=float, default=180, help="Maximum seconds per scene")
    parser.add_argument("--output", type=Path, help="New evidence directory; defaults to /tmp")
    parser.add_argument("--visible", action="store_true", help="Show fixture windows with compatibility rendering and Dummy audio; retain isolation and strict result checks")
    args = parser.parse_args()
    if not args.visible and any(name in VISIBLE_ONLY_CHECKS for name in args.checks):
        parser.error("Selected fixture requires a visible window; use --visible")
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
    report = {"visible": args.visible, "audio": "Dummy" if args.visible else "runner default", "engine": version, "head": head, "git_metadata_available": has_git,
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
        captures = work / "captures"
        (captures / "pcm").mkdir(parents=True)
        env.setdefault("PARITY_PCM_DIR", str(captures / "pcm"))
        env.setdefault("TCG_CONFORMANCE_CAPTURE_DIR", str(captures))
        # A restart contract runs multiple processes against this one disposable profile.
        stages = command_args if command_args and isinstance(command_args[0], list) else [command_args]
        commands = [[executable, *(["--rendering-method", "gl_compatibility", "--audio-driver", "Dummy"] if args.visible else ["--headless"]), "--path", str(ROOT), *stage, *([] if name in BUNDLED_MOD_CHECKS else ["--", "--no-mods"])]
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
        # This lifecycle contract must inspect diagnostics emitted after its marker.
        if name == "threaded_teardown":
            errors.extend(line for line in text.splitlines()
                          if "ObjectDB instance" in line or "Leaked instance:" in line or "resources still in use" in line)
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
