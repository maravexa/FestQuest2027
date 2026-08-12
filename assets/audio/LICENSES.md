# Audio asset licenses

**CC0 ONLY. This is a hard rule, not a preference.**

Every file under `assets/audio/` is **CC0 1.0 Universal (public domain dedication)** — no
attribution is legally required, and nothing here carries a share-alike or non-commercial
restriction. The credits below are kept anyway, both because it is the decent thing to do
and because they are the provenance record for swapping a placeholder out later.

**Do not add attribution-required audio, even permissive licences like CC-BY.** A CC-BY
track was briefly used here and then removed: the licence itself was compatible, but it
made a correct credit a *condition of shipping*, spread across four files, one of which
(`AboutScreen.LICENSE_NOTICES`) is the only copy that reaches a player because
`export_filter="all_resources"` drops `.md`. Under CC0 a missed credit is impolite; under
CC-BY it is infringement. The project takes the safer invariant: if it is not CC0, it does
not go in this tree.

These are **proof-of-concept placeholders**. They are here so the audio *pipeline*
(buses, `AudioMgr`, the settings UI, the call sites) can be built and heard against
real sound. Expect to replace most of them with authored audio before ship; the file
names are the contract, so a replacement only has to keep the path.

Every clip was re-encoded to Ogg Vorbis and peak-normalised to −1.5 dBFS
(sfx `-q:a 4`, music `-q:a 5`). Per-sound loudness trim lives in
`AudioMgr.SOUNDS` (`db`), not in the files, so a re-import never loses the mix.

---

## Music — `assets/audio/music/`

| File | Source | Author | License |
|------|--------|--------|---------|
| `menu_theme.ogg` | [Medieval: The Bard's Tale](https://opengameart.org/content/medieval-the-bards-tale) (`Loop_The_Bards_Tale.wav`) | RandomMind | CC0 |
| `battle_theme.ogg` | [Rock theme](https://opengameart.org/content/rock-theme) | obscure music | CC0 |

`menu_theme.ogg` ships a **seam-free loop master**, which is why it was picked over
better-known tracks that only exist as a one-shot render.

`battle_theme.ogg` does **not**: its only source is a 320 kbps MP3 one-shot render, so two
compromises apply. It is a lossy-to-lossy transcode (MP3 → Vorbis), and its loop has an
audible seam — the render fades to near-silence (−36.8 dBFS over the last 0.3 s) and then
restarts at −21.4 dBFS, so the join breathes rather than clicks. Acceptable for a
placeholder; a replacement should prefer a real loop master. Looping is switched on at
load time in `AudioMgr._load_stream()` rather than in the `.import` files, so re-importing
the project can't silently break the loop.

## Sound effects — `assets/audio/sfx/`

### `ui/` — menu chrome

| File | Source pack | Original | Author | License |
|------|-------------|----------|--------|---------|
| `click.ogg` | [Interface Sounds](https://kenney.nl/assets/interface-sounds) | `click_001.ogg` | Kenney | CC0 |
| `back.ogg` | Interface Sounds | `back_002.ogg` | Kenney | CC0 |
| `error.ogg` | Interface Sounds | `error_004.ogg` | Kenney | CC0 |
| `toggle.ogg` | Interface Sounds | `toggle_001.ogg` | Kenney | CC0 |
| `confirm.ogg` | Interface Sounds | `confirmation_002.ogg` | Kenney | CC0 |

### `element/` — one per `Constants.ElementType`

| File | Element | Source pack | Original | Author | License |
|------|---------|-------------|----------|--------|---------|
| `fire.ogg` | FIRE | [Fire Staff Sound Effects](https://opengameart.org/content/fire-staff-sound-effects) | `LEGIT_FIR_Fire_Staff 11-Audio.wav` | LEGIT Audio | CC0 |
| `storm.ogg` | STORM | [Electricity Game Sound Pack](https://opengameart.org/content/electricity-game-sound-pack) | `groundhit.wav` | faxcorp | CC0 |
| `frost.ogg` | FROST | [Ice breaking/shattering](https://opengameart.org/content/ice-breakingshattering) | `LedasLuzta33.ogg` | IgnasD | CC0 |
| `poison.ogg` | POISON | 80 CC0 RPG SFX | `creature_slime_02.ogg` | rubberduck | CC0 |
| `magic.ogg` | MAGIC | [Magic Spell SFX](https://opengameart.org/content/magic-spell-sfx) | `magical_1.ogg` | Bart Kelsey | CC0 |
| `physical.ogg` | PHYSICAL | [100 CC0 SFX #2](https://opengameart.org/content/100-cc0-sfx-2) | `sfx100v2_hit_02.ogg` | rubberduck | CC0 |
| `heal.ogg` | HEAL | [Cure Magic](https://opengameart.org/content/cure-magic) | `Cure1.wav` | Kistol | CC0 |
| `sanguine.ogg` | SANGUINE | [Energy Drain](https://opengameart.org/content/energy-drain) | `qubodup-PowerDrain.ogg` | qubodup | CC0 |
| `hex.ogg` | HEX | Magic Spell SFX | `magical_4.ogg` | Bart Kelsey | CC0 |
| `shred.ogg` | SHRED | 80 CC0 RPG SFX | `blade_02.ogg` | rubberduck | CC0 |

#### The 2026-08 element pass — and what still needs an ear

Four elements were re-sourced because the clip behind them was not the sound its element names.
Each replacement is a single CC0 source, trimmed to its useful window and peak-normalised — no
layering, no synthesis — so the provenance above stays exact. The old clip and the new one were
compared on properties that can be measured rather than argued about: total length, time-to-peak
(a hit needs a fast attack; ambience ramps), crest factor, spectral centroid, and the share of
energy below 500 Hz / above 4 kHz.

| Element | Was | Why it was wrong | Now |
|---------|-----|------------------|-----|
| STORM | Kenney `zap1.ogg` | a 459 Hz thud, 98% of its energy below 500 Hz and a 122 ms ramp — a synth bass hit, with no crack anywhere in it | a real electrical discharge: 8 ms attack, 87% above 4 kHz |
| FIRE | rubberduck `spell_fire_03.ogg` | a thin hiss (13% below 500 Hz) — a generic magic whoosh that happened to be filed under fire | a designed fire whoosh with body *and* sizzle (36% low, 13% high) |
| FROST | Sound Spark `freeze.wav` | ramped for 910 ms before anything happened — a freezing-over wash, not an impact | a literal ice shatter, 31 ms attack |
| PHYSICAL | Kenney `impactPunch_heavy_001.ogg` | 99% of its energy below 500 Hz, centroid 105 Hz — a muffled thump with no snap on top | a 25 dB-crest impact with body and mid presence |

**Still placeholders, flagged for review:** `magic`, `hex`, `heal`, `sanguine`, `poison`, `shred`.
These are *abstract* — there is no real-world referent to check a candidate against the way there is
for fire or a punch — and no CC0 candidate was found that is clearly better rather than merely
different. They are literal to their names as far as the sources go (an arcane shimmer, a drain, a
slime bubble, a blade), so they were left alone rather than swapped for the sake of it. `magic` is
the weakest of the six on paper: centroid 1140 Hz with nothing above 4 kHz, which is dark for
something described as a shimmer.

**These four were chosen by measurement, not by ear** — the numbers say they are the right *kind* of
sound, they cannot say whether they are the right *sound*. Audition them in Player Profile →
Jukebox → EFFECTS before treating this pass as finished.

### `match/` — Icons TCG match beats

| File | Source pack | Original | Author | License |
|------|-------------|----------|--------|---------|
| `card_play.ogg` | Interface Sounds | `drop_002.ogg` | Kenney | CC0 |
| `creature_death.ogg` | 80 CC0 RPG SFX | `creature_die_01.ogg` | rubberduck | CC0 |
| `shield_break.ogg` | Interface Sounds | `glass_003.ogg` | Kenney | CC0 |
| `turn_start.ogg` | Interface Sounds | `bong_001.ogg` | Kenney | CC0 |
| `victory.ogg` | Digital Audio | `powerUp2.ogg` | Kenney | CC0 |
| `defeat.ogg` | Digital Audio | `lowDown.ogg` | Kenney | CC0 |

---

## Upstream license texts

- **Kenney packs** (Interface Sounds, Digital Audio) — CC0 1.0,
  <https://creativecommons.org/publicdomain/zero/1.0/>. Kenney asks for an optional
  credit to "Kenney" / <https://www.kenney.nl>.
- **OpenGameArt submissions** — each linked page states CC0 1.0 as its license.

## Adding or replacing a sound

1. Drop the new file at the same path (Ogg Vorbis, 44.1 kHz stereo, peak ≈ −1.5 dBFS).
2. **If the source is not CC0, do not commit it.** Not CC-BY, not CC-BY-SA, not
   non-commercial, not "free for indie use". CC0 or nothing — see the rule at the top of
   this file. Record the source and author here regardless, as provenance.
3. Nothing else to register: `AudioMgr.SOUNDS` resolves by path, so an in-place swap
   needs no code change. A *new* sound needs one row in `AudioMgr.SOUNDS`.
