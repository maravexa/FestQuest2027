# Non-Destructive Feature Wins

> Part of the Icons TCG 0.4.2-Alpha pre-launch audit. Baseline commit `0e2401e7`.
> Every finding below was checked by an independent adversarial verifier; its verdict and any
> correction are recorded inline. See [`09_MEASUREMENTS.md`](09_MEASUREMENTS.md) for methodology.

## Verdict

The standalone's main menu is thin (Campaign / Quickplay / Multiplayer / Mods / Exit) but almost everything reachable is genuinely wired — the card browser, concept-art gallery, achievements, profile stats + charts, dev console, sandbox, deck/card editors and LAN all have real entry points. The real gaps are in *settings*: the standalone ships with no display controls at all despite `VideoSettings` being a live autoload that already applies resolution/fullscreen at boot, and `OverworldVideoPanel` (a dependency-free view over it) already ships in the pack. Worse, the one settings surface that IS reachable in-match today — PauseOverlay → Settings — shows three mislabeled control rows and three video toggles that nothing in the game reads, plus a "3D Objects" button that opens an editor onto a library of zero models (verified: 0 `.glb`/`.gltf` in the 41.9 MB pack). Beyond settings there are three real but larger wins: a fully-implemented AI `difficulty_tier` (1–4) that every player-facing match hardcodes to 2, a reusable `CardSummaryPanel` locked inside the dev-only Card Editor, and 24 of 27 `TCGMatchStats` fields never shown post-game.

**11 findings** — 3 high, 3 medium, 3 low, 2 nit. 4 pre-alpha, 7 post-alpha.

*(1 further finding refuted by verification and omitted.)*

| # | Severity | Phase | Finding | Effort | Risk |
|---|---|---|---|---|---|
| 1 | 🟠 HIGH | pre-alpha | [VIDEO settings is a disabled stub although a complete, dependency-free](#1-video-settings-panel-never-wired) | small | low |
| 2 | 🟠 HIGH | pre-alpha | [PauseOverlay's "3D Objects" button ships enabled in the standalone and](#2-pause-3d-objects-dead-button) | trivial | none |
| 3 | 🟠 HIGH | pre-alpha | [The in-match Settings → Controls tab shows three rebindable rows whose](#3-tcg-controls-rows-mislabeled-and-inert) | small | low |
| 4 | 🟡 MEDIUM | pre-alpha | [The in-match Settings → Video tab offers three toggles no code in the ](#4-tcg-video-toggles-have-no-reader) | small | low |
| 5 | 🟡 MEDIUM | post-alpha | [A fully-implemented 1–4 AI difficulty scale is hardcoded to 2 on every](#5-ai-difficulty-tier-hardcoded) | small | low |
| 6 | 🟡 MEDIUM | post-alpha | [CardSummaryPanel is documented as a reusable popup but only ever insta](#6-card-summary-panel-locked-in-dev-editor) | small | low |
| 7 | 🔵 LOW | post-alpha | [TCGMatchStats records 27 fields; the post-game screen renders three of](#7-post-game-shows-3-of-27-stats) | small | none |
| 8 | 🔵 LOW | post-alpha | [DeckDefinition.validate() is called only by headless tools that do not](#8-deck-validate-never-called-in-game) | small | medium |
| 9 | 🔵 LOW | post-alpha | [CombatEventRecorder runs and accumulates on every match with nothing r](#9-combat-event-recorder-no-consumer) | trivial | low |
| 10 | ⚪ NIT | post-alpha | [tools/tcg_sim/deck_stats.gd cannot be surfaced in the deck builder wit](#10-deck-stats-tool-not-reusable-as-is) | medium | low |
| 11 | ⚪ NIT | post-alpha | [The whole cutscene stack ships in the standalone pack with no entry po](#11-cutscene-system-ships-unreachable) | trivial | none |

---

## 1. video-settings-panel-never-wired

**VIDEO settings is a disabled stub although a complete, dependency-free video panel ships in the standalone**

`icons_tcg/scripts/player_profile_controller.gd:960` &nbsp;·&nbsp; 🟠 HIGH &nbsp;·&nbsp; **pre-alpha** &nbsp;·&nbsp; effort: small &nbsp;·&nbsp; risk: low &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** The Icons TCG standalone ships with zero display controls — no resolution, no fullscreen, no vsync — because the Player Profile → Settings → VIDEO button is hard-disabled with an "Under Development" caption. Meanwhile the `VideoSettings` autoload is registered and live in the standalone, already loads `user://settings/video.json` and already calls `_apply_window()` at boot, and `OverworldVideoPanel` — a pure view/editor over it with no ff27 dependencies — ships in the pack.

**Evidence.** player_profile_controller.gd:960-964: `var video_btn := _make_setting_button("VIDEO"); MenuStyle.style_disabled_button(video_btn); video_btn.disabled = true; _add_under_development(video_btn)`. autoloads/video_settings.gd:183-188 `_ready()` → `_load_overrides()` → `_apply_window()` (comment: "Window/resolution is the only setting with no per-scene consumer, so apply it straight away"). ff27/scripts/overworld_video_panel.gd:1-33 — `class_name OverworldVideoPanel extends Control`, `signal back_requested`, `_init()` builds the whole modal in code, `_ready()` only touches `VideoSettings.changed`; grep for ff27/Overworld/Player/Chunk inside the file returns only its own class name. pack_manifest.txt contains `res://ff27/scripts/overworld_video_panel.gdc`. VideoSettings exposes `cycle(key)` / `set_value(key,v)` / `label_for(key)` / `display_value(key)` (video_settings.gd:317,331,399,403).

**Fix.** In `_build_settings_page()` replace the disabled stub with `video_btn.pressed.connect(_open_video_settings)` and add `func _open_video_settings() -> void: var p := OverworldVideoPanel.new(); p.back_requested.connect(p.queue_free); add_child(p); p.visible = true` (the panel sets `visible = false` in `_init`, so the host must show it — see ff27/scripts/overworld_pause_menu.gd:122). Ten of the fifteen rows in `VideoSettings.ORDER` are overworld-only (render_distance, preload_radius, clouds, volumetric_clouds, weather, volumetric_fog, terrain_density, water_quality, felling_fidelity) and would be inert knobs in the card game — so add an optional `var keys: Array[StringName] = VideoSettings.ORDER` field on OverworldVideoPanel that `_build_ui()` iterates instead of the const, and pass `[&"resolution_index", &"fullscreen", &"glow", &"shadow_quality", &"worker_threads"]` from the TCG host. That keeps the change additive for the full build (default arg = today's behaviour).

> **Verifier correction.** Two detail fixes to the proposed fix, not the finding. (a) ORDER has 15 keys but only 9 of them are in the finding's own 'overworld-only' list — object_shadows is the unaccounted 15th, and it belongs in the drop list too. (b) OverworldVideoPanel also builds a master Quality-preset button (_preset_button, reflecting VideoSettings.current_preset()) that is NOT driven off ORDER, so a `keys` subset field alone would leave a preset row that flips Low/Medium/High/Custom based on knobs the TCG host never shows. Also note shadow_quality and glow are near-inert in a 2D card game (no 3D scene), so the honest keep-set is closer to [resolution_index, fullscreen, worker_threads]. VideoSettings has no vsync key at all, so the finding's 'no vsync' is true but the proposed panel would not add one.

---

## 2. pause-3d-objects-dead-button

**PauseOverlay's "3D Objects" button ships enabled in the standalone and opens an editor onto zero models**

`shared/ui/pause_overlay.gd:86` &nbsp;·&nbsp; 🟠 HIGH &nbsp;·&nbsp; **pre-alpha** &nbsp;·&nbsp; effort: trivial &nbsp;·&nbsp; risk: none &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** Every Icons TCG match's pause menu shows a "3D Objects" button, ungated by DevTools or BuildProfile. Pressing it opens ObjectEditor, which calls `GlbLibrary.scan_models()` — a recursive main-thread `DirAccess` walk of the entire `res://` tree — and then displays "0 / 0 models", because the standalone export ships no 3D model files at all.

**Evidence.** pause_overlay.gd:85-87: `# Dev tool: the shared 3D Object Editor, so it is reachable from every mini-game's pause screen.` / `_objects_btn = _make_button(vbox, "3D Objects")` — no visibility guard anywhere in the file (contrast `_settings_btn.visible = MiniGameSettings.has_game(_game)` at line 111). card_battle_controller.gd:2474-2475 mounts it: `var overlay := PauseOverlay.new(); overlay.setup(&"tcg_play", "Quit Match")`. shared/util/glb_library.gd:24 `const SCAN_ROOTS: Array[String] = ["res://"]`; object_editor.gd:94 `_all_models = GlbLibrary.scan_models()`, :358 `_count_label.text = "%d / %d models"`. `grep -icE "\.(glb|gltf)" pack_manifest.txt` → 0 across all 4839 pack entries.

**Fix.** Guard the button in `PauseOverlay._build_ui()` the same way `_settings_btn` is guarded: `_objects_btn.visible = BuildProfile.is_full_build() and DevTools.is_button_visible()` (DevTools already exposes `is_button_visible()` / `button_visible_changed`, used by profile_bar.gd:207-208,612-614). One line plus an optional signal reconnect; no behaviour change in the full build if you keep the DevTools term optional.

---

## 3. tcg-controls-rows-mislabeled-and-inert

**The in-match Settings → Controls tab shows three rebindable rows whose labels describe behaviour the game does not have, and rebinding them changes nothing**

`autoloads/mini_game_settings.gd:58` &nbsp;·&nbsp; 🟠 HIGH &nbsp;·&nbsp; **pre-alpha** &nbsp;·&nbsp; effort: small &nbsp;·&nbsp; risk: low &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** `MiniGameSettings` seeds three real InputMap actions for the card game and the Controls tab (reachable today via ESC → Settings → Controls in any match) persists rebinds to `user://settings/minigame/tcg.json`. But `CardBattleController` reads raw keycodes in a `match event.keycode` block, so no rebind ever takes effect — and the three labels do not match what those keys actually do.

**Evidence.** mini_game_settings.gd:58-60 declares `tcg_end_turn` ("End Turn", KEY_SPACE), `tcg_inspect_card` ("Inspect Card", KEY_TAB), `tcg_confirm` ("Confirm Selection", KEY_ENTER). card_battle_controller.gd:796-806: `match event.keycode:` → `KEY_SPACE: _toggle_hand()`, `KEY_TAB: _combat_log.toggle_expanded()`, `KEY_ENTER, KEY_KP_ENTER: _on_end_phase_pressed()`. So SPACE toggles the hand (not "End Turn"), TAB toggles the combat log (not "Inspect Card"), and ENTER is the one that ends the phase (labelled "Confirm Selection"). `grep -rn 'tcg_end_turn|tcg_inspect_card|tcg_confirm' --include=*.gd .` returns hits only inside mini_game_settings.gd. The actions ARE live in the standalone: `_ready()` (line 146-150) → `_apply_all_bindings()` → `InputMap.add_action` at line 166/237, ungated by BuildProfile.

**Fix.** Two edits. (1) Relabel/rename the three rows in `MiniGameSettings.CONTROLS[&"tcg"]` to `tcg_toggle_hand` "Toggle Hand", `tcg_toggle_log` "Toggle Combat Log", `tcg_end_phase` "End Phase" — the ids are only referenced in this file, so the rename is contained (bump/ignore any existing user://settings/minigame/tcg.json, which no shipped build has written yet). (2) In `CardBattleController._unhandled_key_input` replace the `match event.keycode` block with `if event.is_action_pressed(&"tcg_toggle_hand"): ...` / `tcg_toggle_log` / `tcg_end_phase`, keeping the existing focus-owner and popup guards above it. Non-destructive: defaults reproduce today's keys exactly.

> **Verifier correction.** One nuance the fix must preserve: the SPACE branch is spectator-guarded (`if not is_spectator: _toggle_hand()`), and every branch calls `get_viewport().set_input_as_handled()`. A naive swap to is_action_pressed must keep both. Also the ESC branch above it is deliberately handled before the pause/popup guard and should stay on raw keycode (it is not a rebindable action).

---

## 4. tcg-video-toggles-have-no-reader

**The in-match Settings → Video tab offers three toggles no code in the game reads**

`autoloads/mini_game_settings.gd:105` &nbsp;·&nbsp; 🟡 MEDIUM &nbsp;·&nbsp; **pre-alpha** &nbsp;·&nbsp; effort: small &nbsp;·&nbsp; risk: low &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** `VIDEO[&"tcg"]` declares Card Animations, Board Effects and Particle Density. All three are reachable and clickable today from any match's pause menu, persist to disk, and emit `video_changed` — but nothing in `icons_tcg/` ever calls `MiniGameSettings.video_value()`, so all three are placebo controls in a shipping alpha. The one ready-made reader helper that exists has no callers either.

**Evidence.** mini_game_settings.gd:105-107. `grep -rn 'card_animations|board_fx' --include=*.gd .` → zero hits outside mini_game_settings.gd. `grep -rn 'particle_density' --include=*.gd .` → one hit, shared/vfx/element_palette.gd:91 `static func density_scale(game: StringName, key: StringName = &"particle_density") -> float`; `grep -rn 'density_scale' --include=*.gd .` finds no call site for it (the other hits are ff27's unrelated `fog_density_scale`). `grep -rn 'video_value' --include=*.gd .` returns only mini_game_settings.gd itself.

**Fix.** Cheapest honest option for 0.4.2: drop the two toggles with no plumbing from `VIDEO[&"tcg"]` so the tab does not lie, keeping only rows you wire. Better small win: wire `card_animations` — `CardBattleController` already funnels its reveal/attack tweens through a handful of `create_tween()` sites, so an early-out helper `func _anim_enabled() -> bool: return bool(MiniGameSettings.video_value(&"tcg", &"card_animations"))` that skips the tween and applies the end state directly is both a real accessibility/perf option and the single most valuable knob for the TIER-2GB target. And `particle_density` is one line away: call the existing `ElementPalette.density_scale(&"tcg")` at the board VFX spawn sites.

---

## 5. ai-difficulty-tier-hardcoded

**A fully-implemented 1–4 AI difficulty scale is hardcoded to 2 on every player-facing match and has no UI**

`icons_tcg/scripts/guild_select_controller.gd:585` &nbsp;·&nbsp; 🟡 MEDIUM &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: small &nbsp;·&nbsp; risk: low &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** `AIPersonality.difficulty_tier` is honoured throughout the AI stack — mulligan keep-count, play-selection degradation, target scoring and burrow risk all branch on it — but every path that builds an opponent for a human player assigns a literal. There is no difficulty selector anywhere in the standalone, so the entire tier-1/3/4 behaviour space ships unreachable.

**Evidence.** Consumers: ai_mulligan.gd:22 `var keep_count: int = mini(hand.size(), 3 + tier)  # tier 1 = keep 4, tier 4 = keep 7`; ai_play_scorer.gd:65-67 `if tier <= 2 and actions.size() >= 2: var degrade_chance: float = 0.3 if tier == 1 else 0.2`; ai_controller.gd:48/80/93 pass `personality.difficulty_tier` into mulligan, play scoring and burrow planning. Producers, all literals: guild_select_controller.gd:585 (`= 2`, Quickplay), tcg_main_controller.gd:844 (`= 2`, Campaign), :1053 and :1072 (`= 2`, Play Again / rematch), tournament_leader_controller.gd:394 (`= 3`). Only tools/tcg_sim/sim_matches.gd:142,318 ever varies it.

**Fix.** Add a cycling difficulty control to `GuildSelectController` (which already builds the Quickplay opponent and has the on-screen room beside the guild picker) storing an int 1–4, and put it into the emitted config: `ai_personality.difficulty_tier = _difficulty` at guild_select_controller.gd:585, plus the same field on the Dictionary at tcg_main_controller.gd:840-854 so `_last_match_config` carries it through Play Again (:1053, :1072). Persist it on `StatsMgr` or reuse the `MiniGameSettings` tcg bucket. No engine change — the AI already reads it. Optionally raise Campaign's tier with the bounty tier (common→1, odd→2, rare→3, exotic/tournament→4) using the existing `_campaign_tier_id`.

> **Verifier correction.** The universal quantifier is wrong. NOT every human-facing opponent is built from a literal: bracket matches use hand-authored AIPersonality resources. tournament_manager.gd:113 passes `challenge.ai_personality` (IconChallenge.ai_personality, icon_challenge.gd:21) straight into setup_match, and the five shared/data/ai/*.tres referenced by shared/data/brackets/challenges/*.tres carry `difficulty_tier = 2` (grunt, guardian, beta) and `difficulty_tier = 3` (alpha, shadow). So tier 3 IS reachable today through the Act 1 bracket; only tiers 1 and 4 ship unreachable. Note also that at the engine level tier 3 and tier 4 are behaviourally identical everywhere except mulligan keep-count (the play-scorer degradation only branches on tier <= 2), so the unreachable behaviour space is narrower than 'tier-1/3/4'.

---

## 6. card-summary-panel-locked-in-dev-editor

**CardSummaryPanel is documented as a reusable popup but only ever instantiated embedded inside the dev-gated Card Editor**

`icons_tcg/ui/card_summary_panel.gd:12` &nbsp;·&nbsp; 🟡 MEDIUM &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: small &nbsp;·&nbsp; risk: low &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** `CardSummaryPanel` — windrose/bar/donut/line charts, element pips, Damage Potential and Defense Rating, plus a full 1-vs-1 comparison mode — has exactly one instantiation in the codebase, and it sets `embedded = true` inside `CardEditorController`, a tool the player only reaches after flipping Mods → Dev Tools on. Its documented popup mode (dim backdrop, centring, Close button, Escape) is unreachable, and the player-facing Deck Builder / Shop / card browser offer no stat overview and no way to compare two cards.

**Evidence.** card_summary_panel.gd:1-11 header explicitly documents the popup contract: `var panel := CardSummaryPanel.new(); layer.add_child(panel); panel.compare_requested.connect(...); panel.closed.connect(...); panel.show_profiles(CardSummaryProfile.from_definition(def))`, with `signal compare_requested` / `signal closed` at :14-15 and `var embedded: bool = false` at :32. Only call site: card_editor_controller.gd:1134-1138 `_summary_panel = CardSummaryPanel.new(); _summary_panel.embedded = true`. Card Editor visibility is gated by the Mods Dev Tools toggle (mods_controller.gd:1-18 header). `CardSummaryProfile.from_definition(def)` is a pure static over a `CardDefinition` (card_summary_profile.gd:51) with no board/match dependency. `CardPickerPopup` (icons_tcg/ui/card_picker_popup.gd) already exists to serve the compare picker.

**Fix.** In `DeckBuilderController`, add a "Summary" action to the existing right-click detail preview (the `_card_detail` floating panel, ~line 157) that does `var p := CardSummaryPanel.new(); add_child(p); p.closed.connect(p.queue_free); p.show_profiles(CardSummaryProfile.from_definition(def))` — leaving `embedded` at its default false gives the full-screen overlay chrome for free. For compare, connect `p.compare_requested` to a `CardPickerPopup` and feed the second profile back via `p.show_profiles(a, b)`, mirroring card_editor_controller.gd's `_on_summary_compare_requested`. Gate on `def.is_creature()` — the header notes Gear/Special produce a degenerate profile.

---

## 7. post-game-shows-3-of-27-stats

**TCGMatchStats records 27 fields; the post-game screen renders three of them**

`icons_tcg/scripts/post_game_controller.gd:282` &nbsp;·&nbsp; 🔵 LOW &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: small &nbsp;·&nbsp; risk: none &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** Every match populates a typed `TCGMatchStats` with per-element damage, kills and resurrections bucketed by rarity and class, healing, damage resisted, gear equipped by subclass, and dodge/stun/steal counts split self-vs-enemy. The post-game screen shows damage dealt, creatures spawned and specials used. Everything else is folded into lifetime totals and only ever seen aggregated in the Profile → Stats tab, never for the match you just played.

**Evidence.** tcg_match_stats.gd:11-48 declares 27 counters (player/opponent damage + by element, enemy/ally slain by rarity and class, enemy/ally resurrected by rarity and class, elements inflicted/taken, player_healing, player_damage_resisted, gear_equipped_by_subclass, dodges/stuns/steals self+enemy). post_game_controller.gd:282-294 renders only `player_damage_dealt`, `player_creatures_spawned`, `player_specials_used` plus cards-remaining and final HP. The chart widgets needed already exist and are already used against the same bucket shapes: profile_stats_panel.gd:247,266,353 build `DonutChart` from `{key:int}` dictionaries identical in form to `player_damage_by_element` / `enemy_slain_by_rarity`.

**Fix.** Add a "Details" toggle beside "Quick Stats:" in `PostGameController._build_ui()` that expands a second `VBoxContainer` fed from the same `p_match_stats` Dictionary already passed into `setup()` (post_game_controller.gd:234). Reuse `DonutChart` for `player_damage_by_element` and `enemy_slain_by_rarity`, and `_add_stat_row` for healing / damage resisted / dodges / stuns / steals. No engine or stats change — the Dictionary is already at the call site with the exact legacy key spelling `to_dict()` guarantees.

> **Verifier correction.** Counts are slightly off: the file declares 28 var fields, not 27, and the post-game screen touches 6 of them (3 categories × player/opponent), not 3. total_turns is a 7th recorded field that is also never shown. Path is icons_tcg/scripts/match/tcg_match_stats.gd.

---

## 8. deck-validate-never-called-in-game

**DeckDefinition.validate() is called only by headless tools that do not ship, and its STANDARD rule contradicts the Deck Builder**

`shared/types/deck_definition.gd:183` &nbsp;·&nbsp; 🔵 LOW &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: small &nbsp;·&nbsp; risk: medium &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** A complete deck validator producing human-readable error strings ships in the standalone but is never invoked by it — its only two callers live under tools/, which is stripped by every export preset's exclude_filter. Wiring it into the Deck Builder as-is would be a regression, because STANDARD requires a single-guild deck while the builder imposes no guild restriction at all, so most player decks would report invalid.

**Evidence.** deck_definition.gd:183 `func validate(mode: Constants.DeckMode, card_db: Node) -> Dictionary` returning `{valid, errors: Array[String]}`. `grep -rn '\.validate(' --include=*.gd .` → tools/tcg_sim/sim_matches.gd:188 and tools/tcg_sim/deck_stats.gd:223 only (the third hit is ScriptForge, unrelated). tcg_constants.gd:121 `DeckMode.STANDARD: { "size": 40, "max_guilds": 1 }`. deck_builder_controller.gd:1003-1041 `_add_card_to_deck` enforces DECK_SIZE, MAX_COPIES, ownership, MAX_ICONS and MAX_MINIONS — and nothing about faction; a grep for a guild/faction cap in that file returns nothing.

**Fix.** If you want it: call `deck.validate(Constants.DeckMode.RAINBOW, CardDatabase)` (not STANDARD) from `DeckBuilderController`'s save path around line 1130, and push `result["errors"]` into the existing `_show_status()` label. RAINBOW's `max_guilds: 6` and `size_options: [40, 80]` match what the builder actually permits. Do NOT use STANDARD without first deciding whether single-guild decks are the intended player rule — that is a balance decision, not a wiring one.

---

## 9. combat-event-recorder-no-consumer

**CombatEventRecorder runs and accumulates on every match with nothing reading it**

`icons_tcg/scripts/tcg_match_manager.gd:222` &nbsp;·&nbsp; 🔵 LOW &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: trivial &nbsp;·&nbsp; risk: low &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** A `CombatEventRecorder` is constructed and subscribed to ~20 match signals in `setup_match()` for every match, building an in-memory `CombatEvent` array for the whole game. Neither its `combat_event` signal nor `get_combat_events()` has a consumer anywhere in the project — it is pure cost with no surfaced value.

**Evidence.** tcg_match_manager.gd:222-223 `event_recorder = CombatEventRecorder.new(); event_recorder.setup(self)`; :227-228 `func get_combat_events() -> Array: return event_recorder.to_dicts() if event_recorder != null else []`. `grep -rn 'event_recorder|get_combat_events|combat_events' --include=*.gd .` returns only tcg_match_manager.gd and the recorder itself — no UI, no mod hook, no tool. combat_event_recorder.gd:1-8 states the intent ("mod debugging and headless replay"), and :19-53 wires handlers for spawn, state change, kill, stun, freeze, attack, splash, parry, momentum, element stacks, shield reset, gear, special, conjure and recycle.

**Fix.** Two honest options and I would not call either an easy win. (a) Surface it: a Dev Console command that dumps `TCGMatchManager.get_combat_events()` to `user://` as JSON — roughly ten lines in the dev console command table, and it makes the recorder pay for itself as a bug-report artifact for the alpha. (b) If nothing will consume it before ship, make construction conditional on `DevTools` in tcg_match_manager.gd:222 so retail matches do not accumulate the array; `get_combat_events()` already null-guards.

> **Verifier correction.** setup() connects 31 signals, not ~20 (phase/turn/match start+end, spawn, state change, kill, stun, freeze, attack, splash, splash_heal, parry, momentum, element stacks, shield reset, gear equipped, special, conjure, recycle, direct damage, burn/poison/storm ticks, sanguine drain, deckout damage, bloodlust, bonehunter, soul reaper, gear looted). That makes the per-match allocation cost somewhat larger than the finding implies, which strengthens fix option (b).

---

## 10. deck-stats-tool-not-reusable-as-is

**tools/tcg_sim/deck_stats.gd cannot be surfaced in the deck builder without extraction — not an easy win**

`tools/tcg_sim/deck_stats.gd:66` &nbsp;·&nbsp; ⚪ NIT &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: medium &nbsp;·&nbsp; risk: low &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** I checked this explicitly because it was called out as a candidate. The 892 lines of per-deck analysis are real and would be genuinely useful in the Deck Builder, but the file is a `SceneTree` main-loop script whose analysis lives in instance methods on that main loop, and it sits under tools/ which every export preset strips. Nothing here can be called from game code without first extracting it into a shared static class.

**Evidence.** deck_stats.gd:8-9 usage line `godot --headless --script tools/tcg_sim/deck_stats.gd`; :66 `func _initialize()`, :76 `func _process(_delta: float) -> bool`, :85 `func _run()`. Every analysis entry point is an instance method, not static: `func _analyze_deck(...)` :144, `func _creature_stats(...)` :280, `func _tempo(...)` :364, `func _elements(...)` :392, `func _keywords(...)` :450, `func _gear_package(...)` :505, `func _specials_package(...)` :538. Its CardDatabase handle is fetched from the tree at runtime (`_card_db`) precisely because autoload identifiers do not resolve while a --script tool compiles (:15-19). The `tools/` tree is in every preset's exclude_filter and does not appear in pack_manifest.txt.

**Fix.** If you want deck analytics in-game, the path is: lift `_creature_stats`, `_tempo`, `_elements`, `_keywords`, `_gear_package` and `_specials_package` into a new `shared/util/deck_analysis.gd` as `static func`s taking an explicit `card_db: Node`, then have both deck_stats.gd and a new Deck Builder panel call it. That is a medium refactor of ~400 lines plus a new UI panel — worth scheduling, but it does not belong on a pre-alpha easy-wins list, and I am flagging it here so it is not mistaken for one.

> **Verifier correction.** 'sits under tools/ which every export preset strips' is wrong. Only the two Icons TCG presets strip it: export_presets.cfg:398 and :448 list `tools/*`. The three full-game presets (Windows Desktop :10, Linux :85, macOS :135) have exclude_filter="shared/migrate/assets/*" only, so tools/ ships inside the full game today. That does not change the finding's conclusion for the standalone, but it is a separate full-build issue worth noting.

---

## 11. cutscene-system-ships-unreachable

**The whole cutscene stack ships in the standalone pack with no entry point**

`shared/ui/cutscene/cutscene_player.gd:1` &nbsp;·&nbsp; ⚪ NIT &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: trivial &nbsp;·&nbsp; risk: none &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** CutscenePlayer, CutsceneEditor, CutsceneLibrary, CutsceneDefinition/Beat, the SceneTransition layer, its shader, and the one authored cutscene all ship inside the standalone pack, but the only entry point in the project is the ff27 title screen, which the standalone never boots. This is not an easy feature win — the single authored cutscene is FQ-flavoured, not TCG — but the reusable `SceneTransition` inside it is worth knowing about.

**Evidence.** pack_manifest.txt contains `res://shared/ui/cutscene/cutscene_player.gdc`, `cutscene_editor.gdc`, `res://shared/util/cutscene_library.gdc`, `res://shared/data/cutscenes/intro_festquest.tres.remap` and `res://shared/ui/transitions/cutscene_transition.gdshader`. `grep -rn 'CutscenePlayer|CutsceneEditor' --include=*.gd .` outside shared/ui/cutscene/ returns exactly one call site: ff27/scripts/main_menu.gd:406 `CutsceneEditor.open_for(self)`. `find . -name '*.tres' -path '*cutscene*'` → one file, intro_festquest.tres. `grep -rln SceneTransition --include=*.gd .` → only cutscene_player.gd, scene_transition.gd, cutscene_definition.gd.

**Fix.** No wiring recommended for 0.4.2 — there is no TCG cutscene content to show. Two follow-ups worth noting: (1) `SceneTransition` (none/fade/wipe/dissolve/pixelate, pause-proof, wall-clock driven) is a self-contained reusable layer that could smooth the standalone's menu→battle→post-game transitions independently of the cutscene system; (2) if no TCG cutscene is planned before ship, this is a candidate for the export exclude_filter rather than for wiring.

---
