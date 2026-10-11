# 0046: Elements fidelity and isolated mod currencies

Status: accepted

Date: 2026-10-05

## Decision

Use independently supported wiki rules for the Elements recreation. Correct confirmed rule, deck-legality and challenge differences; retain ambiguous historical behavior until evidence resolves it. Preserve the pinned upstream inputs and record native corrections as reviewed patches. Existing artwork customization and LAN remain supported. Online competitive services are out of scope; Arena is deferred.

Supersede ADR 0041's fixed challenge economy and ADR 0032's shared-currency/shop policy with EtG-only Electrum, rarity-based acquisition, individual card upgrading, quests, score and health/mastery rewards. The shared currency service supports namespaced mod currencies and custom symbols without changing existing Doubloon/Credit APIs or balances. Mod-currency transactions use the same recoverable profile journal and idempotent receipts. Electrum uses the existing doubloon icon with a lowercase `e` overlaid. Existing cards, decks and customizations survive migration; no shared currency is confiscated or implicitly converted. Invalid legacy decks remain inspectable/editable but cannot enter ordinary play until repaired.

Add a daily offline Oracle using the shared Spoils of War slot-machine presentation: first reel element symbol, second corresponding zodiac symbol, third card reward. Oracle claims are bound to the active profile and persisted atomically before revealing rewards, so closing/restarting cannot reroll or duplicate a claim. Its offline reset and award policy must be documented and tested. Oracle does not introduce account services or Arena.

ADR 0095 supersedes the shared-reel presentation with a dedicated Original-inspired wheel. The
atomic daily claim, profile binding and offline scope decided here remain unchanged.

## Related

- [Fidelity sources and remaining uncertainties](../../../mods/iconic_elements/RESEARCH.md)
- [Season and collection](0032-iconic-elements-season-flow.md)
- [Fixed challenge economy, superseded](0041-iconic-elements-fixed-challenge-economy.md)
- [Recoverable transactions](0042-profile-economy-transactions.md)
- [Shared presentation APIs](0045-shared-mod-presentation-apis.md)
- [Oracle wheel presentation](0095-iconic-elements-oracle-wheel.md)
