#!/usr/bin/env python3
"""Run TD contracts with the shared disposable-profile, strict-log and source-drift checks."""

import run_tcg_contract_checks as runner

runner.BUNDLED_MOD_CHECKS = {"default_startup"}
runner.CHECKS = {
    "spoils_restart": ([['tools/verify_td_spoils_restart.tscn', '--', '--cut=0', '--phase=prepare'], ['tools/verify_td_spoils_restart.tscn', '--', '--cut=0', '--phase=recover'], ['tools/verify_td_spoils_restart.tscn', '--', '--cut=1', '--phase=prepare'], ['tools/verify_td_spoils_restart.tscn', '--', '--cut=1', '--phase=recover'], ['tools/verify_td_spoils_restart.tscn', '--', '--cut=2', '--phase=prepare'], ['tools/verify_td_spoils_restart.tscn', '--', '--cut=2', '--phase=recover'], ['tools/verify_td_spoils_restart.tscn', '--', '--cut=3', '--phase=prepare'], ['tools/verify_td_spoils_restart.tscn', '--', '--cut=3', '--phase=recover'], ['tools/verify_td_spoils_restart.tscn', '--', '--cut=4', '--phase=prepare'], ['tools/verify_td_spoils_restart.tscn', '--', '--cut=4', '--phase=recover'], ['tools/verify_td_spoils_restart.tscn', '--', '--cut=5', '--phase=prepare'], ['tools/verify_td_spoils_restart.tscn', '--', '--cut=5', '--phase=recover'], ['tools/verify_td_spoils_restart.tscn', '--', '--cut=6', '--phase=prepare'], ['tools/verify_td_spoils_restart.tscn', '--', '--cut=6', '--phase=recover'], ['tools/verify_td_spoils_restart.tscn', '--', '--cut=7', '--phase=prepare'], ['tools/verify_td_spoils_restart.tscn', '--', '--cut=7', '--phase=recover']], r"^TD SPOILS RESTART: PASS \(0 failures\)$"),
    "stance_ui": (["tools/verify_td_stance_ui.tscn"], r"^TD STANCE UI: PASS \(0 failures\)$"),
    "stances": (["tools/verify_td_stances.tscn"], r"^TD STANCES: PASS \(0 failures\)$"),
    "presentation": (["tools/verify_td_presentation.tscn"], r"^TD PRESENTATION: PASS \(0 failures\)$"),
    "hover_work": (["tools/verify_td_hover_work.tscn"], r"^TD HOVER WORK: PASS \(0 failures\)$"),
    "season_build": (["tools/verify_td_seasons.tscn", "--seasons=s25"], r"^TD SEASON BUILD: PASS \(0 failures\)$"),
    "seasons": ([["tools/verify_td_seasons.tscn"], ["tools/verify_td_seasons_restart.tscn"]], r"(?s)^TD SEASONS: PASS \(0 failures\)$.*^TD SEASONS RESTART: PASS \(0 failures\)$"),
    "rewards": (["tools/verify_td_rewards.tscn"], r"^TD REWARDS: PASS \(0 failures\)$"),
    "default_startup": (["tools/verify_td_bounties.tscn"], r"^TD BOUNTIES: PASS \(0 failures\)$"),
    "cheats": (["tools/verify_td_cheats.tscn"], r"^TD CHEATS: PASS \(0 failures\)$"),
    "waves": (["tools/verify_td_wave_flow.tscn"], r"^TD WAVES: PASS \(0 failures\)$"),
    "range": (["tools/verify_td_range.tscn"], r"^TD RANGE: PASS \(0 failures\)$"),
    "combat": (["tools/verify_td_combat.tscn"], r"^TD COMBAT: PASS \(0 failures\)$"),
    "specials": (["tools/verify_td_specials.tscn"], r"^TD SPECIALS: PASS \(0 failures\)$"),
    "progress": (["tools/verify_td_progress.tscn"], r"^TD PROGRESS: PASS \(0 failures\)$"),
    "progress_restart": ([["tools/verify_td_progress_restart_write.tscn"],
                          ["tools/verify_td_progress_restart_read.tscn"]],
                         r"(?s)^TD PROGRESS WRITE: PASS \(0 failures\)$.*^TD PROGRESS RESTART: PASS \(0 failures\)$"),
    "roster": (["tools/verify_td_roster.tscn"], r"^TD ROSTER: PASS \(0 failures\)$"),
    "named_decks": (["tools/verify_td_named_decks.tscn"], r"^TD NAMED DECKS: PASS \(0 failures\)$"),
    "named_decks_restart": ([["tools/verify_td_named_decks_restart_write.tscn"],
                             ["tools/verify_td_named_decks_restart_read.tscn"]],
                            r"(?s)^TD NAMED DECKS WRITE: PASS \(0 failures\)$.*^TD NAMED DECKS RESTART: PASS \(0 failures\)$"),
    "campaign": (["tools/verify_td_campaign.tscn"], r"^TD CAMPAIGN: PASS \(0 failures\)$"),
    "ui": (["tools/verify_td_ui.tscn"], r"^TD UI: PASS \(0 failures\)$"),
    "battle": (["tools/verify_td_battle.tscn"], r"^TD BATTLE: PASS \(0 failures\)$"),
    "parse": (["tools/verify_scripts_parse.tscn"], r"^RESULT: PASS$"),
}

if __name__ == "__main__":
    raise SystemExit(runner.main())
