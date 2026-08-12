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
| `SoundButton` | `shared/ui/sound_button.gd` | The speaker button that opens that popup, on the ProfileBar and the in-match top bar. |
| `SoundIcon` | `shared/ui/sound_icon.gd` | The drawn speaker glyph, with and without its cross. |
| `JukeboxPanel` | `icons_tcg/ui/jukebox_panel.gd` | The Jukebox tab: browse and audition the registry, over a live visualiser. |
| `JukeboxVisualizer` | `icons_tcg/ui/jukebox/jukebox_visualizer.gd` | Base class for visualisations, and the seam mods plug into. |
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
| Icons TCG → ProfileBar → the white **speaker** button | `SoundButton` → `AudioSettingsPopup` |
| In a match → top bar, left of the Exit **X** | `SoundButton` (compact) → `AudioSettingsPopup` |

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

## The sound button

`SoundButton` is the speaker on the bars, and it does exactly two things: it opens
`AudioSettingsPopup`, and it shows whether the game is currently silent. It holds no audio state.

It appears in two places, from one component:

- **ProfileBar**, between the `">_"` Dev Console button and DECK, painted white and sized to the
  console button's exact width (measured from it at build time rather than hard-coded, so the pair
  stays matched if either glyph changes). Unlike `">_"`, it is *always* visible — the console button
  is a dev tool behind a toggle; volume is a player control.
- **The in-match top bar** (`CombatLogController`), immediately left of the Exit **X**, in its
  compact form. That bar is shared by all three mini-games, so IconsTD and Empire Icon get it too.

The glyph (`SoundIcon`) is drawn, not an image: it has to read at 22 px in a match top bar and at
48 px on the ProfileBar, in whatever colour the host bar is painted, and a vector redraw does that
without an asset per size.

**The cross tracks the MASTER channel** — muted, or dragged to zero. Master is the channel that
means "the game is silent". Muting only the music while the effects still play is not silence, and
crossing the icon out for it would be a lie.

The popup parents to the **scene-tree root**, not to the button and not to the bar: it anchors
full-rect, and a bar button is inside a small container that would squeeze it. Note this differs
from the ProfileBar's *other* overlays (player profile, dev console, deck builder), which the bar
parents to itself — those are full-screen because the bar is, whereas the mixer is a modal that must
cover the window whatever the bar happens to be sized to. A host with a better parent can override
`popup_host`.

## The Jukebox

`JukeboxPanel` is the Jukebox tab of the Player Profile screen, between Gallery and Settings — the
audio counterpart of the concept-art gallery. An 80 / 20 split: the visualiser stage on the left, the
file browser on the right, filtered between MUSIC and EFFECTS.

**It browses the registry, not `assets/audio/`.** The registry is the set of clips the game can
actually address (everything is played by id, never by path), so a stray file on disk that no id
points at is unreachable in play and does not belong in a browser claiming to show the game's audio.
A newly registered sound appears in the Jukebox with no change to the panel. The reading API for
this — `sound_ids()`, `music_ids()`, `sound_path()`, `sound_db()`, `get_sound_stream()`,
`get_music_stream()` — lives on `AudioMgr` beside the registry it reads.

**Playback is the Jukebox's own player**, not `AudioMgr.play_sfx()`, for two reasons: the manager's
50 ms repeat guard exists to collapse combat bursts and would silently swallow a player pressing the
same clip twice, and the manager has no "stop this" for a one-shot. It plays on the same bus and
applies the same per-sound `db` trim the manager would, so an audition is honest about how the clip
sits in the mix. Auditioning a *music* track stops the ambient menu loop and restores it on the way
out — two tracks at once is never what anyone wanted.

### Visualisers, and how to add one

The panel owns the analysis; visualisers only draw. While the tab is visible it installs an
`AudioEffectSpectrumAnalyzer` and an `AudioEffectCapture` on the **Master** bus (removed again when
the tab is hidden or freed — leaving them on would tax every screen in the game for a tab nobody is
looking at), and pushes two feeds to the active visualiser every frame:

- `bands` — normalised 0..1 energy per frequency band, logarithmically spaced 30 Hz → 16 kHz
- `samples` — a rolling window of mono PCM

Two ship: **Waveform** (the default — an oscilloscope trace, the least there is to get wrong) and
**Spectrum Bars**. The ◀ ▶ selector under the stage cycles them.

A custom one is a script extending `JukeboxVisualizer` that overrides `_draw()`, registered with:

```gdscript
JukeboxPanel.register_visualizer(&"my_vis", "My Visualiser", "res://mods/…/my_vis.gd")
```

The script is loaded lazily on selection, so a bad path or a script that is not a
`JukeboxVisualizer` costs a warning and leaves the current visualiser up rather than blanking the
tab. A visualiser never touches the AudioServer and never owns playback — a broken one can only draw
badly.

One thing the panel has to do explicitly: **a silenced master still pushes signal through the effect
chain** (the mute is applied to the bus's output, not to its buffer), so the analysis is gated on the
master mute by hand. A visualiser dancing to audio the player cannot hear reads as a bug.

## Music looping

Both tracks are seam-free loop masters, and looping is switched on **at load time** in
`AudioMgr._load_music_stream()` — not in the `.import` files. A project reimport rewrites import
options from defaults, which would silently turn the loop into a one-shot; doing it in code means it
cannot. `tools/verify_audio.gd` asserts the flag actually took.

## Verifying

```
godot --headless --script tools/verify_audio.gd
```

68 checks, one line each, non-zero exit on any failure — safe to drop into CI. It covers what a
compile pass cannot: that the bus layout installed, that every registered sound resolves to a
loadable stream, that `ELEMENT_SFX` covers the enum, that music comes back looping, that the mix
round-trips through its JSON file, that playback actually starts and the crossfade lands at unity
(a fade to or from `-inf` yields NaN and leaves the track stuck silent — the code reads fine and the
game is quiet), and that the settings UI builds and round-trips in both directions.

The UI checks matter more than they look, because all of these panels are built entirely in code —
there is no `.tscn` for the editor to validate, so nothing else catches a bad node setup until a
player opens the screen. Beyond the mixer they cover the `SoundButton` glyph actually flipping with
the master mute, that the Jukebox lists the **whole** registry (a clip the game can play but the
browser cannot list is a content bug), that every registered visualiser instantiates, and that the
Jukebox takes its Master-bus analysis effects back off when the tab goes away.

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
rubberduck, Bart Kelsey, LEGIT Audio, IgnasD, faxcorp, Kistol, qubodup). Full per-file provenance, including the
original filenames and the encoding settings used, is in `assets/audio/LICENSES.md`.
