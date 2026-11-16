# ADR 0202: TCG side environments and upkeep pulses

Status: Accepted (Mara's balance round, 2026-11-16).

Each TCG side has at most one environment. Hostile weather replaces prior weather;
Arcane Barrier replaces its caster's environment and blocks hostile environment
installation while active. Shield Wall and existing timed stat auras remain independent.
Other games keep their existing elemental tick behavior.

Weather has no immediate damage/pips. Its total is split across the affected side's
next two upkeeps: ceiling-half first, floor-half second, independently for damage
and pips. Weather resolves before ordinary elemental upkeep, so newly applied pips
participate in that upkeep. Weather hits creatures, preserving the existing trio's
scope; it does not damage the identity. Existing same-element cast-turn surge remains.

Barrier protects every creature cell and the identity, including later placements.
It rejects targeted interactions and attacks, blocks HP/shield damage and new pips,
and expires after the protected side's second upcoming upkeep, before PLAY.
Damage prevented during protection is not queued for later repayment; durations
and existing status decay continue. Non-targeted regeneration/economy/support can
continue. Offensive damage casts cannot originate behind a Barrier; Blight retains
its independent resource operations without dealing damage from behind protection.

Storm retains per-pip shield-regeneration disruption, using the pre-consumption
stack count for that upkeep recharge (then clearing the captured tax). Each owner-upkeep consumption
of one Storm pip produces one base STORM damage arc to one live immediate same-row
neighbour, chosen by match RNG; an isolated creature shocks itself. Arcs grant no
pips and cannot recursively arc. A unique or absent neighbour consumes no random
choice. Existing elemental resistance, shield absorption and immunity apply.

Blight retains its poison payload, grants the caster one SP immediately and books
at most one opponent-refresh tax. Barrier blocks its protected target's poison and
tax, never the caster's SP gain. Multiple taxes do not accumulate. AI holds another
copy while its tax is pending, and avoids hostile weather into Barrier. Normal
saves/decks retain identifiers; matching rules/card fingerprints remain required
for in-progress TCG recovery. Environment state and protection are explicit in
checkpoints and public views; malformed records fail closed.

This round updates ADR 0200's legacy Gear fallback to Common/Odd one SP and
Rare/Exotic two SP, including omitted/zero custom overrides; positive authored
prices remain independent. Canonical S25 Gear follows that ladder. Named deck
paths/portraits/difficulty remain stable while display titles change. Saved Standard/XL
decks and editing carry optional explicit difficulty; unknown legacy values use zero.
Only recognized historical Mage aliases undergo display-name migration.

Element pips have no historical caster identity. Already applied pips on an
unprotected body remain autonomous upkeep statuses. Protection blocks those statuses
on protected bodies, and blocks attacks, fresh offensive casts and known sourced
Special/weather damage from protected casters. Paused effects still age; no damage
is accumulated for repayment after protection ends.
