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

`--checks menu_layout` exercises the actual Quick Play selectors, compact Random action, filter disclosure, narrow caption bands, eight-card deck providers and LAN identity rows. Rendered inspection at normal and enlarged UI scales remains separate from the headless geometry assertions.

Run `python3 tools/verify_tcg_docs.py` after changing the canonical entry points or topic pages. It checks local Markdown link targets, retired-context dependencies, borrowed product references, and Git ignore visibility in the active TCG document set. This is a navigation/content check, not gameplay verification, an exhaustive IP search, or validation of external URLs.

Git visibility is reported as unavailable in a snapshot without Git metadata; content and link checks still run there.

## Claim-to-check map

The labels below are printed by [the documentation contract scene](../../../tools/verify_tcg_doc_contracts.gd). It calls production setup, turn transitions, request/apply methods, resolvers, and snapshot builders. Repeated-card fixture decks are deliberate mechanic fixtures; they do not establish legal deck construction.

| Claim / expected example | Owning implementation | Executable check and scope |
| --- | --- | --- |
| E01–E12: opening seven, first turn skips its normal draw, later fixed one-card draws respect seven-card cap; banked +3 income; paid draws cost 1/2/3 and reset next turn; DRAW → PLAY → END | `TCGMatchRules.standard()`, `default.tres`, `TCGMatchManager.start_match`, `_execute_draw_phase`, `_execute_end_phase`, `_purchase_draw` | `--checks docs`: real turn boundaries, independent banks, rejected full-hand/insufficient-SP draws. `rules` adds authored card costs and stance keywords. |
| U01–U06: standard ATTACK upkeep restores zero shield; DEFENSE adds half, rounded up and capped; custom hand/income/draw rules apply | `TCGMatchManager._execute_draw_phase`, `TCGCardInstance.regenerate_shields` | `docs`: 0/5 shield stays 0 in ATTACK; DEFENSE becomes 3 then 5. Custom setup/income/refill/paid-draw example exercises the manager. `bars` also checks stance percentage preservation and rendered pool ceilings. |
| T01–T10: the first player at zero HP loses; results emit once, there is no draw outcome or match turn limit; failed draws cost 5 direct HP | `TCGMatchManager.apply_remote_direct_attack`, `_check_hp_death`, `_begin_turn`, `concede`; `TCGBoardState.draw_cards`, player-HP setters | `docs`: both seats' lethal attacks and terminal snapshots, repeated terminal calls and concessions, full-hand empty-deck HP 15 → 10 → 5 → 0 with shields unchanged under fixed/refill rules, first-lethal ordering, both decks exhausted and 61 real turns despite legacy limit input. `rules` also checks legacy resource/dictionary loading, fixed settings, opening-deal exemption, partial multi-draw fatigue and successful last-card draws. |
| N01–N10: supported remote requests use authoritative legality and pricing; referee/clock paths can advance or terminate play | `TCGMatchManager.request_purchase_draw`, `apply_remote_*`, `referee_end_phase`, `referee_force_win`, `_process` | `docs`: local/remote paid-draw parity; wrong phase, index, ownership and finished-match rejection; actual remote spawn, referee advance/winner, timer expiry on an empty active board. This is engine API coverage, not transport coverage for every action. |
| N11–N14: each seat sees its own hand; spectators see counts with both hands concealed; seat B perspective is reversed | `MultiplayerBattleViewController._build_snapshot_for_peer`, `TCGBoardState.build_side_view` | `docs`: real tournament seat A/B/spectator snapshot construction, distinct face HP, turn flags and progressive draw price. |
| P01–P04: a deterministic ordinary attack preview preserves target state and global RNG, then agrees with committed damage | `TCGMatchManager.preview_attack`, `_resolve_attack` | `docs`: repeated four-damage ranged preview followed by commit into two shield and two HP. `parry` and `mending` add representative return/heal/special cases. These examples do not prove all preview branches agree. |
| A warded creature's predicted survival agrees with committed healing-before-damage | `TCGCardInstance._apply_transmutation_ward`, shared `attack_outcome.gd`, UI/AI adapters | `--checks ward`: [13 fixtures](../../../tools/verify_tcg_preview_ward_contract.gd) include Living/Mech/Undead, wounded/full/overhealed HP, shields, Sanguine, Fire suppression and multiple ward points. The original 2/3 HP, ward 1, incoming 3 case survives at 1 HP in prediction and commit. |

## Focused contracts

These selections are part of the default runner. Their fixtures call production code with independent expected outcomes; broader visual/platform behavior still needs the release checks below.

| Selection | Contract and boundary |
| --- | --- |
| `audio`, `audio_lifecycle` | Audio playback and production shutdown, including immediate music/SFX exit and window-close handling. The manager waits for playback retirement rather than suppressing engine errors. |
| `reveal` | Earned top-card knowledge, actual per-seat snapshot privacy, mirrored reconstruction, old-snapshot defaults, draw/shuffle invalidation and the deck indicator. |
| `outcomes` | [`verify_tcg_attack_outcomes`](../../../tools/verify_tcg_attack_outcomes.gd): direct damage/healing/immunity/Cleanse and separate Parry/ward return probabilities against actual commits. Random on-hit changes can alter later effects; this is not an exhaustive sequence simulator. |
| `specials` | [`verify_tcg_special_effects`](../../../tools/verify_tcg_special_effects.gd): direct/side/banded damage, buff ordering/duration, healing, recurrence, economy and preview purity through the shared Special catalog. |
| `actions_rng` | [`verify_tcg_action_rng_contracts`](../../../tools/verify_tcg_action_rng_contracts.gd): local and both remote seats share spending/rejection/targetability; seeded matches repeat under interleaving and unrelated global draws; UI/AI predictions preserve their RNG streams. |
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
| `bars` | `tools/verify_card_slot_bars.tscn`: stat bars, shield ratios, pips and gear previews | Headless assertions do not establish visual polish on exported platforms. |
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
