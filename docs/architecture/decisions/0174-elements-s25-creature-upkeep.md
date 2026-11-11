# ADR 0174: S25 source-ordered creature upkeep and wards

Status: Accepted. Date: 2026-11-11.

## Context

The partial native S25 port now admits creatures whose stance/passive abilities
share regeneration and retaliation mechanisms with worn equipment. Granting each
piece independently would multiply effects that the source resolves once.

## Decision

Use the first active matching source: passive ability, current stance ability,
then Weapon, Shield, Armor, Amulet. Regeneration reads keyword magnitude when
present, otherwise the ability damage modifier, floored at one. The selected
source owns its overflow flag; later pieces do not add a second payment.
Regeneration pays on its owner's upkeep and skips Undead. Native Heal immunity
also excludes Mechs; the source `can_heal` helper permits a Mech restoration here,
a narrow discrepancy from the authored shared Heal matrix. Fire-blocked missing
healing does not become overflow; only nominal surplus beyond missing HP can
become overheal. This retains the suppression rule in ADR0172 rather than the
source helper's accidental blocked-heal overflow.

REGENERATE_ADJACENT heals the carrier and live immediate same-row neighbours.
MENDING sums live friendly carriers after individual upkeep and heals the whole
friendly field. Both follow Living/Undead/Mech healing, including lethal Undead
burn and immediate authoritative death cleanup. Geometry remains the native
three-row, center-out mapping in ADR0170. Stance-gated abilities pay only while
active. AUTO_BRACE runs after the entire outgoing combat wave, before handoff
and incoming upkeep, with no extra action spend.

A melee ward is likewise the first live source, captured before a lethal hit.
Its keyword magnitude (legacy unspecified means zero), not attack modifier,
sets guaranteed typed retaliation damage; its stack count sets guaranteed pips.
PARRY resolves first, no counter chain is added, and a dead attacker receives
nothing further. Ranged/spell hits do not trigger the ward. This refines the
shared equipment/on-hit mechanism in ADR0172; no Original engine path changes.

## Consequences and verification

All programs remain development-gated. Trigger tests cover precedence, life,
stance, owner, adjacency, lethal cleanup, bracing after multiple swings, lethal
wards and observation/copy-on-write/RNG parity. Actual TCG upkeep and combat
resolver comparisons supplement profile/stat goldens; see the
[batch evidence](../../audit/2026-11-11-elements-s25-upkeep.md).
No source TCG card resource/handler or installed Original artifact changes.
