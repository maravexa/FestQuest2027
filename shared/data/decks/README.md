# Shipped DeckDefinition `.tres` decks

Hand-authored `DeckDefinition` resources, grouped into folders by rarity pool / role.
Consumers load these by directory path (see the reader map below).

## The S25 Campaign bounty pools (`common/`, `odd/`, `rare/`, `exotic/`, `tournament/`)

Each of these folders is one Campaign tier's opponent pool. It holds eight named encounters plus **18 original decks —
three archetype decks per S25 guild** (6 guilds × 3 archetypes). `CampaignMainController`
rolls a random deck from the tier's folder for each bounty and rotates the poster art
through that deck's tier-appropriate creatures, so every archetype gets its own line-up of
faces. Filenames are `<guild>_<archetype>.tres`; `deck_name` carries the tier prefix that
`DeckDefinition._name_tier()` parses (e.g. `"RARE - Hearty Chefs"`).

Every deck is 40 cards, single-guild, and legal under `Constants.DECK_RULES[STANDARD]`.
The hand-balanced `exotic/` archetypes are the source of truth. Run
`python3 tools/tcg_sim/sync_s25_campaign_decks.py` as a drift check, or add `--write` to sync the
`tournament/` twins and rebuild the lower learning tiers. The original eighteen Exotic/Tournament packages use a pure Minion
pillar: 10 copies of its COMMON Minion plus 10 copies of its paired ODD Minion from
`Constants.MINION_PILLARS`.
The per-tier slot template (Icons / Minions / Gear / Specials) is:

| Tier         | Icons                    | Minions | Gear | Specials | Poster playlist |
|--------------|--------------------------|---------|------|----------|-----------------|
| `common`     | 2–4 RARE                 | 20      | 8–10 | 8        | the COMMON minions |
| `odd`        | 2–4, mostly RARE         | 20      | 8–10 | 8        | the signature ODD minion |
| `rare`       | 4 (usually 3 RARE + 1 EXOTIC) | 20 | 8 | 8        | its RARE Icons |
| `exotic`     | 5, hand-balanced         | 20      | hand-balanced | hand-balanced | its EXOTIC Icons |
| `tournament` | (mirror of `exotic/`)    | —       | —    | —        | its EXOTIC Icons |

Common is predominantly Common/Odd and uses one upgraded signature Special only in the four weakest
packages. Odd normally adds one Rare Special; those same packages get two and introduce up to two
of their Exotic template's Icons. Rare uses four Icons, three Rare Specials, and the guild amulet
(Rare for Bards/Mages/Gourmet, Exotic for the other three guilds). Its remaining support stays
Common/Odd. The measured exceptions live beside the base budgets in the sync script, keeping power
and rules density controlled while each deck converges on its Exotic themes.

The archetype roster and its rationale live in
`docs/games/icons-tcg/campaign-and-content.md` → "S25 Campaign deck archetypes". Every supported S25 Campaign card appears in at least one of these decks (196 definitions; the retained historical `giant_skeleton` identity is explicitly excluded).

## The S25 XL bounty pools (`xl/`)

DeckXL mode: 80-card decks under `Constants.DECK_RULES[XL]` (every Standard copy cap doubled —
minions 20/20, support 10/6, and RARE/EXOTIC cards and Icons 2 each). Any two legal Standard decks
can therefore be combined without a copy-count violation. Five build-style folders, all generated
by the [XL deck tooling](../../../tools/tcg_sim/xl/README.md):

| Folder | Decks | Build style |
|---|---|---|
| `xl/pillarmax/` | 18 | one guild, one heavily concentrated minion pillar (20 COMMON + 10 ODD copies) |
| `xl/mono_duo/` | 18 | one guild, two pillars blended |
| `xl/mono_trio/` | 6 | one guild, all three pillars balanced |
| `xl/duo/` | 135 | two guilds, one pillar each (every guild-pair × pillar-pair permutation) |
| `xl/rainbow/` | 6 | cross-faction exploit decks, one per audited OP synergy (DeckMode.RAINBOW) |

`CampaignMainController.XL_TIER_POOLS` unions these folders into the S25 XL board's per-tier
opponent pools (Common = pillarmax only, up to Exotic/Tournament = everything incl. rainbow).
The Deck Editor browses all five as `XL *` groups. `deck_name` carries an `XL <STYLE> - ` prefix,
which is deliberately NOT a rarity-tier prefix — poster art falls back to each deck's Icons.

## Twin folders (duplicated deck contents)

Two folder pairs hold duplicate copies of the same decks. The two copies exist because
different consumers reference the same content set under a context-appropriate name — one
name for the deck-builder/collection view, another for the tournament role — but the split
was implemented by **physically copying the files** rather than sharing a single source.

| Pool A (rarity/collection name)      | Pool B (role name)                | Files | Status                              |
|--------------------------------------|-----------------------------------|-------|-------------------------------------|
| `exotic/`                            | `tournament/`                     | 26    | identical `card_ids`; `deck_name` differs only in its tier prefix (`EXOTIC - ` vs `TOURNAMENT - `) |
| `s26/exotic/`                        | `s26/tournament/`                 | 7     | byte-identical (verified)           |

(33 duplicate files total, including the eight named S25 pairs.)

`common/` and `s25_starter_decks/` used to be a third such pair. They are no longer twins:
`common/` became the Campaign's Common-tier bounty pool (18 archetype decks) while
`s25_starter_decks/` keeps its six faction-named starter decks, which is what both the
first-run profile grant and Quickplay hand out.

### Why both copies are read

- `icons_tcg/scripts/deck_builder_controller.gd` — the Deck Editor browses **both** members
  of each pair as separate labelled groups (`EXOTIC` + `TOURNAMENT`, `S26 EXOTIC` +
  `S26 TOURNAMENT`), so both folders surface in the picker.
- `icons_tcg/scripts/campaign_main_controller.gd` — reads all five S25 tier folders (and
  their `s26/` counterparts) as the bounty-board opponent pools.
- `icons_tcg/scripts/tournament_leader_controller.gd` — reads only `exotic/`
  (`EXOTIC_DECK_DIR`) as the LAN tournament Exotic-bot deck pool.
- `shared/util/dev_cheats.gd` — reads only `exotic/` (`DEFAULT_DECKS_DIR`).
- `icons_tcg/scripts/profile_bar.gd` — reads `s25_starter_decks/` (`STARTER_DECK_DIR`) for
  the first-run per-guild default decks.
- `icons_tcg/scripts/guild_select_controller.gd` — reads `s25_starter_decks/` (and
  `s26_starter_decks/`) for per-guild starter decks.

## ⚠ Silent-divergence hazard

Because each twin pair is a physical copy, **editing one folder's deck does not update its
twin.** A balance tweak or card swap applied to `exotic/foo.tres` will silently leave
`tournament/foo.tres` on the old contents (and vice-versa), so the deck-builder view and the
tournament view can drift out of sync without any error.

When touching one of these decks, apply the identical change to its twin, or re-copy the
whole folder afterward, until the duplication is removed.

## Recommended future consolidation

Collapse each pair to a **single source** and have the second consumer reference the same
folder (or an explicit alias list), rather than a copy. This needs care: several controllers
hard-code these directory paths, so a consolidation must repoint every reader listed above at
once. Do **not** delete a folder without repointing its readers first.

_Do not delete these folders as part of unrelated work — the duplication is load-bearing for
the current path-based loaders._

## Named S25 encounters

`named_*.tres` resources are generated from `tools/tcg_sim/named_s25_decks.json` by `sync_named_s25_decks.py`. Each named leader has one legal 40-card roster per tier, explicit difficulty and a fixed portrait. Existing archetype paths remain supported. See [the balance playtest contract](../../../docs/games/icons-tcg/balance-playtest.md).
