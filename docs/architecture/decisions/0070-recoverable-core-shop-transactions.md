# ADR 0070: Recoverable core Shop transactions

Status: accepted

Date: 2026-10-09

## Context

The core Icons TCG Shop previously saved currency, collection copies, and purchased
card unlocks through separate manager calls. A failed second write could charge a
profile without granting its card or entitlement, while a failed sale could remove
a card without durably granting its payout. The shared Shop is also used by IconsTD,
so this is a profile-economy contract rather than a screen-local concern.

[ADR 0042](0042-profile-economy-transactions.md) already defines the profile journal
and recovery guarantees. The core Shop needs to participate without changing card
prices, unlock gates, sale policy, or existing document names.

## Decision

Core Shop buy, sell, and individual unlock operations use
`CurrencyMgr.apply_profile_transaction` with detached after-images for every other
participant. Collection and stats managers prepare candidates without publishing
them. After the journal commits, the participant after-image is installed in memory
before currency change signals are emitted, so signal observers cannot see a new
balance paired with old Shop state.

Buy and sell identities are random per user operation and are recorded in both
`currency.json` and the additive `shop_transactions` field in `collection.json`.
An interrupted operation retains its identity for an in-process retry. Purchased
card unlocks use the deterministic identity `core_shop:unlock:<card-id>` and the
existing entitlement as their duplicate guard. Every operation is bound to the
profile id active when requested; a callback for another profile is rejected.

Pending journals are recovered before preparing a new Shop candidate. A service
does not report success or emit collection/stat signals until commit completes.
The existing profile journal remains the source of crash recovery and file-conflict
rules.

## Consequences

- A committed Shop exchange recovers to matching currency and card/entitlement
  state after process interruption, and repeating its identity is a no-op.
- Existing collection files remain readable. Transaction receipts are additive and
  are retained because the matching currency identities are also retained.
- Core Shop prices, visibility, Exotic unlock eligibility, and the current ability
  to sell any owned copy are unchanged. Protecting copies used by saved decks is a
  separate product decision.
- Direct collection grants, match rewards, reel payouts, developer cheats, and save
  slot deserialization are not silently converted into Shop exchanges. They require
  their own participant and receipt decisions if made transactional later.
- Transactions are synchronous in one process. ADR 0042's limitations for power
  loss, filesystem damage, and concurrent processes still apply.

## Related implementation and knowledge

- Code/configuration: `icons_tcg/scripts/shop_transaction_service.gd`,
  `icons_tcg/scripts/deck_builder_controller.gd`,
  `autoloads/03_card_collection_manager.gd`, `autoloads/04_currency_manager.gd`,
  `autoloads/stats_manager.gd`
- Verification: `tools/verify_core_shop_transactions.tscn`,
  `tools/verify_core_shop_restart.tscn`
- Documentation: [Decks, editors, and history](../../games/icons-tcg/decks-editors-and-history.md)
- Extends: [ADR 0042](0042-profile-economy-transactions.md)
