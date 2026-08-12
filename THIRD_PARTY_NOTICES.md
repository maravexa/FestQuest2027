# Third-Party Notices

Icons & Minions / FestQuest 2027 includes third-party material. This file is the authoritative
record of what, from whom, and under what terms.

> **This file does not ship.** Godot's `export_filter="all_resources"` excludes `.md` files, so
> nothing here reaches the player's machine. The shipping copy lives in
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

## Character assets (full FestQuest build only)

CC0 community assets from the [MakeHuman community](http://www.makehumancommunity.org/), credited
per-asset in [`shared/data/CREDITS_makehuman.json`](shared/data/CREDITS_makehuman.json) —
143 outfits, hair and accessories.

**Not used by the standalone Icons TCG build**, whose export presets exclude
`shared/data/outfits/*` and `shared/3d/bodies/*`.

---

## Adding third-party material

1. Confirm the licence is neither share-alike nor non-commercial (see
   `assets/audio/LICENSES.md`).
2. Record it here **and** in the per-domain licence file for that asset type.
3. If it ships in the standalone, add it to `AboutScreen.LICENSE_NOTICES` as well — otherwise the
   attribution never reaches a player.
