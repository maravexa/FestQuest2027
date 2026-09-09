# Icons & Minions

**A tactical card game about festival performers, cooks, pirates and the undead.**

`0.6.3-Alpha` · Godot 4.7 · Windows & Linux · single-player and LAN multiplayer

---

## What this is

Icons & Minions is a Gwent-style card battler. You field creatures across two rows, flip them
between **Attack** and **Defense** stances, equip them with gear, and win by outlasting your
opponent rather than by racing them down.

Three things give it its shape:

- **Living types.** Every creature is Living, Undead or Mech, and healing behaves differently for
  each — a heal spell is a weapon against the Undead.
- **Stances.** Each creature has a different ability, element and stat line in each stance.
  Half of playing well is deciding what to flip and when.
- **Elements.** Fire, Poison, Frost, Storm, Physical, Magic and Heal stack on their targets and
  interact with resistances, so damage is rarely just a number.

The card game ships standalone, but it is extracted from a larger project — **FestQuest 2027**, a
3D overworld RPG in which this is a game the protagonist plays. See
[CLAUDE.md](CLAUDE.md) if you're interested in that.

## This is an alpha

It is playable start to finish, and it is not finished.

- **Season 25 only.** Season 25 is complete: 196 cards across six guilds, a full bounty-board
  campaign, and a tournament bracket. Season 26 exists but is switched off in this build — its art
  is 22% complete, and unlocking it would have handed you coloured placeholders as a reward.
- Read [KNOWN_ISSUES.md](KNOWN_ISSUES.md) before filing a bug — several rough edges are already
  documented there.
- [CHANGELOG.md](CHANGELOG.md) records what changed and why.

## Download and run

Grab the latest build from the [Releases page](../../releases).

| Platform | File |
|---|---|
| Linux | `IconsTCG_0.6.3-Alpha.x86_64` |
| Windows | `IconsTCG_0.6.3-Alpha.exe` |

Single self-contained executable — no installer, no runtime to fetch. Saves live in your user
data directory, not next to the binary.

**Minimum specs.** The target is deliberately low. An OpenGL 3.3 GPU (2012-era integrated
graphics is fine), a dual-core CPU, and about 300 MB of RAM in play. The renderer is Godot's
Compatibility backend; there is no 3D in the card game.

## Playing

| | |
|---|---|
| **Campaign** | The bounty board. Work up through Common → Odd → Rare → Exotic → Tournament, unlocking cards and doubloons as you go. |
| **Quickplay** | A single match against a chosen guild's AI. |
| **Multiplayer** | LAN. One player hosts, the other joins from the server browser; a third can spectate. Deck lists are exchanged on connect. |
| **Deck Builder** | 40-card Standard, 80-card XL, or Rainbow across multiple guilds. |
| **Card Browser** | Every card you've unlocked, with full stat and ability detail. |

Five AI personalities (All-In, Defensive, Control, Attrition, Countersteal) drive opponents, and
some Icons switch personality mid-match when the board turns against them.

## Building from source

```bash
git clone <this repo>
godot --headless --import          # first run: import assets
godot                              # open in the editor
```

Requires **Godot 4.7** (no C#, no GDExtension — GDScript only).

To export the standalone card game rather than the full FestQuest build:

```bash
mkdir -p build/iconstcg
godot --headless --export-release "Icons TCG — Linux"    # or "Icons TCG — Windows"
```

The standalone is selected by the `tcg_only` export feature tag; every runtime difference runs
through `shared/util/build_profile.gd`. See
[docs/systems/build/icons-tcg.md](docs/systems/build/icons-tcg.md) — read it before touching either
export preset.

## Repository layout

| Path | |
|---|---|
| `icons_tcg/` | The card game: match engine, AI, UI, screens |
| `shared/` | Cross-layer code and all card data (`shared/data/cards/`) |
| `autoloads/` | Singletons — constants, card database, collection, currency, saves |
| `docs/` | Architecture references, one per system |
| `docs/audit/` | The pre-launch audit this release was built from |
| `tools/tcg_sim/` | Headless AI-vs-AI simulator used for balance work |
| `ff27/`, `empire_icon/`, `icons_td/`, `icon_arena/`, `icon_brawl/` | The other game layers, not part of the standalone |

`CLAUDE.md` is the full technical specification.

## Modding

The game loads content packs from `user://mods/`. Cards, cosmetics and themes are JSON plus
images — no code required. See [docs/modding/](docs/modding/).

## Licence

**WTFPL v2** — see [LICENSE](LICENSE). You just do what the fuck you want to.

Bundled third-party material keeps its own terms: the Godot Engine is MIT, and **all audio is
third-party CC0** by RandomMind, XCVG, Kenney, rubberduck, Bart Kelsey, LEGIT Audio, IgnasD,
faxcorp, Kistol and qubodup. Full record in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md), and in-game under
Player Profile → Settings → About.
