# Mini-Game Settings

Per-mini-game **Controls / Video** settings, opened from the shared mini-game pause menu
(`PauseOverlay`). Every setting this manager owns is scoped to a single mini-game — editing one
game's hotkeys or graphics never touches another's.

The popup's third tab, **Audio**, is the exception: it is global, owned by `AudioMgr`, and merely
*shown* here. See "Audio — the one tab that is not per-game" below and `docs/systems/audio.md`.

## Pieces

| Piece | Path | Role |
|-------|------|------|
| `MiniGameSettings` (autoload) | `autoloads/mini_game_settings.gd` | The per-game registry + persistence for controls and video. Owns the InputMap seeding/rebinding and the video values. Single source of truth. |
| `MiniGameSettingsPopup` | `shared/ui/mini_game_settings_popup.gd` | The tabbed popup — tabs on the left (Controls / Audio / Video), settings on the right. A pure view/editor over the manager, except the Audio tab, which views `AudioMgr`. |
| `AudioSettingsPanel` | `shared/ui/audio_settings_panel.gd` | The Audio tab's contents: the global master / music / sfx mixer rows. Owned by the audio system, not this one — see `docs/systems/audio.md`. |
| `PauseOverlay` | `shared/ui/pause_overlay.gd` | The shared pause menu. Its **Settings** button opens the popup, scoped to the pause context's game. |

The pause menu's rows are **Resume → (host extras) → Settings → Help → Dev Settings → Quit**.
**Help** opens the rules reader declared by the mini-game's trusted UI descriptor. A context with no
help scene hides the button rather than opening an empty screen — see
`docs/games/icons-tcg/presentation-and-input.md` → "The Help reader". `Dev Settings`
swaps the same panel for a submenu holding the two developer tools (Theme, 3D Objects) plus Back, and
appears only while `DevTools.is_dev_tools_enabled()` — the Mods menu's DEV TOOLS toggle. Escape unwinds
one level at a time: out of the submenu first, then out of the pause menu.

The whole overlay draws at `PauseOverlay.OVERLAY_Z_INDEX` (500). That is not decoration: a play screen
raises its own furniture — the Icons TCG hand panel is anchored across the bottom of the screen at
z 10 — and at the default z the pause panel lost its lowest rows, Quit included, behind the cards.
Anything that must beat it (`ThemeEditor.OVERLAY_Z_INDEX`, the post-game results screen) is expressed
against that constant rather than as a literal. Guarded by
`godot --headless tools/verify_battle_overlay_order.tscn`.

## Game identity

A mini-game is identified by a short id: `tcg`, `td`, `iconic_elements`, `empire`, `arena`, `brawl`. The pause menu
derives it from the play context's prefix (`"tcg_play"` → `tcg`). The **Settings** button only
appears when `MiniGameSettings.has_game(<id>)` is true, so a context with no settings slice hides it.

All five games and IconicElements use the shared pause/settings contract. The popup stacks its
tabs above its scrollable body on narrow viewports and sizes to the available viewport.

## Isolation (the core invariant)

Changing one game's setting must not affect another's. This holds on three layers:

1. **State** is bucketed per game (`_bindings[game]`, `_video[game]`) and saved to a per-game file
   `user://settings/minigame/<game>.json` → `{ "controls": {...}, "gamepad": {...}, "video": {...} }`.
2. **Rebind conflict resolution** (`action_using` / displacement) only looks within one game, so the
   same physical key may map to different actions in different games.
3. **The InputMap actions** a game's controls bind to are **namespaced** to that game
   (`arena_move_forward`, `brawl_attack_weak`, …). The empire abilities reuse the pre-existing real
   `ei_ability_1..8` actions, which only Empire Icon reads.

## Controls

`MiniGameSettings.CONTROLS[game]` lists each rebindable action as
`{ action, label, category, default }` with optional `joy`, `joy_axis`, and `joy_value` defaults. The actions are **real InputMap actions**: the manager
seeds them on startup and rewrites them on rebind, so a game reads its binding with
`Input.is_action_pressed(&"<action>")` the moment it adopts the action.

- **Empire** consumes selection, commands, camera/cursor and ability actions.
- **Icons & Minions** reads every one of its `tcg_*` rows through `is_action_pressed` in
  `CardBattleController._input` → live today.
- **Icon Arena** and **Icon Brawl** consume their declared namespaced actions directly; controls that
  include movement, aim, combat and pause.
- **Icons TD** consumes its declared namespaced actions directly.

### The Icons & Minions row set

| Action | Default | Pad | What it does |
|---|---|---|---|
| `tcg_select` | `SPACE` | A | Confirm. Picks up the hand card under the gold selector, locks a held card into the square the selector is on, and opens a square's details in freeform. |
| `tcg_freeform` | `F` | L3 | Unpins the arrows from the hand / target set so the cursor can roam the whole board. |
| `tcg_toggle_combat_log` | `TAB` | Y | Expands the combat log. |
| `tcg_end_phase` | `ENTER` | Start | Ends the turn. |

**Direction is NOT in this table, on purpose.** The cursor moves on the built-in `ui_up` / `ui_down`
/ `ui_left` / `ui_right` actions, which already carry a controller's d-pad and left stick alongside
the arrow keys. Giving the battle its own private movement actions would have meant re-deriving the
pad mapping and letting the battle drift from every other menu in the game; the cost is that
movement is not rebindable from the Controls tab, which is the right trade for a direction key.

`tcg_select` **took SPACE over from a `tcg_toggle_hand` row that no longer exists.** ↑/↓ now raise
and lower the hand directly (see `docs/games/icons-tcg/presentation-and-input.md` → "Keyboard & controller"), so a
dedicated toggle key was a third way to do the same thing — and it was sitting on the key confirm
needed. A stale `tcg_toggle_hand` in a player's saved overrides is ignored: `_load_overrides` only
applies keys the spec still declares.

Keyboard and controller overrides are independent. Controller capture accepts buttons and signed
axes, rejects small stick drift, and displaces conflicts only within that game. `rebind_pad()` and
`get_pad_binding()` expose the pad contract; reset restores both defaults. Existing integer keyboard
files load unchanged. Directional menu navigation remains the shared `ui_*` convention.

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

**A row belongs in `VIDEO` only once something reads it.** The `tcg` list was empty for a while for
exactly that reason — it used to carry Card Animations / Board Effects / Particle Density, three
switches wired to nothing. Its rows today are real runtime contracts:

| Game | Key | Options | Read by |
|---|---|---|---|
| `tcg` | `animation_speed` | Instant / **Fast** / Slow | `CardBattleController.animation_delay()` |
| `tcg` | `particle_quality` | Off / Low / Medium / **High** | Shared authored/procedural battle effects |
| `td` | `particle_quality` | Off / Low / Medium / **High** | TD shared projectile/hit presentation |
| `iconic_elements` | `particle_quality` | Off / Low / Medium / **High** | Elements tracers, quanta wipes, and cloak fog decoration |

Iconic Elements also exposes `animation_speed`, but that row aliases the TCG-owned value rather
than creating a second preference. Changes from either surface notify both settings views, and an
Elements Video reset says explicitly that it also resets shared Animation Speed. Particle quality is independent for TCG, TD, and Elements.
High is the compatibility default; Off retains readable action feedback and Elements' opaque cloak
mask. See [ADR 0072](../architecture/decisions/0072-particle-runtime-quality.md).

`animation_speed` is the pause the battle inserts **between one visible move and the next** — the AI's
pacing between its plays and attacks (`TCGMatchManager.ai_action_delay`, the engine's single pacing
knob) and the player's own sequential face-attack volley. The seconds behind each option live in
`CardBattleController.ANIM_SPEED_SECONDS` (`[0.0, 0.5, 1.0]`); the table above only names them.
Instant resolves a whole AI turn inside one frame. The battle follows `video_changed` while it is
running, so changing the row from the in-match pause menu re-paces the very next move.

Two matches ignore it and always run at zero: a LAN match on either seat (its moves arrive when the
wire delivers them) and the headless simulator in `tools/tcg_sim/`.

**It has a second writer: the top bar's speed button** (`shared/ui/speed_button.gd`), a one-press
cycler sitting beside the mixer speaker on `CombatLogController`'s in-match bar. Pacing is a thing
you want to change *mid-match*, and a modal is too far to reach for it. The button adds no state —
it writes the same `animation_speed` key through `set_video`, and both it and the Settings row
repaint off `video_changed`, so the two can never disagree.

It cycles **slowest → fastest → wrap** (`>` Slow → `>>` Fast → `>>>` Instant), which is why it
*decrements* the stored index: `VIDEO` lists the options fastest-first, and a glyph that gains
chevrons as you press has to walk that list backwards. The bar is shared by all three mini-games, so
the button is opt-in per host (`CombatLogController.show_speed_button`) — only a game that declares a
pacing key has anything to cycle, and today only `tcg` does.

## Audio — the one tab that is *not* per-game

`MiniGameSettings` owns no audio state, and deliberately never will. The Audio tab embeds the shared
`AudioSettingsPanel` (`shared/ui/audio_settings_panel.gd`), which edits **`AudioMgr`'s global**
master / music / sfx mix. See `docs/systems/audio.md`.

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

## Runtime graphics and device input

`MiniGameRendererSettings` applies shadows, object shadows, fog, antialiasing and supported glow to
existing and newly attached 3D nodes. Compatibility hides glow and labels its functional 2× MSAA
fallback for the legacy FXAA index. Motion blur is absent because no implementation exists.
Particle quality is scoped to all games. The three 3D games gate allocation at Off, limit active
transient effects at lower tiers and observe live quality changes; core combat cues remain visible.

`GameplayTouchControls` aggregates finger ownership before releasing an action. Gameplay adapters
reset held actions and navigation on pause, focus loss and teardown. TD and Elements use geometric
selectors and the existing authoritative action handlers; 3D games provide explicit touch regions.
Synthetic checks cover ownership and routing; physical controller, Android and renderer acceptance
still requires device testing.
