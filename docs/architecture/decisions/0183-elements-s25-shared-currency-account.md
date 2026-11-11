# ADR 0183: S25 namespaced account and legacy-wallet migration

Status: Accepted. Date: 2026-11-11.

## Decision

Supersede ADR0181's collection-embedded wallet and custom account-history display.
Use the established shared currency account/ledger contract from ADR0141 and
ADR0046. S25 owns `iconic_elements_s25:electrum`, distinct from Original
`iconic_elements:electrum`, Doubloons and Credits. CurrencyMgr remains the balance
and transaction authority. Existing accounts are preserved; matching labels or
icons never merge them. Transactions record the actual parent game
`iconic_elements` with explicit S25 reasons. Reuse the shared account browser.

Collection schema 2 replaces the embedded Electrum field with the account ID and
an optional legacy-wallet migration receipt. Entry, collection/session participants
and account debit commit together; terminal receipts, score/wins, retired session
and account credit commit together. Admissions bind their currency receipt.
Mismatched account/collection receipts fail closed, including a previously
committed account transaction whose participant documents disagree. Repeated
matching admissions/settlement remain no-ops. A collection draft cannot replace a
newer owned snapshot or account participant.

Support the gated schema-1 S25 documents already created during development.
Validate the old complete document before mutation. Atomically import its exact
remaining balance into an unused S25 account and publish schema 2, annotating its
existing admissions with the migration receipt. Record one prospective opening
migration; do not invent the old individual purchase/entry/payout history.
Replaying the journal completes the same migration once. An existing conflicting
S25 account, malformed data or unavailable storage preserves all files and blocks
mutation; no balance is guessed, reset, summed or copied from Original.

Source wallet migration does not change the reward formula, earned ownership,
decks, score, native replay identity or existing match receipts. Schema 1 remains
readable solely for validated migration. All new writes use schema 2. This is a
season integration correction, not a shared currency infrastructure redesign.
