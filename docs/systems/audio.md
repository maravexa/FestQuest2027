# Audio

Sound effects and music. One manager (`AudioMgr`), one bus graph, one global mix, and a per-layer
presenter that decides what makes a noise.

**Status: proof of concept.** The pipeline is real and finished; the *content* is placeholder CC0
audio chosen to be roughly right rather than authored for this game. Swapping a clip is a file
overwrite — see "Replacing a sound" at the end.

Icons TCG and IconsTD share match music and the same element, deployment, death,
shield-break and terminal clips. Empire Icon consumes shared spawn/cast/impact and
terminal cues through its scene-owned presenter; its simulation owns hit timing.
Icon Arena consumes registered spawn/cast/impact/death/pickup/terminal cues and
shared battle music through its scene-owned presenter, restoring prior music on
exit. Its one-per-shot event is distinct from per-pellet hitscan. Menu music and
the global button-click hook cover the host menus. Icon Brawl registers its own
menu and match tracks.

### Overworld vehicle radio

Press **U** while driving the Rochester sedan or motorcycle to cycle through
named mini-game stations, then back to Off. Rebind it under Driving. The station
and track appear in the driving HUD; selecting Off or dismounting restores the
previous music. Playback uses the existing Music volume, mute and crossfade.
Icons TCG, IconsTD and Icon Arena currently share a battle theme; Empire Icon
uses the shared host theme. Icon Brawl uses its own match theme. The Iconic
Elements station appears when at least one included track is unlocked; the
vehicle radio never grants a music unlock.

## Pieces

Iconic Elements selects `attack_miss` for a resolved shield dodge. This uses the
existing CC0 back/whoosh clip at its own mix level; it does not play the physical
hit sound for the missed attack. Damage sounds start with their presentation beat.

| Piece | Path | Role |
|-------|------|------|
| `AudioMgr` (autoload) | `autoloads/07_audio_mgr.gd` | The whole system: sound registry, playback, the mix, persistence, the global click hook. Single source of truth. |
| Bus layout | `shared/data/audio_bus_layout.tres` | `Master` → `Music` + `SFX`. Registered as `audio/buses/default_bus_layout` in `project.godot`. |
| `AudioSettingsPanel` | `shared/ui/audio_settings_panel.gd` | The three mixer rows (label + slider + readout + Mute). A pure view over `AudioMgr`. |
| `AudioSettingsPopup` | `shared/ui/audio_settings_popup.gd` | A framed modal with Mixer and Radio pages, for screens with no tab strip to embed it in. |
| `SoundButton` | `shared/ui/sound_button.gd` | The speaker button that opens that popup, on the ProfileBar and the in-match top bar. |
| `SoundIcon` | `shared/ui/sound_icon.gd` | The drawn speaker glyph, with and without its cross. |
| `JukeboxPanel` | `icons_tcg/ui/jukebox_panel.gd` | The Jukebox tab: browse and audition the registry, over a live visualiser. |
| `JukeboxVisualizer` | `icons_tcg/ui/jukebox/jukebox_visualizer.gd` | Base class for visualisations, and the seam mods plug into. |
| `BattleAudioPresenter` | `icons_tcg/scripts/battle/battle_audio_presenter.gd` | Turns `TCGMatchManager` signals into sound. The audio sibling of `BattleResultsPresenter`. |
| `TDBattleAudioPresenter` | `icons_td/scripts/ui/td_battle_audio_presenter.gd` | The same, for `TDEngine` — IconsTD's match audio, on the same clips. |
| `EIBattlePresenter` | `empire_icon/scripts/ui/ei_battle_presenter.gd` | Visible Empire battle cues; restoration and scene cleanup suppress playback. |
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

The mixer gives each channel an equal-height row with a full-width slider below its label,
percentage, and mute button. Track and handle thickness scale with the available height.
Root-parented sound-button popups close when their originating control hides or leaves the tree.
`tools/verify_menu_layout_refresh.tscn` checks mixer and deck-picker layouts at 960×540,
1280×720, and 1920×1080 using isolated test data.

## Playing something

```gdscript
AudioMgr.play_sfx(&"ui_click")                 # a registered sound, by id
AudioMgr.play_sfx(&"creature_death", 0.08)     # ±8% random pitch, so repeats don't machine-gun
AudioMgr.play_element_sfx(element)             # Constants.ElementType → the right attack sound
AudioMgr.play_music(&"battle", 0.8)            # crossfade in over 0.8s
AudioMgr.stop_music(0.5)
```

Mods register namespaced tracks with `register_music()`. Its optional `gain_db` is a per-master
loudness correction applied before the player's Music bus setting. A locked track becomes selectable
after `unlock_music()` records its first encounter in the active profile. Core tracks are available
by default. The unlock is saved before `music_unlocked` is emitted, so its notification cannot replay
after an interrupted exit.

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

### Playback ownership and shutdown

Application Quit actions and native window-close notifications call `AudioMgr.request_quit(exit_code)`.
It rejects new playback immediately, defers teardown until synchronous close-notification saves
finish, cancels music fades, and stops/detaches every tracked player. It then observes weak references
to the actual playback handles until the audio server retires them before quitting the tree. This is
a completion condition, not a fixed delay. A two-second deadline reports an error and exits unsuccessfully
if the driver cannot finish retirement; it does not hide leaked resources.

`AudioStreamPlayer.stop()` schedules retirement on the audio mixer. Quitting the tree immediately
can stop the mixer before that work finishes; stopping players only in `_exit_tree()` was insufficient
on Godot 4.7.2. Keep application exit paths on `request_quit()` instead of direct `SceneTree.quit()`.
Scene-owned players (currently the Jukebox and cutscene player) start through
`AudioMgr.play_stream(player, from_position)` so their replaced and freed playback handles participate
in the same shutdown. Tracking uses weak references and does not keep those owners alive.

Music fade cancellation also releases every outgoing voice: stopping midway through a crossfade
must not leave the older background track playing after the foreground track stops.

### Per-sound trim

`SOUNDS` carries a `db` per entry. Balance a clip that sits too loud or too quiet **there**, not by
re-encoding the file — the files on disk stay the untouched normalised masters, so a later re-encode
or a source swap does not inherit an old mixing decision.

Music uses the equivalent `gain_db` metadata on each registered track. Current core and Iconic
Elements masters were measured with integrated loudness analysis and trimmed toward roughly
−19.5 LUFS while retaining at least 1.5 dB of true-peak headroom. This keeps crossfades consistent
without rewriting source audio or changing the player's global volume.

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

## What makes a noise in an IconsTD level

`TDBattleAudioPresenter` is the same idea against `TDEngine`, connected in
`TDBattleController._connect_engine()`. It plays the **same clips** rather than a second set, so a
tower zap and a card-game attack are the one sound; only the signal that triggers it differs.

| IconsTD signal | Sound | The TCG beat it mirrors |
|---|---|---|
| match start | battle music takes over the menu loop | `match_started` |
| `wave_changed` | soft bell — a wave is IconsTD's turn boundary | `turn_started` |
| `TDField.tower_deployed(card)` | authored spawn cue; empty/missing falls back to card-on-table, `__none__` is silent | `creature_spawned` |
| `hit_landed` | the hit's **element**, plus a glass tink if a shield broke | `attack_resolved` |
| `creep_killed` | death sound | `creature_killed` |
| `base_leaked` | the leaking creep's **element** | `direct_damage_dealt` |
| `level_won` / `level_lost` | victory / defeat stinger | `match_ended` |

Plus four IconsTD-only entries with no card-game counterpart, all of them mouse-on-the-field actions
that are **not** `BaseButton` presses and would otherwise be the only silent controls in the match:
selling a tower (back click), flipping its stance (toggle tick), a refused placement (error), and a
tower levelling up (confirm chime — a reward, not an impact).

TD audio consumes committed outcomes immediately. Named visual requests carry the
presentation metadata but do not schedule another sound at visual arrival or delay
rules. A primary tower delivery plays its authored cast cue once; splash recipients
do not repeat it. Specials use `special_cast` once, including delayed pulse zones.
Empty, missing or `__none__` cast IDs add no cast cue. Hit cues use
`AudioMgr.play_ability_hit`: empty/missing uses the resolved element fallback;
explicit `__none__` silences both the hit and its shield-break layer. This preserves
the existing TD silence policy; a separately authored cast cue remains independent.
See [ADR 0192](../architecture/decisions/0192-td-shared-presentation-adoption.md).

Dodge/immune outcomes keep their impact silent; an independently authored cast
can still sound. Two derivations specific to this engine:

- **Deaths come from `creep_killed`, not `hit_landed`'s `killed` flag.** A creep that burns down on
  an element damage-over-time tick dies with no hit to hang the sound on, and a poisoned wave
  expiring in silence is the case that would be most obviously wrong.
- **A sale is `TDField.tower_sold`, not a second `tower_placed`.** Both refresh the HUD identically,
  but the deployment sound must not play for the sale that undid it.

`TDBattleController._exit_tree()` hands the music back to the menu loop, for the same reason
`CardBattleController` does: the presenter is a `RefCounted` with no tree notifications, and the
controller is the one node that reliably learns the screen is gone (forfeits and the CyberGIRL
popping the layer included).

Two derivations that are easy to get wrong, both handled in the presenter:

- **Shield break** is derived (`shield_absorbed > 0 and hp_lost > 0`), because the engine has no
  "shield broke" flag. A hit the shield soaked entirely left it standing and stays silent.
- **`shield_reset` is not a shield break.** That signal fires on the per-turn refill *back to full*,
  for every creature, every turn. Hooking it would have rung a glass tink for every shieldless
  creature on the board once a turn.

Battle music is started by the presenter but stopped by `CardBattleController._exit_tree()` — the
presenter is a `RefCounted` with no tree notifications, and `_exit_tree` covers the exits that never
produce a match result (surrender, the CyberGIRL popping the layer) as well as the ones that do.

## Empire battle cues

[Empire presentation](../games/empire-icon/presentation.md) owns the consumer
contract. It calls the existing semantic AudioMgr API only from committed visible
events, including ranged impacts at authoritative arrival. Fog gates foreign
sounds as well as decoration. Restore suppression and scene-owner cleanup prevent
replayed cues and voices surviving the match; presentation never advances combat
or consumes the simulation RNG.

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
over reads that as a bug. Popup entry points share Mixer and Radio pages; Radio shows the live track,
visualizes the Master bus, and can replace it with any music unlocked by the active profile. The
mini-game settings tab embeds only the mixer:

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

**Both panels fold, so the visualiser can have the whole tab.** The browser folds sideways to a slim
`›` slice, and the now-playing line + control grid beneath the stage folds DOWNWARD to a slim strip
carrying a `▼` / `▲` chevron — both through the shared `CollapsiblePanel` (`wrap_edge(…, Edge.BOTTOM)`
for the vertical one). Measured at 1600×900: folding the controls takes the stage from 878 to 1036
logical px tall, and folding both leaves it 2044 × 1036 — the full tab bar the two chevrons. Content
is hidden rather than freed, so the filter, the playing clip, and every switch survive the round
trip. `set_controls_collapsed()` / `are_controls_collapsed()` drive the lower fold from code.

**It browses the registry, not `assets/audio/`.** Effects and default music come from the registry;
profile-locked music is omitted until its first encounter. The registry is the set of clips the game can
actually address (everything is played by id, never by path), so a stray file on disk that no id
points at is unreachable in play and does not belong in a browser claiming to show the game's audio.
A newly registered sound appears in the Jukebox with no change to the panel. The reading API for
this — `sound_ids()`, `music_ids()`, `sound_path()`, `sound_db()`, `get_sound_stream()`,
`get_music_stream()` — lives on `AudioMgr` beside the registry it reads.

The same panel runs in `radio_mode` inside `AudioSettingsPopup`. That mode lists only unlocked
music, follows `AudioMgr.music_changed`, and sends selections through `play_music()` so it changes
the soundtrack in menus and matches instead of creating a private audition player.

**Playback is the Jukebox's own player**, not `AudioMgr.play_sfx()`, for two reasons: the manager's
50 ms repeat guard exists to collapse combat bursts and would silently swallow a player pressing the
same clip twice, and the manager has no "stop this" for a one-shot. It plays on the same bus and
applies the same per-sound `db` trim the manager would, so an audition is honest about how the clip
sits in the mix. Auditioning a *music* track stops the ambient menu loop and restores it on the way
out — two tracks at once is never what anyone wanted.

**MENU MUSIC** (under STOP) silences that ambient loop outright. Auditioning a music clip already
displaces it, but auditioning a sound *effect* does not — the loop plays under the clip, which is
right for judging a clip in context and wrong for judging it at all. The toggle outranks the
audition's automatic restore (a clip ending must not undo a deliberate silence) and is released when
the tab is left, so a player can never walk away from the jukebox leaving the game mute.

### Visualisers, and how to add one

The panel owns the analysis; visualisers only draw. While the tab is visible it installs an
`AudioEffectSpectrumAnalyzer` and an `AudioEffectCapture` on the **Master** bus (removed again when
the tab is hidden or freed — leaving them on would tax every screen in the game for a tab nobody is
looking at), and pushes these feeds to the active visualiser every frame:

| Feed | What it is |
|---|---|
| `bands` | Normalised 0..1 energy per frequency band, logarithmically spaced 30 Hz → 16 kHz |
| `samples` | A rolling window of mono PCM, ~46 ms |
| `stereo` | The same window as L/R pairs, for anything that needs the stereo image |
| `peak` | The loudest band this frame — level |
| `flux` | Onset strength, 0..1 — how much energy *rose* since the last frame |
| `beat` | True on the frame an onset crossed the adaptive threshold |

`flux` / `beat` come from **spectral flux onset detection** in the panel: the mean rise in band
energy frame to frame, compared against a running mean of the last ~0.7 s. The threshold is relative
rather than a fixed level because a fixed one is deaf on a quiet track and fires every frame on a
loud one, and `flux` is normalised against the same mean so a visualiser gets a usable 0..1 on any
material instead of a number it has to calibrate itself. There is a short lockout after each beat.

Two conveniences on the base class: `palette_at(t)` (a point on the dim → bright gradient) and
`band_energy(from, to)` (mean energy over a slice of the spectrum, given as fractions, so a
visualiser can ask for "the bass" without assuming how many bands there are).

**Motion** uses `get_process_delta_time()` — `push_analysis` is called from the panel's `_process`,
so that is the correct frame delta. Integrate motion there, not in `_draw`: `push_analysis` is
guaranteed once per frame and `_draw` is not, so animating in `_draw` makes the speed depend on how
often the control happens to be redrawn.

Ten ship:

| Visualiser | Feed | What it draws |
|---|---|---|
| **Waveform** (default) | `samples` | The oscilloscope trace — the least there is to get wrong |
| **Spectrum Bars** | `bands` | Bars with falling peak caps |
| **Radial Spectrum** | `bands` | The bars bent into a slowly turning ring, mirrored about the vertical |
| **Circular Wave** | `samples` | The trace wrapped into a closed breathing ring |
| **Kaleidoscope** | `bands` | A six-fold mirrored polar figure, drawn on the GPU (see below) |
| **Vectorscope** | `stereo` | The studio phase scope, with a self-against-its-past fallback on mono |
| **Pulse Rings** | `beat` | A ring born on every onset — also the clearest read of the detector |
| **Particle Splash** | `beat` | Fireworks: each onset sets off a shell at a fresh point on the stage |
| **Starfield Tunnel** | `bands`, `beat` | A star tunnel whose speed the bass sets and a kick punches; each star is a disc with a motion-blur streak |
| **Spectrogram** | `bands` | Scrolling frequency-vs-time history — the only one with memory |

The ◀ ▶ selector under the stage cycles them. A custom one is a script extending `JukeboxVisualizer`
that overrides `_draw()`, registered with:

```gdscript
JukeboxPanel.register_visualizer(&"my_vis", "My Visualiser", "res://mods/…/my_vis.gd")
```

The script is loaded lazily on selection, so a bad path or a script that is not a
`JukeboxVisualizer` costs a warning and leaves the current visualiser up rather than blanking the
tab. A visualiser never touches the AudioServer and never owns playback — a broken one can only draw
badly.

**Kaleidoscope is the shader seam.** Folding the angle into one wedge and mirroring it is a
per-pixel operation — done in `_draw()` it means stamping a polygon N times and living with polygon
edges, and an earlier CPU version of exactly this was dropped for looking like a fan of leaves.
Instead of drawing, it owns a full-rect `ColorRect` child running
`kaleidoscope.gdshader` and feeds it uniforms; the spectrum crosses to the GPU as a 1-pixel-tall
texture (x = band, red = energy), because a texture is one upload where a uniform float array would
be a call per element. Use that pattern for anything a fragment shader is good at — per-pixel polar
maths, smooth full-stage gradients — and `_draw()` for anything with discrete shapes or per-object
state. Two constraints it is written to: the shader is branch-free and loop-free because it is the
only visualiser whose cost scales with the size of the stage rather than with what it draws, and it
takes its clock from a uniform the visualiser advances rather than from `TIME`, because the Jukebox
runs over a paused tree and `TIME` keeps going while the game is paused.

One thing the panel has to do explicitly: **a silenced master still pushes signal through the effect
chain** (the mute is applied to the bus's output, not to its buffer), so the analysis is gated on the
master mute by hand. A visualiser dancing to audio the player cannot hear reads as a bug.

### Palettes

A visualiser draws from exactly two colours — `accent` and `accent_dim` — which is what makes the
second ◀ ▶ selector possible: **palettes are orthogonal to visualisations**. Every visualiser, shipped
or modded, is repainted by one without either knowing the other exists (Waveform uses the primary for
the trace and the dim for the zero line and the mirrored ghost; Spectrum Bars ramps dim → primary
across the spectrum and caps the bars in the primary).

The list is **Default Gold**, then **Rainbow**, then one palette per guild of every season the
profile has **unlocked** — the same `StatsMgr` gate every other menu asks, so the selector can never advertise a
season the player has not reached (`Constants.GUILD_SEASON_MAP` supplies the split). A guild's
palette is its `GUILD_FILL_COLORS` entry as the primary and its `GUILD_ALT_COLORS` entry as the
secondary, but neither is used raw: the authored set spans pure black (Redfang's accent) to bone
white (Black Banner's), which is right on a card face and unreadable on a near-black stage, so the
primary gets a brightness floor and the secondary a fixed brightness. An accent with no saturation
left carries no identity once dimmed, so that guild's fill is used for both ends instead.

**Rainbow** is the one palette whose colours are not a fixed pair: its hue walks the wheel over 14 s,
and its two ends are held 0.42 of a turn apart so the ramp between them is an arc of spectrum rather
than one colour at two brightnesses. That needs the ramp itself to be hue-aware — mixing two hues in
RGB passes through grey (red → green goes via olive) — so `palette_at()` interpolates around the
wheel whenever `palette_wheel` is set, which the panel does only while Rainbow is the *settled*
palette (mid-crossfade the two colours belong to different palettes and are not an arc of anything).
The Kaleidoscope shader gets the same treatment through a `hue_wheel` uniform, with the "which way
round the wheel" decision resolved on the CPU rather than a million times a frame in the fragment.

Three controls sit beside the selector — HOLD and FADE stacked, so each caption sits with its own
arrows instead of four identical buttons running across the footer:

| Control | Default | What it does |
|---|---|---|
| CYCLE | off | Rotates through the whole palette list |
| HOLD | 15 s | How long a palette stays up before the next one takes over (5–120 s) |
| FADE | 2.0 s | How long that handover takes (0–10 s; `Instant` at zero) |

The handover crossfades the *colours*, not the visualiser, so it costs nothing per frame beyond two
`Color.lerp`s and works for a modded visualiser that has never heard of palettes. The hold only
starts counting once a transition has landed.

### What is remembered

The visualiser, palette, cycle toggle and both durations live in `IconsSaveManager` under
`jukebox_prefs`. Reopening the tab reads that in-memory state; save-slot serialization includes it
in the plugin payload. These preferences do not have independent per-profile disk persistence, and
switching profiles does not reload them. Three details matter when changing this payload:

- Both selections are stored **by id, not by index**, because neither list is stable: a mod can
  register a visualiser, and the palette list grows and shrinks with the profile's season unlocks.
  An id that no longer resolves leaves the default up rather than landing on whatever now occupies
  that slot.
- The key is **additive**, so `SCHEMA_VERSION` does not move. A payload written before it existed
  reads back as "no preferences saved", and an older build ignores the key instead of rejecting the
  whole payload as being from the future (which would take match history down with it).
- Only a palette picked **by hand** is remembered. The cycle calls the same selection path, and
  saving on every rotation would reopen the tab on wherever the rotation happened to be rather than
  on the palette the player chose.

Writing a preference does not touch the disk: the manager's payload is collected by the plugin save
pipeline (`IconsAndMinionsEntry.extract_save` → `SaveOrchestrator`) whenever the game saves, so
keeping it current costs one dictionary write per button press.

The MENU MUSIC toggle is deliberately **not** saved — it is scoped to the tab and released on the
way out.

## Music looping

Both tracks are seam-free loop masters, and looping is switched on **at load time** in
`AudioMgr._load_music_stream()` — not in the `.import` files. A project reimport rewrites import
options from defaults, which would silently turn the loop into a one-shot; doing it in code means it
cannot. `tools/verify_audio.gd` asserts the flag actually took.

## Verifying

```
python3 tools/run_tcg_contract_checks.py --checks audio audio_lifecycle
```

The runner creates disposable profiles, requires completion markers, and rejects runtime errors,
including errors reported during shutdown, even when the engine exits with status zero. Warnings
remain visible in the logs. The audio smoke test covers what a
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

The palette checks are in the same spirit: that the list is season-gated (a palette for a locked
season would leak content the rest of the game hides), that every palette is actually *visible* once
the authored colours have been through the brightness rules, that a cycle both advances and settles
on the palette it selected, that Rainbow's hue actually moves and keeps its two ends apart on the
wheel, and that a MENU MUSIC silence survives an audition ending but not leaving
the tab. The saved preferences are checked both ways: that they survive the serialize/deserialize
round trip, that a fresh panel comes up on the visualiser and palette that were saved, and that an id
which no longer resolves falls back to the default.

**Every visualiser is driven through the awkward feeds** — no analysis at all (the frame before the
capture produces anything), a one-band spectrum and a one-sample window (every `count - 1` divisor's
worst case), a silenced master, and a stage with no size yet. A visualiser is arithmetic over two
arrays whose length it does not control, so a divide-by-zero on a frame nobody wrote it for is the
characteristic bug, and all four of those states happen in normal play. `_draw()` really does run
under `--headless` (the canvas is still serviced), so this exercises the drawing code and not just
`push_analysis`.

`verify_audio_lifecycle.tscn` starts both music voices, overfills the SFX pool, replaces and frees
a scene-owned player, then immediately requests application shutdown. The external runner checks the
complete process log, including teardown after the scene's success marker. Its `--window-close` user
argument exercises the native-close notification path. These checks cover resource lifetime and
playback state; they do not measure audible quality or certify every operating-system audio driver.

### Seeing them

```
godot --script tools/shot_jukebox.gd     # needs a display
```

The other half — what a visualiser *looks* like — which no assertion covers. It plays a real track
through the panel, captures every visualiser to a PNG, and prints what each costs per frame. Real
music rather than a synthetic feed on purpose: a smooth test curve makes every spectrum visualiser
look good, and the contrast and smoothing constants have to be tuned against lumpy material.

Measured at 1600×860 on an integrated GPU (Radeon 780M, Compatibility renderer), every visualiser
including the shader sits between **0.77 and 1.01 ms/frame** for the whole panel. Re-run it
before/after any change to `kaleidoscope.gdshader`, the one whose cost scales with stage size.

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
