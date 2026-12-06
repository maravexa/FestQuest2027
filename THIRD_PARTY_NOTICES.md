# Third-Party Notices

Icons & Minions / FestQuest 2027 includes third-party material. This file is the authoritative
record of what, from whom, and under what terms.

> Godot's `export_filter="all_resources"` does not automatically embed this file. Desktop release archives include it alongside the game. The in-game summary lives in
> `AboutScreen.LICENSE_NOTICES` (`icons_tcg/ui/about_screen.gd`), rendered in-game under
> **Player Profile → Settings → About → Licenses & Attribution**.
> **Keep the two in sync.** If you add third-party material, update both.

---

## Godot Engine

The game is built with and distributes the Godot Engine.

```
Copyright (c) 2014-present Godot Engine contributors.
Copyright (c) 2007-2014 Juan Linietsky, Ariel Manzur.
```

Licensed under the **MIT License**. The MIT licence requires that the copyright notice and
permission notice accompany the software, which is why the notice is reproduced in the About
screen and not only here. Godot also bundles its own third-party components (FreeType, Mesa,
Thorvg and others) under their respective licences; the complete text is available at
<https://godotengine.org/license> and via `Engine.get_license_text()`.

---

## Rochester GIS (full FestQuest only)

The Rochester prototype uses [USGS 3DEP](https://www.usgs.gov/3d-elevation-program)
public-domain elevations and [NYS ITS Streets](https://gis.ny.gov/streets-addresses)
(CC0 1.0) centerlines. The game modifications include reprojected/sampled terrain,
roads, and estimated bridge decks. Building meshes and district approximations are
authored, and their placement uses Microsoft Global ML Building Footprints under
the [CDLA-Permissive 2.0](https://cdla.dev/permissive-2-0/) license. The
[full text](ff27/data/rochester/ROCHESTER_BUILDING_DATA_LICENSE.txt) accompanies the
building-coverage data.

Rochester stop-control data is © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright)
under the [Open Database License 1.0](https://opendatacommons.org/licenses/odbl/1-0/).
The [scope notice](ff27/data/rochester/ROCHESTER_STOP_DATA_LICENSE.txt) and
licensed source extract in `tools/data/rochester-osm-stop-snapshot.json.gz`
accompany the adaptation. This notice does not change the license of game code
or other game databases.

### Rochester car

The Rochester starter car uses the [Spectral GT RS](https://jaronkbragg7337.github.io/spectral-gt-rs/)
by JaronKBragg7337, released under [CC0 1.0 Universal](https://creativecommons.org/publicdomain/zero/1.0/).
The project ships an [adapted GLB and source record](ff27/assets/vehicles/rochester_sedan/SOURCE.md),
not a Dodge Challenger asset.

### Rochester ground and sidewalk surfaces

[Concrete Pavement 02](https://polyhaven.com/a/concrete_pavement_02),
[Leafy Grass](https://polyhaven.com/a/leafy_grass), and [Dirt](https://polyhaven.com/a/dirt)
by Charlotte Baglioni / Poly Haven, [CC0 1.0](https://polyhaven.com/license).
See the [surface source record](ff27/assets/rochester_surfaces/SOURCES.md) for the shipped adaptations.

---

## Audio — all CC0 1.0, by policy

**Every** file under `assets/audio/` is third-party and dedicated to the public domain under
[CC0 1.0 Universal](https://creativecommons.org/publicdomain/zero/1.0/). None of it is original
work by the project author, whose contribution is implementation only — the bus layout, the sound
registry, and the per-element hookups.

**CC0 is a hard requirement for audio, not a preference.** Attribution-required licences — even
permissive ones like CC-BY — are deliberately excluded, because they turn a missed credit from
impolite into infringement, across four files of which only one reaches a player. See
`assets/audio/LICENSES.md` for the full rule.

CC0 imposes no legal attribution requirement. It is given anyway, and Kenney's requested credit is
honoured.

### Music

| File | Work | Author |
|---|---|---|
| `menu_theme.ogg` | [Medieval: The Bard's Tale](https://opengameart.org/content/medieval-the-bards-tale) | RandomMind |
| `battle_theme.ogg` | [Rock theme](https://opengameart.org/content/rock-theme) | obscure music |

### Interface & effects

| Source | Author | Note |
|---|---|---|
| [Interface Sounds](https://kenney.nl/assets/interface-sounds) | **Kenney** | kenney.nl — credit requested by the author, gratefully given |
| OpenGameArt contributions | rubberduck, Bart Kelsey, LEGIT Audio, IgnasD, faxcorp, Kistol, qubodup | |

Per-file provenance, including the original filename each clip was derived from, is recorded in
[`assets/audio/LICENSES.md`](assets/audio/LICENSES.md).

---

## UI symbol fonts — SIL Open Font License 1.1

`assets/fonts/fq_symbols_math.ttf`, `fq_symbols_misc.ttf` and `fq_symbols_extra.ttf` are **subsets**
of Noto Sans Math, Noto Sans Symbols 2 and Noto Sans Symbols, built by `tools/build_symbol_fonts.py`
and holding only the 49 glyphs this UI draws that the engine's default typeface does not contain —
arrows, geometric shapes, ★, ♥, ✓, ✕ and a handful of monochrome pictographs.

- Copyright © The Noto Project Authors — <https://github.com/notofonts>
- Licensed under the SIL Open Font License, Version 1.1 — <https://scripts.sil.org/OFL>
- Full licence text ships in the repository at `assets/fonts/LICENSE`

Unlike the audio above, this is a licence **condition** rather than a courtesy: OFL 1.1 requires the
notice to travel with the font. Because `export_filter="all_resources"` drops `.md` and plain
`LICENSE` files from the pack, the player-facing copy lives in the About screen's
"Licenses & Attribution" panel (`icons_tcg/ui/about_screen.gd` → `LICENSE_NOTICES`) — keep the two
in step.

The subsets are renamed ("FestQuest Symbols …") so a shipped file is not passed off as stock Noto.
OFL permits this; Noto declares no Reserved Font Name, so it is politeness rather than obligation.

## Character assets (full FestQuest build only)

CC0 community assets from the [MakeHuman community](http://www.makehumancommunity.org/), credited
per-asset in [`shared/data/CREDITS_makehuman.json`](shared/data/CREDITS_makehuman.json) —
143 outfits, hair and accessories.

**Not used by the standalone Icons TCG build**, whose export presets exclude
`shared/data/outfits/*` and `shared/3d/bodies/*`.

---

## Icon Brawl combat animation

Brawl adapts [Universal Animation Library](https://quaternius.itch.io/universal-animation-library),
[Universal Animation Library 2](https://quaternius.itch.io/universal-animation-library-2), and the
[Ultimate Animated Character Pack](https://quaternius.com/packs/ultimatedanimatedcharacter)
by Quaternius under [CC0 1.0 Universal](https://creativecommons.org/publicdomain/zero/1.0/).
See [the exact clip and file provenance](docs/games/icon-brawl/animation-provenance.md).

---

## FestQuest Rochester architecture

The urban entrance adapts one geometry module and its 1K material from Poly
Haven's [Modular Urban Apartments Facade](https://polyhaven.com/a/modular_urban_apartments_facade),
under [CC0 1.0](https://polyhaven.com/license). See
[exact source and processing](ff27/assets/rochester_architecture/SOURCES.md).
This module is used in the full Overworld, not standalone mini-games.

---

## Adding third-party material

1. Confirm the licence is neither share-alike nor non-commercial (see
   `assets/audio/LICENSES.md`).
2. Record it here **and** in the per-domain licence file for that asset type.
3. If it ships in the standalone, add it to `AboutScreen.LICENSE_NOTICES` as well — otherwise the
   attribution never reaches a player.
