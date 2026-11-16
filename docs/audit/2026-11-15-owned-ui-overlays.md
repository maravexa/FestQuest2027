# Owned UI overlay implementation — 2026-11-15

Approved scope: phases 1–3 of the UI audit. Baseline: clean main
`9fdac58a3a4a9e260713541630eb722afb2c6edd`; Godot
`4.7.2.stable.official.ed1daf0bf`, matching `.godot-version`.

## Result

The viewport-owned host orders modal surfaces independently of gameplay z values,
contains/restores focus, retires floating inspection and long-press tooltips, and
keeps ownership when a popup moves out of a clipped or scaled container. Owner
connections are shared and retired when unused. Focus correction is deferred to
avoid re-entry during control construction. There is no per-frame host tree scan,
render texture or per-pip canvas.

Shared dialogs, settings, pause, dropdowns, loading gates, deck/card pickers,
ProfileBar overlays, developer-editor launchers, TCG battle information/sandbox/
graveyard/results, Elements choice viewers and floating inspection use the host.
Static inspection keeps its embedded layout. Decorative TCG pips ignore input.
Modal roots seal outgoing wheel propagation while dropdown content still scrolls.
Android Back targets the active scope through the existing deferred Escape path;
match-level Back retains its original game-owned pause/checkpoint behavior.

No gameplay rules, save schemas, multiplayer clocks, menu actions, authored theme
values or hosted workflows changed. Downstream game-specific migration and broader
layout/accessibility/allocation work remain separate. See ADR 0198.

## Verification

Final unchanged-source headless run: **11/11 selectors passed**, including:

- `owned_ui_overlays`: nested ordering, focus, viewport isolation, immediate loading
  gate registration, wheel delivery, pip clicks, pending/visible inspection,
  embedded/floating transitions, long-press tooltip ordering and owner cleanup.
- `owned_ui_battles`: actual TCG, Original Elements and retained native S25 action/
  pause presentation across 1920×1080, 1280×720, 1024×600 and 1024×768. Original
  settings/viewers also exercise enlarged text. The raised cloak/frozen permanent
  is a synthetic presentation fixture, not a claim of native gameplay reachability.
- `scripts_parse`: **1,366 scripts**, zero failures.
- `gameplay_device_actions`, `hover_modes`, `card_inspection`.
- `minigame_pause_lifecycle`: nested Back dismissal, repeated notifications,
  game-owned pause holds, local clock freezing and LAN clock continuity.
- `tcg_turn_checkpoint_policy`: real checkpoint/restart parity.
- `elements_session_recovery`: isolated write/restart continuity.
- `profile_lifecycle`, `iconic_elements_resume`: profile changes and 152 lifecycle
  assertions, preserving rules state and RNG.

Final compatibility-rendered run: **2/2 selectors passed**, with **28 whole-screen
captures**. Representative TCG, Original and S25 captures were visually inspected.
These are Linux source-runtime checks, not an exported APK or physical-device proof.
Documentation, Testing Editor catalogue (229 selectors), and diff-whitespace checks
passed. Earlier unchanged-source `menu_standards`, `cross_game_settings_vfx`, battle
ordering and ruleset/presentation lifecycle checks also passed.

Evidence retained at
`/home/mara/Documents/Codex/2026-11-15/task/overlay-evidence/`:
`final-headless/results.json`, `final-rendered/results.json`, source manifests,
per-selector logs and rendered captures. Disposable profiles are excluded from that
retained evidence bundle. Native S25 artifacts were copied from the existing normal
checkout for isolated verification; no native engine was rebuilt or changed.

## Limits and baseline findings

`adb devices -l` returned no connected devices. Physical Android touch, Back,
background/resume, handset readability/performance and exported-runtime acceptance
remain open. No build, installation, publication, commit or push was performed.

The broader legacy fixtures below fail on unchanged baseline source too. They were
not used as passing acceptance and their unrelated implementation was preserved:

- `menu_layout`: removed grid `columns` field.
- `editor_dropdown`: nil editor controls / obsolete construction assumptions.
- `iconic_elements_ui`: one existing playable-hand-title gold assertion. Its two
  changed ownership assertions now search the actual descendant tree.
- `elements_s25_player`: missing `source_id` on admitted Classic extension cards;
  later old catalogue-count/filter assumptions also fail. The fixture was preserved.
  New native S25 overlay checks pass independently.
- `tcg_session_recovery`: removed `scheduling_frames` diagnostic and stale coalescing
  assertions. Current checkpoint/restart and Elements recovery selectors pass.

Baseline comparison logs are retained under `overlay-evidence/baseline-*`. No new
failures remained in the selected final acceptance. The full legacy fixture corpus,
exhaustive contrast review and physical LAN were not certified by this change.
