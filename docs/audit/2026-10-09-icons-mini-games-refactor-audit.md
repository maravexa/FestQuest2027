# Icons TCG, Iconic Elements, and IconsTD refactor audit

Date: 2026-10-09

Baseline: `38f1b0f714575b238f5adf7be2d224eae9d6a82b` (`SYNC:BCY63`)

Status: audit and proposed work packages; no implementation authorized by this report.

The highest-value refactor is to finish the boundaries between gameplay, presentation, and host services. There is already substantial reuse. The remaining friction comes from shared widgets that still require TCG gameplay objects, consumers accessing private widget state, presentation and lifecycle work concentrated in controllers, and features that were integrated into one consumer but not the others.

Start with purchase durability, authoritative action parity, particle lookup and quality controls, and reliable verification. Then make the browser, card presentation, and match presentation contracts explicit. These changes would simplify Iconic Elements more directly than breaking large files into arbitrary smaller files.

Keep three separate rules owners: TCG's turn-based engine, Elements' pinned native Original engine, and TD's fixed-step simulation. Share display and service contracts around them. Elements' resource model, targeting, deck rules, and reward arithmetic should remain its own.

This is dated evidence, not a replacement for the canonical game documentation or an accepted architecture decision. Cross-domain proposals below need an ADR before implementation relies on them. Existing accepted decisions and compatibility contracts remain in force.

## Scope and evidence

The review covered the three games' entry points, match/controller boundaries, card and deck tooling, shared selectors and presentation, settings, particles, persistence, mod integration, network presentation boundaries, verification runners, and relevant current documentation. Vendored Original gameplay was treated as an external implementation with local adapter/patch contracts; this was not a fresh audit of every upstream skill or every authored card.

The worktree was clean before inspection. Only this report is added. No gameplay, settings, tests, assets, configuration, native binaries, or personal profile data were edited. Runtime checks used the repository's disposable XDG profile runner.

Evidence labels used below:

- **Confirmed:** directly observed in implementation or an executed check.
- **Risk:** a concrete structure that permits a problem, without reproducing every failure scenario.
- **Candidate:** a proposed improvement whose benefit or product behavior needs validation.

Priority means implementation ordering: **P1** addresses correctness, user-visible inconsistency, or a prerequisite for safe refactoring; **P2** improves architecture and maintainability; **P3** is conditional cleanup or optimization. No P0 emergency is asserted.

### Size and responsibility inventory

Counts are raw `.gd` line counts, including comments and blanks. They identify inspection targets, not automatic defects.

| Source root | GDScript files | Lines |
| --- | ---: | ---: |
| `icons_tcg/` | 160 | 76,879 |
| `icons_td/` | 40 | 8,475 |
| `mods/iconic_elements/scripts/` | 51 | 11,268 |

The mod's local native `src/` adds 906 Rust lines; that number excludes vendored rules and native tests. Shared/autoload code is outside the three GDScript totals.

| Implementation | Lines | Responsibility-based concern |
| --- | ---: | --- |
| [TCGMatchManager](../../icons_tcg/scripts/tcg_match_manager.gd) | 3,985 | Turn orchestration, action admission, AI execution, attack resolution, keyword effects, deaths, and events share one owner. |
| [CardBattleController](../../icons_tcg/scripts/card_battle_controller.gd) | 3,933 | Local and viewer interactions, selection, authoritative stance changes, presentation wiring, and lifecycle remain interdependent. |
| [Card editor](../../icons_tcg/scripts/card_editor_controller.gd) | 3,614 | Form construction, binding, preview, resource/JSON hydration, navigation, and save orchestration. Existing save workflow extraction is useful. |
| [Deck builder](../../icons_tcg/scripts/deck_builder_controller.gd) | 3,051 | Player deck, Shop, developer deck editor, stats, XL, and other-game roster modes. |
| [TCGCardInstance](../../icons_tcg/scripts/tcg_card_instance.gd) | 2,703 | Runtime stats, gear, buffs, keywords, damage, statuses, and display-facing compatibility; TD also depends on it. |
| [SpecialResolver](../../icons_tcg/scripts/effects/special_resolver.gd) | 2,212 | Many effect families; do not mechanically split the card catalogue into one class per card. |
| [Player profile controller](../../icons_tcg/scripts/player_profile_controller.gd) | 2,189 | Profile editing, picture/banner/background selectors, preview layout, and game-specific cosmetics. |
| [Card browser](../../icons_tcg/ui/card_browser_controller.gd) | 1,820 | Good virtualization mixed with TCG filter construction, selection, sorting, and private helper reuse. |
| [Elements battle view](../../mods/iconic_elements/scripts/battle_view.gd) | 1,745 | Retained widgets, privacy-filtered snapshots, event presentation, targeting, geometry, particles, hotkeys, and pause/editor entry points. |
| [TD engine](../../icons_td/scripts/sim/td_engine.gd) | 700 | Already substantially decomposed; optimize measured work before adding more abstraction. |
| [TD battle controller](../../icons_td/scripts/ui/td_battle_controller.gd) | 645 | HUD, input, pause, settlement, and results coordination. |

### Executed checks

Engine: `4.7.2.stable.arch_linux.ed1daf0bf`. Thirteen distinct contract selectors were run: twelve passed and one failed. A separate TD simulation benchmark completed successfully. The runners reported no executable source changes during these runs.

| Checks | Result | Evidence |
| --- | --- | --- |
| TCG `actions_rng`, `outcomes` | Pass | `/tmp/festquest-tcg-contracts-qfop9dmg/` |
| `particle_editor`, `menu_standards` | Pass | Same directory |
| Elements `iconic_elements_collection`, `iconic_elements_ui` | Pass | Same directory; UI fixture reports 1,136 checks |
| `mod_presentation_api` | **Fail** | Same directory; 29 checks, one failure on pending AI after pause/resume |
| TD `combat`, `waves`, `roster`, `battle` | Pass | `/tmp/festquest-tcg-contracts-extv_5hn/` |
| Shared dropdown and editor dropdown fixtures | Pass | `/tmp/festquest-tcg-contracts-ezxjkajn/` |
| TD engine benchmark | Completed; deterministic across three runs | `/tmp/festquest-tcg-contracts-olun6qfx/` |

An isolated repeat of `mod_presentation_api` reproduced the same single failure: `/tmp/festquest-tcg-contracts-fijl6ict/`. It also reported no executable source changes. This is a repeat of one selector, not an additional distinct check.

The TD benchmark measured **90.35 microseconds per update**, aggregated over 9,084 updates of its generated wave-40 workload. It supplies benchmark resources, excludes UI/audio/persistence, and does not establish normal campaign viability or rendered performance.

The Elements UI fixture retained **1,315 controls over 20 refreshes**, taking **1,025,952 microseconds total**, approximately 51.3 ms per refresh in that headless fixture. This supports further reconciliation profiling; it is not a desktop frame-time measurement or a claim that every refresh recreates those controls.

No rendered screenshot review, exported-device run, GPU profile, full balance sweep, full LAN process suite, or exhaustive card-behavior sweep was performed. Visual and device-performance acceptance remains part of the work packages below. Passing existing particle tests does not establish a working quality setting or a bounded animated picker.

## Existing components to preserve and extend

Avoid commissioning replacements for systems that already exist:

- [DeckShopShell](../../icons_tcg/ui/deck_shop_shell.gd), [CardBrowserController](../../icons_tcg/ui/card_browser_controller.gd), deck pickers/headers, and [roster workflow](../../icons_tcg/scripts/editor/roster_deck_workflow.gd) already supply substantial shared deck/shop infrastructure.
- [ThemedDropdown](../../shared/ui/themed_dropdown.gd) already supports search, item metadata, bounded icons, keyboard selection, focus restoration, and popup cleanup. Its existing focused checks pass.
- [AssetPickerGrid](../../shared/ui/asset_picker_grid.gd) and [ImagePickerGrid](../../shared/ui/image_picker_grid.gd) already provide catalogue filters and deferred thumbnail loading. Card browser virtualization serves a different tile/data contract; share infrastructure selectively.
- [MatchAnimation](../../shared/util/match_animation.gd), [CombatLogController](../../shared/ui/combat_log_controller.gd), [AttackArrowsOverlay](../../shared/ui/attack_arrows_overlay.gd), [PauseOverlay](../../shared/ui/pause_overlay.gd), and [VictoryScreenFrame](../../shared/ui/victory_screen_frame.gd) are existing presentation owners.
- [TCGPlayValidation](../../icons_tcg/scripts/match/tcg_play_validation.gd), [attack outcomes](../../icons_tcg/scripts/effects/attack_outcome.gd), [upkeep resolver](../../icons_tcg/scripts/match/tcg_upkeep_resolver.gd), and [SpecialEffectCatalog](../../icons_tcg/scripts/effects/special_effect_catalog.gd) are useful gameplay seams.
- TD already has separate wave, Special, roster, run-provenance, preview, and static-board owners. Its enemies deliberately reuse selected TCG instance/effect calculations, not the whole TCG turn lifecycle.
- Elements already has a retained board, compact native snapshots, a native action boundary, separate collection/economy/deck policies, and receipt-based transactions. These are strengths to extend.
- [ProfileJSON](../../shared/util/profile_json.gd) and the currency manager's transaction APIs already implement recoverable profile writes. Reuse them instead of creating another transaction framework.

## Findings and recommendations

### F01 Core purchases do not commit currency and cards together

**P1 · Confirmed structure; failure-injection coverage needed.** [Deck builder](../../icons_tcg/scripts/deck_builder_controller.gd), `_on_buy_pressed`, `_purchase_card_unlock`, and `_on_sell_pressed` (around lines 2570–2640), persist currency and collection/unlock changes sequentially. [CardCollectionMgr](../../autoloads/03_card_collection_manager.gd), `add_card`, `remove_card`, and `_save_to_disk`, mutate memory, write directly to the live file, and return no success result to the caller. Buy can therefore spend successfully before a collection write fails; Sell can report success without a durable matching payout. This shared Shop also serves roster-mode consumers.

Backport the transaction pattern used by [Elements collection](../../mods/iconic_elements/scripts/collection_service.gd), `_exchange`, and [reward flow](../../mods/iconic_elements/scripts/reward_flow.gd). Core doubloons already have `CurrencyMgr.apply_profile_transaction`; the missing work is preparing the other documents and publishing committed memory/signals consistently. Keep prices, progression gates, and file schemas unchanged initially. Audit core reel payouts and campaign rewards as transaction participants too; do not assume the Elements implementation automatically protects them.

Acceptance: failed writes, restart recovery, duplicate reward receipts, profile switching, and successful buy/sell/unlock must leave currency, collection, and entitlement state consistent. A file's existence or successful close is not proof of a complete multi-file operation.

### F02 TCG combat action validation still differs by caller

**P1 · Confirmed.** [TCGMatchManager](../../icons_tcg/scripts/tcg_match_manager.gd), `request_attack` at line 1473 and `apply_remote_attack` at line 1765, have different admission checks. The remote path checks ordinary target membership and explicit friendly-action exceptions; the local path does not perform the equivalent general target-membership check before `_resolve_attack`. [CardBattleController._toggle_stance](../../icons_tcg/scripts/card_battle_controller.gd) also directly changes authoritative stance and remaining actions, while the remote manager carries parallel rules. Existing hand-action validation extraction does not cover all combat/activation actions.

Add side-explicit combat/stance/activation validation and one commit path per action. UI, AI, local input, and remote input should consume it, with transport/seat checks remaining outside it. Return structured rejection reasons so highlights, tooltips, and actions use the same rule. Extend `TurnActionAvailability` through these queries rather than maintaining another legality interpretation. This is a correctness prerequisite, not merely deduplication.

### F03 The AI worker boundary assumes more isolation than it enforces

**P1 · Risk.** [TCGMatchManager._decide_ai_play](../../icons_tcg/scripts/tcg_match_manager.gd), around line 1424, sends live hand/board/controller references to `JobSystem`. Its comment says the main thread is suspended while awaiting; only that coroutine is suspended. The [current AI contract](../games/icons-tcg/ai.md) correctly acknowledges shared live references. No race was reproduced in this audit.

Choose and enforce one policy: a read-only planning snapshot with stable IDs/revisions, or an explicit mutation gate for the entire planning interval, including dev tools, timer actions, concessions, and teardown. Check a match generation/revision before accepting a returned plan, and revalidate each committed action. Preserve separate AI and engine RNG streams. Do not move additional work to threads until this ownership is demonstrated.

### F04 Particle quality has no player-facing runtime policy

**P1 · Confirmed missing feature.** [MiniGameSettings.VIDEO](../../autoloads/mini_game_settings.gd), around line 169, does not declare Off/Low/Medium/High particles for TCG or Elements. TD declares an unrelated `projectile_fx` row whose runtime has no reader. Effects are created in the shared overlay/path effect, Elements fog/quanta presentation, and composite lightning without a common quality budget.

Implement the proposed quality contract later in this report through the existing Video tab. A working setting needs runtime consumers, persistence, live changes, and effect cleanup; adding a dropdown alone would repeat the existing unwired-settings problem. Keep visual quality separate from animation pacing, authored `__none__`, combat logs, targeting information, and simulation.

### F05 TD settings and actual input do not agree

**P1 · Confirmed.** [MiniGameSettings](../../autoloads/mini_game_settings.gd) advertises TD shadow quality, fog, projectile effects, and damage numbers. Searches of `icons_td/scripts/` found no readers for those keys. It also declares `td_start_wave` and `td_toggle_speed`; [TDBattleController._input](../../icons_td/scripts/ui/td_battle_controller.gd), around line 361, instead reads Space and 1–4 directly. Tab is preserved for focus in the TD documentation, while the settings row claims Tab toggles speed.

Create an inventory of every displayed setting and its consuming code. Wire supported settings and actions, or hide/remove unsupported rows with safe handling of old saved keys. Prefer namespaced actions for wave dispatch and Specials. Do not change Tab's documented focus role merely to make an obsolete registry row appear functional. Add remap tests with a text field and modal open.

### F06 TD authoring and TD runtime effects are only partially connected

**P1 · Confirmed integration gap; intended behavior needs a decision.** TD has a particle editor with an `icons_td` context under [ADR 0059](../architecture/decisions/0059-host-owned-particle-preview-contexts.md). However, [TDTower](../../icons_td/scripts/sim/td_tower.gd) exposes the older projectile shape/scale, [TDEngine._emit_hit](../../icons_td/scripts/sim/td_engine.gd) carries those values, and [TDField._on_hit_landed](../../icons_td/scripts/render/td_field.gd) calls the shared overlay without tracer/impact IDs or the TD preset context. The new authored particle/sound IDs used by TCG and Elements are not carried through this path.

Decide whether edited card presentation should affect TD, then connect the existing ability fields through a TD presentation adapter. Resolve automatic impacts and the `icons_td` context explicitly. Cover primary, splash, heal, and Special effects and maintain the shorter TD tracer timing. Do not advertise this as an already working end-to-end feature.

### F07 Runtime particle lookup repeats catalogue discovery and resource replacement

**P1 · Confirmed work; rendered impact unmeasured.** [ParticlePresetLibrary](../../shared/util/particle_preset_library.gd), `load_by_id`, invokes `entries(context)` once to find overrides and again to find core entries. Each invocation scans both directories, loads every resource using `CACHE_MODE_REPLACE`, and sorts. [AttackArrowsOverlay.add_flash_arrow](../../shared/ui/attack_arrows_overlay.gd) resolves tracer and impact per effect. Elements also performs fallback lookups, while [ParticleColorMappingLibrary](../../shared/util/particle_color_mapping_library.gd) replaces its resource on each color/blend read.

Separate discovery from runtime lookup: maintain a context/ID index, cache resolved presets and color mappings, and invalidate on successful editor saves, reloads, or context changes. Include negative lookup caching and deterministic mod-over-core precedence. Keep live editor updates working. Then profile resource duplication, texture generation, and gradients/materials in [ParticlePathEffect2D](../../shared/vfx/particle_path_effect_2d.gd) and [ParticlePreset](../../shared/types/particle_preset.gd) before deciding whether an emitter pool or immutable compiled preset cache is worthwhile.

### F08 Picker display can disagree with runtime override precedence

**P2 · Confirmed selection inconsistency risk.** Runtime `load_by_id` explicitly prefers a context-local mod preset. [ParticlePresetPicker._build_tiles](../../shared/ui/particle_preset_picker.gd) instead iterates name-sorted raw entries and keeps the first occurrence of each ID. That list has no guaranteed mod-first ordering. A core tile can therefore represent an ID whose runtime lookup resolves to a mod override.

Have the library expose both effective entries for selection and raw source entries for authoring. Use the effective entry consistently in picker tiles, selected profiles, and runtime. Verify two resources with the same ID and different appearance, including rename, save, and reload. This belongs in the cache/index work rather than another local workaround.

### F09 Animated particle browsing is bounded per tile, not per picker

**P1 · Confirmed structure; performance risk.** [ParticlePresetPicker](../../shared/ui/particle_preset_picker.gd) creates every preset tile, fixes five columns, and filters by `visible`. [ParticleProfileButton](../../shared/ui/particle_profile_button.gd) starts a timer and emitter/companion per tile. There is no viewport activation budget or explicit pause for filtered/offscreen previews. The particle cap is 48 for the simple-emitter branch; composite visuals have their own spark bounds but remain separate active nodes.

Use a responsive/virtualized picker surface, activate previews only for visible cells plus a small buffer, and suspend hidden timers and companion processing. Five 172-pixel tiles plus four 10-pixel gaps impose a **900-pixel grid minimum** before popup chrome. That cannot adapt to the narrow/portrait target. Preserve the accepted live-preview intent from [ADR 0069](../architecture/decisions/0069-live-particle-profiles-and-quanta-beams.md); static thumbnails everywhere would be a product change, not a neutral refactor.

### F10 Elements stretches authored square geometry nonuniformly

**P1 · Confirmed contract disagreement.** [Elements battle view._fit](../../mods/iconic_elements/scripts/battle_view.gd), line 223, independently scales X and Y from a 1600×980 reference. Its comment explicitly favors filling the landscape viewport. This can turn squares and circles into rectangles and ellipses when the available aspect ratio differs. The [shared geometry standard](../systems/ui/themes.md) requires fixed-ratio content to preserve its proportions.

Resolve the intended layout before modifying it: uniform stage scaling with centered placement, or a responsive layout that redistributes panels while preserving component ratios. A landscape-first board may need a scroll/zoom or dedicated narrow presentation. Do not silently override either the standard or the historical layout intent. Add assertions against transformed/global rectangles, not just a control's unscaled local size.

### F11 A current presentation test fails across overlapping lifecycle gates

**P1 · Confirmed failing check; likely fixture problem.** [verify_mod_presentation_api](../../tools/verify_mod_presentation_api.gd), around lines 128–143, mounts a real Elements battle, pauses, resumes, waits three frames, and requires the AI revision to advance. The battle separately starts a [three-second coin flip](../../shared/ui/coin_flip_overlay.gd), and `is_presenting_actions()` includes `_coin_flip_presenting`. The AI correctly waits for that presentation gate too.

The inspected sequence strongly suggests the fixture tests pause/resume before the opening presentation has completed. It does not establish a permanently stuck AI. Make the fixture establish the intended precondition, then test pause and presentation gates independently, including their overlap. Do not disable the production opening animation or simply extend a magic frame count to hide the failure.

### F12 Shared browser reuse depends on private members

**P1 · Confirmed architectural debt.** [Elements collection view](../../mods/iconic_elements/scripts/collection_view.gd), especially lines 126–249 and 391–414, writes `_grouped` and `_sort_field`, calls private filter builders/stylers, opens `_deck_picker._open_picker()`, and updates `_entries`. Its modal check inspects `_layer`. [Elements menu](../../mods/iconic_elements/scripts/menu.gd), around line 774, reaches into picker/grid/search internals. Core deck and roster consumers also use private picker state.

Promote the actual needs to small public contracts: sort/group state, filter descriptors, selected stable ID, entry metadata, popup open/close/query, and catalogue refresh. Extract filter widgets from the virtualized browser. Migrate both core and mod consumers so the mod no longer depends on implementation fields. Avoid a single enormous options dictionary covering every possible screen; use a small set of tested roles.

### F13 Shared card widgets require gameplay objects for presentation

**P1 · Confirmed; highest-leverage Elements simplification.** [CardAdapter.make_instance](../../mods/iconic_elements/scripts/card_adapter.gd), line 455, constructs a `CardDefinition`, `CardAbility`, and `TCGCardInstance` solely to display native cards. It maps weapons/shields to Gear and spells/permanents/pillars to Special, then stores native data in `iconic_elements` metadata. [Elements detail panel](../../mods/iconic_elements/scripts/detail_panel.gd) invokes the TCG superclass and then hides or replaces many of its labels, ability cells, and other private children. The hand tile follows a similar inheritance pattern.

Introduce a presentation-only card model/provider with identity, artwork/crop, title, costs, stat rows, ability sections, badges, accessibility text, privacy, and display capabilities. Keep a TCG adapter over real instances and an Elements adapter over already-redacted native data. Pilot on one detail panel and one catalogue tile before extending it. The existing [CardViewCodec](../../icons_tcg/scripts/presentation/card_view_codec.gd) remains the TCG wire/display codec; a UI model is not a replacement for its compatibility fields.

### F14 Ruleset routing is encoded as named-mod special cases

**P2 · Confirmed.** [TCGModContext](../../shared/util/tcg_mod_context.gd) hardcodes Elements paths, currency, onboarding, catalogue caching, and cosmetic providers. [TCGMainController](../../icons_tcg/scripts/tcg_main_controller.gd), [ProfileBar](../../icons_tcg/scripts/profile_bar.gd), and [multiplayer browser](../../icons_tcg/scripts/multiplayer_browser_controller.gd) contain Elements-specific routing or identity checks.

Define a narrow host-provider contract for the existing two rulesets: menu routes, collection/deck policy, display identity, onboarding, currency, settings identity, and optional match factories. Start with a built-in TCG provider and one Elements provider. Preserve `BuildProfile` capability checks and lazy path loading so a mod-disabled or stripped build has no native dependency. A general plugin framework or generic rules interpreter is unnecessary.

### F15 Large controllers still own multiple independent workflows

**P2 · Confirmed.** The responsibility inventory identifies actual mixed ownership, not just long files. Extract along the boundaries in the target ownership table below. Keep the existing controller as a compatibility facade while moving one workflow at a time.

In particular, separate player deck editing from Shop transactions and developer authoring. TD's roster-mode integration should depend on a deck-library/policy contract, not the remaining TCG/XL/Shop branches. TCG match orchestration can retain public request/signal APIs while attack resolution, AI driving, and phase work move to focused collaborators. Do not create dozens of one-method pass-through classes to reduce line counts.

### F16 Presentation completion and cancellation need an explicit shared contract

**P2 · Confirmed duplication; reuse candidate.** [Elements ActionTimeline](../../mods/iconic_elements/scripts/action_timeline.gd), battle view, menu AI loop, and multiplayer acknowledgements coordinate beats, effect tails, results, and cancellation. Core [BattleResultsPresenter](../../icons_tcg/scripts/battle/battle_results_presenter.gd) has its own pending face-hit queue and other asynchronous effect paths. Elements checks `_ability_tracers._arrows` directly to determine completion.

Extract the generic lifecycle: queued presentation groups, completion signal, generation/cancel token, and explicit `is_idle`/`await_idle` surface. Keep native observation grouping, core attack interpretation, and LAN acknowledgements in their owners. Include settings changes to Off/Instant and view teardown in the completion contract so removing visual effects cannot strand a match, timer, or results screen. Do not force TD's continuous simulation through the turn-based action queue.

### F17 Dropdown and picker conventions exist but are not consistently adopted

**P2 · Confirmed.** The shared dropdown tests pass, but [Particle Editor](../../shared/ui/particle_editor/particle_editor.gd) constructs six plain `OptionButton`s and [Elements sandbox](../../mods/iconic_elements/scripts/sandbox_controller.gd) constructs four. Core ability particle selection is a text dropdown while Elements uses a live profile grid. Asset filters use a horizontal bar; card filters use sidebar sections; profile/deck pickers each assemble additional controls.

Adopt a standard by control purpose, not one layout for every screen. Use `ThemedDropdown` for small value sets, visual grids for art/decks/effects, and reusable filter sections for large catalogues. Make theme context explicit instead of relying on the default empty context. The proposed UI table below provides the behavior to standardize. Preserve stable values and metadata; displayed sort order must not become an enum ID.

### F18 Typography, theme updates, and overlay geometry need shared ownership

**P2 · Confirmed inconsistencies; rendered acceptance required.** [Elements menu style](../../mods/iconic_elements/scripts/menu_style.gd) sets raw font sizes/colors for labels; [ParticleProfileButton](../../shared/ui/particle_profile_button.gd) and [DeckShopShell](../../icons_tcg/ui/deck_shop_shell.gd) construct local styleboxes with hardcoded colors. [Elements popup](../../mods/iconic_elements/scripts/popup.gd) clamps a requested minimum only when opened and reaches into private confirmation-dialog children. Other surfaces use `UITextStandard`, theme signals, and shared overlay constants.

Separate semantic element/card colors from neutral chrome, map ordinary text to existing roles, and make popup containment/focus/resize lifetime a reusable contract. Preserve intentionally fixed-ratio card artwork and game-specific board layouts. Keep title-only menus as specified; a variable named `subtitle` is not automatically a violation, such as TD's season label beside its heading. There is no basis here for declaring every existing menu noncompliant.

### F19 The shared effect API carries too many positional concerns

**P2 · Confirmed.** [AttackArrowsOverlay.add_flash_arrow](../../shared/ui/attack_arrows_overlay.gd), line 110, has fourteen positional/default parameters spanning geometry, gameplay labels, pacing, palette, shape, preset context, and sound. It also owns classic drawing, particle lookup, effect allocation, lifetime, and relay signals. [ParticlePreset](../../shared/types/particle_preset.gd) preloads its runtime lightning implementation from `shared/ui/particle_editor/`.

Introduce a small presentation request object/builder and keep the existing method as a compatibility adapter initially. Make settings scope and preset context explicit. Keep normalized wire fields in existing codecs rather than serializing runtime nodes/resources. Move runtime lightning ownership to `shared/vfx/` with path/UID compatibility where needed; the authoring editor should consume runtime effects. Avoid changing RPC signal fields during a cosmetic API migration.

### F20 Board caches are constrained by publicly mutable collections

**P2 · Confirmed.** [TCGBoardState](../../icons_tcg/scripts/tcg_board_state.gd), `get_front_row` and `get_back_row` at lines 217–223, invalidate occupant caches on read because they return mutable arrays. `get_all_creatures` returns a copy to protect its internal cache. UI and tooling can still mutate rows or instances outside board operations, which complicates aura invalidation and worker safety.

Introduce explicit mutation methods and separate snapshot/read access while retaining compatibility accessors during migration. Add a board revision and targeted invalidation only when its semantics are clear. Do not remove defensive invalidation before all mutation callers and fixture setup paths are accounted for. Do not claim immutable rules: current setup copies mutable resources and stores some values on the board too.

### F21 TCG model and Special reuse should be narrowed, not duplicated

**P2 · Candidate with confirmed coupling.** [TDEnemy](../../icons_td/scripts/sim/td_enemy.gd) wraps a `TCGCardInstance`, and [TDSpecialCatalog](../../icons_td/scripts/sim/td_special_catalog.gd) derives values from TCG's `SpecialEffectCatalog` before applying TD targeting/duration/economy adaptations. This is useful reuse but gives TD a broad parse/dependency surface through a large TCG runtime model.

Consider extracting shared damage/status/stat calculations only as consumers are migrated and checked. Keep TD's time units, spatial hit rules, base protection, and utility substitutions explicit. Consolidate repeated effect-family mechanics in `SpecialResolver` after confirming common semantics; leave card-specific exceptions visible and authored descriptions authoritative. A universal combat object spanning TCG, TD, and Original would increase complexity and risk.

### F22 Elements still does avoidable work inside retained refreshes

**P2 · Performance candidate.** The retained board is real and its identity/focus checks pass. Nevertheless, [battle_view.refresh](../../mods/iconic_elements/scripts/battle_view.gd), line 233, deep-copies visible/presented player data and walks all sections; `_process` recomputes damage previews every frame. [CardAdapter.formatted_rules](../../mods/iconic_elements/scripts/card_adapter.gd) constructs and compiles several regexes on each invocation. [Match](../../mods/iconic_elements/scripts/match.gd) normalizes snapshots and copies prior state for observations.

Profile snapshot normalization, text formatting, style refresh, and reconciliation separately. Cache regexes and immutable card text by catalogue/customization revision. Refresh derived damage previews on relevant state changes. Add per-unit presentation signatures or dirty sections without breaking retained UIDs, hidden-data clearing, death order, or scroll/focus. The native backend already supports compact snapshots; do not propose that as new work. Replacing its JSON boundary is a later measured option, not the starting refactor.

### F23 TD's likely next optimization is presentation, not a new simulation architecture

**P3 · Measured baseline and candidates.** [TDField._process](../../icons_td/scripts/render/td_field.gd) updates the engine, refreshes hover presentation, and redraws every active frame. [TDPreviewController.entity_at](../../icons_td/scripts/input/td_preview_controller.gd) scans enemies for a hover target, including a stationary cursor. Tower acquisition and splash also scan enemies, but the existing four-tower benchmark is inexpensive on this machine.

Measure live field drawing, portrait work, floating text, and effects before adding a spatial index or object pool. Preserve the already separated static board and art caches. If idle redraw/preview work dominates, use state/geometry invalidation while still noticing moving creeps under a stationary cursor. Stress overlapping waves, high speed, and the 240-step catch-up cap; retain unprocessed simulation time and deterministic target/tie order. Never solve a visual stall by silently dropping simulation steps.

### F24 Error, cancellation, and profile-scope handling should be reusable

**P2 · Candidate grounded in repeated patterns.** Elements collection/editor/reward flows repeatedly capture profile scope, reload files before merging, recover journals, reject stale work, and refresh services. TD has its own protected commit and run settlement. These policies are valuable; consolidating them carelessly could remove protections.

Extract a small profile operation context and typed success/error result for workflows, building on `ProfileJSON` and existing managers. Standardize stale-profile rejection and post-commit notification. Keep each game's schema/migrations, entitlement rules, and file ownership separate. A collection browser or results panel should render the operation result rather than implement persistence ordering itself.

### F25 Comments contain stale claims and development history

**P2 · Confirmed.** [MiniGameSettings](../../autoloads/mini_game_settings.gd), lines 1–4, says Audio is a disabled stub even though the popup embeds a working global Audio panel. Its particle comment around line 176 says TCG draws no particles. [MultiplayerSession](../../icons_tcg/scripts/net/multiplayer_session.gd) still describes the in-match bridge as scaffolded. The AI comment in F03 makes an unsafe concurrency claim. The [settings document](../systems/settings.md) also lists an older TCG row set than current code.

Replace false claims with present invariants and links to the owning contract. Remove tuning diaries, deleted-code narratives, and unsupported universal performance statements when touching their owners. Retain the useful reasons: RNG order, profile isolation, hidden-information rules, fixed RPC paths, parse/export capability guards, and event/death ordering. TCG has 18,562 full-line comment lines, but comment quantity alone is not evidence that they are bad.

### F26 Dormant compatibility surfaces need an explicit retirement inventory

**P3 · Confirmed dormant code; deletion not authorized.** [converted_catalog](../../mods/iconic_elements/scripts/converted_catalog.gd), [converted_card_editor](../../mods/iconic_elements/scripts/converted_card_editor.gd), and [hand_area](../../mods/iconic_elements/scripts/hand_area.gd) document dormant conversion behavior. The active catalogue carries no-op conversion methods. [card_editor.gd](../../mods/iconic_elements/scripts/card_editor.gd) is a useful compatibility shim, and an existing test explicitly verifies its delegation. [TCGBoardState](../../icons_tcg/scripts/tcg_board_state.gd) also retains a documented no-shipped-caller reset operation.

Inventory code, scenes, resource paths/UIDs, public mod access, old save files, exports, and tests before retiring anything. Keep small compatibility shims where they cost little. If the converted mode is intentionally abandoned, remove its implementation through a deliberate retirement task while preserving or documenting recovery of stored mappings. A text search with no caller is insufficient evidence for deleting a resource or public method.

### F27 Verification coverage does not track all shared refactor dependencies

**P1 · Confirmed CI gap.** [.github/workflows/iconic-elements-integrity.yml](../../.github/workflows/iconic-elements-integrity.yml) triggers on mod paths and runs `run_integrity.py --native-only`. Changes to the shared browser, particles, settings, core presentation, or persistence can break the mod without triggering this workflow; the native-only job also cannot detect the observed Godot presentation failure. The inspected workflow set does not supply a general TCG/TD Godot contract job.

Add dependency-aware paths and bounded Godot checks for affected shared contracts. Integrate the existing dropdown/layout fixtures into a documented runner selection so contributors need not discover them independently. Preserve isolated profiles, strict error/marker checks, stable source manifests, and retained logs. Expand tests around behavioral boundaries rather than private node layouts or exact helper counts.

## Proposed ownership after refactoring

These are roles, not mandatory new classes. Prefer an existing owner when it can support the contract cleanly.

| Role | Reuse or evolve | Responsibility and exclusions |
| --- | --- | --- |
| Ruleset host provider | `TCGModContext`, launchers, profile routes | Menu/collection routes, identities, capabilities, settings scope; no combat rules. |
| Card presentation provider | `CardViewCodec`, Elements `CardAdapter`, detail/tile hooks | Already-authorized display data and art; no synthetic gameplay object requirement. |
| Catalogue model and filter view | `CardBrowserController`, existing picker helpers | Stable IDs, sort/group/filter state, counts and selection; renderer retains virtualization. |
| Deck editing session | `DeckSaveWorkflow`, `RosterDeckWorkflow`, Elements collection policy | Working deck, dirty state, validation, load/save/identity actions; no widget internals. |
| Shop transaction service | Currency transactions, collection policies | Prepare/commit/publish buy/sell/unlock operations; no button styling. |
| Card editor form binding | Existing card save workflow and form sections | Populate/read/change one field family consistently across core resource and JSON loading. |
| TCG action service | `TCGPlayValidation`, manager commit methods | Side-explicit legality and commits; UI/AI/network are callers. |
| TCG attack/phase/AI collaborators | Existing effect/upkeep helpers | Preserve signal and RNG order; manager remains public facade during migration. |
| Presentation queue and effect host | Elements timeline, core presenter, shared overlay | Completion/cancellation and rendering requests; no simulation ownership. |
| Particle catalogue and quality policy | Existing preset/mapping libraries and settings | Effective resource lookup, budgets and live invalidation; no authored file mutation for quality. |
| Results presenter | `VictoryScreenFrame`, `PostGameController`, reward hooks | Review/reel/reward display over committed domain results. |

The highest-impact sequence for reducing Elements code is **public browser/picker API → presentation-only card model → host provider → presentation lifecycle**. Extracting core attack mechanics is useful for TCG correctness but does not make Original's rules disappear, and should not be justified as doing so.

## Mod-to-core and cross-game backport candidates

| Candidate | Origin/current state | Recipients | Recommendation |
| --- | --- | --- | --- |
| Recoverable purchase/reward transactions | Elements already uses shared journal/currency APIs | Core TCG and TD shared Shop; later other games | Highest priority. Reuse transaction mechanics, retain each economy. |
| Protect copies reserved by saved decks when selling | Elements `sellable_count` uses the maximum copies needed by any saved deck | Core TCG/TD Shop | Product candidate. Current core Sell checks ownership only. Decide whether to block or clearly warn; account for Standard/XL and other-game rosters. |
| Live particle profile selection | Elements editor over shared profile/picker widgets | Core card editor, TD authoring | Backport after fixing picker responsiveness and active-preview budgets. |
| Public action-unavailable explanations | Elements exposes native reasons in `action_unavailable_reason` | Core TCG, TD placement/Special UI | Share result/reason presentation; each engine owns legality. |
| Grouped action presentation and completion | Elements native observations/timeline | Core TCG local/replay presentation | Extract lifecycle, then provide a core event adapter. Keep network compatibility explicit. |
| Retained unit/widget reconciliation | Elements board is already retained | Other frequently rebuilt core panels | Reuse the pattern where profiling shows reconstruction; core already has retained slots and deferred refreshes. |
| Profile-local editor isolation and merge-on-save | Elements customization and collection | Core editor/profile workflows | Preserve malformed files and stale-profile rejection; keep authoring targets separate. |
| Flexible faction/element-themed preview | Elements faction editor | Core faction tooling where product needs match | Share palette/gradient/sigil controls, not Elements faction IDs or save schema. |
| Deck import/export | Elements Original code codec | Core deck tools | Optional product feature requiring a distinct, versioned core format. Do not reuse Original encodings for unrelated card IDs. |
| Run provenance and durable settlement | TD `TDRunSession` | Core/Elements workflows with similar lifecycle needs | Borrow the pattern and tests; avoid replacing their different eligibility and reward rules. |

Already shared and therefore **not new backports**: the particle catalogue, authored tracer/impact/sound fields for TCG and Elements, speed timing, much of the deck/shop shell, illustrated combat log, and shared result/reel components.

Daily Oracle, Electrum prices, Original upgrades/deck constraints, quanta rules, and TD real-time Special adaptations are game features. Moving them into core would be a separately scoped product change.

## Proposed UI conventions

Extend [the existing UI standard](../systems/ui/themes.md) and [text standard](../systems/ui/text.md); avoid another parallel style guide. The following contracts should be exercised in the same small component gallery/verification fixture.

| Surface | Standard to adopt | Verification |
| --- | --- | --- |
| Small enum/value selector | `ThemedDropdown` with explicit theme context, stable item IDs, current selection, disabled/empty states, consistent search behavior | Keyboard/pad activation, Escape restores focus and selection, popup fits viewport, metadata survives filtering |
| Visual asset/deck/particle picker | Shared popup shell and responsive grid; tile factory/provider varies by domain | Minimum tile size, aspect ratio, visible range, selection retention, no hidden active previews |
| Catalogue filters | Reusable search + domain filter sections, reset behavior, active state, count/no-results state; sidebar versus top bar chosen by available width | Same behavior across Shop, deck, profile, asset, and particle consumers; long labels and narrow widths |
| Search | Consistent placement, clear action, focus behavior; filtering preserves stable selected ID when possible | Empty result, selected item filtered out, IME/text-entry isolation; debounce only expensive queries |
| Detail/editor form | Shared label/control spacing, section rhythm, numeric bounds, help placement, reset/save status | Long content scrolls; focused control remains reachable; pending edits survive mode changes |
| Typography and colors | `UITextStandard` roles and live theme tokens for chrome; domain palette for semantic card/element meaning | Theme switch while open; enlarged text; contrast and meaningful state beyond color alone |
| Modal/popup | Public content-slot API, bounded layout, consistent layer convention, focus capture/restore, owner-hidden/free cleanup | Resize while open, open over pause, profile switch, Escape nesting, no click-through |
| Titles and guidance | Standalone menu titles; guidance beside relevant control or in Help | Actual placement inspection; do not flag legitimate adjacent season labels by name alone |
| Board/preview geometry | Preserve squares, circles, card art ratios, and production structural proportions | Global transformed rectangles at 1024×600 plus portrait/narrow and wide landscape |
| Settings rows | A real reader for every setting and an actual action for each binding; describe shared versus game scope accurately | Change setting, observe next frame/action, reopen/restart, reset, switch games |

A small shared fixture that mounts the production components is preferable to screenshots of independent mock widgets. Headless bounds checks and rendered review cover different failures; require both for redesigned screens.

## Proposed particle quality contract

### Ownership and scope

Use `MiniGameSettings` and `MiniGameSettingsPopup` under **Video/Graphics → Particles**. Store a stable four-value enum: **Off, Low, Medium, High**. Keep `VideoSettings` responsible for existing global display preferences.

Pass three distinct identities where necessary: game/settings ID, theme context, and particle override context. They are not interchangeable: today TD settings use `td` while particle resources use `icons_td`; Elements uses TCG pause/theme/pacing but `iconic_elements` particle resources.

Recommended product decision: independent particle preferences for TCG, TD, and Elements, while retaining the currently shared TCG/Elements animation speed. If Elements should inherit TCG's particle quality instead, make that explicit in the provider/setting specification and tests. Do not add a second unrelated global setting that competes with the per-game manager.

For existing installations, High is the safest initial migration default to retain authored density. Exact device defaults and budgets should follow profiling rather than an unmeasured assumption that Medium is necessary everywhere.

### Tier behavior

These density fractions are starting proposals, not measured budgets.

| Tier | Cosmetic emission | Composite/ambient effects | Essential feedback |
| --- | --- | --- | --- |
| Off | No particle emitters or decorative motes | No decorative fog, branches, quanta wipes, or particle visualizer work in the chosen scope | Keep legal-target markers, required concealment mask, selection, state changes, log, and readable basic hit/heal feedback |
| Low | Approximately 25% authored density, small concurrent budget | Reduced branches/update rate; cap ambient and preview work | Same gameplay information and action completion |
| Medium | Approximately 50% authored density, moderate budget | Intermediate complexity | Same gameplay information and action completion |
| High | Authored density within validated global limits | Full supported complexity | Same gameplay information and action completion |

Enforce both per-effect and total active-emitter/particle budgets. Prioritize current actions over ambient decoration. A single amount multiplier is insufficient for composite lightning, procedural arrow motes, and many simultaneously visible picker tiles. The policy should not change simulation delta, attack cadence, outcome, RNG consumption, or the speed preference. Effects may become cheaper without making an action wait forever for an emitter that was never spawned.

### Consumers to inventory and wire

- Shared `AttackArrowsOverlay`, including its manually drawn particle/mote branch and authored tracer/impact nodes.
- `ParticlePathEffect2D`, `ParticlePreset` application, and lightning companion generation/refresh/sparks.
- Elements quanta-generation wipes, continuous cloak fog, and other battle emitters. An Off setting must still conceal hidden information; keep an opaque/static mask and existing redaction.
- TD hit/splash/heal/Special feedback through its presenter, including legacy procedural effects.
- Particle picker/profile previews with a separate small visibility budget. The full authoring preview may explicitly show authored fidelity; prevent that exception from changing the player's saved quality preference or leaking into gameplay.
- Particle-based menu/audio visuals, including [VisParticleSplash](../../icons_tcg/ui/jukebox/vis_particle_splash.gd), if the setting's scope includes them. That visualizer already uses a bounded pool; do not replace it simply because it is not `CPUParticles2D`.

### Acceptance requirements

1. Each tier visibly changes the actual consumers; Off allocates no cosmetic emitters in scope.
2. Setting changes apply live, safely retire existing effects, and survive restart/reset without changing another game's preference.
3. Authored preset IDs, empty automatic values, and explicit `__none__` remain intact. Quality modifies runtime configuration, never committed resources or profile card edits.
4. No hidden information appears when fog is disabled. Logs, targeting, accessibility labels, and necessary status feedback survive.
5. The same seeded action sequence produces identical authoritative results with every tier, including Instant speed, pause, teardown, LAN presentation acknowledgements, and terminal attacks.
6. Tests cover overrides, missing presets, cache invalidation, and identical IDs in core/mod scopes.
7. Record rendered CPU/GPU/frame-time and allocation measurements for dense TCG turns, Elements resource bursts/full board, TD overlapping high waves, and a large picker catalogue. Include low-end/Android and supported core web builds; Elements' native adapter does not imply web support.

## Work packages for later agents

These are dispatchable future assignments. No implementation agents were launched for this audit. Each package should preserve the stated baseline contracts, update only its owning documentation, and report before/after evidence. Use small reviewable changes within a package rather than one repository-wide replacement.

| Package | Scope and concrete deliverable | Dependencies | Acceptance and relevant checks |
| --- | --- | --- | --- |
| **A01 Establish trustworthy gates** | F11/F27; diagnose pause/presentation test preconditions; register dropdown/layout selectors; add shared-path Godot CI coverage | First | Existing failing check is explained and then passes without weakening the runtime contract; isolated logs and source hashes retained |
| **A02 Transactional core Shop** | F01/F24; operation service over existing currency/ProfileJSON APIs; prepare/publish collection and unlock state | A01; agree participant documents first | Buy/sell/unlock failures and restarts, duplicate operations, profile changes; `presentation`, `mod_currencies`, Elements collection/rewards, TD rewards/roster as applicable |
| **A03 Particle catalogue and runtime resources** | F07/F08/F19 resource ownership; effective-entry index, cache invalidation, override precedence, shared mapping cache | Independent of UI contracts | `particle_editor`; override duplicate-ID and saved-edit refresh cases; measure lookup/allocation work; preserve resource IDs/UIDs |
| **A04 Particle quality settings** | F04/F05; agree settings identity, add four tiers and complete runtime consumers; public budget/cleanup interface | A03; coordinate A05 and A06 | All seven particle acceptance requirements; core/Elements state parity; menu/reset/profile/game-scope checks; no inert row |
| **A05 TD settings and authored presentation** | F05/F06; action-map migration, remove unsupported rows, carry TD ability presentation IDs/context to runtime | Agree API with A04/A11; may begin input work independently | `combat`, `waves`, `range`, `specials`, `battle`; custom preset actually renders on TD hit; remaps and modals; fixed-step outcomes unchanged |
| **A06 Public picker/filter components** | F09/F12/F17/F18; public browser/picker API, reusable filter view and responsive budgeted particle picker | Define API before A07; coordinate edits to shared widgets | Dropdown/editor layout, menu layout, Elements collection/editing, TD roster/named decks; no production private-field accesses in migrated consumers; rendered narrow/portrait review |
| **A07 Presentation-only cards** | F13; pilot model/provider with core and Elements detail/tile adapters; preserve compatibility bridge during migration | A06 contract where browser binding changes | Hidden/revealed cards, native multi-trigger text, resource costs, art crop, retained selection; `iconic_elements_ui`, `iconic_elements_privacy`, `iconic_elements_editing`, core presentation |
| **A08 Authoritative TCG action parity** | F02; shared combat/stance/activation admission and commit paths; rejection result | A01 | Both seats and local/remote/AI cases; invalid target/stance/phase pure rejection; `actions_rng`, `outcomes`, `docs`, `ward`, `aoe`, relevant keyword and LAN suites |
| **A09 TCG model and controller decomposition** | F15/F20/F21; one responsibility at a time, starting attack/phase or editor session; facade retained | A08/A15 for gameplay; A06/A07 for editor UI | Relevant focused checks plus parse for broad GDScript movement; event/RNG/save/wire traces unchanged; count removed duplicate responsibilities, not only lines |
| **A10 Ruleset host provider** | F14; replace named-mod routing with two concrete providers; explicit capabilities/settings identity | A06/A07 interface agreement | Core with mod disabled, native unavailable, profile switching, onboarding, Shop/Deck, local and LAN routes, stripped/standalone builds |
| **A11 Presentation lifecycle and effects API** | F16/F19; explicit completion/cancel interfaces and request payload; adapt both card games | A01; agree event/presentation boundaries with A08 and A04 | Pause, speed change, Off, cancel, profile switch, late join, final death, results ordering; `mod_presentation_api`, Elements interactions/UI/privacy and LAN checks |
| **A12 Geometry and theme consistency** | F10/F17/F18; resolve Elements ratio contract, apply agreed roles/chrome/overlay behavior to target surfaces | A06/A07; layout decision recorded first | 1024×600, portrait/narrow, wide landscape, enlarged text; transformed ratios, bounds, focus/controller/touch; shared/core/mod layout checks |
| **A13 Measured optimization** | F22/F23; split rendered timing by snapshot, text, layout, effects, and TD drawing; optimize demonstrated hotspots | Establish A03/A04 baseline first | Repeated same-workload measurements; unchanged state signatures, node lifetime, hidden data, and selection; native snapshot and TD/browser tools as applicable |
| **A14 Comments and compatibility retirement** | F25/F26; replace false claims; inventory dormant paths and retire only approved ones | Follow changed owners; retirement after dependency inventory | No deleted compatibility IDs/save data, documented replacements, parse/build checks, legacy-library test; canonical docs reflect actual behavior |
| **A15 AI planning ownership** | F03; choose immutable planning input or an enforced mutation gate; add match-generation/revision checks, stale-result rejection, and teardown handling | Coordinate manager ownership with A08; before broad A09 moves | Planning overlaps with pause, timer expiry, concession, dev mutations, and view teardown; stale plans cannot commit; seeded AI/engine RNG traces and valid actions remain unchanged |

### Dispatch order and shared-file coordination

Start A01 and the independent A03 workstream first. A02 and A08 can prepare their contracts concurrently, with behavioral changes gated on A01's explained baseline. Prioritize A15 alongside action-boundary work, using sequential ownership of the match manager. Define the A04/A05/A11 effect request and settings interfaces before their implementations overlap. Run A06 before large browser/card/editor rewrites. Follow with A07, A10, and A11, then the broader controller decomposition and measured optimizations. Package numbers identify ownership, not a strict execution order.

Avoid assigning concurrent ownership of `card_battle_controller.gd`, `deck_builder_controller.gd`, `card_browser_controller.gd`, `attack_arrows_overlay.gd`, or `mini_game_settings.gd`. Those are the likely merge-conflict and semantic-conflict points. A packet touching one should publish its interface change before dependent agents migrate callers.

Each agent handoff should include: findings addressed, owned files, accepted/proposed decision distinction, preserved compatibility surfaces, exact focused checks and logs, remaining risks, and the next dependent package. Avoid accepting a refactor solely because it parses or because source line count dropped.

### Decisions to settle before dependent implementation

- Particle preferences: independent Elements scope or deliberate inheritance from TCG; recommended independent quality with shared established animation pacing.
- Elements board geometry: uniform scale/centering versus responsive rearrangement that preserves square/circle ratios.
- TD presentation: whether authored core card tracer/impact/sound overrides are intended to carry into TD; recommended yes through a TD adapter.
- Core sale policy: prevent selling deck-reserved copies or permit with an explicit warning; this changes behavior and should not be bundled invisibly into transaction work.
- Converted mode: supported dormant extension, compatibility-only storage, or formally retired feature.

## Verification and measurement recipes

The commands below reproduce the checks selected for this audit. They do not implement any changes.

```sh
python3 tools/run_tcg_contract_checks.py --checks actions_rng outcomes particle_editor mod_presentation_api menu_standards iconic_elements_collection iconic_elements_ui --timeout 120
python3 tools/run_td_contract_checks.py --checks combat waves roster battle --timeout 120
python3 tools/run_tcg_contract_checks.py --checks mod_presentation_api --timeout 60
```

The dropdown fixtures and TD benchmark were run through the same isolation/log/source-hash runner by supplying in-memory selector definitions, without modifying repository scripts:

```sh
PYTHONPATH=tools python3 -c 'import run_tcg_contract_checks as r; r.CHECKS = {"dropdown": (["tools/verify_dropdown.tscn"], r"^Dropdown verification: 0 failures$"), "editor_dropdown": (["tools/verify_editor_dropdown_layout.tscn"], r"^Editor dropdown layout: 0 failures$")}; raise SystemExit(r.main())' --checks dropdown editor_dropdown --timeout 120

PYTHONPATH=tools python3 -c 'import run_tcg_contract_checks as r; r.CHECKS = {"td_engine_benchmark": (["--script", "tools/bench_icons_td_engine.gd"], r"\"deterministic\": true")}; raise SystemExit(r.main())' --checks td_engine_benchmark --timeout 60
```

Further checks should be chosen from [TCG verification](../games/icons-tcg/verification.md), [TD verification](../games/icons-td/verification.md), and [Elements native verification](../../mods/iconic_elements/native/README.md). Native integrity, multi-process LAN privacy, exports, and rendered/device checks are separate gates. Run profile-writing scenes only through a verified isolation mechanism.

For performance comparisons, keep build, renderer, resolution, UI scale, content, seed, action sequence, and quality tier fixed; separate cold load from warm steady state. Record frame-time percentiles, worst stalls, active effects, allocations/node churn, and memory before/after repeated open-close cycles. Existing browser headless timings are structural comparisons, not a device frame budget.

Success means fewer duplicated policies and private dependencies, reliable behavior across all consumers, and measured improvement where optimization was claimed. A rewritten rules engine, renamed compatibility IDs, different economy, or loss of Original fidelity is outside this refactor's proposed scope.
