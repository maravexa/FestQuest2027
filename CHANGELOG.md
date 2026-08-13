# Changelog

All notable changes to **Icons & Minions** are recorded here. Versions follow the build number in
`Constants.BUILD_VERSION`, which is the single source of truth and is shown in-game under
Player Profile → Settings → About.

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
