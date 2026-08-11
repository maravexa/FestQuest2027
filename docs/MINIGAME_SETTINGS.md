# Mini-Game Settings

Per-mini-game **Controls / Video** settings, opened from the shared mini-game pause menu
(`PauseOverlay`). Every setting this manager owns is scoped to a single mini-game — editing one
game's hotkeys or graphics never touches another's.

The popup's third tab, **Audio**, is the exception: it is global, owned by `AudioMgr`, and merely
*shown* here. See "Audio — the one tab that is not per-game" below and `docs/AUDIO.md`.

## Pieces

| Piece | Path | Role |
|-------|------|------|
| `MiniGameSettings` (autoload) | `autoloads/mini_game_settings.gd` | The per-game registry + persistence for controls and video. Owns the InputMap seeding/rebinding and the video values. Single source of truth. |
| `MiniGameSettingsPopup` | `shared/ui/mini_game_settings_popup.gd` | The tabbed popup — tabs on the left (Controls / Audio / Video), settings on the right. A pure view/editor over the manager, except the Audio tab, which views `AudioMgr`. |
| `AudioSettingsPanel` | `shared/ui/audio_settings_panel.gd` | The Audio tab's contents: the global master / music / sfx mixer rows. Owned by the audio system, not this one — see `docs/AUDIO.md`. |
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

## Audio — the one tab that is *not* per-game

`MiniGameSettings` owns no audio state, and deliberately never will. The Audio tab embeds the shared
`AudioSettingsPanel` (`shared/ui/audio_settings_panel.gd`), which edits **`AudioMgr`'s global**
master / music / sfx mix. See `docs/AUDIO.md`.

This is the one intentional exception to the isolation invariant above, and it is an exception
because the invariant does not apply: hotkeys and graphics are properties *of a game*, but volume is
a property *of the player's speakers*. A player who mutes the music and then hears it again one
screen over would read that as a bug, not as isolation. So there is exactly one mix, reachable from
every settings entry point, and the panel says as much on its face.

Consequences worth knowing:

- **Reset to Defaults** on the Audio tab resets the global mix, not this game's settings. The status
  line says so ("all games").
- Audio settings live in `user://settings/audio.json`, **not** in `user://settings/minigame/<game>.json`.
  A per-game settings file never contains an audio key.
- Opening the popup from a different mini-game shows the same three levels, because they are the
  same three levels.
