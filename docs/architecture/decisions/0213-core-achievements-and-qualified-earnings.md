# ADR 0213: Core achievements and qualified gameplay earnings

Status: Accepted

## Decision

Core is a shared achievement category, visible in every first-party product. The
five existing Season 25 collection IDs move to Core without changing their IDs,
conditions or unlocked/avatar identities. Game-specific combat, tutorials and deck
milestones remain local. Elements keeps its mod-owned achievements and economy.
Hidden or disabled-game/mod unlocks and progress remain stored. Cross-game goals
that require more games than a product ships are hidden without deleting progress.

Add a versioned gameplay-earnings counter to the existing currency document. Old
profiles begin at zero: balance, lifetime credits, ledger opening entries and old
receipts cannot establish qualified historical earnings. Only explicit positive
qualified standard-Doubloon payouts at authoritative settlement boundaries count.
They commit with the same wallet receipt and participant journal. Starting funds,
refunds, developer adjustments, generic credits, imports/save-slot restores and
Elements Electrum never count. Spending/loss penalties do not reduce earned totals.
Archive restore retains the counter; slot snapshots cannot replace it.

Unlock mutations use detached after-images. Persist before changing live unlocks
or emitting notifications. Failed or unsupported writes retain bytes and produce
no false unlock. Unknown IDs/fields, legacy aliases and mod progress are retained;
profile changes cannot redirect in-flight callbacks or queued notifications.

Existing 3D first-win IDs remain stable and describe the implemented qualified
Skirmish/Deathmatch/stock match modes. Added milestones read existing qualified
win/result counters; placeholder Campaign and Multiplayer routes grant nothing.

Archive all 33 original TCG images byte-for-byte under Season 25 achievement
concept art. New opaque square illustrations use a cohesive generated art direction,
512px optimized WebP runtime assets, and per-ID prompt/source/runtime provenance.
Achievement avatar keys remain ID-based. No hidden full-resolution generation
payload is added to game exports.

## Owners

See the [achievement contract](../../systems/achievements.md),
[`AchievementMgr`](../../../autoloads/achievement_manager.gd),
[`CurrencyMgr`](../../../autoloads/04_currency_manager.gd) and
[art provenance](../../../assets/achievements/PROVENANCE.json).
