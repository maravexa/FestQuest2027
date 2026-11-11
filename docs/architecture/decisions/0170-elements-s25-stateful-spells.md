# ADR 0170: Stateful native S25 spell programs

Status: accepted for gated development; playable S25 remains unfinished

Date: 2026-11-10

## Context

The eight-spell slice in [ADR0169](0169-elements-native-season-authoring.md)
contains no creature, equipment or timed-state implementation. Mara authorized
continuing the complete S25 port. The next coherent slice extends native programs
for healing, timed buffs, elemental pips, spatial damage and resource schedules.
It does not activate a partial season or change Original saves.

## Decision

The development authoring schema is version 2. The stable 197-card identity ledger
adds explicit life, faction, subclass, printed stats, speed, companion IDs,
attack-type and keyword traits. Source-resource hashes remain frozen. Booleans,
integers, lists, effect parameters and source-slot treatments are checked strictly;
unknown shapes still fail rather than receiving a template or damage fallback.

Native match state owns timers, pips, life overrides, overheal, the Fire healing
budget, Frost readiness, recurring effects and temporary quanta. Clones use copy
on write; nonempty state participates in authoritative hashes. Original's default
catalogue, command behavior and empty-state hash path remain unchanged. None of
these fields is reconstructed from presentation events or accepted as uploaded
programs through a native JSON request.

- Full-round buffs expire after two END boundaries per authored turn. A surge
  belongs to the casting player and expires at the next END, including for bodies
  summoned after its cast. Flat modifiers stack; resistance/dodge use the strongest
  active value. Recurring Feast healing keeps the stronger amount/longer duration;
  separate resource grants and Noxmist effects retain independent schedules.
- Stun taxes source action steps and decrements once per owner's completed turn.
  A successful source Frost upkeep roll independently blocks readiness for that
  owner's turn. Native freeze counters remain distinct. Pips tick before decay;
  the remaining Fire depth arms a budget spent once across subsequent healing.
- HEAL restores Living HP, reverses against Undead and does nothing to Mech.
  Explicit overheal grants benefit all three types, preserve printed maximum HP,
  erode on damage and cannot be recreated by ordinary healing. Sanguine caps use
  surviving overheal. Undead have direct Poison resistance and pip immunity;
  direct Poison resistance is not complete damage immunity.
- Direct resistance rounds up; tick resistance truncates. Source shield-stat buffs
  currently map to native per-hit armor, explicitly named armor in native text.
  This is a native adaptation, not parity with the TCG's depleted shield pools.
- Banded Specials resolve on the production Elements three-row layout, primary,
  near left/right, then far left/right. Their row-only native footprint is explicit;
  the source TCG area helper can also include its other rank. Captured UIDs prevent
  deaths/replacements from retargeting remaining effects. Only guaranteed core
  pips are comparable across different source/native random generators.
- Source spawn-point income maps to marked quanta. Blood Ritual pays its native
  spell cost before resolution, sacrifices the chosen ally and grants current HP
  as this-turn quanta. Track actual capped/generated pools, spend temporary grants
  first and remove only unspent grants at END. Existing permanent income survives.
  Costs/affinities and paired variants remain provisional balance data.

The current slice authors 42 of 197 cards, all Specials. Native target fixtures
exercise these programs; this is not proof of complete interaction with the
remaining creature/gear mechanics. In particular, surge proc bonuses need the
source-creature on-hit path before final conformance. Readiness stays false.

## Source discrepancy and compatibility

The actual source Feast helper restores HP to Mechs through `can_heal()`, despite
its comment and the documented Heal matrix. The development implementation follows
the intended Heal matrix. The source/native comparison explicitly checks that
one exception; it does not relabel it as parity. No TCG production rule was changed
as a side effect, preserving existing authoritative replay behavior.

Development libraries remain isolated. Existing exact-byte recovery bindings,
installed libraries, personal profiles and released APKs remain untouched. Default
builds still work without partial data; production catalogue selection and release
artifact guards still reject the development season. Full creature/equipment
behavior, six remaining Specials, per-season progression/ownership, recovery/LAN,
exports and physical acceptance remain required before activation.

See [the active plan](../../plans/mini-game-foundation-refactor.md) and
[the spell batch evidence](../../audit/2026-11-10-elements-s25-stateful-spells.md).
