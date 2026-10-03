# IconsTD

IconsTD is the Season 25 tower-defense mini-game. Players place Icon towers and cast Specials around a path to defend a base. It shares card definitions, art, selected combat helpers and UI with Icons & Minions; TD owns its spatial targeting, real-time effects and economy. See [rewards and content eligibility (ADR 0020)](../../architecture/decisions/0020-td-rewards-and-content-eligibility.md), [rotating bounties and testing (ADR 0019)](../../architecture/decisions/0019-td-opponents-and-testing.md), [wave and Special rules (ADR 0018)](../../architecture/decisions/0018-td-campaign-waves-and-specials.md), [ADR 0016](../../architecture/decisions/0016-td-runtime-and-profile-contracts.md), [Special adaptations](specials.md) and [verification](verification.md).

## Loadout and campaign

A loadout contains up to **four distinct owned S25 Icons and four distinct supported S25 Specials**. Starting a match requires at least one Icon. An empty saved loadout can fall back to up to four owned S25 Icons; a nonempty Special-only loadout is rejected. Launch never grants database cards. [TDRosterPolicy](../../../icons_td/scripts/data/td_roster_policy.gd) supplies the shared editor, persistence and launch policy. The engine independently enforces registered card identity, class, season, uniqueness and caps at action boundaries.

The profile bar’s **DECK** action opens the shared builder with TD's card limits. Players can name, save, select and delete TD decks, then choose an Icon portrait from the deck header. Campaign and Quick Play use this same entry point; their duplicate deck selectors are removed. Selecting a saved deck changes the next match's loadout; composition edits require **Save Deck**. Portrait preferences save independently of pending card edits. TD decks belong to `icons_td.json`, never the TCG Standard/XL library; existing flat rosters become **TD Deck** with reserved IDs preserved. [ADR 0017](../../architecture/decisions/0017-named-mini-game-decks.md) defines this shared UI and separate storage contract.

Campaign uses the five stable built-in maps. Common always uses Harbor Approach; Odd, Rare and Exotic use Market Row, Guild Gate and Inner Keep. **Odd requires 5 Common wins, Rare 10 Odd wins, Exotic 15 Rare wins, and Endless 25 Exotic wins**, matching the TCG Standard thresholds. TD stores its own counters separately from TCG. Quick Play exposes every library level, including mod maps, but grants no Campaign progress. The four finite tiers have **30 Common, 40 Odd, 50 Rare and 60 Exotic waves**. The fifth map is **Endless Mode**, unlocked after 25 Exotic wins; it generates waves indefinitely until defeat or forfeit. Icon creeps appear every tenth generated wave. Quick Play uses large buttons with the actual map layout and the selected commander’s portrait and deck name. Built-in Quick Play maps roll from the same S25 catalogue as Campaign and launch the displayed opponent; returning rerolls them. Custom maps retain their authored pools. [TDLevelLibrary](../../../icons_td/scripts/data/td_level_library.gd) loads authored map overrides and appends mod maps, so edited/custom content can have different wave tables.

The Campaign bounty board reuses the TCG [poster presentation](../../../shared/ui/bounty_poster_visuals.gd): card-art portraits, guild frames, rarity borders and lock bands. Each portrait is the rolled [opponent deck’s commander](opponents.md), who actually appears in that attempt’s Icon waves. Opponents rotate through all authored S25 Icons using a shuffled pool; normal progress refreshes retain the displayed opponent, while returning from a match rerolls it. Retry retains the same commander and deck. Best stars stay attached to the tier map, and the save also tracks wins/stars against each commander. The [TD campaign controller](../../../icons_td/scripts/ui/td_campaign_controller.gd) supplies map names, wave counts, earned stars, win counts, the Endless best wave and rarity unlock requirements. The heading places **Bounty Board** on the left and **Season 25** on the right, using TCG’s subtitle size. Deck names sit immediately below commander names; large stars show saved tier progress. Endless uses TCG’s Tournament red. Posters wrap into a scrolling grid on narrow screens; keyboard focus remains visible after resizing, and profile changes refresh decks, locks and stars.

Generated waves keep authored creep HP and shield for waves 1–5, then add **0.15 times the authored value per wave**: ×4.75 at wave 30, ×4.90 at 31, ×5.20 at 33 and ×6.25 at 40. Count and spawn pressure still grow each wave; rarity advances every ten waves. This avoids a separate durability jump at a rarity transition. The multiplier applies to HP and shield, not elemental immunity or typed resistance. Beyond wave 60, Endless adds `0.02 × (wave − 60)²` to durability and increases movement speed by 2.5% per wave up to ×3. Spawn queues cap at 200 Minions and 12 Icons, while durability keeps rising.

Clear every finite wave and its remaining creeps to win; zero base HP or forfeiting loses. **Three stars requires zero creeps reaching the base**, even if protection prevented their damage or later healing restored HP. Another win earns two stars at at least half the starting base HP, otherwise one. TD has no doubloon clear payout. Qualified finite Campaign victories offer the same **Spoils of War** reels as TCG: **1/2/3/5 spins** for Common/Odd/Rare/Exotic and the same **25% win chance per spin** and winning-outcome tables. Candidates come from the defeated commander and its active TCG pillar decks, scoped to S25. Cards join the shared collection; collectables and jackpots use the shared reward services. Endless, Quick Play, losses and assisted runs have no victory spins.

## Simulation and combat

Towers start in ATTACK and fire in both stances. ATTACK adds the attack ability's damage modifier; DEFENSE uses base attack. The active stance contributes its speed modifier. A non-physical defense ability supplies the DEFENSE firing element, otherwise the attack ability does. Proc chance uses the shared card-derived calculation. Tower shields are informational because creeps do not attack towers; protective Specials instead affect an enclosed base.

| Attack type | ATTACK radius, in cells | ATTACK effect | DEFENSE effect |
| --- | --- | --- | --- |
| Melee | 2.1 | 50% stun chance | 100% stun chance |
| Ranged | 3.675 | 25% critical chance | 50% critical chance |
| Spell | 5.25 | At least 2-cell splash | Same splash rule |

DEFENSE halves each targeting radius. Acquisition and splash intersect their circles with the visible creep body, whose radius is **0.32 cells**. Rendering and hit tests share `TDEnemy.body_radius_px`; a creep can therefore be hit before its centre enters the circle. Spell splash preserves any larger authored radius and deals 50% damage to secondary targets before their own defenses. Its two-cell minimum reaches adjacent wave-one minions, whose initial centre spacing is 1.87 cells. Targets are ordered by path progress, including progress within a segment. Resizing reprojects creeps along the path.

Fire cooldown is `1.3 seconds × attack-type multiplier ÷ active speed`: Melee uses 0.8, Ranged 1.0 and Spell 1.55. At speed one these are 1.04, 1.3 and 2.015 seconds. Both stances use this formula; attack type, proc chance, typed resistance and the shared card's authored stats retain their existing contracts.

[TDEnemy](../../../icons_td/scripts/sim/td_enemy.gd) handles typed resistance, shields, healing, status immunity and elements using shared card-instance helpers. HEAL towers prioritize an injured base in range; otherwise they target Undead. Living creeps are not attacked by healing towers and Mech are immune to healing. Tower healing against Undead uses shielded damage; Feast of Champions explicitly uses true damage. TD does not execute the entire TCG keyword, gear or turn lifecycle.

The engine advances fixed simulation steps, retains unprocessed time and uses a match-local RNG. Pause freezes simulation time; speed scales it. Once a match ends, later updates/actions cannot grant combat or Essence changes. Numeric cadence, XP and tower tuning live in [tower_defense_constants.gd](../../../autoloads/constants/tower_defense_constants.gd), exposed through `Constants.TD_*`.

Placement costs `100 + 50 × deployed permanent Icon count` Essence. Specials unlock once per match for **100/150/200/250 Essence**, counting only previously unlocked Specials. A permanent Icon must be deployed before buying a locked Special, including through a hotkey. Buying either type does not increase the other’s price. Unlocked Specials recharge in **20/25/30 simulation seconds for Odd/Rare/Exotic**, with no per-cast charge. Selling refunds half the price paid and frees that Icon for redeployment. Kills and wave clears provide Essence; [Special collection bonuses](specials.md) affect those rewards with fractional carry. Towers earn XP from direct/splash damage and killing blows, advance from level one to four, and gain 15% damage per level above one. Temporary Necromancy support has a separate cap and lifetime.

## Input, UI and map editing

Left-click places the armed Icon, aims a Special or selects an existing tower/creep. Right-click cancels an armed card or toggles a tower; Shift-right-click sells. Selected towers also expose visible stance and sell actions. Recall uses a source-tower selection followed by a destination. The field owns armed selection and publishes changes to the palette. Keys **1–4** unlock and arm the equipped Specials in deck order; their portraits show a recharge donut and remaining seconds. Tab retains keyboard focus traversal. **Space** starts the next wave as soon as the current queue has spawned, even with survivors still on the map. Early dispatch grants **2 Essence per surviving creep, capped at 50**, without collection multipliers. Surviving creeps keep their originating wave’s kill reward; each wave pays its clear reward once. Text fields and modal overlays retain their input. Pause and result screens stop the field. Base-effect messages occupy a fixed sidebar area; appearing, wrapping or expiring text cannot resize the field or move the palette.

Campaign, Quick Play, palette and editor surfaces use shared text/theme helpers and bounded or scrolling layouts. Previews explain TD range, cadence and casting rules. Developer tools gate the Map Editor entry. [TDMapEditor](../../../icons_td/scripts/ui/td_map_editor.gd) validates the complete map before writing, preserves edits on failure and confirms replacement of a dirty document. Authored overrides are saved as `icons_td/data/maps/<id>.tres`.

## Profile progress and settlement

[IconsTDSaveManager](../../../icons_td/scripts/icons_td_save_manager.gd) writes `icons_td.json` in the active profile directory. Roster changes and qualified terminal results commit through a temporary file and rename; failure leaves the previous committed memory and file intact. An unreadable or unsupported profile file is preserved and blocks writes until repaired. Profile creation, switching, refresh and deletion reset/reload TD state through [ProfileMgr](../../../autoloads/profile_manager.gd).

[TDRunSession](../../../icons_td/scripts/data/td_run_session.gd) captures initiating profile, mode, content eligibility and a unique run ID. The first terminal outcome, metrics and eligibility are frozen. Only built-in Campaign attempts without gameplay assistance or gameplay-affecting mods qualify; showing developer tools or opening the console alone does not disqualify a run. Gameplay-assistance entry points call `mark_developer()`. Bundled packs are shipped content and do not disqualify ordinary Campaign runs. Imported card packs are MOD-season content and cannot replace shipped cards, so unused cards or maps do not disqualify S25 Campaign. Enabled user hooks targeting TD (or all games) and the selected custom mod map still make the attempt practice. Packs explicitly targeting other games and cosmetic-only packs do not. Switching profiles cannot settle a pending result into the new profile. Retry creates a new run ID and preserves launch provenance; terminal callbacks and save retries cannot double-count a committed run.

The battle settles before presenting rewards. A failed save shows **Progress not saved** with **Retry Save**; leaving or retrying an unsaved result requires an explicit leave-unsaved choice. Achievement checks follow a successful progress commit. The result uses Review, Spoils of War and Rewards tabs. Its primary button runs all remaining spins before offering Continue; Retry is disabled while spins remain. A persisted entitlement is claimed before the first spin, so rebuilding results cannot reroll it. Failed claims leave spins unspent, and rewards cannot transfer to another active profile. Closing the application during a claimed animation does not resume the remaining spins, matching the TCG lifecycle. Gameplay navigation does not award progress.

Profile storage is authoritative over global plugin-slot snapshots. A same-profile snapshot cannot roll back an existing profile file; an absent TD payload has no effect. Foreign or unsupported-version snapshots are retained in `legacy_imports` without applying their progress. Historic fifth-map clears and legacy unqualified clears remain in `legacy_clears`, not Campaign gates or achievement counters. Eligible legacy roster cards can fill an empty roster; displaced/ineligible IDs remain in `reserve_ids`, and the original import is retained. Reserved IDs are recovery data, not active playable cards. Older saves preserve best stars and already unlocked tiers; migration credits one known win per cleared tier without inventing historical replay counts. Existing achievement unlocks remain intact. Qualified Endless runs retain the highest wave in `stats.endless_best_wave`; they grant no finite clear or win-only achievement.

## Developer testing

Enable Dev Tools and use `/help` in the profile-bar console or battle log. [TD cheat reference](dev-testing.md) covers profile setup, rarity progression, battle state, Special effects, timing and terminal results. Mutating battle commands mark the attempt assisted before acting; inspection does not. Explicit profile commands can set test progress.

## TD achievements

[AchievementMgr](../../../autoloads/achievement_manager.gd) evaluates these against committed, qualified TD data. Boss kills and cast kills can count on Campaign losses; achievements explicitly requiring a win do not.

| Achievement | Requirement |
| --- | --- |
| Tower Defender (`td_campaign_win`) | Win one qualified Campaign match |
| Campaign Defender (`td_campaign_complete`) | Clear all four finite Campaign maps |
| Unbroken Defense (`td_three_star_clear`) | Earn three stars in Campaign |
| Complete Defense (`td_campaign_three_stars`) | Earn three stars on all four finite maps |
| Veteran Tower (`td_veteran_tower`) | Win after a tower reached level four, even if later sold |
| Icon Breaker (`td_icon_breaker`) | Defeat 100 Icon creeps across eligible Campaign attempts |
| Prepared Caster (`td_prepared_caster`) | Win after successfully casting four different Specials |
| Concentrated Fire (`td_concentrated_fire`) | Defeat five creeps with one Special cast, including attributed delayed kills |

## Implementation owners

| Responsibility | Source |
| --- | --- |
| Registration and launch | [IconsTDEntry](../../../addons/icons_td/icons_td_entry.gd), [PluginLoader](../../../core/plugin_loader.gd), [project.godot](../../../project.godot) |
| Menus, roster and run creation | [TDMainController](../../../icons_td/scripts/ui/td_main_controller.gd) |
| Simulation, wave lifecycle and result metrics | [TDEngine](../../../icons_td/scripts/sim/td_engine.gd), [TDWaveDirector](../../../icons_td/scripts/sim/td_wave_director.gd), [TDEnemyPool](../../../icons_td/scripts/sim/td_enemy_pool.gd) |
| Card-to-tower stats | [TDTower](../../../icons_td/scripts/sim/td_tower.gd), shared [CardStatProfile](../../../shared/combat/card_stat_profile.gd) |
| Special conversion and execution | [TDSpecialCatalog](../../../icons_td/scripts/sim/td_special_catalog.gd), [TD Special runtime](../../../icons_td/scripts/sim/td_special_runtime.gd) |
| Field input/rendering and previews | [TDField](../../../icons_td/scripts/render/td_field.gd), [TDPreviewController](../../../icons_td/scripts/input/td_preview_controller.gd), [TDPreviewPopup](../../../icons_td/scripts/ui/td_preview_popup.gd) |
| Battle UI, result/save recovery and audio | [TDBattleController](../../../icons_td/scripts/ui/td_battle_controller.gd), [TDBattleAudioPresenter](../../../icons_td/scripts/ui/td_battle_audio_presenter.gd), shared [MatchResultOverlay](../../../shared/ui/match_result_overlay.gd) |
| Map representation and validation | [TDMapDef](../../../icons_td/types/td_map_def.gd), [TDMapValidation](../../../icons_td/scripts/util/td_map_validation.gd) |

TD has hard autoload, plugin and achievement dependencies. Removing its directories requires updating those integration points. [Verification coverage and limits](verification.md) distinguish contract fixtures, rendered UI checks and performance probes from campaign balance or device certification.
