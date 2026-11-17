# Achievements

[`AchievementMgr`](../../autoloads/achievement_manager.gd) owns profile unlock IDs,
conditions and the visible roster. Core contains shared Season 25 collection goals,
qualified gameplay earnings and wins across distinct installed games. TCG, TD,
Empire, Arena and Brawl keep their own playable-mode goals. Elements remains a
separate mod category with its own economy. A product hides goals requiring games
it does not ship; unavailable and disabled-mod progress remains on disk.

There are 80 first-party entries: Core 10, TCG 38, TD 17, and five each for Empire,
Arena and Brawl. All 61 earlier IDs remain valid. Existing `*_campaign_win` keys
for the 3D games now describe qualified Skirmish, Deathmatch and stock matches.
The other new 3D goals require 5/10/50 qualified wins or 10 qualified results;
TD adds wave 25 and 25 qualified Campaign victories. Practice, assisted and
mod-disqualified results follow the existing progression owners' eligibility.
Placeholder Campaign/Multiplayer buttons do not award achievements.

## Qualified Doubloons

`currency.json.gameplay_earnings` is a version-1 object containing a copper-unit
Doubloon total. Old profiles begin at zero, regardless of balance, legacy lifetime
statistics or old transaction receipts. The Core thresholds are 1,000, 10,000 and
100,000 copper. They count explicit positive standard-Doubloon payments from the
TCG settlement/reel and qualified TD spoils boundaries after tracking begins.
No currency payout is invented for games whose results currently award only wins.

The wallet total and earned total commit under the same idempotent receipt and
participant journal. Starting money, refunds, generic/developer credits, imported
slot balances and Elements Electrum add nothing. TCG assisted terminals and older
terminals without the earnings eligibility field still follow their existing
payout rules but add no qualified earnings. Spending and loss penalties do not
subtract earnings. Profile archives retain the field; slots cannot replace it.
Unsupported counter versions block mutation and retain their bytes.

## Persistence and art

Unlock writes persist detached after-images before updating memory or publishing
notifications. Failed writes are silent and retryable. Unknown IDs/fields, aliases,
avatar keys and hidden mod counters survive valid migrations. Profile creation,
switching and deletion retire outgoing notifications; deferred currency checks
carry their initiating profile ID.

All 80 first-party entries use 512px generated WebP illustrations. The original
33 TCG images are preserved byte-for-byte as Season 25 concept art. The
[provenance manifest](../../assets/achievements/PROVENANCE.json) records prompts,
source/runtime hashes, generation dates and original concept hashes. High-resolution
generation sources stay in the retained task evidence rather than game exports.
Avatar references remain `achievement:<stable-id>`, including `sabrina`'s existing
migration to `bewitched`.

## Local verification

Run `python3 tools/verify_achievement_art.py` for asset/provenance integrity (Pillow
required). The shared local contract runner includes `core_achievements`,
`core_achievements_restart` (three fresh processes), and
`core_achievements_rendered --visible`. The rendered case opens the production
profile, Core/game/Elements filters and popup at desktop, 1024×600, 4:3 and phone
landscape sizes with normal/enlarged role text. This is simulated desktop evidence,
not physical Android acceptance. Reward and TD spoils restart checks cover journal
interruption at participant replacement boundaries.

See [ADR 0213](../architecture/decisions/0213-core-achievements-and-qualified-earnings.md)
and the [verification guide](verification.md).
