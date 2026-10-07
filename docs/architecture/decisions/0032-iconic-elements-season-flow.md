# ADR 0032: Iconic Elements as the active TCG season

Status: accepted

Date: 2026-10-04

## Decision

While the `iconic_elements` pack is enabled, Icons & Minions routes Campaign to the
mod challenge menu, Quickplay to the shared two-seat deck selection scene with only
EtG decks, and Multiplayer to the mod LAN flow. Menu labels remain Campaign,
Quickplay and Multiplayer. Mods and Exit keep their existing behavior. Disabling
the pack restores the standard routes; other mini-games retain their own routes.

Deck and Shop use the original EtG catalogue, element filters and its five card
types: creatures, weapons, shields, spells and permanents. Player decks contain
30–60 cards and carry a mark (one of twelve elements) plus a portrait chosen from
their own cards. EtG ownership, decks and portrait preferences persist separately
per profile in `iconic_elements_collection.json`. A new profile receives the twelve
original starter lists and enough copies to play them. Player decks require owned
copies. Shop uses shared doubloons with an explicit mod pricing schedule, independent
of the temporary artwork donor's price or rarity. Original source decks remain available for rules validation in
Quickplay. They are not silently rewritten to meet player deck limits.

The shared dev console and combat log use a mod command context while this pack
and Dev Tools are enabled. Commands that grant cards or decks affect EtG state;
core season unlocks and core deck grants do not run through that context. Shared
currency retains its existing profile owner.

Supersede the donor-card reward policy in ADRs 0027 and 0028: mod Spoils of War
awards original EtG cards into the mod collection using the pinned Original loot
selection rules. Existing shared postgame and spin presentation are retained,
with optional provider hooks so ordinary TCG callers keep their reward policy.
The Original AI2/AI3/AI4/False God spin counts and HP-based rewards come from the
pinned `MainMenu.jsx`; candidate/reel selection comes from `Result.jsx` and
`Card.js`. Local Level 0/1 practice uses the AI2 row; Top 50 stays unavailable.
The mod charges no entry fee and therefore refunds none. PVP and losses continue
to grant no rewards. Profile-bound receipts still prevent duplicate match payout.

## Implementation boundaries

Optional mod scripts are loaded by path at the shared entry points, preserving
builds that exclude the mod. Original EtG card IDs are not registered in the core
CardDatabase; detached presentation adapters may resolve their temporary artwork
through that database. Mod state never rewrites core decks or collection files.

The shared profile bar keeps one console implementation and its existing Dev Tools
visibility rule. Its avatar aligns with the banner's left edge. Console glyph
padding increases and Deck/Shop chips fit their labels more closely. Match cards
occupy the creature panel directly, without redundant outlined slot backplates.

## Related

- [Original validation](0028-iconic-elements-original-validation.md)
- [Card customization](0031-iconic-elements-card-customization.md)
- [Iconic Elements](../../../mods/iconic_elements/README.md)
