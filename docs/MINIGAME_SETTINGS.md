# Mini-Game Settings

Per-mini-game **Controls / Audio / Video** settings, opened from the shared mini-game pause menu
(`PauseOverlay`). Every setting is scoped to a single mini-game — editing one game's hotkeys or
graphics never touches another's.

## Pieces

| Piece | Path | Role |
|-------|------|------|
| `MiniGameSettings` (autoload) | `autoloads/mini_game_settings.gd` | The per-game registry + persistence for controls and video. Owns the InputMap seeding/rebinding and the video values. Single source of truth. |
| `MiniGameSettingsPopup` | `shared/ui/mini_game_settings_popup.gd` | The tabbed popup — tabs on the left (Controls / Audio / Video), settings on the right. A pure view/editor over the manager. |
| `PauseOverlay` | `shared/ui/pause_overlay.gd` | The shared pause menu. Its **Settings** button opens the popup, scoped to the pause context's game. |

## Game identity

A mini-game is identified by a short id: `tcg`, `td`, `empire`, `arena`, `brawl`. The pause menu
derives it from the play context's prefix (`"tcg_play"` → `tcg`). The **Settings** button only
appears when `MiniGameSettings.has_game(<id>)` is true, so a context with no settings slice hides it.

The unified pause menu is currently shown by Icons TCG (`tcg_play`) and Icons TD (`td_play`); the
other three games' slices are registered and ready for when they adopt `PauseOverlay`.

## Isolation (the core invariant)

Changing one game's setting must not affect another's. This holds on three layers:

1. **State** is bucketed per game (`_bindings[game]`, `_video[game]`) and saved to a per-game file
   `user://settings/minigame/<game>.json` → `{ "controls": {...}, "video": {...} }`.
2. **Rebind conflict resolution** (`action_using` / displacement) only looks within one game, so the
   same physical key may map to different actions in different games.
3. **The InputMap actions** a game's controls bind to are **namespaced** to that game
   (`arena_move_forward`, `brawl_attack_weak`, …). The empire abilities reuse the pre-existing real
   `ei_ability_1..8` actions, which only Empire Icon reads.

## Controls

`MiniGameSettings.CONTROLS[game]` lists each rebindable action as
`{ action, label, category, default }`. The actions are **real InputMap actions**: the manager
seeds them on startup and rewrites them on rebind, so a game reads its binding with
`Input.is_action_pressed(&"<action>")` the moment it adopts the action.

- **Empire** abilities are already consumed by `EIMatchController` (`ei_ability_*`) → live today.
- The other games still read hardcoded keycodes today, so their rows are **wired-up-ready**:
  rebinding persists and updates InputMap, and the game honours it once it switches its input check
  from the hardcoded `KEY_*` to `Input.is_action_pressed(&"<game>_<action>")`.

Write API: `rebind(game, action, keycode)`, `unbind(...)`, `reset_action(...)`, `reset_controls(game)`.
Read API: `get_keycode(...)`, `get_key_label(...)`, `keycode_label(...)` (static), `action_using(...)`.
Signal: `controls_changed(game, action)` (empty `action` = the whole game changed).

## Video

`MiniGameSettings.VIDEO[game]` lists each setting as `{ key, label, type, default }` (+ `options`
for an `enum`). `type` is `"enum"` (value = int index into `options`) or `"toggle"` (value = bool).
The sets are tailored per game — the 3D games (empire/arena/brawl) carry shadow/fog/AA/glow, the 2D
card game (tcg) carries its presentation knobs, TD sits between.

Each game's renderer pulls the value it cares about through the typed read API and the
`video_changed(game, key)` signal — exactly how the overworld's `VideoSettings` consumers work.

Read API: `video_value(game, key)`, `video_enabled(...)`, `video_index(...)`, `video_display(...)`.
Write API: `set_video(game, key, value)`, `cycle_video(...)`, `reset_video(game)`.

## Audio

A deliberate stub: sound is not implemented yet (`AudioMgr` is an API skeleton). The Audio tab shows
a "coming soon" notice and has no rows; the manager exposes no audio state to wire up.
