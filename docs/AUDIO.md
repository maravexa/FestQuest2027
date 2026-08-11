# Audio

Sound effects and music. One manager (`AudioMgr`), one bus graph, one global mix, and a per-layer
presenter that decides what makes a noise.

**Status: proof of concept.** The pipeline is real and finished; the *content* is placeholder CC0
audio chosen to be roughly right rather than authored for this game. Swapping a clip is a file
overwrite — see "Replacing a sound" at the end.

**Scope: Icons TCG.** The TCG is the only layer wired for match audio today. Menu music plays on the
title screen and the TCG menus, and the global button-click hook covers the entire game (overworld
included) because it costs nothing to have it there. The overworld and the other four mini-games
have no music or gameplay SFX yet; adopting them is a call into `AudioMgr`, not new plumbing.

## Pieces

| Piece | Path | Role |
|-------|------|------|
| `AudioMgr` (autoload) | `autoloads/07_audio_mgr.gd` | The whole system: sound registry, playback, the mix, persistence, the global click hook. Single source of truth. |
| Bus layout | `shared/data/audio_bus_layout.tres` | `Master` → `Music` + `SFX`. Registered as `audio/buses/default_bus_layout` in `project.godot`. |
| `AudioSettingsPanel` | `shared/ui/audio_settings_panel.gd` | The three mixer rows (label + slider + readout + Mute). A pure view over `AudioMgr`. |
| `AudioSettingsPopup` | `shared/ui/audio_settings_popup.gd` | A framed modal wrapping the panel, for screens with no tab strip to embed it in. |
| `BattleAudioPresenter` | `icons_tcg/scripts/battle/battle_audio_presenter.gd` | Turns `TCGMatchManager` signals into sound. The audio sibling of `BattleResultsPresenter`. |
| Assets | `assets/audio/` | `music/`, `sfx/ui/`, `sfx/element/`, `sfx/match/`, plus `LICENSES.md`. |
| Verifier | `tools/verify_audio.gd` | Headless smoke test — buses, registry, element coverage, loops, mix round-trip, playback, settings UI. |

## The bus graph

```
Master  ← "master" channel
 ├── Music  ← "music" channel   (2 crossfading AudioStreamPlayers)
 └── SFX    ← "sfx" channel     (12-voice round-robin pool)
```

Three channels, three buses. `master` is the parent, so muting it silences everything — which is
why the settings panel greys the other two rows' readouts when master is muted (an "80%" that you
cannot hear is a lie).

`AudioMgr` is the **only** writer of bus volume/mute at run time. The values in the `.tres` are the
shipped defaults; never bake a player setting into it.

## Playing something

```gdscript
AudioMgr.play_sfx(&"ui_click")                 # a registered sound, by id
AudioMgr.play_sfx(&"creature_death", 0.08)     # ±8% random pitch, so repeats don't machine-gun
AudioMgr.play_element_sfx(element)             # Constants.ElementType → the right attack sound
AudioMgr.play_music(&"battle", 0.8)            # crossfade in over 0.8s
AudioMgr.stop_music(0.5)
```

Every clip is addressed by a **StringName id**, never a path. That indirection is the whole point of
the registry: replacing the placeholder behind `&"attack_fire"` is a one-line table edit and touches
no caller.

Two behaviours worth knowing before you call in:

- **`play_music` no-ops on the track already playing.** A screen can call it unconditionally in
  `_ready()`, and menu music then rides across screen changes instead of restarting from the top on
  every navigation. This is load-bearing — `TCGMainController`, the title screen and
  `CardBattleController._exit_tree()` all rely on it.
- **`play_sfx` de-duplicates.** The same id will not retrigger within `SFX_REPEAT_GUARD` (50 ms) of
  its own last play. The TCG engine emits ~22 signals per attack and more for a splash or a momentum
  chain; without this, one attack across four targets would play four phasing copies of the same
  hit. With it, a splash reads as one impact.

### Per-sound trim

`SOUNDS` carries a `db` per entry. Balance a clip that sits too loud or too quiet **there**, not by
re-encoding the file — the files on disk stay the untouched normalised masters, so a later re-encode
or a source swap does not inherit an old mixing decision.

## Element attack sounds

`ELEMENT_SFX` maps `Constants.ElementType` → sound id, and covers all ten elements:

| Element | Sound | Element | Sound |
|---------|-------|---------|-------|
| FIRE | whoosh of flame | HEAL | rising chime |
| STORM | electric zap | SANGUINE | draining hum |
| FROST | ice crack | HEX | dark shimmer |
| POISON | wet bubble | SHRED | blade slash |
| MAGIC | arcane shimmer | PHYSICAL | blunt impact |

The element is resolved from `attacker.get_active_element()` — the *same* call the engine uses to
pick the attack element in `TCGMatchManager._resolve_attack` — so what you hear always matches what
was actually rolled, including gear and stance overrides. A parry or direct damage uses the element
the signal hands over directly.

An element with no row falls back to the physical hit and warns once, so a newly added element is
audible before anyone authors a sound for it. `tools/verify_audio.gd` fails on that gap, because a
silent fallback is a content bug rather than a design choice.

## What makes a noise in a match

All of it lives in `BattleAudioPresenter`, connected in `CardBattleController._connect_signals()`
alongside `BattleResultsPresenter` (which does the visual half — log lines, arrows, floating
numbers). The audio presenter owns no game state and makes no gameplay decisions; deleting it
silences the match and changes nothing else.

| Engine signal | Sound |
|---------------|-------|
| `match_started` | battle music takes over from the menu loop |
| `turn_started` | soft bell |
| `creature_spawned` / `gear_equipped` / `special_played` | card hitting the table |
| `attack_resolved` | the attacker's **element**, plus a glass tink if a shield broke |
| `parry_resolved` | the **defender's** element |
| `direct_damage_dealt` | the damage's element |
| `splash_resolved` | the attacker's element (usually folded into the primary hit by the repeat guard) |
| `creature_killed` | death sound |
| `match_ended` | victory / defeat stinger |

Deliberate silences: a **dodge** and an **immune** hit make no sound. `BattleResultsPresenter`
already pops a "DODGE" label, and an attack that connected with nothing must not sound like one
that did.

Two derivations that are easy to get wrong, both handled in the presenter:

- **Shield break** is derived (`shield_absorbed > 0 and hp_lost > 0`), because the engine has no
  "shield broke" flag. A hit the shield soaked entirely left it standing and stays silent.
- **`shield_reset` is not a shield break.** That signal fires on the per-turn refill *back to full*,
  for every creature, every turn. Hooking it would have rung a glass tink for every shieldless
  creature on the board once a turn.

Battle music is started by the presenter but stopped by `CardBattleController._exit_tree()` — the
presenter is a `RefCounted` with no tree notifications, and `_exit_tree` covers the exits that never
produce a match result (surrender, the CyberGIRL popping the layer) as well as the ones that do.

## The global button-click hook

`AudioMgr` connects to `SceneTree.node_added` and wires `pressed` on every `BaseButton` in the game,
present and future. This is one hook instead of several hundred call sites each remembering to make
a noise, and it is why buttons click on screens nobody explicitly wired.

The sound is picked from the button's kind at press time (not at hook time, so a button whose text
is set later still gets the right one):

- `CheckBox` / `CheckButton` → toggle tick
- text starting with Back / Close / Cancel / Exit / Quit / Return → the softer back click
- everything else → the default click

**Opting out:** `button.set_meta(AudioMgr.NO_CLICK_META, true)` before it enters the tree. Use it for
a control that plays its own sound (the mixer's Mute buttons do) or one that fires `pressed` on every
frame of a drag.

Hooking is idempotent via a marker meta rather than `is_connected()`: the connected callable is
bound (`_on_button_pressed.bind(button)`), and `is_connected` would need an identically-bound
callable to answer correctly — easy to get subtly wrong, and re-parenting a control re-fires
`node_added`.

## The mix, and why it is global

Three channels, each a 0..1 linear volume plus a mute flag, persisted to `user://settings/audio.json`
and applied to the buses.

**Audio settings are global, not per-layer or per-mini-game.** `MiniGameSettings` scopes controls and
video per game; audio deliberately does not. Hotkeys and graphics are properties of a game, but volume
is a property of the player's speakers — a player who mutes the music and hears it again one screen
over reads that as a bug. So there is one mix, and the same `AudioSettingsPanel` is shown from every
entry point rather than being re-implemented per screen:

| Entry point | Form |
|-------------|------|
| Mini-game pause menu → Settings → **Audio** tab | panel embedded in the tab |
| Title screen → **Settings** | `AudioSettingsPopup` |
| CyberGIRL → Controls → Settings → **Audio** row | `AudioSettingsPopup` |
| Icons TCG → Player Profile → Settings → **AUDIO** | `AudioSettingsPopup` |

Because they are all views over the same manager and all repaint from `mix_changed`, two copies open
at once cannot disagree.

Implementation notes that exist for a reason:

- **Mute preserves volume.** Unmuting restores the level the player had, rather than snapping to a
  default.
- **A channel at zero is muted outright**, not driven to `linear_to_db(0)` (`-inf`), which some
  platforms render as a click.
- **Saves are debounced** by 0.4 s. A slider emits `value_changed` every mouse-move frame; the live
  mix applies immediately, only the disk write waits.
- **Everything runs on `PROCESS_MODE_ALWAYS`** — players, tweens, and the debounce timer. Every
  settings screen in the table above sits over a paused tree, and a volume slider that is silent
  because the tree is paused would be useless.

## Music looping

Both tracks are seam-free loop masters, and looping is switched on **at load time** in
`AudioMgr._load_music_stream()` — not in the `.import` files. A project reimport rewrites import
options from defaults, which would silently turn the loop into a one-shot; doing it in code means it
cannot. `tools/verify_audio.gd` asserts the flag actually took.

## Verifying

```
godot --headless --script tools/verify_audio.gd
```

48 checks, one line each, non-zero exit on any failure — safe to drop into CI. It covers what a
compile pass cannot: that the bus layout installed, that every registered sound resolves to a
loadable stream, that `ELEMENT_SFX` covers the enum, that music comes back looping, that the mix
round-trips through its JSON file, that playback actually starts and the crossfade lands at unity
(a fade to or from `-inf` yields NaN and leaves the track stuck silent — the code reads fine and the
game is quiet), and that the settings UI builds and round-trips in both directions.

Run it after touching `AudioMgr`, the registry, the bus layout, or anything in `assets/audio/`.

## Replacing a sound

1. Drop the new file at the same path. Ogg Vorbis, 44.1 kHz stereo, peak ≈ −1.5 dBFS.
2. Trim its level with `db` in `AudioMgr.SOUNDS` if it sits wrong against the rest.
3. Update `assets/audio/LICENSES.md`. If the source is **not** CC0, check it against the project's
   distribution terms first — nothing in this tree may be share-alike or non-commercial.
4. Re-run the verifier.

Adding a *new* sound needs one row in `SOUNDS`; nothing else registers it. A new music track needs
one row in `MUSIC`.

## Licensing

Everything under `assets/audio/` is **CC0 1.0** (Kenney; OpenGameArt contributors RandomMind, XCVG,
rubberduck, Bart Kelsey, Kistol, qubodup, Sound Spark LLC). Full per-file provenance, including the
original filenames and the encoding settings used, is in `assets/audio/LICENSES.md`.
