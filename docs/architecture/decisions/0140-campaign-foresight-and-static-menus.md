# ADR 0140: Static campaign menus and Oracle foresight

Status: accepted

Date: 2026-11-01

## Decision

Campaign builds all static level buttons, title/rarity bands, state and rewards synchronously on entry and on return from Deck/Shop. Opponent artwork and deck identity alone may resolve later. Without foresight the portrait stays gray with a question mark and the deck name stays `???`; no opponent-art lookup or subscription is performed. Locked False God concealment remains independent of foresight.

Each fresh eligible daily Oracle claim refreshes foresight to seven Campaign matches. Existing card, Electrum and three-battle pet rewards remain unchanged. Older records without foresight start at zero; no retroactive claim is invented. Replayed claims do not refresh it.

A played eligible match is a successfully initialized Campaign battle mounted for play, after its normal entry checks and charge. Menu visits, failed setup, Quickplay and PvP do not consume foresight. Before gameplay admission, Oracle atomically records the match ID and decrements once when a charge exists. A failed write blocks player/AI admission and permits retry or ordinary exit. The existing entry charge policy is unchanged. Receipts survive service reload and new daily claims; resuming the same match ID cannot consume again. This does not add a new persisted match-save system.

Shared menu readiness keeps cancellation, held-input release and ownership checks, but draws no full-screen loading shade or text. Campaign's return gate remains input-only. Required static tier labels are content labels, not a tagline beneath the menu title.

## Verification

The campaign-foresight contract checks legacy Oracle data, refresh/replay, seven uses, receipt reload, failed writes, profile isolation, immediate poster construction, placeholder subscriptions, actual match admission, and desktop/small-landscape label geometry. Existing Oracle, reward, resume, artwork, UX29 and full shared-contract checks remain required.
