# ADR 0176: S25 area combat and source-qualified caster scaling

Status: Accepted. Date: 2026-11-11.

## Context

Splash, Magic Circle and Energy Siphon require actual recipient geometry and live
source-qualified counts. Direct selection and collateral use different gates.

## Decision

Magic Circle counts OTHER live friendly ICONs whose lower-case subclass ends in
"mage". Faction or a generic spell element does not qualify a card; Mage Minions
and Alchemists do not count. Energy Siphon counts live creatures on BOTH sides
whose active stance ability is SPELL, including the carrier. Equipped SPELL
weapons do not count. Both quantities update on stance/death without mutations,
read-side RNG or received-aura recursion.

Splash damage starts from the primary's effective damage BEFORE armor. Apply the
authored percentage (default 50), floored, then each captured neighbour's dodge,
immunity, resistance and native per-hit armor independently. The percentage is
also each neighbour's chance for one elemental pip. Area hits cause no PARRY or
ward chain. Preserve captured UID/incarnation and deterministic left/right then
cross-row order; death or revival cannot retarget an old footprint.

Native damage splash uses immediate same-row neighbours and adjacent-row cells
in the same visual column, extending the source two-row footprint to the native
three-row board. The actual source default radius is zero and its geometry clamps
that to one; these five admitted cards all resolve effective radius one. Do not
claim equal full-board geometry between the two engines.

A Mech primary ends the HEAL hit before any Splash. A Living HEAL primary selects the source healing-splash branch: floor
of the primary Heal amount, same-row neighbours only, no dodge, Living restore,
Mech ignore and Undead ordinary armor damage WITHOUT another 150% multiplier or
its usual typed resistance chain. An Undead primary selects ordinary damage
splash after the primary 150% conversion; do not multiply each neighbour again.
Healing recipients use the actual actor's allegiance. The source healing helper's
`can_be_targeted()` defaults to an enemy view and can overrestrict a friendly Body
Double; native support follows the shared actor-aware targeting contract.

Body Double/UNTARGETABLE_UNTIL_LAST blocks direct enemy selection, not collateral.
Hard hiding and enemy spawn protection still block collateral. Apply this shared
rule to Splash, Sweep and banded Specials. Sweep also applies its source guaranteed
one-pip collateral rule after its distance falloff, without a second dodge roll.
Ordinary Special collateral retains native spell-prevention events; true/direct
Special behavior and Original paths remain unchanged.

## Verification and limits

Native tests cover live class/subclass/type counts, weapon exclusion, primary
resistance and floor order, native geometry, hidden/sleeping and Body Double
recipients, healing versus damage branches, immunity, lethal/raised incarnations,
Sweep pips and ordinary Special prevention, plus observation/RNG/COW parity.
Actual TCG area resolutions compare primary/left/right/aligned-cross-row HP on
shared geometry. Source profile goldens now use a real singleton board/auras so
Energy Siphon's self-contribution is checked. See [evidence](../../audit/2026-11-11-elements-s25-area-and-scaling.md).
The season stays partial; player choices, full combined behavior and Android
acceptance remain open. Source TCG handlers/resources are unchanged.
