# Shipped DeckDefinition `.tres` decks

Hand-authored `DeckDefinition` resources, grouped into folders by rarity pool / role.
Consumers load these by directory path (see the reader map below).

## Twin folders (byte-identical duplicate content)

Three folder pairs currently hold **byte-identical** copies of the same decks. The two
copies exist because different consumers reference the same content set under a
context-appropriate name — one name for the deck-builder/collection view, another for
the tournament/starter role — but the split was implemented by **physically copying the
files** rather than sharing a single source.

| Pool A (rarity/collection name)      | Pool B (role name)                | Files | md5 status                    |
|--------------------------------------|-----------------------------------|-------|-------------------------------|
| `exotic/`                            | `tournament/`                     | 12    | identical (verified)          |
| `s26/exotic/`                        | `s26/tournament/`                 | 7     | identical (verified)          |
| `common/`                            | `s25_starter_decks/`              | 6     | identical (verified)          |

(25 duplicate files total.)

### Why both copies are read

- `icons_tcg/scripts/deck_builder_controller.gd` — the Deck Editor browses **both** members
  of each pair as separate labelled groups (`EXOTIC` + `TOURNAMENT`, `COMMON` + `S25 Starter
  Decks`, `S26 EXOTIC` + `S26 TOURNAMENT`), so both folders surface in the picker.
- `icons_tcg/scripts/tournament_leader_controller.gd` — reads only `exotic/`
  (`EXOTIC_DECK_DIR`) as the LAN tournament Exotic-bot deck pool.
- `shared/util/dev_cheats.gd` — reads only `exotic/` (`DEFAULT_DECKS_DIR`).
- `icons_tcg/scripts/profile_bar.gd` — reads only `common/` (`COMMON_DECK_DIR`) for the
  first-run per-guild default decks.
- `icons_tcg/scripts/guild_select_controller.gd` — reads `s25_starter_decks/` (and
  `s26_starter_decks/`) for per-guild starter decks.

## ⚠ Silent-divergence hazard

Because each twin pair is a physical copy, **editing one folder's deck does not update its
twin.** A balance tweak or card swap applied to `exotic/foo.tres` will silently leave
`tournament/foo.tres` on the old contents (and vice-versa), so the deck-builder view and the
tournament/starter view can drift out of sync without any error.

When touching one of these decks, apply the identical change to its twin, or re-copy the
whole folder afterward, until the duplication is removed.

## Recommended future consolidation

Collapse each pair to a **single source** and have the second consumer reference the same
folder (or an explicit alias list), rather than a copy. This needs care: several controllers
hard-code these directory paths, so a consolidation must repoint every reader listed above at
once. Do **not** delete a folder without repointing its readers first.

_Do not delete these folders as part of unrelated work — the duplication is load-bearing for
the current path-based loaders._
