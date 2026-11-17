# Icons & Minions TCG verification

Use the smallest check that exercises the changed contract. Source inspection, an engine parse, a passing assertion, and a completed integration scenario establish different things. Current card descriptions define intended behavior; obsolete test expectations must not override them. See [known issues](../../../KNOWN_ISSUES.md) for unresolved behavior and release coverage.

Run from the repository root on Linux with Python 3 and the Godot version pinned in [`.godot-version`](../../../.godot-version), after the project has its normal imported assets and class cache:

```sh
python tools/run_tcg_contract_checks.py --godot godot
python tools/run_tcg_contract_checks.py --godot godot --checks docs rules
```

[The runner](../../../tools/run_tcg_contract_checks.py) creates new XDG data/config/cache directories for each process, passes `--no-mods`, and retains logs, command lines, engine version, HEAD, working-tree status, source hashes, and JSON results in a printed temporary directory. `--output /absolute/new/directory` selects another evidence destination; it must not already exist. `--timeout 180` bounds each engine process. HEAD alone does not identify a dirty working tree; use the source hash manifest alongside it.

Prepared source snapshots without Git metadata report HEAD/status as unavailable. Their source hashes and execution checks still run.

Each check must exit zero, print its specific success marker, and emit no assertion, script, parse, or engine `ERROR:` lines. Timeouts, missing markers, and source changes during a run fail the runner. Warnings remain visible in logs. The runner does not prepare imports or change production rules. It refuses custom project user-directory configuration until its isolation is reviewed. Other operating systems need an equivalent isolated profile arrangement before executing checks that write saves.

## Documentation navigation check

`--checks menu_standards` checks cross-game action colors, Icons Mini carousel navigation and build filtering, profile control proportions, flush banners, the lazy profile-customization boundary at desktop/landscape/portrait sizes, half-board art dimensions/persistence/rendering, and legacy AI/LAN history captions.

`--checks menu_layout` exercises the actual Quick Play selectors, compact Random action, filter disclosure, narrow caption bands, eight-card deck providers and LAN identity rows. Rendered inspection at normal and enlarged UI scales remains separate from the headless geometry assertions.

Run `python3 tools/verify_tcg_docs.py` after changing the canonical entry points or topic pages. It checks local Markdown link targets, retired-context dependencies, borrowed product references, and Git ignore visibility in the active TCG document set. This is a navigation/content check, not gameplay verification, an exhaustive IP search, or validation of external URLs.

Git visibility is reported as unavailable in a snapshot without Git metadata; content and link checks still run there.

## Claim-to-check map

The labels below are printed by [the documentation contract scene](../../../tools/verify_tcg_doc_contracts.gd). It calls production setup, turn transitions, request/apply methods, resolvers, and snapshot builders. Repeated-card fixture decks are deliberate mechanic fixtures; they do not establish legal deck construction.

| Claim / expected example | Owning implementation | Executable check and scope |
| --- | --- | --- |
| E01–E12: opening seven, first turn skips its normal draw, later fixed one-card draws respect seven-card cap; banked +3 income; paid draws cost 1/2/3 and reset next turn; DRAW → PLAY → END | `TCGMatchRules.standard()`, `default.tres`, `TCGMatchManager.start_match`, `_execute_draw_phase`, `_execute_end_phase`, `_purchase_draw` | `--checks docs`: real turn boundaries, independent banks, rejected full-hand/insufficient-SP draws. `rules` adds authored card costs and stance keywords. |
| U01–U06: standard ATTACK upkeep restores zero shield; DEFENSE adds half, rounded up and capped; custom hand/income/draw rules apply | `TCGMatchManager._execute_draw_phase`, `TCGCardInstance.regenerate_shields` | `docs`: 0/5 shield stays 0 in ATTACK; DEFENSE becomes 3 then 5. Custom setup/income/refill/paid-draw example exercises the manager. `bars` also checks flat stance SHD grants/removals, empty pools, doubled modifiers, overshield and rendered pool ceilings. |
| T01–T10: the first player at zero HP loses; results emit once, there is no draw outcome or match turn limit; failed draws cost 5 direct HP | `TCGMatchManager.apply_remote_direct_attack`, `_check_hp_death`, `_begin_turn`, `concede`; `TCGBoardState.draw_cards`, player-HP setters | `docs`: both seats' lethal attacks and terminal snapshots, repeated terminal calls and concessions, full-hand empty-deck HP 15 → 10 → 5 → 0 with shields unchanged under fixed/refill rules, first-lethal ordering, both decks exhausted and 61 real turns despite legacy limit input. `rules` also checks legacy resource/dictionary loading, fixed settings, opening-deal exemption, partial multi-draw fatigue and successful last-card draws. |
| N01–N10: supported remote requests use authoritative legality and pricing; referee/clock paths can advance or terminate play | `TCGMatchManager.request_purchase_draw`, `apply_remote_*`, `referee_end_phase`, `referee_force_win`, `_process` | `docs`: local/remote paid-draw parity; wrong phase, index, ownership and finished-match rejection; actual remote spawn, referee advance/winner, timer expiry on an empty active board. This is engine API coverage, not transport coverage for every action. |
| N11–N14: each seat sees its own hand; spectators see counts with both hands concealed; seat B perspective is reversed | `MultiplayerBattleViewController._build_snapshot_for_peer`, `TCGBoardState.build_side_view` | `docs`: real tournament seat A/B/spectator snapshot construction, distinct face HP, turn flags and progressive draw price. |
| P01–P04: a deterministic ordinary attack preview preserves target state and global RNG, then agrees with committed damage | `TCGMatchManager.preview_attack`, `_resolve_attack` | `docs`: repeated four-damage ranged preview followed by commit into two shield and two HP. `parry` and `mending` add representative return/heal/special cases. These examples do not prove all preview branches agree. |
| A warded creature's predicted survival agrees with committed healing-before-damage | `TCGCardInstance._apply_transmutation_ward`, shared `attack_outcome.gd`, UI/AI adapters | `--checks ward`: [13 fixtures](../../../tools/verify_tcg_preview_ward_contract.gd) include Living/Mech/Undead, wounded/full/overhealed HP, shields, Sanguine, Fire suppression and multiple ward points. The original 2/3 HP, ward 1, incoming 3 case survives at 1 HP in prediction and commit. |

## Focused contracts

`stance_preview` exercises Beast Tamer Jason's local stance switches, shield grants,
input release, and mounted hover preview. It checks generated resistance text for
implicit single-element and explicit multi-element coverage without changing authored data.

`ui_consistency` mounts core and TD shops at logical 1024×600 and 600×900,
checks responsive inventory geometry and exact deck columns after navigating to the visible Details pane, and
checks achievement filter identity and combat-log popup lifetime/theme contexts.

`faction_orbs` checks all core faction defaults, circular transparency, live filter/detail
refresh, enable fallback, profile isolation, validation, and editor separation/containment
at 1024×600 and 600×900.

`profile_bound_persistence` checks history and faction-editor profile ownership,
failed writes and preservation of existing replay data in disposable profiles.
`raise_dead_picker` checks local/viewer Icon and Minion eligibility, affordability,
class-specific capacity, stable identity and independent graveyard highlights.
`lan` includes mandatory standard-rules capability compatibility at registration
and launch; build-version consent cannot override missing capabilities.

`iconic_elements_refresh_work` exercises mounted detail refresh coalescing and
card/theme invalidation. Its timings are diagnostic CPU-work measurements, not
device acceptance or frame-rate targets. Physical LAN, target-device/export and
end-to-end manual acceptance remain separate, deferred work.

`deck_edit_session` checks detached Standard/XL drafts, format and dirty identity,
combine operations, production validation/resource construction, and format-specific
save routing with a fake manager. Roster and authored-resource persistence remain
outside the session.

`deck_profile_safety` exercises real Standard/XL saves in disposable profiles,
forced temporary-file write failures, runtime/disk preservation, signal suppression,
mounted editor profile-switch reset, and stale draft rejection.
Keep `deck_selection`, `deck_portrait` and `deck_xl` for existing active-deck,
immediate portrait persistence and format/combine behavior.

`filter_chip_layout` checks shared filter-chip construction and the card browser's
compatibility factories. Elements collection/editing checks exercise domain filtering;
the helper owns presentation, not filtering policy or card data.
`iconic_elements_collection_layout` checks the opted-in responsive catalogue at
logical 1024×600 and 600×900 sizes: fewer fixed-ratio columns, separate regions,
a restorable narrow filter panel, reachable Buy/Sell tabs and shop actions, and
scroll-owned detail rules. Exact-column core and mini-game deck panes retain their existing layout; narrow screens navigate between Filters, Cards and Details rather than showing three simultaneous columns.
Rendered inspection remains separate from these geometry assertions.

`ruleset_host` checks core/Elements provider selection, host identities, optional-pack
gating and route/editor factories in a disposable profile. Keep `iconic_elements_flow`
and `profile_lifecycle` for onboarding and profile-switch integration.

The [inactive shared-contract template](../../../.github/workflows/shared-contracts.yml.disabled)
retains bounded TCG, TD and Elements commands for local execution. Run applicable
checks before committing, with a fresh prepared snapshot and disposable profiles;
Elements requires its Linux native prerequisite. Retain preparation and strict-log
evidence locally. Hosted CI is disabled under
[ADR 0197](../../architecture/decisions/0197-local-only-verification.md).

`core_shop_transactions` exercises committed buy/sell/unlock state, duplicate
identities, coherent signal observations, failed writes, journal recovery and
stale-profile rejection. `core_shop_restart` uses two processes sharing one
disposable profile to verify interrupted-purchase recovery and retry idempotency.
These checks cover core Shop participants, not arbitrary reward or save-slot writes.

`presentation_model` exercises the display-only card adapter, mounted hand/detail
and preview rebinding, hidden-data clearing, and public catalogue controls. Keep the
broader Elements collection/editing/privacy checks when changing their consumers;
this model is not the network snapshot contract.

`presentation_lifecycle` exercises shared queue ordering, native observation grouping,
live Instant pacing, cancellation and teardown, and overlay completion/request
compatibility. Keep `presentation`, `mod_presentation_api`, `iconic_elements_ui` and
`particle_runtime_quality` for integration with match results and real effects.

`actions_rng` also holds a real AI continuation at its action gate or timer, then
concedes, starts a replacement match, or queues its manager for deletion. Releasing
the wait must neither apply the stale hand action nor advance the replacement turn.

`restless_bones_admission` exercises the shared side-explicit graveyard activation
boundary, local/remote/AI routes and mutation-free rejection. This is not coverage
for other specialized action families.

`graveyard_action_admission` checks RAISE_DEAD and RECYCLE admission/commit,
explicit graveyard identity, phase/ownership/stance/resources/space rejection,
driver-state preservation, and placeable random conjure choices. LAUNCHER and
EMPOWER_ICON use the separate specialized-action checks below.

`grave_action_transport` checks host dispatch and guest submission for the explicit
RAISE_DEAD/RECYCLE graveyard verbs, including seat mapping and invalid/stale choices.
Use `lan` for the separate real-ENet compatibility handshake; these fixtures do not
replace two-device acceptance or establish support in older builds.

`specialized_action_admission` exercises shared LAUNCHER and compatibility
EMPOWER_ICON admission and commits. Passive AMPLIFY remains an aura multiplier,
not an ally-targeted attack. `specialized_action_transport` checks guest submission
and host validation for these actions and explicit Regrowth graveyard choices.
These are manager/dispatcher checks, not two-device gameplay acceptance.

`asset_picker_filters` mounts the shared asset picker at landscape and narrow
logical sizes, checking selector identity, filtering and popup/thumbnail lifetime.
Keep `iconic_elements_editing` for the derived Elements art-picker integration;
rendered inspection remains separate from geometry assertions.

`dropdown` and `editor_dropdown` exercise the production shared selector's
filtering, metadata, focus and editor popup layout. Rendered/device acceptance
is separate from these headless assertions.

`particle_editor` exercises context-local Save to Mod round trips, preset loading,
live emitter application, the shared tuning surface and core-card preview layering.
It also checks themed selectors, stable enum IDs, and popup containment at landscape
and narrow sizes. `PARTICLE_EDITOR_DROPDOWN_CAPTURE_DIR` requests rendered popup
captures when the runner uses a rendered engine invocation.
`particle_runtime_quality` exercises tier densities, settings scopes, cached effective
preset lookup, live effect retirement, fallback feedback and responsive preview
budgets. Rendered picker captures can be requested with `PARTICLE_QUALITY_CAPTURE_DIR`
and a rendered engine invocation using disposable user directories. Headless checks
do not establish GPU, exported-build or device performance.

`mod_presentation_api` exercises the actual shared speed button and timing API,
core/mod agreement, deterministic frame-paced native AI, live speed changes,
cancellation when a match closes or its profile changes, actual pause/resume,
reward-source reset on a reused screen, and the legacy library's delegation to
the active collection UI.
The pause fixture waits for the real opening presentation while pause remains
open, checks that neither gate releases AI prematurely, and then resumes.
The editing/reward/presentation checks cover both consumers of the public picker,
detail and postgame seams. The editing check also exercises the Iconic Elements
Shop-shell card/faction menus and profile-local orb/Mark theme persistence.

`profile_lifecycle` exercises active-profile deletion through real mod overlays,
last-used fallback, currency reload and final-profile recreation.
`mod_achievements` exercises mod registration, live profile tabs, event thresholds,
disabled-pack retention, profile isolation and legacy saves. Both use disposable
profiles. `iconic_elements_rewards` additionally checks receipt-bound achievement
events and rejection of duplicate, losing, spectator and PVP settlements.

These selections are part of the default runner. Their fixtures call production code with independent expected outcomes; broader visual/platform behavior still needs the release checks below.

| Selection | Contract and boundary |
| --- | --- |
| `audio`, `audio_lifecycle` | Audio playback and production shutdown, including immediate music/SFX exit and window-close handling. The manager waits for playback retirement rather than suppressing engine errors. |
| `illustrated_log` | [`verify_illustrated_combat_log`](../../../tools/verify_illustrated_combat_log.gd): shared tall rows, focused square artwork, explicit references, original replay text, accessible names, filtering, missing-art fallback, unchanged compact mode, both battle integrations and validated Elements LAN references. `iconic_elements_privacy` also checks that actual cloak-removal actions do not expose a card-art reference. |
| `reveal` | Earned top-card knowledge, actual per-seat snapshot privacy, mirrored reconstruction, old-snapshot defaults, draw/shuffle invalidation and the deck indicator. |
| `outcomes` | [`verify_tcg_attack_outcomes`](../../../tools/verify_tcg_attack_outcomes.gd): direct damage/healing/immunity/Cleanse and separate Parry/ward return probabilities against actual commits. Random on-hit changes can alter later effects; this is not an exhaustive sequence simulator. |
| `specials` | [`verify_tcg_special_effects`](../../../tools/verify_tcg_special_effects.gd): direct/side/banded damage, buff ordering/duration, healing, recurrence, economy and preview purity through the shared Special catalog. |
| `actions_rng` | [`verify_tcg_action_rng_contracts`](../../../tools/verify_tcg_action_rng_contracts.gd): local, both remote seats and ordinary AI attacks share side-explicit combat admission/commit; stance mutation is manager-owned; wrong-target/side/phase/terminal rejection has no side effects; seeded matches repeat under interleaving/global noise; UI/AI predictions preserve their RNG streams. Also checks both seats’ tier-dependent placement orders, formation/resistance scoring, full-row rejection, seeded Common placement variation, ranked choice bands, and deck-grade mapping. Reports diagnostic dense-board atomic-plan timing, not a device frame budget. |
| `presentation` | [`verify_tcg_presentation_persistence`](../../../tools/verify_tcg_presentation_persistence.gd): card/deck save and reload, malformed packs and old save payloads, profile-history isolation, complete display views and missing additive fields, result rendering without a battle controller, and delayed view removal. Writes use a disposable profile. |
| `lessons` | [`verify_tcg_tutorial_contracts`](../../../tools/verify_tcg_tutorial_contracts.gd): five production-manager sections cover mechanics taught by the five lessons, separately from demonstration animation. |
| `tournament` | [`verify_tcg_tournament_contracts`](../../../tools/verify_tcg_tournament_contracts.gd): Winners/Losers paths and one-final elimination across 8/16/32 entrants; controller concessions set HP to zero, persist terminal replay/history, and settle campaign/tournament rewards once; seated disconnects and referee selection preserve the first result. Disconnect fixtures call production handlers; they do not replace device/network testing. The single final is the approved rule. |

## Existing checks and limits

| Runner selection | Existing artifact / assertions | Verification limit |
| --- | --- | --- |
| `undead`, `mending`, `parry`, `sanguine` | `verify_undead_rules`, `verify_mending_lifesteal`, `verify_parry_counterattack`, `verify_sanguine_cap` scenes | Narrow Living/Undead/Mech, healing, return damage, status and capped-HP cases. No claim of exhaustive keyword or card coverage. |
| `asset_manifest` | `tools/verify_tcg_asset_manifest.tscn`: season feature interpretation, actual TCG preset exclusions and generic image/model source-scan filtering | Preserves other-product behavior; tests catalogue eligibility without editor-only APIs. Pack inspection must still confirm emitted references resolve in each actual export. |
| `elements` | `tools/test_element_ticks.gd`: element ticks, resistance, cumulative proc chance and speed scaling | Check the current authored Mesmerize moves and their actual STUN contract; historical corpus counts are not design rules. |
| `canon` | `tools/verify_card_canon.tscn`: current authored abilities, named cards, fire/storm contracts | Current descriptions govern intended behavior. Multiple authored stat modifiers are valid; an older universal one-stat rule must not reject them. |
| `bars` | `tools/verify_card_slot_bars.tscn`: stat bars, flat stance shield modifiers, pips and gear previews | Headless assertions do not establish visual polish on exported platforms. |
| `lan` | `tools/verify_multiplayer_versions.tscn`: real ENet loopback handshake, mismatch consent/rejection, role assignment, late join and OS/binary-architecture metadata | Requires free TCP/UDP game port 9510. It does not test all relayed gameplay verbs or guarantee previous-release compatibility; the optional legacy-client scenario requires an actual previous-release script. |
| `tutorial`, `help` | `tools/verify_tutorial.tscn`, `tools/verify_help_menu.tscn`: registry/content, popup/demo construction, live lesson wiring, reward/campaign-stat separation, help navigation/layout | Tutorial reward checks write the disposable profile. Engine-backed demonstrations and independent lesson fixtures verify specific claims; arbitrary save migration and full campaign progression remain broader than these checks. Audio-owning scenes exercise production shutdown. |
| `aoe` | `tools/verify_aoe_targeting.tscn`: whole-side targeting predicates, card data and actual controller input | Background, empty-square and protected-occupant clicks check card/SP spending, wrong-side cancellation, protection and empty-side no-spend. Audio-owning scenes exercise production shutdown. |

See [turns and combat](turns-and-combat.md) for gameplay ownership, [networking](networking.md) for supported verbs, and [shared verification](../../systems/verification.md) for project-wide parse checks. The runner records commands and hashes; do not turn dated run counts into permanent mechanics.

## Release checks still required

- Play a fresh-profile tutorial and campaign win/loss, then restart and verify currency, collection, progression and settings persisted. Exercise an existing-profile migration separately.
- Complete a local match and a two-machine LAN match from each seat, plus spectator/referee views. Check rejected inputs, disconnect/forfeit outcomes and hidden information. The automated API and handshake examples do not replace these flows.
- Exercise the documented special-targeting and healing lessons through real clicks. Inspect small-window help, card previews and post-game screens on the intended renderer, including fast exit during music/SFX playback.
- Export and launch the intended TCG desktop/web products with release season gates, bundled notices and expected resources. Presets, parser success and a headless full-project scene run do not prove an export works.
- Check deck editing, save/load/reload, mods and history/replay compatibility with their focused existing tools when those contracts change. This audit did not establish complete persistence, replay, statistical balance, or difficulty-ordering coverage.

## Alternate rules mod

Build [IconicElements' optional Original engine](../../../mods/iconic_elements/native/README.md) with `python3 mods/iconic_elements/native/build_native.py --test`. This verifies pinned source hashes and runs Original fixtures plus the bundled upstream tests. The native replay tool described there completes all 65 valid imported decks at two seeds and compares actions/state hashes with presentation effects enabled and disabled.

`python3 tools/run_tcg_contract_checks.py --checks iconic_elements_catalogue iconic_elements iconic_elements_ui iconic_elements_privacy iconic_elements_rewards iconic_elements_editing iconic_elements_collection iconic_elements_flow iconic_elements_symbols iconic_elements_onboarding` covers the 478-card import, exact native fields, original starters/named decks, library/editor, dormant mapping preservation, S25/S26 type-compatible/name-matched art donors, original actions/private views, native AI completion, classic square/vertical-hand presentation, shared portrait identities, actual hand/discard input and profile-bound Spoils of War. `python3 mods/iconic_elements/tests/run_network_checks.py` runs actual multi-process mod ENet and shared menu-to-postgame routes. Bundled mods are enabled for these checks; writes use disposable XDG profiles. This evidence covers representative rules and adapter boundaries, not every card interaction, balance or export compatibility. Akebono is explicitly unavailable because its source deck references missing code `3042`; no Top 50 dataset is supplied. Only Linux x86_64 native execution has been exercised.

The `iconic_elements_editing` selection exercises the mod library gear, shared deck/art picker and
popup shells, profile-specific save/reload/reset, actual native edited stats, validation and profile
isolation, doubled detail text, full source-art framing and scrolling long rules.
`iconic_elements_ui` checks zero-cost hand display, gold playability, pip images,
staggered 8/7/8 creature rows, 9/7 permanent rows, section borders and viewport clicks on the
END/DISCARD action alongside input/privacy/layout. Native and causal-presentation fixtures also cover
shield-first attack endpoints, source-square MISS/resolved-damage text, ranged Freeze/Delay returns,
and melee HP retaliation. The mod ENet runner includes `--case custom_cards`
for host-authored values and artwork reaching a guest. Native checks cover edited draws, clones,
transformations, card text and rejected overrides; imported/default gameplay fixtures remain separate.

`iconic_elements_collection` covers original-card ownership/purchases, 30–60-card
validation, profile persistence and concurrent grants, element/portrait pickers,
EtG filters, actual core/mod shell and browser reuse, and profile changes.
`iconic_elements_symbols` checks core fallback and mod CC0 symbol loading, bundled resource artwork,
enlarged Mark art and flat fallbacks across field/shared tile/detail surfaces, zero-cost display and blank hidden faces.
The three-row UI fixture exercises all 23 creatures per side, 16 distinct permanent
targets per side, equipment, guest orientation and reserved corners. Inspect its
rendered captures at 1280×720 and 1600×900 for visual fit.

`python3 mods/iconic_elements/tests/run_integrity.py` rebuilds and checks the
native engine, its pinned-source provenance, 130 deterministic deck replays,
extension loading, and isolated mod contracts. Native fixtures cover Chroma
payment, every live spell description, Purify/attack ordering, capped healing,
Sosa and Neurotoxin. `--native-only` runs in CI on mod pushes/pull requests.

`python3 mods/iconic_elements/tests/run_transaction_checks.py` covers twelve
interruption boundaries with paired processes sharing a disposable XDG profile.
It checks purchase/sale inventory and balances, reward receipts and achievement
progress, incomplete entry-fee refunds, idempotent recovery and preservation of
malformed or unexpectedly edited files. This is process-restart evidence, not a
power-loss or concurrent-process guarantee; see
[ADR 0042](../../architecture/decisions/0042-profile-economy-transactions.md).
`python3 mods/iconic_elements/assets/build_quanta.py --check` verifies the twelve
supplied CC0 WebPs, their alpha-processed runtime PNGs and the retained Chroma
exception against recorded hashes; provenance and processing live in
[the mod asset record](../../../mods/iconic_elements/assets/marks/README.md).
`iconic_elements_flow` exercises actual main-menu
buttons, shared Quickplay grids through native match startup and return, mod PVP,
Deck/Shop routes, console gating/grants and restoration of core routes after the
mod is disabled. Reward checks use pinned Original loot selection and assert
actual EtG collection writes without core card grants.

`iconic_elements_onboarding` exercises first-entry starter selection with the real
shared profile-creator component, cancellation without allocation, per-profile
persistence, existing-save migration and the common entry gate. Collection checks
cover adaptive element-filter columns, a separate Chroma control and scroll reachability through the filter accordion.
Profile-writing fixtures use the runner's disposable XDG directories.

`iconic_elements_interactions` uses actual viewport clicks for play/activation,
public targets, desktop hover previews with complete rules, touch press/release inspection,
active-finger ownership, hover-setting gating, target submission after release, shared pause-menu
Escape flow, and hidden-card privacy. It also
checks counted poison/freeze circles and player poison overlays. It also exercises
base/upgraded Shard of Sacrifice visibility, expiry, public snapshots and Cloak; actual
Deflagration singleton/stack impacts; and exhausted Dissipation Shield/Field removal
in the same impact beat.
`iconic_elements_ui` checks Enter/keypad Enter, text-entry and modal guards, the
wider creature sections, larger squares and scrolling support bands. Inspect
the captured dense board and status examples at both supported test resolutions.

`mod_currencies` verifies isolated registered balances, symbol rendering, profile changes, legacy saves, malformed storage, overflow and multi-document recovery. `iconic_elements_oracle` verifies daily UTC claims and countdown formatting, restart/clock rollback protection, profile binding, all twelve wheel sectors, active quanta-symbol reuse, zodiac correspondence, persisted fortune text, the cyan split result presentation, equal responsive reward frames, profile-bar currency-symbol reuse, card acquisition, visible pet artwork with concealed identity, the three-battle lifetime and final-slot native placement across Campaign configuration. Collection/reward checks cover seven quests, upgrade conversion, editable legacy decks, six-copy families, Electrum mastery payouts, atomic per-match score-history points, pre-reveal settlement, and reel-priority Spoils geometry at 1024×600 plus a narrow diagnostic viewport. The season-flow check covers the campaign score button and full-screen tracker empty state. `python3 mods/iconic_elements/tests/run_transaction_checks.py` exercises interruption recovery for purchases, sales, progression rewards, pair/card spins and entry refunds. These fixtures do not establish every historical card interaction or replace Android-device inspection around system bars and display cutouts.

`card_browser_artwork` exercises the shared loader and mounted core/Elements consumers with an
isolated profile: source deduplication, visible priority, queue/concurrency/cache limits, cancellation
of started loads, user-image decoding, metadata-only catalogue setup, same-ID rebinding, parked and
hidden renderer cleanup, and deferred deck panes. Run
`python3 tools/run_tcg_contract_checks.py --checks card_browser_artwork`. These checks do not measure
rendered/device frame budgets. `tools/bench_card_browser.gd` separately checks viewport-bounded
recycling at larger synthetic catalogue sizes; repeated definitions do not stress unique-art memory.

## Cross-game runtime contracts

`--checks asset_picker_virtualization arena_brawl_runtime empire_runtime mini_game_progress
runtime_work_budget` checks bounded shared catalogues, 3D gameplay/lifecycle adapters, profile-safe
settlement and retained simulation scheduling. `gameplay_device_actions` requires the native
Elements prerequisite and checks TD and Elements selector routes. These selectors use the same
isolated, fail-closed runner. Shared CI now selects a mini-game runtime job for 3D/plugin changes.

`RuntimeWorkMetrics` is opt-in with `--measure-mini-games`: bounded samples report count, mean,
maximum and p50/p95/p99 for atomic TCG planning, Elements JSON encoding/native request/decoding and
match commits and synchronous presentation binding. Ordinary gameplay keeps sampling disabled.
Elements retained Graveyard buttons install constant glyph/font/styles once, and player identity
setters update only when their inputs change; live palette, tooltips, forecasts, geometry and causal
presentation still refresh. Rendered Instant AI may yield between
committed actions after 2 ms, with existing generation/turn checks on resumption. Headless defaults
to synchronous scheduling. Atomic scoring and native calls remain main-thread work; no mutable
match graph is submitted to workers and an atomic operation can exceed the cooperative budget.

## Foundation hardening

`mod_extension_contracts` covers overlapping pack identities, whole-file duplicate
card rejection, card/art collision protection and owner-scoped unload.
`ability_hit_audio` exercises real presenter and arrival playback: missing authored
IDs fall back by element, registered CC0 hits wait for arrival, and `__none__`
remains silent. These checks do not establish durable match recovery; see
[ADR 0142](../../architecture/decisions/0142-minigame-foundation-hardening.md).

`minigame_pause_lifecycle` verifies Back routing, local clock/AI holds, independent
pause owners, tutorial composition, LAN non-pausing and rematch cancellation.
`iconic_elements_resume` additionally propagates Android Back through the live
scene tree. These are headless lifecycle checks, not physical Android acceptance.

## Authoritative recovery checks

`active_session_store` runs paired fresh processes with a disposable profile and
checks exact numeric preservation, abandoned temporary files, stale revisions,
failed writes, corruption/future-schema preservation and terminal tombstones.
`tcg_match_checkpoint` round-trips a complete local human-PLAY graph, equipped
cards and private zones, verifies exact RNG streams and compares the next real
randomized action in another process. `tcg_session_recovery` mounts the actual
menu/battle resume flow, verifies no repeat deal/coin flip, Save & Return, visible
write failures and terminal retirement retry.

`elements_match_recovery` replays accepted native commands into a detached engine,
compares full responses and subsequent randomized actions, and restores in a fresh
process. `elements_session_recovery` checks interrupted admission, idempotent
entry/pet usage, blocked play after failed saves and receipt-backed retirement.
Both require the existing native Elements library.

Additional recovery and authoring selectors run through the same isolated runner:

| Selector | Executed contract | Limits |
| --- | --- | --- |
| `tcg_command_journal` | Paired fresh processes write and replay an untimed command journal, comparing stance changes, randomized attack, a complete AI turn, concession and expanded special-action fixtures. Rejected commands/corrupt prefixes must not publish partial recovered state. | Opt-in adapter; not complete production autosave, timed/direct-volley command capture or arbitrary mid-coroutine recovery. |
| `tcg_settlement_restart` | Paired fresh processes interrupt a stats/currency/receipt transaction, recover the journal, assert one payout and one stats application, reject changed receipt outcomes, and check defeat/ineligible handling. | Quick Play terminal settlement only; not campaign/tutorial/LAN/tournament/reel acceptance. |
| `recovery_build_identity` | Checksummed provenance, missing-source fallback, readable-source mismatch, schema/traversal/native-target rejection and actual source/native manifest generation. An optional fixture compares Python/Godot canonical manifests. | Source-workspace contract fixtures do not alone establish stripped-export or Android acceptance. |
| `elements_customization_overlay` | Data-only overlay JSON round trip, strict validation, profile-bound atomic edits, retained live-match state, shared editor controls and disabled reviewed-provider scaffold. | Assets are referenced, not bundled; no executable discovery or automatically playable new ruleset. |
| `session_plain_data` | Independent original-validator parity across scalar/type/numeric/key/depth boundaries, aliases and cycles; graph copy isolation. | Component contract; optional real-record timings are not whole-save latency. |
| `session_json_writer` | Exact graph/text schema-1 file/checksum/result parity; owned parse/validation, malformed/unsafe/deep rejection, READY/RUNNING guards, CAS/corruption, failure/retry, threaded/fallback behavior and actual profile deletion. | Text admission is not durable acknowledgement; no device, multi-process or fsync guarantee. See [ADR 0162](../../architecture/decisions/0162-session-validation-traversal.md). |
| `tcg_save_transport` | Real coordinator command/text autosave, older nested-event mutation rejection, authoritative graph fallback recovery and later fresh journal recovery. | Every save still needs a new live capture and exact continuity; frozen text is not freshness proof. |
| `async_session_writer` | Detached single-job storage, polling, failure/barrier behavior and draining matching work before actual profile-directory deletion. | Main-thread capture remains separate; no device, multi-process or fsync guarantee. |
| `tcg_timer_restart` | Paired fresh processes preserve the exact remaining clock and RNG, compare timeout/AI continuation and exercise mounted pause ownership. | Local supported checkpoints; not timed production command-journal coverage. |
| `tcg_campaign_restart` | Paired fresh processes recover graded Campaign settlement and claim card, art, skin, jackpot and miss outcomes through per-spin receipts. | Standard/XL local Campaign only; tutorial, tournament and LAN remain outside recovery scope. |
| `card_skin_transactions` | Transaction-backed earned-skin mutations, durable failure/recovery and notification behavior with isolated profiles. | A storage/receipt check, not rendered skin or export validation. |
| `elements_recovery_performance` | Chunk binding/hash/corruption, publication failure, cancellation/profile changes, retry parity and growing synthetic-journal measurements. | Use `--timeout 240`; 2,048 accepted configure commands are a synthetic fixture, not typical gameplay. Native replay remains linear with synchronous preparation and non-preemptible individual calls. |
| `tutorial_director_recovery` | Authored-lesson digest, fired/pending hint ordering, immediate restored gate and deferred unread popup behavior. | Director state only; requires integrated codec/controller/settlement checks for playable recovery. |
| `tcg_tournament_checkpoint` | Paired processes reconstruct built-in 8/16/32 single-human brackets from explicit results, preserve exact RNG/decks and compare next AI outcomes. | Bracket codec prerequisite; production active/between-round integration is checked by `tcg_tournament_recovery` and atomic progression by `tcg_tournament_transactions` under ADR 0164. Finished-result entitlement remains separately checked under ADR 0153. |
| `tcg_engine_journal` | Authoritative command envelopes, atomic direct-volley validation/order including post-lethal hits, exact clocks/timeouts and pause/cancellation. | Engine boundary check; production persistence requires the mounted restart selector. |
| `elements_chunk_cleanup` | Both-generation reachability, validated orphan removal, corruption/unknown/foreign/link preservation and revision/profile cancellation. | Above 4,096 entries the preflight aborts without deletion; manual investigation is required. Cleanup is not an archive-retention feature. |
| `tcg_live_journal_restart` | Paired processes mount the production controller/coordinator, save and resume a verified command segment with checkpoint fallback. | Segments rebase at 32 commands; not complete lifetime history. Replay verification remains synchronous and must be measured. |
| `tcg_tutorial_recovery` | Three phases capture tutorial recovery, finish a lesson and recover terminal settlement across fresh processes. | Tutorial codec/director/controller/receipt integration; not tournament or LAN acceptance. |
| `tcg_journal_state_equality` | Exact bounded structural comparison, near-equal floats, large integers, ordered arrays/encoded pairs and deep changes; only observational event timestamps are ignored. | Must not rely on native container equality or drop authoritative fields. |
| `tcg_snapshot_operations` | Independent generic/specialized/fused comparison and canonical-copy parity, malformed rows, exact shared budgets, deep/cyclic data, close floats and output isolation. | No event prefix or revision cache; all history remains freshly captured. |
| `tcg_recovery_compatibility` | Exact installed TCG implementation alias, checksummed policy/schema/duplicate rejection and unchanged unknown-implementation identity. | Only the reviewed equivalent source anchor retains baseline identity; engine/build/content guards remain strict. See [ADR 0161](../../architecture/decisions/0161-tcg-fused-canonical-verification.md). |
| `tcg_event_encoding` | Typed event encoder byte/tag/reference/budget parity with fresh recursive data and representative encoding timings. | Component benchmark, not total UI or device latency. |
| `tcg_live_journal_timed` | Paired mounted UI restart with timed command capture and strict recovered clock/state parity. | Supported production command boundaries, not wall-clock playback or coroutine restoration. |
| `tcg_journal_rollback` | Rejected speculative commands preserve accepted tape/live state and rebuild the private verifier safely for later work. | Checkpoint fallback remains explicit; rejection is not successful journaling. |
| `tcg_journal_performance` | Comparable rich 32-action preparation/capture/export/replay measurements with strict parity checks. | Include initialization and flush separately; no mobile budget follows from mean desktop timings. |
| `tcg_journal_precision` | Paired durable full-precision journal v2 round trip, distinct close floats and preserved rejection of inner v1. | Outer wrapper/store schema and generic ProfileJSON contracts remain unchanged. |
| `tcg_live_journal_performance` | Paired actual-UI 32/33-command rollover, fresh-process parity and preparation/verification/flush/barrier instrumentation. | Segments bound commands, not cumulative history; report synchronous long-tail costs rather than only warm averages. |
| `tcg_event_rows` | Codec v3/event-schema v1 fixed-row ordering, exact scalar/integer grammar, recursive data/reference parity, malformed rejection and old-codec preservation. | Every historical event is freshly captured; no event-count cache or silent migration. |
| `tcg_event_rows_performance` | Representative event-row payload, copy/hash and encoder comparisons with semantic and structural-budget parity. | Component/footprint benchmark, not end-to-end UI or device acceptance. |
| `tcg_live_journal_autosave` | Paired production autosave/restart across a growing 33-action workload, queue tokens, receipt-only paths and blocked/durable timing attribution. | Whole-queue wait differs from the last job's main-thread/observed timings; cumulative multi-job main-thread cost is not measured. |

The checkpoint codec additionally covers timed local human PLAY state and explicit
terminal snapshots. Snapshot recovery retains the previous human checkpoint during
AI work. Local Quick Play and graded Standard/XL Campaign are the prior verified
production scope. Tutorial and production timed/direct-volley journal integration
must be assessed through their newer mounted selectors, not inferred from an
isolated command-adapter test. Tournament remains a prerequisite-only codec and
LAN is unsupported. No selector establishes every event or match mode. These
fixtures do not certify all card interactions, Android
power-loss durability, every stripped export or long-match frame budgets. See
[ADR 0143](../../architecture/decisions/0143-authoritative-mini-game-sessions.md)
and its refinements in
[ADR 0144](../../architecture/decisions/0144-card-session-recovery-refinements.md),
[ADR 0145](../../architecture/decisions/0145-asynchronous-session-persistence.md)
and [ADR 0146](../../architecture/decisions/0146-production-command-recovery-and-chunk-retention.md).


`android_feedback` verifies deferred recoverable TCG/Elements profile writes, one final reward
batch, failed-write retry, real deck exit/draft restoration, campaign poster and reward-label
geometry at Android landscape sizes, guild filter order/columns, actual Elements achievement
counts in IconsMini, and radio metadata/volume routing. It uses disposable profiles and headless
geometry. Physical Android rendering/performance and standard tournament save timing remain
outside this check. See [ADR 0152](../../architecture/decisions/0152-android-save-boundaries.md).

`championship_rewards` covers the standard/tournament pending-plan owner, ten frozen spins,
original bounty guarantees, final-write interruption/restart, Finish Rewards routing through an existing play flow without injecting a main-menu button,
partial background flush and duplicate protection. See [ADR 0153](../../architecture/decisions/0153-standard-and-championship-reward-batches.md), which supersedes the tournament exclusion in ADR 0152.

### Android dialog, tracker and shield regression

`android_bugs` checks shield count zero, optional quest timestamps and legacy preservation,
active/completed ordering and color, bounded dialog bodies, shared currency tracker
navigation, newest-first transaction text and escaping, adaptive OHLC display, round ticks,
exact range selection, and the radio footer at landscape and portrait widths.
Use `--capture-dir` with the scene in an isolated rendered run for screenshots.
`score_history`, `currency_accounts`, `audio`, and `iconic_elements_rewards` cover
shared consumers. The native `adrenaline_damage_curve_actual_volley_and_observations_both_seats`
fixture checks independent expected hits and actual HP/UI observations across 18 attack
values, both seats, a frog and three dragons. It does not certify every buff or historical variant.

### Elements combat indicators and Upgrade tab

`elements_polish` exercises Gravity Pull retarget badges, Voodoo passive presentation,
native Silence duration and hand markers, native Cloak volleys toward player/shield
and from concealed creatures, masked LAN event validation, tracer/fog geometry,
owned-copy upgrade conversion, already-upgraded preview, responsive tabs and reel stars.
The Original native fixtures also verify Voodoo surviving Lobotomize and Gravity
Pull clearing only with its selected creature. See
[ADR 0155](../../architecture/decisions/0155-public-cloaked-attack-paths.md) for
the public-path/private-identity contract. Capture the focused scene with an isolated
profile for rendered evidence; this does not replace physical Android acceptance.

`card_inspection` verifies fixed TCG/Elements side panels at supported widescreen and 4:3 sizes with isolated profiles. It checks 5:7 portrait geometry, sibling containment, all 26 compact effect rows, wrapping, native ability labels, current/full attack, HP/counters, hidden rebind cleanup, fitted equipment thumbnails and the absence of hover scrolling. Native inspection fixtures verify Devourer classification and passive retention after Lobotomize. Compiled/rendered source checks remain distinct from physical Android acceptance.

`android_round33` covers native permanent-stack targeting (both owners, base/upgraded cards), one action per touch, ready-copy selection, touch help scrolling, chart gesture ownership, aligned cluster statistics and drilldown, transaction metadata accordions, continuous display candles, and Oracle deadline indicators. `card_inspection` now checks fixed side panels without hover scrolling; this supersedes its earlier scrolling-list contract. These checks use isolated profiles and desktop-simulated touch streams. Physical Android density, gesture comfort and performance require device acceptance.

`inspection_context` checks compact TCG-width, full-card-height flanks and retained gear placeholders in the production Oracle and both battle screens, with whole-screen captures under the project canvas policy, handheld text simulation, and tracker Close consistency. Width/content/obscured-control assertions supplement containment. Physical Android acceptance remains separate; follow the [shared UI acceptance standard](../../systems/ui/themes.md#ui-change-acceptance).

`hover_modes` verifies legacy preference migration and reload, all three preview modes, mouse/focus cycling, menu-only card inspection, and element title contrast. `inspection_context` additionally checks real Oracle/match mode behavior, aligned values, description/status font agreement, and hand exclusion. Its optional rendered reference harness loads captured original TCG components without altering their behavior. Whole-screen rendered touch checks remain simulated acceptance; physical Android review is required.

The current inspection acceptance matrix is widescreen 1280×720 and 1920×1080, the 1024×600 landscape floor, and 1024×768 (4:3) as the narrowest aspect. Prior 600×900/640×1080 portrait probes are supplemental historical diagnostics, not supported targets or production layout requirements. Record the canvas and image dimensions and scale for each run.

## Cross-ruleset foundation conformance

This matrix describes supported TCG/Elements contracts, not arbitrary engines or
private asset bundles. Run selectors through the isolated runner above. The
[foundation batch report](../../audit/2026-11-10-tcg-foundation-conformance.md)
records source identity, exact executions, failures and platform limits.

| Contract | Selectors and checked boundary |
| --- | --- |
| Hierarchy, discovery, import and ownership | `mod_hierarchy`, `modpacks`, `mod_extension_contracts`: strict declarations/templates, duplicate/collision and malformed rejection, missing/disabled/reloaded parent, scoped authoring, owner unload, reviewed non-Elements launcher and no executable manifest discovery. |
| Editing and portable data | `elements_customization_overlay`, `editor_data_roundtrip`, `cross_ruleset_conformance`: strict native overlay versus generic unknown-field retention, save/cancel/dirty draft, pack save destination/profile guard, missing asset references, repeated actual asset-grid rebuild, shared workspace and scoped Mods. No general private-asset bundling claim. |
| Profile and mounted lifecycle | `profile_lifecycle`, `profile_bound_persistence`, `ruleset_host`, `ruleset_host_lifecycle`, `minigame_pause_lifecycle`: profile isolation, cache invalidation, fresh parentless adapters, ownership/double-close/reentrancy, editor and route close/back/pause. |
| Artwork, audio and particles | `card_browser_artwork`, `asset_picker_virtualization`, `asset_picker_filters`, `ability_hit_audio`, `audio_lifecycle`, `particle_runtime_quality`, `cross_game_settings_vfx`, `mod_presentation_api`, `presentation_lifecycle`, `presentation_model`, `iconic_elements_av`: registered-asset references, missing-hit fallback, mute/settings, effect ownership/quality/cleanup. Dummy audio does not certify audible hardware output. |
| Touch/controller and UI | `gameplay_device_actions`, `iconic_elements_editing`, `cross_ruleset_conformance`, `menu_standards`: production action routing, hover/click/touch scrolling, focus and supported landscape editor/Mods geometry. Optional `TCG_CONFORMANCE_CAPTURE_DIR` saves rendered editor/Mods captures; tournament recovery's initial phase captures the production bracket. Simulated input and Linux rendering do not establish Android acceptance. |
| Active local tournament | `tcg_tournament_progress`, `tcg_tournament_transactions`, `tcg_tournament_recovery`, `tcg_tournament_checkpoint`: 8/16/32 bracket parity and championships, five-process real-menu admission/active/between-round/failed-transaction/forfeit recovery, exact RNG/IDs, duplicate and stale receipts, ineligible results, corruption/profile preservation. Legacy `championship_rewards` still checks finished-result entitlement separately. |
| Existing recovery and compatibility | `tcg_recovery_compatibility`, ordinary checkpoint/journal/timer/Campaign/tutorial/settlement and Elements session/match checks: exact source binding, unsupported identity rejection and existing authoritative save boundaries. New tournament mode and terminal v2 deliberately reject in older readers. Cross-version ordinary saves require independent paired-process evidence. |

Rendered landscape contexts are 1280×720, 1920×1080, 1024×600 and 1024×768 with
the production 1920×1080 canvas. Review occupied area/readability, focus and
whole screens; containment assertions alone are insufficient. A stripped Linux
export additionally checks compiled-code dependency/provenance and packaged
recovery. Physical Android lifecycle, actual touch/controller/audio, thermal and
long-match latency checks follow this batch. Windows/toolchain and general
cross-game adoption remain separate.

## Environment balance round

`environments` checks authored/default Gear prices, flavorful tier names, real odd
weather core save/reopen, two-upkeep splits/expiry, late spawns and identity protection,
replacement/Shield Wall independence, Storm targeting/RNG/shield disruption, actual
Blight transactions/AI conservation, malformed checkpoints and public view remapping.
`environments_rendered --visible` mounts the production battle at desktop, compact
and portrait sizes, checks all side cells, Effects Off/High, late spawns and cosmetic
RNG purity, and captures whole screens. These are simulated checks; portrait density
and physical touch/controller acceptance remain separate. `deck_profile_safety`
includes flavored-name/difficulty/active-selection disk reload and legacy fallback.

## Line of sight and forward orders

`forward_combat` checks both-seat rational ray geometry, open diagonals, exact cell
boundaries, DIRECT/Taunt, pure queries, contact Momentum and formation sampled before
Splash, surviving/dead Recruits, center-column non-propagation, sequential target
replacement, repeated paid Stampedes, bonus versus normal attack allowances,
sleep/freeze/Barrier exclusion, ordinary counters, actors killed before their turn,
multiple nonrecursive Rachels, public readiness defaults, and real installed-card
checkpoint/RNG continuation and primitive replay events.

`forward_rendered --visible` mounts the production battle and captures targeting,
Command and Stampede at 1280×720, 1920×1080, 1024×600 and 1024×768. A 600×900 probe
is supplemental, unsupported portrait evidence. It exercises the actual controller's
self-confirm gesture and checks preview RNG purity. These are Linux rendering and
simulated input checks, not physical touch/controller or Android acceptance.

## Background-loaded leaf views and teardown

`leaf_views` compares each single-node browser, hand-card and element-pip factory
with every authored root property in its retained scene. Existing scene paths and
ordinary `.new()` defaults remain supported.

`threaded_teardown` runs background controller-only loading and three real Mini
launcher TCG/TD cycles in separate fresh processes, then drains all owned loads.
The runner rejects ObjectDB and leaked-resource diagnostics emitted during native
shutdown, including diagnostics after a passing marker and zero exit. This avoids
counting a bounded native leak as a passing lifecycle check. The pinned engine's
nested-preload trigger and its project-level avoidance are recorded in
[ADR 0210](../../architecture/decisions/0210-background-loaded-tcg-leaf-views.md).
