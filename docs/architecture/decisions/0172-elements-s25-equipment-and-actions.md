# ADR 0172: Native S25 equipment and shared combat actions

Status: accepted for gated development; player S25 remains unavailable

Date: 2026-11-11

## Context

[ADR0171](0171-elements-s25-authoritative-graves.md) authors 44 Specials. The
remaining four Specials require equipment, stance and exact grave selections.
Gear needs actual owned instances and lifecycle state, not a disposable spell
that grants an unrelated nearest-template effect.

## Decision

Compile the 45 source gear specifications as immutable native programs. Keep each
UID, owner, holder, slot and potion lifetime in copy-on-write, hashed S25 state.
Worn items are live attachments, never grave members. Replacing any of the five
slots reverses static bonuses and graves the displaced item to its actual owner.
Completed creature death drops its worn items once. Recall returns all five
slots to their owners, reserves space for the returning body and graves overflow.
Static HP changes and their reversal preserve real healing and surviving overheal.

Internal source identity version 4 adds exact gear traits and Special damage
profiles. Native authoring version 3 adds equipment and typed damage programs.
Both remain internal development formats. Every present source slot has an
explicit treatment; unused legacy attack resources on Gear remain inactive.
The development catalogue and stable base/paired codes do not change. Paired
forms still have provisional identical mechanics and costs, not a finished
upgrade policy. Native equipment costs one faction quanta; source spawn-point
costs and native quanta are deliberately different economies.

- Potions proc at equip and at the next non-expiring owner upkeep; expire before
  a third proc. Static bonuses reverse; already applied pips and healing remain.
  Healing follows Living/Undead/Mech rules, including surplus overheal and Fire
  suppression of missing-health healing. Offensive Poison alone may target foes.
- Permanent gear provides live defenses, additive dodge, stack immunity,
  regeneration, weapon type/element overrides and on-hit/retaliation effects.
  Weapon elements override only in ATTACK; a physical weapon preserves the
  natural element. Non-melee weapon types override the stance type. Magic
  Potion is conditional on an actual SPELL attack and does not retype its holder.
- Armor retains the documented native per-hit adaptation. Direct damage bypasses
  it; ordinary Specials retain the native spell-prevention event, independently
  of their authored MELEE/RANGED/SPELL type. Spell-type resistance and elemental
  immunities remain separate. HEAL/Poison conversion and true damage stay distinct.
- Fire/Frost/Storm surge bonuses follow the operative element after a live weapon
  or stance change, rather than the card's quanta affinity. Proc bonuses feed the
  matching weapon on-hit path. Natural creature stance profiles remain part of
  the subsequent creature conversion.
- Append native stance and attack wire opcodes 7/8, preserving Original 0–6.
  Manual attacks and automatic outgoing volleys share a spent-action ledger;
  speed gear adds only newly earned actions. Sleep, Frost freeze, ownership,
  phase, target and exhausted-budget admission are authoritative and read-only.
  Misses consume actions. Lethal melee wards resolve before final equipment drop.
  These are development primitives; complete creature targeting, AI, player
  controls and portable command/recovery transport remain later work.
- Mass Dispel destroys enemy permanent gear without resetting other state or
  removing potions. Steal stuns for one action step and takes one random permanent
  piece, transferring ownership and using hand capacity. Forest Stampede deals
  three ordinary physical melee damage before forcing surviving targets to ATTACK.
  Grave Robbing takes exact ordered gear UIDs from either grave; omitted choices
  use source rarity/stat ranking, explicit empty choices take nothing, and a
  whole invalid selection is rejected before payment, revision or RNG mutation.

This supersedes ADR0170's temporary-dodge merge rule: source dodge bonuses add and
renew the longest duration. Resistance takes the strongest value with the longest
duration. It also completes ADR0171's deferred gear-return portion of Recall.

## Explicit source discrepancies

Current Jagged Armor and Scrap Shield text describes melee Poison retaliation,
but their source gear keyword is empty. Their native equipment programs supply
that ward. Murkwater Wine authors STUN 50, but the source keyword finder omits
potions; the native worn potion exposes that keyword until expiry. These are
intent-preserving, named native mappings, checked separately from source parity.
The source TCG production rules and replay history are unchanged.

## Boundary

This slice provides 93 development programs: all 48 Specials and all 45 Gear.
All 104 creatures, their complete active/passive interaction coverage, class-aware
normal spawning, player choice/stance/attack controls, LAN/recovery transport,
season progression and production admission remain unfinished. Passing isolated
native and source goldens does not establish full-season or Android acceptance.

Readiness remains false. Development artifacts remain release-ineligible. Preserve
installed Original libraries and their exact recovery bindings; equivalent
Original responses are not permission to substitute a new binary for an old
checkpoint. No recovery hash alias, release or profile migration is introduced.
