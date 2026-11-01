# ADR 0127: Currency history and stacked browsing

Status: accepted

Date: 2026-10-30

## Decision

Custom-currency history lives in each currency entry in the existing per-profile
currency document. The authoritative idempotent transaction adds the balance
change, timestamp, reason and resulting balance to the same atomic commit as its
other participants. Replays do not append; zero-change outcomes do not invent
debits. Existing balances become an explicitly dated opening observation, never
reconstructed past transactions. Journal recovery and rollback include history.
Corrupt history fails validation without resetting user data. Core currency
behavior and economic rules remain unchanged.

Elements supplies explicit purchase, sale, upgrade and quest reasons. Entry fees,
reels, campaign rewards and Oracle use their existing transaction boundaries. The
Currency tab reuses the shared score chart with transaction ordinals and Electrum
values. History is prospective and retained; no prior transactions are invented.

Browser ownership selection (All/Owned/Not Owned) is independent of grouping and
stacked presentation. Stacking changes row pitch and visible binding range, not
physical copy counts. Tree order follows slot order for overlapping hit testing.
An optional full-width header occupies the same scroll surface as the grid.
Deck legality remains authoritative; browsing unowned cards cannot add copies.

Choose-deck search/close and starter entry controls sit above their scrollable
content. Shared text prompts occupy an upper viewport scroll area and adjust to
the platform keyboard height in viewport coordinates. Physical-device keyboard
behavior remains a separate acceptance gate from simulated layout checks.

Starter card faces render in a bounded design-size host so font/minimum-size
changes cannot feed back into aspect layout. Narrow starter pages scroll their
three-column content horizontally while entry/actions remain above the page.
