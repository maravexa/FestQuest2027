# ADR 0181: S25 ownership, challenges and atomic settlement

Status: Accepted. Date: 2026-11-11.

## Decision

S25 owns a separate profile document, wallet, score, starter selection, saved decks,
entry admissions and durable settlement receipts. It never reads ownership from
Original or spends its Electrum. Browsing an unlocked season does not create a
save. Invalid or unavailable content and unreadable saves preserve existing data.
The sealed native catalogue admits all 197 base cards; provisional paired forms
are excluded. Source faction is a presentation/starter grouping, distinct from a
card's compiled native quanta affinity and its typed attack element.

The six starter choices each grant a deterministic legal 30-card deck: two
lowest-rarity Minions at six copies, three Icons, three Gear and three Specials at
two copies. Ties use stable source IDs. Starters use Chroma because a source
faction can contain several native affinities. Existing Chroma income supports
all twelve affinities; this trades focused income for access to mixed cards.
Saved decks may select Chroma or one of the twelve native marks and follow the
shared 30–60 card / six-copy admission rules. No source upgrade curve is invented.

The six challenge labels are Legend, Demi God, Younger God, Neo God, Elder God
and Void Mother. Reuse the existing six playable Original difficulty/reward rows
(0, 1, 2, 3, 4, 6) as an explicit initial balance policy, multiplying opponent mark
income by the sealed S25 three-quanta baseline. Higher challenges may use all
cards in their selected source faction. Opponent generation uses a local seeded
shuffle, never consumes authoritative match randomness, and freezes the resulting
loadout before admission. Source/native affinity and cost tuning remains a balance
acceptance task; these defaults do not claim equivalence with the source engine.

Reuse existing pure buy/sell formulas with source rarity plus one. Purchases admit
any compiled S25 base card; selling must leave at least one playable saved deck.
No Original resources, Oracle rewards, upgrade purchases or loot-spin pool are
borrowed implicitly. Challenge currency and score use the selected existing reward
row, with the exact reward breakdown frozen by the session owner. Losses grant no
currency. UI must show the actual settlement components, not promise a loot system
that has not been implemented.

Entry debit and the active-session document share one existing ProfileJSON atomic
transaction. Terminal currency, score, wins, immutable receipt and settled session
share another. A repeated matching identity is a no-op; changed outcome/context is
an error. Settlement requires a recorded admission. Keep bounded receipts rather
than evicting once-only guarantees; reaching a cap preserves the prior save and
requires an explicit later migration. Reject stale in-memory drafts using the
current collection file checksum before committing. The session owner binds the
native terminal result and frozen challenge context; arbitrary UI/network input
is never a reward authority.

Reuse the existing Elements-family immutable chunk container, with a separate
`iconic_elements_s25_chunks` directory and sealed S25 base identity. Each checkpoint
exports only a bounded command tail and references previously sealed chunks. The
small session document commits after chunk verification; missing or changed
chunks fail closed. Detached replay uses ordinary typed commands, verifies every
native-state digest (including the exact hexadecimal native hash), and never pays
rewards. Restore retains the originating artifact identity even when verified
compatible local bytes provide portable execution. Async restoration yields
between chunks and bounded command batches and rechecks profile/cancellation.
Physical cross-platform restoration remains a separate acceptance claim.

This decision defines the collection/settlement and replay contracts. It does not assert that
season UI, match replay, LAN, stripped exports or physical Android acceptance are
complete. Those boundaries require their own executable evidence before admission
is exposed to players.

See [service and restart evidence](../../audit/2026-11-11-elements-s25-owned-progression.md).
