# ADR 0141: Currency identity and account ledgers

Status: accepted

Date: 2026-11-01

## Decision

This supersedes the core-currency exclusion and Elements-only currency browsing in [ADR 0127](0127-currency-history-and-stacked-browser.md). Other browser decisions remain unchanged.

Games declare `currency_id`, `currency_label`, and `currency_icon` in their UI descriptor. Only the ID determines account identity. Identical labels or icons never merge accounts. Current Icons & Minions, IconsTD, Empire Icon, Icon Arena, and Icon Brawl declare `doubloons`, preserving their existing shared purse. Iconic Elements declares `iconic_elements:electrum`; FF27 retains `credits`. Icons Mini is a launcher, not a new economy.

The profile widget uses the current game declaration for balance and presentation. Its account browser lists each ID once, displays its ID and associated games, and defaults to that game's account. Blank icons retain the established coin fallback. Existing core fields and custom-currency entries remain authoritative; no transfer, reset, duplicate balance, or holding account is introduced.

Core ledger rows live in `currency.json` under `core_history`, keyed by currency ID. Existing custom histories stay in place. Tracking an older balance creates a dated opening observation with unknown earlier reasons. Known future mutations record their reason and originating `game_id` separately from the account ID. Shop exchanges retain their atomic multi-document commit and idempotency. Save-slot balance restoration records a reconciliation adjustment rather than erasing newer history. Unknown sources remain explicitly unknown. No historical game provenance is inferred for old rows.

Chart OHLC is over actual account balances: first before-balance, maximum/minimum of all included before/after balances, final after-balance. Transaction ranges are inclusive and one-based in the UI. UTC date ranges are start-inclusive/end-exclusive. Bundles group consecutive selected observations (including 5 and 10); time groups align to Unix UTC intervals. Empty intervals are omitted; singleton buckets retain both sides of the change. Origin filters show selected observations of the shared balance, not an invented per-game subaccount. Accounts are never summed or mixed.

## Verification

`currency_accounts` covers legacy preservation, repeated opening migration, core receipts, shared IDs, distinct IDs with matching labels, provenance, reload reconciliation, chart boundaries/empty/singleton/bundles, profile isolation, and widget defaults. Existing core shop, mod currency, profile lifecycle and full CI aggregates remain required. Render the account and campaign screens at desktop and small landscape sizes using disposable profiles.
