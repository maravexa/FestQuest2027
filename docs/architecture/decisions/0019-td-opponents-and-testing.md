# TD rotating opponents, rarity progression and testing

Status: accepted

Date: 2026-10-03

This supersedes the one-clear unlock ladder and fixed faction opponents in ADR 0018. Common always uses Harbor Approach; the other tier maps and 30/40/50/60 wave counts remain. Each bounty rolls an S25 Icon-led TD opponent deck. Every authored S25 Icon has a named deck with explicit weights across its faction's three TCG pillars. Pillar Minions come from the authored TCG deck resources; the named commander supplies the Icon waves. The displayed opponent and its composition are frozen for the attempt and Retry. Returning from a match rerolls opponents, independently of progress refreshes.

TD uses TCG's Standard prerequisite counts (5 Common, 10 Odd, 15 Rare, 25 Exotic wins); the final TD unlock is Endless. TD owns its counters separately from TCG. Best stars remain attached to the tier's stable map ID, with wins/stars also recorded per opponent. Old stars survive migration; legacy unlocked tiers remain accessible without inventing historical win totals. Run IDs, atomic writes, initiating-profile ownership and achievement qualification continue to apply.

Bundled packs are part of the shipped baseline, not evidence of player modifications. Their presence must not discard ordinary Campaign results. User-installed TD gameplay packs and custom maps remain practice. Packs targeting other games do not disqualify TD. Verification must include normal startup with bundled packs enabled, not only the isolated no-mods configuration.

TD receives profile cheats analogous to TCG's collection, unlock, achievement and deck commands, plus battle-only tools for resources, waves, towers, creeps, statuses, Specials, timing and outcomes. Mutating battle cheats mark the attempt assisted before changing simulation state, including terminal commands. Explicit profile progress cheats may alter test progression. Help and inspection do not mark a run assisted. Commands validate arguments, require developer tools, use TD state, and never mutate authored card resources or TCG progression.
