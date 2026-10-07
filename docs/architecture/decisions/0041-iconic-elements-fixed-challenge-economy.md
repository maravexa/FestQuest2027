# ADR 0041: Iconic Elements fixed challenge economy

Status: accepted

Date: 2026-10-05

## Decision

Keep the entry fees and fixed victory payouts displayed by the campaign menu.
`loot_policy.gd` owns the amounts and spin counts. Payouts do not scale with
remaining health, and victories do not refund the entry fee. A loss forfeits the
entry fee without another loss penalty. Failed match setup must not charge a fee.
PVP remains free and awards no campaign rewards.

This supersedes the free-entry and health-scaled currency portions of ADRs 0027
and 0028. Their Original card-prize algorithm, separate collection, profile binding
and duplicate-settlement prevention remain in effect. The current table is a
local economy policy, not an assertion of parity with upstream currency rewards.

## Related

- [Rewards integration](0027-iconic-elements-match-ui-and-rewards.md)
- [Original validation](0028-iconic-elements-original-validation.md)
- [Iconic Elements](../../../mods/iconic_elements/README.md)
