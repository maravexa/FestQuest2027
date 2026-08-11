# Audio asset licenses

Every file under `assets/audio/` is **CC0 1.0 Universal (public domain dedication)** —
no attribution is legally required, and none of it carries a share-alike or
non-commercial restriction. The credits below are kept anyway, both because it is the
decent thing to do and because they are the provenance record for swapping a
placeholder out later.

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
| `battle_theme.ogg` | [Fast fight / battle music (looped)](https://opengameart.org/content/fast-fight-battle-music-looped) (`fight_looped.wav`) | XCVG | CC0 |

Both sources ship a **seam-free loop master**, which is why these two were picked over
better-known CC0 tracks that only exist as a one-shot render. Looping is switched on at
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
| `fire.ogg` | FIRE | [80 CC0 RPG SFX](https://opengameart.org/content/80-cc0-rpg-sfx) | `spell_fire_03.ogg` | rubberduck | CC0 |
| `storm.ogg` | STORM | [Digital Audio](https://kenney.nl/assets/digital-audio) | `zap1.ogg` | Kenney | CC0 |
| `frost.ogg` | FROST | [Freeze Spell](https://opengameart.org/content/freeze-spell-0) | `freeze.wav` | Sound Spark LLC | CC0 |
| `poison.ogg` | POISON | 80 CC0 RPG SFX | `creature_slime_02.ogg` | rubberduck | CC0 |
| `magic.ogg` | MAGIC | [Magic Spell SFX](https://opengameart.org/content/magic-spell-sfx) | `magical_1.ogg` | Bart Kelsey | CC0 |
| `physical.ogg` | PHYSICAL | [Impact Sounds](https://kenney.nl/assets/impact-sounds) | `impactPunch_heavy_001.ogg` | Kenney | CC0 |
| `heal.ogg` | HEAL | [Cure Magic](https://opengameart.org/content/cure-magic) | `Cure1.wav` | Kistol | CC0 |
| `sanguine.ogg` | SANGUINE | [Energy Drain](https://opengameart.org/content/energy-drain) | `qubodup-PowerDrain.ogg` | qubodup | CC0 |
| `hex.ogg` | HEX | Magic Spell SFX | `magical_4.ogg` | Bart Kelsey | CC0 |
| `shred.ogg` | SHRED | 80 CC0 RPG SFX | `blade_02.ogg` | rubberduck | CC0 |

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

- **Kenney packs** (Interface Sounds, Digital Audio, Impact Sounds) — CC0 1.0,
  <https://creativecommons.org/publicdomain/zero/1.0/>. Kenney asks for an optional
  credit to "Kenney" / <https://www.kenney.nl>.
- **OpenGameArt submissions** — each linked page states CC0 1.0 as its license.

## Adding or replacing a sound

1. Drop the new file at the same path (Ogg Vorbis, 44.1 kHz stereo, peak ≈ −1.5 dBFS).
2. If the source is not CC0, add its real license here **and** check it against the
   project's distribution terms before committing — nothing in this tree may be
   share-alike or non-commercial.
3. Nothing else to register: `AudioMgr.SOUNDS` resolves by path, so an in-place swap
   needs no code change. A *new* sound needs one row in `AudioMgr.SOUNDS`.
