# ADR 0173: Source creature profiles in the native S25 engine

Status: accepted for gated development; player S25 remains unavailable

Date: 2026-11-11

## Context

[ADR0172](0172-elements-s25-equipment-and-actions.md) provides the 93 Special/Gear
programs and native equipment/action primitives. Creature conversion must retain
separate attack, defense and passive roles, rather than reducing a source card to
one keyword or inferring its attack element from its quanta affinity.

## Decision

Compile explicit immutable creature profiles alongside the existing programs.
Internal identity version 5 records source profiles for all 104 creatures; native
authoring version 4 admits only individually implemented programs with supported
handlers. Source-profile inventory is not conversion completion. The first slice
admits 16 Imperial Legion creatures; the Trebuchet and other 87 remain unfinished.
Every present source ability slot and orphan top-level keyword has a treatment.

- Retain printed stats, actual stance abilities, passive ability, faction,
  subclass, named companions, elemental/type/proc parameters and area geometry.
  Only the current stance ability and passive are operative. Passive-first
  lookup matches source first-covering resistance semantics; dodge/stun add.
- Default new and reset source bodies to DEFENSE. Place Minions in the native
  center seven cells and Icons in the outer sixteen. Reject a full class region
  before payment; unrelated free cells do not substitute. Preserve the native
  row geometry explicitly rather than claiming the source nine/four layout.
- Normal bodies sleep through the enemy interval and wake at the next owner
  upkeep. Existing exact-UID grave, incarnation and captured-pulse rules apply.
- Read live stance attack/shield/speed modifiers, self-excluding Valor/Inspire
  auras, directional named companions and same-row adjacent Formation. Do not
  retain a dead broadcaster or count its own broadcast back onto itself.
- Body prices use the source 1/2/3 schedule as faction quanta: Common Minions one,
  other Minions two, Icons three. A live DEFENSE Empress reduces Imperial Minion
  costs by one, floored at zero. Quote and charge the same live amount.
- Apply source life/element/type defenses in order with ceiling rounding, then
  the documented native per-hit armor. True-damage Specials omit armor and
  attack-type resistance while retaining relevant life/element defenses.
  Undead Bane, Beast Bane, Bounty Hunter and source-scoped defenses read actual
  runtime life, class and subclass. Weapon overrides and conditional spell buffs
  use the operative stance, not printed quanta affinity.
- Elemental procs use the source class/rarity standard, STUN exemption, source
  stack counts and weapon floor/bonus rules. Surge bonuses feed that same path.
- Surviving defenders may take one free normal Parry attack. It resolves damage,
  dodge and riders but does not spend an action or trigger another Parry.
  Melee wards still retaliate on lethal hits, after counter processing.
- Sweep retains direction, authored distance/decay and captured identities.
  Append opcode 9 for leftward sweep; existing opcodes 0–8 remain unchanged.
  Default/right remains opcode 8. Validate direction and ownership before changes.
- Converted source bodies obey front-first manual targeting and cannot attack a
  screened identity. Remaining automatic END actions use legal bodies first,
  then an exposed identity, sharing the manual spent ledger. This is the native
  automatic-combat adaptation; source TCG uses player/AI combat actions. Existing
  Original cards and ordinary native fixture bodies retain their native volleys.
  This makes native creature defenses, counters and elemental riders operative
  during unattended combat without changing faithful Original behavior.

A development-only typed-damage preview is a pure fidelity seam. It accepts
bounded native enum values, computes defenses/armor and never mutates state,
revision, observations or RNG. It does not accept scripts or effect programs.

## Source discrepancy and delivery boundary

Jason's top-level RESIST_MELEE tag has no live CardAbility. The source damage
pipeline requires an actual ability, so the orphan tag supplies no additional
resistance. Record it as inactive legacy data rather than inventing a new defense.
Source code and TCG replay rules remain unchanged.

The 16 initial creatures extend the gated catalogue to 109/197 programs. The
other 88 creatures, complete interaction/AI/player/presentation coverage, season
progression/ownership/rewards, frozen runtime admission, LAN/recovery transport
and sealed player content remain unfinished. Paired forms remain provisional.
Full roster/profile inventory and passing isolated cases do not establish a
complete port or Android acceptance.

Preserve installed Original artifacts and exact recovery bindings. Development
artifacts remain excluded from releases, readiness remains false, and no profile
migration or cross-binary hash alias is introduced.
