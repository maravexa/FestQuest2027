# Changelog

All notable changes to **Icons & Minions** are recorded here. Versions follow the build number in
`Constants.BUILD_VERSION`, which is the single source of truth and is shown in-game under
Player Profile → Settings → About.

---

## Unreleased

---

## 0.4.3-Alpha — profiles, and a balance pass

Several profiles on one device, a Profile Manager to keep them straight, and a round of card
balance across the Bards College and the rarity tiers.

### Added

- **Multiple profiles.** The game can now hold as many saved profiles as you like and switch
  between them at any time from the menus — no restart, no reinstall. Each keeps its own cards,
  decks, doubloons, stats, achievements, custom cards and cosmetics.
- **Profile Manager**, a new sub-menu at Player Profile → Settings. It lists every profile on the
  device (avatar, name, when you last played it) and gathers every whole-profile action in one
  place: **Switch**, **New Profile**, **Export**, **Import**, **Refresh Active** and **Delete**.
  Refresh, Export, Import and Delete used to be four loose buttons on the Settings tab; with more
  than one profile around, each of them needs to say *which* profile it means.
- **Export any profile**, not only the one you are playing. Backing up an old account no longer
  means switching to it first.

### Changed

- **Importing a profile whose name is already on this device now asks what you meant** — *Replace*
  (restore over it) or *Add as New* (import a second profile beside it), instead of silently
  overwriting the local profile of that name.
- **Deleting a profile no longer drops you to the first-run prompt** unless it was your last one.
  Delete the profile you are playing and the next most recent one takes over.
- Creating a profile with a name you already have no longer moves into — and overwrites — the
  existing profile's save. It gets its own storage.

### Balance — Bards College

- **Fire Dance** goes from 1 copy to 3 (its Odd-rarity maximum) in the **Bards College starter
  deck**, trading out 2 Murkwater Wine. The starter had almost no way to push damage; it now opens
  with three castings of a board-wide burn.
- **Tangled Silks** is now **Odd** rarity and stuns for **2 turns** (was Common, 1 turn). As a
  Common it was a one-turn tap you could run five of — the same effect Ring Toss carries as a
  rider. It is now the guild's dedicated single-target lock, at 3 copies.
- **Ring Toss** now **hits the target and both of its row neighbours for 2 physical damage each**,
  and stuns **only the target**, for **1 turn** (was 2 physical to one target, stun 2 turns).
  Unlike Chain Lightning, the neighbours take the full damage rather than half. The stun
  deliberately does not spread — a three-wide stun plus three-wide damage would leave Tangled
  Silks with no reason to exist.

### Balance — rarity pass

- **Fortify** (Imperial Legion) is now **Odd** rarity, matching **Arcane Barrier**, the Mages Guild
  card it mirrors. Both are the same effect — 50% damage resistance to your whole side — and there
  was no reason one of them cost a Rare slot and the other did not. Side effect: the Imperial
  Legion starter deck's two copies of Fortify are now legal (Odd allows 3, Rare allowed 1).
- **Slippin Cyd** and **Oak Witch Hannah** (Trashfighters) swap rarities — Cyd becomes **Exotic**,
  Hannah becomes **Rare**. The guild had two Exotic witches; it now has one.
- **Decks reseeded around that swap.** Slippin Cyd is now an Exotic-only pick: he is out of the
  Trashfighters **starter deck** and out of every Common, Odd and Rare bounty deck, with Oak Witch
  Hannah taking his slot in each. Both still appear together in the Exotic and Tournament decks.

### Season 26 (still switched off)

- **Flamesurfer Michalena is now Flamesurfer Michelena** — card name, id, creature tag and filename.
- **The 126 Season 26 Minion, Gear and Special cards with no art yet have been removed**, ahead of
  reauthoring that half of the season. Icons all stay (art or not), as does every card that already
  has art, so what remains is 125 cards: 83 Icons, 28 Minions and 14 Gear — every one of the
  non-Icons illustrated. Season 26 decks still reference the removed cards and will be rebuilt
  alongside the new ones.

### Fixed

- Card art variant (theme) choices leaked between profiles: they were never reloaded when the
  saved data was refreshed, so one profile's per-card themes could paint another's cards and be
  written into its file.

---

## 0.4.2-Alpha — first public alpha

The first build published outside the project. Focused on making the game honest about what it
is, and small enough to run on modest hardware.

### Season 26 is not in this build

Season 26 (Vampirates) is **switched off**. Its card art is 22% complete — 196 of its 251 cards
have no illustration yet — so unlocking it would have handed you a set of coloured placeholders as
the reward for finishing Season 25. Season 25 is complete and is the whole of this alpha.

S26 returns when its art is finished and it has been balance-tested. Nothing is lost in the
meantime: progress on the Season 25 board is kept.

### Added

- **New battle music.** "Rock theme" by **obscure music** (CC0) — 1:07, replacing the
  25-second placeholder.
- **Licenses & Attribution** panel in the About screen. The game's audio is entirely third-party
  CC0 work and now says so in the build itself rather than only in the repository, since `.md`
  files are not exported and never reach a player.
- **Audio is now formally CC0-only**, documented as a hard rule in `assets/audio/LICENSES.md`.
  Attribution-required licences are excluded even when otherwise compatible: under CC0 a missed
  credit is impolite, under CC-BY it is infringement.
- `THIRD_PARTY_NOTICES.md`, `CHANGELOG.md` and `KNOWN_ISSUES.md`.
- **Jukebox**, a new Player Profile tab between Gallery and Settings: browse every music track and
  sound effect in the game, play any of them, and watch a live visualiser. **Ten visualisations
  ship** — Waveform, Spectrum Bars, Radial Spectrum, Circular Wave, Kaleidoscope, Vectorscope,
  Pulse Rings, Particle Splash, Starfield Tunnel and Spectrogram — and custom ones can be
  registered by mods.
- **Jukebox colour palettes.** A second selector repaints whichever visualiser is up: the screen's
  own gold, a Rainbow that walks the hue wheel, or the colours of any guild from a season you have
  unlocked. Cycle rotates through them on a timer you set, with a fade you set. Your visualiser,
  palette and cycle settings are remembered per profile.
- **A MENU MUSIC toggle in the Jukebox**, so the game's ambient loop can be silenced while you
  listen to a sound effect. It is released when you leave the tab.
- **A speaker button on the top bar** — on the Icons & Minions bar between `>_` and DECK, and in a
  match beside the Exit button. It opens the same volume/mute panel as every other audio setting,
  and shows crossed-out while the game is muted, so the mixer is one click away from anywhere.

### Changed

- **Memory use roughly halved.** Card art is now loaded on demand and held in a bounded cache
  instead of loading the entire catalogue at startup and keeping it forever. Measured on a
  headless run: 400 MiB → 112 MiB at startup, and 400 MiB → 218 MiB after browsing every card in
  the game.
- **The concept-art gallery no longer holds full-resolution images to draw thumbnails**, which cost
  296 MiB for one season. Thumbnails are downscaled to the size actually displayed: 296 MiB → 35 MiB.
  Opening an image still shows it at full resolution.
- Startup no longer spends ~2 seconds pre-loading card art that the title screen does not display.
- Audio credits corrected: "Music" and "Sound Design" were attributed to the project author over
  third-party CC0 work. They now credit RandomMind, XCVG, Kenney, rubberduck, Bart Kelsey,
  LEGIT Audio, IgnasD, faxcorp, Kistol and qubodup.
- **Four element attack sounds re-sourced** (all CC0, as ever). Lightning now cracks instead of
  thudding, fire has body instead of hissing, frost shatters instead of fading in, and a physical
  hit has a snap on top of the thump. The remaining six are still placeholders.

### Fixed

- The release build printed developer diagnostics to the terminal on every launch — including the
  raw contents of your save file and absolute paths to your home directory. Diagnostics are now
  off in release builds entirely.
- 235 "card art not found" warnings per launch collapsed into a single summary line.
- 72 stale resource references across 36 card definitions, which produced load warnings on every
  launch.
- Removed an orphaned developer test scene that shipped in the build.

### Developer-facing

- `/vampirates26` — dev-console cheat revealing Season 26 for authoring and balance testing.
  `Constants.S26_RELEASED` is the single switch that ships the season for real.
- `BuildProfile.card_texture_cache_cap()` — one place to retune the resident card-art budget.
- `docs/audit/` — the full pre-launch audit this release was built from: 97 findings across seven
  areas, a remediation plan, a hardware-tier memory budget, and every measurement command.

---

## 0.4.1-Alpha and earlier

Internal development builds. No changelog was kept; the project history is in the git log.
