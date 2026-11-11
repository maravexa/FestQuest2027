# ADR 0175: S25 source body contracts and explicit bare keyword grants

Status: Accepted. Date: 2026-11-11.

## Context

The remaining source bodies require HP-dependent stats, non-damage targeting and
healing/immunity behavior that cannot be represented by relabelling a native card.
The source also distinguishes operative bare keywords from indexed ability tags.

## Decision

Compile reviewed body grants explicitly. Cheese Artisan Natalie's unclaimed
ATTACK_EQUALS_HALF_HP is operative: the source bodyweight helper reads the bare
keyword. Compile that exact ID/keyword as `native_keyword`; keep Jason's orphan
RESIST_MELEE inactive because its actual damage pipeline requires an ability.
Unknown orphan treatments still fail authoring. There is no generic script,
program or arbitrary keyword registration path.

In ATTACK, half-HP replacement uses floor(current HP/2) in place of printed
attack, retaining runtime stat modifiers, stance bonuses and Hex. DEFENSE keeps
printed attack. Healing mastery doubles outgoing HEAL attacks before Undead's
ceiling 150% reversal and ordinary typed defenses; it does not inflate displayed
base attack. An equipped Heal weapon can activate this on every mastery carrier.

Preserve the source's measured ordinary potion and regeneration amounts. Its
passive text says "Healing effects are doubled", but actual source helpers double
HEAL attacks and separately authored MAX_HEAL gear, not ordinary HEAL potions or
regeneration. No MAX_HEAL gear is in this S25 roster. This wording/handler
mismatch is an explicit finding, not an assertion that the broader text is met.
Do not silently retune all received healing or rewrite card descriptions during
this port. Source TCG handlers/resources remain unchanged.

Antidote gives full Poison damage immunity and blocks new Poison pips. Other pip
immunities and reductions use the active ability's scoped elements; these two
Alchemists author Poison only. A blocked Poison hit ends before riders/counters.
ROTBORN remains separate: non-Undead holders restore Poison and retain pips.
Melee stun wards apply their authored action tax after PARRY and elemental wards,
even on a lethal defender hit, provided the attacker still lives.

DIRECT bypasses the front-body screen while its stance is active; it is not true
damage and does not bypass an occupied identity screen. UNTARGETABLE blocks
attacks and all ordinary targeting, including friendly support. Surfacing is a
legal stance transition while burrowed; summoning sickness still blocks attacks.
A source burrower may dive after exhausting actions, retaining its spent ledger;
it cannot surface again to obtain free attacks. HASTE omits ordinary spawn sleep.
These remain explicit S25 contracts; Original opcodes/behavior are unchanged.

## Verification and limits

Native tests cover wounded HP rounding/runtime modifiers, mastery weapon and
potion boundaries, source-scoped immunity, direct screens, normal/haste spawning,
sleeping and exhausted burrow transitions, lethal stun and observation/RNG/COW.
Actual source combat/potion and both-stance typed defense comparisons supplement
them. See [evidence](../../audit/2026-11-11-elements-s25-body-contracts.md).
The season remains partial and release-ineligible; player controls, full combined
interactions, retained Original runtime recovery and physical Android remain open.
