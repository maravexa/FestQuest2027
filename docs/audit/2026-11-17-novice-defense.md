# Novice Mage Defense correction — 2026-11-17

The earlier Novice balance change raised shared base damage from 2 to 3. TCG adds
the attack ability's two damage only in ATTACK, so the effective unbuffed pair was
5/3. Mara requires Defense damage to stay at one. The three canonical S25 Novice
Flame, Frost and Storm Mages now have a TCG-only one-damage limit in DEFENSE.
Their unbuffed ATTACK damage remains five; HP five and price two SP remain intact.

The pure limit in `DamagePipeline` is shared by runtime stat reads, offensive
resolution/prediction, converted HEAL damage and TCG card-summary profiles. Gear,
auras, permanent bonuses, board surge, bonus hit damage and target-specific offensive
bonuses cannot bypass it. Target immunity, suppression and shields still work normally;
zero is not raised to one. Canonical IDs identify the rule; new custom card IDs retain
user-authored damage. No save field, wire field or card resource changed. Current rule:
[turns and combat](../games/icons-tcg/turns-and-combat.md#novice-mage-defense-damage).

All changes are in the normal Xena main checkout. Shared card resources and the
shared `CardStatProfile`/`IconUnitProfile` formulas were preserved. The shared TD
and 3D consumers remain on their existing stats; no TD, Arena or Empire implementation
was edited for this correction. Concurrent Arena/settings work was preserved.

## Verification

Pinned Godot 4.7.2 and disposable profiles; no hosted CI or export. Evidence and
commands are in [the results record](2026-11-17-novice-defense-results.json) and
`/home/mara/Documents/Codex/2026-11-16/task/tcg-balance-evidence/novice-defense/`.

The extended `s25_balance` check passed **73 new Novice-specific assertions**:
all three cards, both seats, 5/1 stats and summary, gear/aura/permanent/board and
extra-hit bonuses, pure AI/UI prediction, public display values, actual creature
and face hits, shield absorption, doubled HEAL versus Undead, immunity/suppression,
unchanged shared card/TD/3D consumers and independently authored custom IDs. Existing
mod/editor cost/resistance persistence, economy and roster checks also passed.

`ward`, `rules`, `forward_combat` and TD `combat` passed. The final parser checked
1,402 scripts with zero failures. Documentation verification passed. The first main
TCG run passed with 61 new assertions; the concurrent main TD runner executed parser
and combat successfully but failed its source-stability guard because the Arena test
runner and rendered fixture changed during execution. That run is retained as failed.
Final checks ran against a stable disposable snapshot, with code/resources copied and
binary artwork/import caches linked read-only. Snapshot Git metadata is unavailable;
source hashes are retained, and every owned source file was byte-identical to main
when the checks finished. Both final runner batches passed with no source changes.

Numeric presentation values were checked, without a new layout/device certification.
The older Linux candidate predates this correction; use the normal main editor/source
launcher for the fix. Normal profiles were not rewritten; no push was made.
