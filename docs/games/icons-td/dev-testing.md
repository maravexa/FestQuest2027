# TD developer testing

Enable **Dev Tools** under Mods, then use the profile-bar console or the battle log. `/help` lists commands available in that context. TD reuses the shared [DevCheats dispatcher](../../../shared/util/dev_cheats.gd); [TD profile commands](../../../icons_td/scripts/dev/td_profile_cheats.gd) and [battle commands](../../../icons_td/scripts/dev/td_battle_cheats.gd) own TD mutations.

## Profile setup and progression

| Command | Effect |
| --- | --- |
| `/cardcollector` | Grant five copies of every S25 card to the shared collection |
| `/deckmaxxing` | Grant S25 cards and save 18 named `DEV:` TD loadouts derived from the TCG pillars, capped at four Icons/four Specials |
| `/unlock odd`, `/unlock rare`, `/unlock exotic`, `/unlock endless` | Set TD prerequisite win counts to open that tier and its prerequisites |
| `/tdprogress common 5 3` | Explicitly set Common to five wins and three best stars; accepts Common/Odd/Rare/Exotic, nonnegative win counts and 0–3 stars |
| `/achieve all` or `/achieve td_campaign_win` | Force-unlock TD achievements only |
| `/opensesame` | TD deck grants, all TD tiers/achievements and 1,000,000 doubloons; no TCG tier or later-season unlocks |
| `/tdopponents` or `/tdopponents il` | List commander IDs, deck names and identities; guild prefixes are `il`, `mg`, `bc`, `gg`, `sl`, `tf` |
| `/ilovemoney 500`, `/curator` | Existing shared currency or art/skin grants |

Profile commands persist immediately. Collection, currency and cosmetics are shared profile features; TD decks and rarity counters remain separate from TCG. `DEV:` deck names are reserved for repeatable test grants and are replaced when that command runs again. Progress commands are deliberate test edits; they do not reconstruct wins discarded by older code. Old earned achievement unlocks are retained.

## Battle tools

Every successful mutating battle command marks the attempt assisted **before** changing state, including a forced terminal outcome. That attempt and Retry cannot earn ordinary Campaign stars, wins or achievements. Returning to the menu and starting a fresh unassisted attempt restores normal eligibility. `/tdstatus`, `/help`, unknown commands and rejected arguments do not disqualify an attempt.

| Area | Commands |
| --- | --- |
| Inspect | `/tdstatus` prints mode, initiating profile/run, qualification flags, resources, towers and numbered creeps |
| Resources/base | `/tdessence 1000`, `/tdhp 20`, `/tdgod on` or `off`; zero HP tests defeat, god mode prevents damage while retaining leak counts |
| Wave/opponent | `/tdwave 30`, `/tdopponent il_empress_rachel`; wave jump replaces current creeps, opponent selection changes future spawns |
| Creeps | `/tdspawn il_vampire_hunter 5`, `/tdcreep 0 100 10` (index, HP, shield), `/tdclear`, `/tdleak` |
| Elements/dispel | `/tdpips 0 fire 2` applies normal immunity-aware stacks; `/tdbuff creep 0 2 3 5` adds a dispellable damage/shield buff for five seconds |
| Towers | `/tdtower il_blademaster_rio 0 0`, `/tdxp 0 0 1000`, `/tdstance 0 0 defense`, `/tdsell 0 0`; an undeployed roster slot may be replaced to test another Icon |
| Timed tower buffs | `/tdbuff tower 0 0 2 1 5` adds two damage and one speed for five seconds |
| Specials | `/tdspecial 1 mg_special_recall` equips and unlocks a Special; `/tdready` unlocks/recharges all equipped Specials; normal 1–4 and aiming then exercise the real cast path |
| Corpses/support | `/tdcorpse il_vampire_hunter 0 0` supplies a corpse for Grave Robbing or Necromancy; Blood Ritual and Regrowth use normal tower selection/casting |
| Timing | `/tdspeed 0` pauses; values through 10 set test speed. `/tdstep 1` explicitly advances one simulation second even while paused, bounded to 60 seconds per command |
| Terminal UI | `/tdwin 1`, `/tdwin 2`, `/tdwin 3`, `/tdlose`; Endless rejects forced victory |

Coordinates are zero-based build-grid cells. Creep indices come from `/tdstatus` and can change as enemies die. `/tdspawn` accepts authored S25 Minions or Icons, with up to 200 per command. Runtime edits leave card resources unchanged. Tower placement keeps the four-tower cap, supplies missing purchase Essence, and updates the palette. Special replacement keeps the four-slot cap and rejects duplicate IDs.

The TCG Sandbox offers board-slot creature editing, player HP changes and manual combat setup. TD's corresponding surfaces are creep/tower commands, base/Essence controls, effect and corpse setup, and explicit simulation stepping. TD has no player hand, gear slots, turn actions or tournament bracket to fabricate. The Map Editor and shared profile/shop/deck UI remain their own developer and player flows.

See [verification](verification.md) for isolated command checks and the normal-startup save regression. Do not run profile-writing fixtures against personal data.
