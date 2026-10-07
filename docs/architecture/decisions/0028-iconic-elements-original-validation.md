# ADR 0028: IconicElements original-content validation

Status: accepted

Date: 2026-10-04

## Context

The requested validation baseline is openEtG's `src/vanilla/cards.csv` and `src/vanilla/Decks.json`. These use the Original rules, while the initial Godot prototype approximated a small subset of the Open rules. Importing the original names and costs into that approximation would not validate their actual abilities or interactions.

## Decision

Make the pinned Original catalogue and decks the active IconicElements content. Preserve the Icons converter and its user overrides as dormant development inputs. Original gameplay never reads those overrides or registers its definitions into the shared CardDatabase. Assign reproducible temporary S25/S26 Icons art donors independently of each original card's identity and behavior; S27 stays excluded as an art donor.

Vendor the upstream Rust rules implementation at commit `1a86d6f81e020d781ad7c203cede320cced1ca64` with its permission notice and provenance. A mod-local GDExtension wraps `Game(CardSet::Original)` and the original AI/generator. Godot retains menus, shared match controls, presentation, network session ownership, private snapshots and postgame. Native loading is explicit and optional outside this mod; a missing platform binary produces an actionable build message, never approximate substitute rules. Source builds require the documented Rust build step. Exported platforms require their own matching extension artifact.

Keep printed costs, cost elements, activation costs, upgrades, statuses and every skill trigger intact. Native legality governs actions and target sets. Godot's adapters must honor untargeted spells, hand targets, cloaking and earned visibility. No source rule is simplified to the previous one-ability model. Optional presentation-only instrumentation records actual resource gains without changing game state, event ordering or RNG draws; preserve its patch separately and verify FX-on/off equivalence.

Correct the upstream Original opening redraw's use of empty UID `0`: inspect occupied hand slots and return only real cards to the deck. Preserve real-card ordering and RNG calls. Record this correctness change separately from the desktop compilation gate and presentation patch, with deterministic card-conservation fixtures and source hashes. Normal inactive resignation keeps upstream timing; a seated network disconnect is an explicit administrative forfeit using immediate native player death.

Preserve original deck strings and validate every decoded reference. A supplied deck with missing card codes remains listed with its error and cannot start. Do not silently repair it. Original AI2/AI3/AI4/False God difficulties follow upstream settings; retained Level 0/1 choices are explicitly local starter practice. Top 50 remains visibly unavailable because the supplied vanilla files contain no such deck collection or ranking.

Use source-specific fixtures and native upstream tests as the rules evidence, with Godot integration and LAN tests for the adapter boundary. A loaded catalogue or completed match alone does not establish complete interaction coverage. Record detected source inconsistencies and remaining coverage limits.

Retain the existing profile-bound Spoils of War policy. Original gameplay cards require no collection ownership; collection prizes remain real S25/S26 Icons cards selected through eligible art donors. Label that distinction in postgame rather than introducing original card IDs into shared collection saves.

## Later Icons remapping

The original printed cost range (currently 0–15) is the calibration reference. Future conversion should compare stat totals, abilities and comparable original cards across that range, without treating raw SP or stat sums alone as complete balance estimates. Potions, amulets and armor are candidates for exclusion; Specials should map to implemented original spells. These choices are deferred until the original baseline is validated and do not change dormant user mappings now.

## Related

- [ADR 0025](0025-iconic-elements-mod-engine.md)
- [ADR 0027](0027-iconic-elements-match-ui-and-rewards.md)
- [IconicElements](../../../mods/iconic_elements/README.md)
