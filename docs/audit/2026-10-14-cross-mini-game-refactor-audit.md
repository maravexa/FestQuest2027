# Cross mini-game refactor audit

**Date:** 2026-10-14  
**Baseline:** `96e39265fe3adf92fb3951d2662d3faa97282a2d`  
**Scope:** Icons & Minions TCG, IconicElements, IconsTD, Empire Icon, Icon Brawl, and Icon Arena, including their shared services and extension boundaries. Icons Mini and CyberGIRL were inspected as integration consumers, not additional games.  
**Change scope:** Report only. No production code, scenes, settings, saves, contracts, or accepted architecture decisions were changed. Runtime checks used disposable profiles.

## Main findings

The project already shares considerably more infrastructure than the games' different levels of polish suggest. All five games have plugin descriptors, shared profile/deck entry points, semantic menu styling, and shared pause/settings integration. TCG and IconicElements already have virtualized card catalogues and asynchronous artwork loading. Empire already batches trees, indexes nearby resources and units, and pools projectiles.

The main opportunity is to finish adopting and strengthen these existing seams:

- **Input completeness is the largest device-readiness gap.** TCG has a substantial D-pad/button path. TD lacks a controller field cursor. Empire requires pointer selection, right-click commands, and keyboard camera controls. Arena requires mouse look/fire. Brawl's shield, dodge, and grab remain raw keys. IconicElements does not inherit TCG's battle navigation merely by sharing its UI.
- **Shared UI still has concrete geometry failures.** The Settings popup has a fixed 740-pixel minimum width. Empire's command bar exceeds its reserved height, and its fixed center cluster crowds other controls at smaller sizes. A headless production-widget probe reproduced these issues.
- **The 3D games advertise graphics settings without runtime consumers.** Shadows, AA, fog, and other listed per-game options are not wired into those games' renderers. Their particle effects also lack the working Off/Low/Medium/High contract used by TCG, TD, and Elements.
- **Mod support is strongest for content and reviewed integrations.** Generic hooks can register, but no production dispatch sites were found. TD Special support and several game translations remain tied to shipped identities or fixed tables. The Elements provider proves useful adapter seams, but adding another ruleset still requires changing a hardcoded host.
- **The strongest remaining catalogue optimization target is the shared asset picker.** It lazily loads textures but creates all cells and requests all thumbnails. This differs materially from the card browser's bounded visible window.
- **Progress and roster ownership need standardization before the prototypes expand.** TD has profile isolation, qualification, validation, and durable settlement. The three 3D games use simpler global slot-backed managers and much weaker launch validation.

Ten existing focused checks passed. These establish their exercised contracts, not mobile FPS, complete controller usability, or exported Android acceptance.

## Method and confidence

This was a risk-focused source audit across each game's launch, data, simulation, input, presentation, persistence, and mod-loading stack. Implementation was compared with the nearest current documentation. Searches excluded `docs/archive/`; older audits were not treated as current behavior. The pinned Elements engine was inspected at its Godot/native API boundary rather than re-auditing every upstream rule.

Evidence labels used below:

- **Source:** A behavior or missing consumer is traceable in the current implementation. Negative findings are bounded to the searched production code, not claims about arbitrary external mods.
- **Checked:** An existing focused runtime fixture passed during this audit.
- **Measured layout:** A temporary headless probe mounted production controls and recorded rectangles. It did not establish rendered readability or physical touch comfort.
- **Performance risk:** A concrete work/allocation path was identified; its device impact remains unmeasured.

Priorities indicate refactor sequence, not emergency severity: **P1** blocks a stated shared/mod/device requirement or exposes a concrete user-facing failure; **P2** improves maintainability or addresses a performance/lifecycle risk that needs bounded verification; **P3** is a later extraction or scaling opportunity. Recommendations are proposals, not new contracts. Cross-domain choices should receive an ADR before implementation relies on them.

## Code-stack map

| Game | Main ownership chain | Existing strengths | Principal boundary to improve |
| --- | --- | --- | --- |
| Icons TCG | [Entry](../../addons/icons_and_minions/icons_and_minions_entry.gd) → [main controller](../../icons_tcg/scripts/tcg_main_controller.gd) → [match manager](../../icons_tcg/scripts/tcg_match_manager.gd), board/instances/resolvers → battle presenters | Authoritative action validation, match RNG, previews, LAN/replay views, substantial input navigation, profile services | Reusable presentation still lives under TCG; AI scoring reads mutable state synchronously |
| IconicElements | [Ruleset provider](../../mods/iconic_elements/scripts/ruleset_provider.gd) → menu/collection → [match adapter](../../mods/iconic_elements/scripts/match.gd) → [Godot backend](../../mods/iconic_elements/scripts/backend.gd) → [Rust backend](../../mods/iconic_elements/native/src/backend.rs) → pinned Original rules | Separate rule authority, explicit snapshots/actions, retained causal presentation, shared collection/reward/profile adapters | Battle input parity, extensible provider discovery, synchronous JSON/native work |
| IconsTD | [Entry](../../addons/icons_td/icons_td_entry.gd) → menus/[run session](../../icons_td/scripts/data/td_run_session.gd) → [engine](../../icons_td/scripts/sim/td_engine.gd), wave director/Special runtime → field/presenters | Fixed steps, local RNG, explicit action methods, shared card statistics, profile-bound settlement, visible tower actions | Controller targeting, public effect adaptation, dense-wave work |
| Empire Icon | [Entry](../../addons/empire_icon/empire_icon_entry.gd) → main/[match controller](../../empire_icon/scripts/ei_match_controller.gd) → world/faction/economy/unit/building/god systems → HUD/input helpers | Shared model/picking/camera helpers; extracted HUD; forest batching, spatial queries, projectile pool | RTS command API, compact HUD, graphics settings, profile/roster contracts |
| Icon Brawl | [Entry](../../addons/icon_brawl/icon_brawl_entry.gd) → main/[match controller](../../icon_brawl/scripts/ui/ib_match_controller.gd) → fighters/move table/[combat resolver](../../icon_brawl/scripts/sim/ib_combat_resolver.gd) | Separate input intent, pure damage/knockback model, centralized hit arbitration, shared model/VFX/result UI | Complete input adapters, authored moves, event-based presentation, progress ownership |
| Icon Arena | [Entry](../../addons/icon_arena/icon_arena_entry.gd) → main/[match controller](../../icon_arena/scripts/ui/ia_match_controller.gd) → world/pawns/weapons/modes → input/camera | Shared locomotion and card/model translation; mode interface; independent weapon instances | Playable mode completion, controller/touch aim and fire, lifecycle and result contracts |

The user's maturity ordering is consistent with these architectural observations. It should not be used as a device certification: a polished desktop presentation can still have missing controller actions or narrow-layout failures.

## HCI readiness

Ratings below concern the complete gameplay interaction loop. Shared menus accepting ordinary button input do not by themselves make a match playable on that device.

| Game | Touchscreen | Controller | Specific remaining obstacle |
| --- | --- | --- | --- |
| Icons TCG | Substantial adaptation: tap/release, long-press stance, short-press graveyard inspection, shared scrolling and previews | Strongest existing path: D-pad navigation, confirm, stance, freeform, log, end phase; deck toolbar/grid actions | Battle deliberately rejects stick-motion events; keyboard-only rebinding; full modal/device journey still needs hardware testing |
| IconicElements | Explicit press-lifetime inspection and release-driven card buttons; touch Mark preview; shared scroll/pickers | Partial ordinary button/grid support; no equivalent TCG battle cursor/action mapping | Battle hotkeys admit keys only; Space/Tab shortcuts and right-click cancellation diverge from shared action bindings |
| IconsTD | Good foundation: tap placement/targeting, long-press stance/disarm, visible stance/sell actions | Menus/pause can use shared focus; complete match play is missing | No controller cell/area target cursor; wave/Special hotkeys reject joypad events |
| Empire Icon | HUD buttons and some long-press tooltip support exist; complete RTS interaction is missing | Shared menus/pause only | Right-click context commands, marquee selection, camera movement/rotation/zoom, and placement need device-independent paths |
| Icon Brawl | Complete gameplay path missing | Complete gameplay path missing | No touch controls or pad defaults; shield/dodge/grab read Space/Shift/I directly; movement is digital |
| Icon Arena | Complete gameplay path missing | Complete gameplay path missing | Captured mouse look and held left-click fire; no right-stick/touch aim or complete pad mapping |

Input evidence: [TCG battle routing](../../icons_tcg/scripts/card_battle_controller.gd), [BattleKeyboardNav](../../icons_tcg/scripts/battle/battle_keyboard_nav.gd), [Elements battle](../../mods/iconic_elements/scripts/battle_view.gd), [Elements card button](../../mods/iconic_elements/scripts/card_view.gd), [TD battle](../../icons_td/scripts/ui/td_battle_controller.gd), [TD field](../../icons_td/scripts/render/td_field.gd), [Empire routing](../../empire_icon/scripts/ei_match_controller.gd), [RTS camera](../../shared/3d/rts_camera_rig.gd), [Brawl input](../../icon_brawl/scripts/input/ib_player_input.gd), [Arena input](../../icon_arena/scripts/input/ia_player_input.gd), and [settings bindings](../../autoloads/mini_game_settings.gd).

## Shared standards and assets worth carrying forward

| Component/standard | Current reusable value | Porting recommendation |
| --- | --- | --- |
| [IMiniGame](../../plugin_api/i_mini_game.gd), [UI descriptor](../../plugin_api/mini_game_ui_descriptor.gd), [PluginLoader](../../core/plugin_loader.gd) | Launch identity and trusted UI capabilities; descriptor-driven launcher/pause discovery | Keep as the integration entry point; add explicit input/render capabilities when there are consumers |
| [MenuStyle](../../shared/util/menu_style.gd), [UITheme](../../shared/types/ui_theme.gd), [text standard](../systems/ui/text.md) | Semantic actions, context themes, responsive typography | Already used across games; extend geometry verification to setup screens and HUDs |
| [ProfileBar](../../icons_tcg/scripts/profile_bar.gd), [DeckShopShell](../../icons_tcg/ui/deck_shop_shell.gd), [CardBrowserController](../../icons_tcg/ui/card_browser_controller.gd) | Shared profile/shop/deck entry, host-owned policy/actions, responsive collection allocation and virtualization | Formalize adapters and ownership; avoid copies of TCG controllers in other games |
| [VirtualIconGrid](../../icons_tcg/ui/virtual_icon_grid.gd), [artwork service](../../icons_tcg/scripts/presentation/card_artwork_service.gd) | Visible-window recycling, released offscreen art, cancellation, priority, bounded cache/backpressure | Reuse their contracts for general pickers; promote generic ownership with compatibility paths |
| [PauseOverlay](../../shared/ui/pause_overlay.gd), [Settings popup](../../shared/ui/mini_game_settings_popup.gd) | All five match integrations already share these surfaces | Fix narrow geometry and wire advertised settings before treating this as a finished standard |
| [UITouch](../../shared/ui/touch_input.gd), [TouchScroll](../../shared/ui/touch_scroll.gd), [TouchTooltip](../../shared/ui/touch_tooltip.gd) | Gesture lifetime, long-press suppression, scroll ownership, target floors | Reuse for UI; gameplay needs its own action/aim adapters and physical target measurements |
| [CombatLogController](../../shared/ui/combat_log_controller.gd), [MatchResultOverlay](../../shared/ui/match_result_overlay.gd), [score history](../systems/shared-mini-game-ui.md) | Shared feedback/result/history presentation | Adopt consistent result and inspection behavior while each game retains scoring/settlement authority |
| [ParticleQuality](../../shared/vfx/particle_quality.gd), presets, [AttackArrowsOverlay](../../shared/ui/attack_arrows_overlay.gd) | Working independent 2D quality scopes and essential fallback feedback | Extend quality/context contracts to 3D effects; preserve gameplay and information when decoration is Off |
| [CardStatProfile](../../shared/combat/card_stat_profile.gd), [IconUnitProfile](../../shared/combat/icon_unit_profile.gd) | Common authored card-to-stat/model translation | Keep pure statistics separable from 3D scene construction; add optional capabilities explicitly |
| [UnitModelFactory](../../shared/util/unit_model_factory.gd), [WorldPicker](../../shared/util/world_picker.gd), [CharacterMotor](../../shared/3d/character_motor.gd), [RTSCameraRig](../../shared/3d/rts_camera_rig.gd) | Useful 3D rendering, picking, locomotion, and camera seams | Drive them through game input adapters instead of assuming shared helpers are already device-neutral |
| [RarityXPBar](../../shared/ui/rarity_xp_bar.gd), [ArtFocus](../../shared/art/art_focus.gd) | Reusable progress styling and aspect-preserving portrait framing | Prefer these over additional local progress/crop implementations |
| [CardRosterRules](../../shared/types/card_roster_rules.gd), TD roster/run/save contracts | Policy normalization, reserve IDs, owned eligibility, profile-bound exactly-once results | Port the contracts to 3D games, preserving each game's existing IDs and deliberate progression rules |

Keep TCG turns, TD path/cooldown semantics, Empire economy/research, Brawl knockback/hit arbitration, Arena hitscan/modes, and Elements' native rules in their domains. Sharing art or base stats is not evidence that these mechanics should become one engine.

## Prioritized findings

### F01 — P1: Make advertised 3D graphics settings executable

**Evidence: Source.** `MiniGameSettings.VIDEO` declares Empire/Arena/Brawl shadow, object-shadow, fog, AA, and additional glow/motion-blur rows. No production readers of those per-game keys or `video_changed` subscribers were found in their stacks. Arena and Brawl enable sun shadows directly. Empire's terrain density follows global `VideoSettings`, a separate preference. See [settings registry](../../autoloads/mini_game_settings.gd), [Arena environment](../../icon_arena/scripts/sim/ia_world.gd), [Brawl world setup](../../icon_brawl/scripts/ui/ib_match_controller.gd), and [Empire world](../../empire_icon/scripts/world/ei_world.gd).

**Refactor:** Add a renderer adapter that applies supported game settings at construction and on change. Capabilities should determine which rows appear. Distinguish atmospheric decoration from Empire's gameplay fog-of-war visibility; an optimization toggle must not reveal hidden entities. Account for Compatibility-renderer support before exposing effects.

**Acceptance:** Each visible row demonstrably changes the owning light/environment/SubViewport, survives restart, and leaves other games' values unchanged.

### F02 — P1: Complete action and aim seams before adding device controls

**Evidence: Source.** [Brawl input](../../icon_brawl/scripts/input/ib_player_input.gd) already presents a useful intent object, but shield, dodge, and grab bypass the settings registry. [Arena input](../../icon_arena/scripts/input/ia_player_input.gd) couples mouse capture/look and left-button fire to gameplay. [Empire routing](../../empire_icon/scripts/ei_match_controller.gd) holds context-command selection and targeting; [RTSCameraRig](../../shared/3d/rts_camera_rig.gd) polls raw keys. [TD](../../icons_td/scripts/ui/td_battle_controller.gd) rejects non-key hotkey events and its field has no controller cursor.

**Refactor:** Extend existing intent/action interfaces with move, aim, confirm, cancel, inspect, stance, and domain-specific commands. Feed them from keyboard/mouse, controller, and touch adapters. TD needs cell and area targeting; Empire needs selection plus explicit move/gather/attack/build commands; Arena needs independent movement and aim; Brawl needs simultaneous held controls. Share focus/input-context utilities, not genre-specific interaction rules.

**Acceptance:** Complete one match's required actions without a mouse or keyboard, including cancel, pause, inspection, and returning from results. Test simultaneous fingers, analog dead zones, disconnect/reconnect, and held-input reset.

### F03 — P1: Bring Elements battle controls onto explicit actions

**Evidence: Source.** In [Elements battle](../../mods/iconic_elements/scripts/battle_view.gd), `_input()` returns before hotkeys unless the event is an `InputEventKey`; it then handles literal Space/Tab. The apparently configurable combat-log action is therefore not a pad path there. `_unhandled_key_input()` remains a key-only callback. Pending target cancellation is right-click; there is no `BattleKeyboardNav` equivalent. The Elements controls slice is empty. Its [collection view](../../mods/iconic_elements/scripts/collection_view.gd) does have generic `ui_*` grid interaction, so the gap is specifically broader battle parity.

**Refactor:** Supply an Elements action adapter and navigation over native UIDs/legal-target sets. Reuse spatial focus and modal gating behavior from TCG; keep native legality authoritative. Decide and document whether shared TCG actions or an Elements namespace owns the bindings.

**Acceptance:** A pad can inspect, play, activate, choose targets, discard, cancel selection, finish a turn, and open pause. Keyboard rebinding should remove reliance on hardcoded alternative keys unless that fallback is an explicit contract.

### F04 — P1: Repair shared popup and Empire HUD geometry

**Evidence: Source + measured layout.** [Settings](../../shared/ui/mini_game_settings_popup.gd) fixes its panel minimum at `740×540` without a width breakpoint. [EIHud](../../empire_icon/scripts/ui/ei_hud.gd) reserves 168 pixels but its children require more height; its center cluster fixes both side regions at 170 pixels and the portrait at 150.

The headless probe mounted the actual Settings control and built the production EIHud with a minimal, unbuilt EIWorld. Measurements are logical canvas pixels:

| Viewport | Settings panel | Empire command sections | Buttons outside Empire viewport |
| --- | --- | --- | --- |
| 1920×1080 | 740×540, contained | Starts at y=912; height 203; extends to y=1115 | 9 |
| 1024×600 | 740×540, contained | Starts at y=432; height 203; section widths 251 / 522 / 251 | 9 |
| 600×900 | 740×540, exceeds right edge by 140 | Width 678; section widths 78 / 522 / 78; extends below viewport | 13 |

Some Empire side buttons were only 8 pixels wide in the 600-pixel case. Setup-screen wrappers also exceeded bounds: Empire was 666 pixels high at the 600-pixel floor and 721 pixels wide in portrait; Arena was 630 pixels wide in portrait. **All measured setup buttons themselves remained contained**, so these wrapper observations do not establish clipped setup actions.

**Refactor:** Use bounded popup allocation and a narrow tab layout. Give Empire an explicit compact command layout, accurate reserved height, and scrolling/collapsible regions. Remove the setup guidance subtitles from [Empire](../../empire_icon/scripts/ei_main_controller.gd), [Arena](../../icon_arena/scripts/ui/ia_main_controller.gd), and [Brawl](../../icon_brawl/scripts/ui/ib_main_controller.gd), relocating guidance beside controls or into help per the [menu standard](../systems/ui/themes.md).

**Acceptance:** Check production controls, sibling separation, parent containment, and aspect ratios at 1024×600 and portrait/narrow sizes, including large text and open popups. Repeat with live state and rendered/device inspection.

### F05 — P1: Define 3D progress ownership and settlement

**Evidence: Source.** [Empire](../../empire_icon/scripts/empire_icon_save_manager.gd), [Arena](../../icon_arena/scripts/ia_save_manager.gd), and [Brawl](../../icon_brawl/scripts/ib_save_manager.gd) maintain in-memory rosters/counters serialized through plugin slots. They lack TD's profile reload/reset lifecycle and terminal run receipts. [ProfileMgr](../../autoloads/profile_manager.gd), `_resync_managers()`, reloads TD but not these three. Their menu result callbacks increment progress and check achievements without a durable profile commit/error contract. Global slots live under `user://saves/`.

This differs from TD; it is not proof that every slot save fails. The risk is ambiguous ownership while the same shared profile UI can switch identity/collection around global game state.

**Refactor:** Decide explicitly which state is profile progression versus a resumable slot. Reuse TD-style initiating-profile identity, frozen terminal metrics, qualification, idempotency, atomic writes, and retry UI where progression is profile-owned. Preserve/migrate current plugin data rather than replacing its schema silently.

**Acceptance:** Profile switching and process restart cannot transfer or double-count progress; save failures are visible and recoverable; achievements follow the intended committed owner.

### F06 — P1: Validate rosters at persistence and launch boundaries

**Evidence: Source.** The 3D save setters trim/deduplicate IDs, but do not validate card class, season, ownership, or faction. Deserialization does not apply even those roster caps. Arena's `_resolve_player_card()` accepts the first existing saved definition; Brawl likewise resolves saved definitions without the editor's full eligibility policy. Empire checks hero faction in its menu resolver but not the complete shared roster contract. See the three managers in F05 and [Arena launch resolution](../../icon_arena/scripts/ui/ia_match_controller.gd), [Brawl roster resolution](../../icon_brawl/scripts/ui/ib_match_controller.gd), [Empire hero resolution](../../empire_icon/scripts/ei_main_controller.gd).

**Refactor:** Adopt [CardRosterRules](../../shared/types/card_roster_rules.gd) through per-game policies, following [TDRosterPolicy](../../icons_td/scripts/data/td_roster_policy.gd). Retain unavailable/disabled-mod IDs as reserves, normalize loaded data, and independently validate launch. UI filtering must not be the sole enforcement boundary.

**Acceptance:** Invalid, oversized, unowned, unavailable, and wrong-class/season rosters produce deterministic rejection or documented fallback without data loss.

### F07 — P1: Turn generic mod hooks into a real supported contract

**Evidence: Source.** [IModHook](../../plugin_api/i_mod_hook.gd), [ModRegistry](../../core/mod_registry.gd), and [ModLoader](../../autoloads/11_mod_loader.gd) support registration/removal and payload transformation. A production search found registration/removal references but **no calls to `ModRegistry.fire()` or other production dispatch sites**. A mod can load its hook successfully without receiving the example gameplay events.

**Refactor:** Define a small versioned list of supported extension points with owning game/service, payload/result schemas, ordering, validation, and failure behavior. Connect only intentional dispatch sites. Keep rule mutation with authoritative owners; cosmetic observers should not need to copy an engine. Existing payload dictionaries are an API boundary, not a sandbox for arbitrary GDScript.

**Acceptance:** A small example mod changes one supported behavior through a tested dispatch point, while invalid hook output fails predictably and seeded/event-order compatibility is checked.

### F08 — P2: Make registered content reachable and eligibility explicit

**Evidence: Source.** [TD Specials](../../icons_td/scripts/sim/td_special_catalog.gd) whitelist shipped IDs and [TD roster policy](../../icons_td/scripts/data/td_roster_policy.gd) intentionally restricts supported shipped seasons. Installing a MOD-season Special therefore does not make it playable in TD. [Empire's library](../../empire_icon/scripts/ei_library.gd) appends mod buildings, and its research/faction editors enumerate them, but [the match HUD](../../empire_icon/scripts/ui/ei_hud.gd) builds only `BUILDING_GRID`'s fixed entries. [Brawl moves](../../icon_brawl/data/ib_move_library.gd) are three code-defined defaults; Arena modes are a fixed constructor switch.

**Refactor:** Separate installed content, game eligibility, and player progression eligibility in public adapters. Add opt-in registrations for supported effect profiles, build entries, moves, or modes where product scope requires them. A mod should receive a useful unsupported-content reason. Preserve TD Campaign qualification and current scope unless deliberately changed.

**Acceptance:** A supported custom object can be selected and used through normal gameplay, not just viewed in an editor; unsupported objects are explained rather than silently omitted.

### F09 — P1: Share validation between editors and mod imports

**Evidence: Source.** [TD map validation](../../icons_td/scripts/util/td_map_validation.gd) checks dimensions, lane connectivity, finite positive wave values, and spawn bounds. [ModLoader](../../autoloads/11_mod_loader.gd), `_convert_td_level()`/`_load_mod_td_levels()`, bypasses this validator. Arena/Brawl converters accept geometry with minimal shape checks, without equivalent extent/count validation. [TDWaveDirector](../../icons_td/scripts/sim/td_wave_director.gd) eagerly expands a declared count into one dictionary per spawn; a large imported count therefore creates immediate allocation work. The generated-wave caps are not an import-wide limit.

Also, `mod.json.games` is read after game content registration and filters discovery/eligibility, not all file-loading work. It should not be documented or assumed to enforce a content-loading boundary.

**Refactor:** Give each content type one conversion/validation boundary used by authored resources, editor saves, and JSON imports. Validate finite values, references, geometry, per-entry and aggregate workload limits before registration/queue expansion. Define game-target semantics explicitly.

**Acceptance:** Malformed/extreme packs produce actionable errors without partial unusable registration or unbounded spawn/geometry allocation; valid shipped packs retain their identities and behavior.

### F10 — P2: Generalize the reviewed ruleset-provider seam

**Evidence: Source.** [TCGRulesetProvider](../../shared/util/tcg_ruleset_provider.gd) already separates display/capabilities/settings/currency/routes from rules. Elements consumes it successfully. [TCGRulesetHost](../../shared/util/tcg_ruleset_host.gd), however, knows exactly one optional provider path and two relevant contexts. This is a good reviewed integration, not a general registration API for another ruleset mod.

**Refactor:** Add trusted provider registration/discovery with stable identity and versioned capabilities. Supply catalog/presentation/action adapters instead of requiring another copy of collection/profile/reward code. Keep optional implementations path-loaded so stripped products do not gain parse dependencies.

**Acceptance:** A second minimal trusted provider integrates with existing shell surfaces without editing the shell's provider switch or loading unavailable code in a no-3D/no-mod build.

### F11 — P2: Extract real shared ownership without dragging game engines with it

**Evidence: Source.** ProfileBar, the deck/shop shell, both virtual grids, and the artwork service are cross-game infrastructure physically owned under `icons_tcg/`. The card browser's default path constructs `TCGCardInstance`; TD creeps use actual TCG instances/element helpers, and TD's numeric Special catalog preloads a TCG-owned file. [IconUnitProfile](../../shared/combat/icon_unit_profile.gd) also combines a pure stat representation with model/animator construction.

**Refactor:** Promote generic catalogue models, artwork loading, grid navigation, and shell ownership behind compatibility adapters. Extract only the pure combat/status/numeric behavior that truly has multiple consumers. Allow game-specific adapters for duration, targeting, shields, or element semantics. Shared base stats do not imply shared full combat: Arena proc data is currently cosmetic, Empire applies its own armor/HP path, and Brawl accumulates knockback damage.

**Acceptance:** New consumers can use shared presentation/stat contracts without instantiating a TCG match or introducing unavailable 3D classes into stripped builds. Existing IDs, enums, save/wire fields, RNG draws, and event order remain preserved.

### F12 — P1: Virtualize the shared asset picker

**Evidence: Source + checked existing contrast.** [ImagePickerGrid](../../shared/ui/image_picker_grid.gd), `_fill_grid()`, creates a Button for every result and queues every thumbnail. [AssetPickerGrid](../../shared/ui/asset_picker_grid.gd) inherits it and can queue offscreen model renders as well. Lazy decode prevents some frame stalls but does not bound cells or retained texture references. [ListPool](../../shared/ui/list_pool.gd) similarly retains the largest row count; pooling alone is not virtualization.

TCG/Elements already use [CardBrowserController](../../icons_tcg/ui/card_browser_controller.gd)'s visible-window binding and cancellable artwork subscriptions. Profile pictures use [VirtualIconGrid](../../icons_tcg/ui/virtual_icon_grid.gd). Their foundations should be retained; this audit found no need to rewrite those browsers from scratch.

**Refactor:** Give the general picker a visible window, overscan, recycled cells, logical selection independent of nodes, and on-demand thumbnail/model requests. Release parked art and preserve selected identities through filters.

**Acceptance:** Large catalogues bound live cell/texture counts to viewport size. Fast filter/scroll/close sequences neither paint stale art nor continue unnecessary offscreen work; keyboard/controller selection survives recycling.

### F13 — P2: Bound aggregate background loading and finalize work

**Evidence: Performance risk.** [LazyLoader](../../shared/util/lazy_loader.gd) limits dispatch per frame, not total outstanding work across pickers. Its reset clears queued jobs, while dispatched jobs still complete. [JobSystem](../../shared/util/job_system.gd) has shared queues and per-lane finalize budgets; independent loaders can keep adding work. The artwork service has stronger explicit in-flight/backpressure/cancellation behavior. Separate browser binding and finalize budgets can also consume a significant combined portion of a mobile frame.

**Refactor:** Reuse ownership tokens, priorities, bounded in-flight work, and cancellation in the generic streaming path. Define an aggregate main-thread budget rather than assuming each helper's local millisecond budget can be spent simultaneously. Review worker counts on Android's heterogeneous cores with measurements.

**Acceptance:** Repeatedly opening/filtering/closing several pickers leaves bounded queues and memory. Capture frame-time percentiles and queue peaks on the intended device; do not infer capacity from worker count alone.

### F14 — P2: Optimize TD dense-wave work while preserving fixed-step behavior

**Evidence: Source + checked hover behavior.** [TDEngine](../../icons_td/scripts/sim/td_engine.gd) advances at 60 Hz, retaining time carry, with up to 240 steps per update. Target acquisition scans enemies for each ready tower, splash scans again, cleanup allocates a replacement array each step, and reward completion builds counts by originating wave. Overlapping early-dispatched waves can exceed a single generated wave's count. `TDEnemyPool` is a definition-selection catalogue, not an object recycler.

[TDField](../../icons_td/scripts/render/td_field.gd) redraws dynamic presentation and refreshes preview each frame; battle UI also refreshes palette state and some text each frame. The existing static board layer and pinned-hover fast path are useful optimizations already present; the dense pinned-hover check passed.

**Refactor:** Profile first; candidates are stable spatial/path indices, maintained wave counts, reusable scratch storage, dirty/throttled UI binding, and a bounded per-frame simulation work policy that retains correct elapsed time. Preserve target tie-breaking, body-radius intersection, reward/RNG order, and wave timing.

**Acceptance:** Compare the existing engine benchmark plus overlapping-wave/3×/resume-backlog workloads, with identical outcomes. Measure mounted render/VFX cost separately from headless CPU updates.

### F15 — P2: Measure and isolate atomic AI/native work

**Evidence: Performance risk.** TCG's [AI contract](../games/icons-tcg/ai.md) and [manager](../../icons_tcg/scripts/tcg_match_manager.gd) explicitly keep scoring on the authoritative thread because it reads mutable board/card graphs. Instant can resolve substantial turn work with zero presentation delay. Elements yields between AI moves, but [backend requests](../../mods/iconic_elements/scripts/backend.gd) synchronously stringify JSON, call native code, and parse a response; [match commits](../../mods/iconic_elements/scripts/match.gd) deep-copy previous state and adopt snapshots. One move per frame does not bound the cost of that move.

Elements already uses compact deck snapshots, cached forecasts, retained widgets/signatures, and refresh coalescing. Those are strengths to preserve.

**Refactor:** Instrument decision, snapshot encoding/decoding, forecast, presentation binding, and worst single-action latency independently. For TCG worker planning, first build a complete detached input model; keep generation/revision validation. For Elements, assess a typed or delta bridge only after measuring the existing compact protocol, retaining privacy and causal presentation semantics.

**Acceptance:** Longest decision/action and frame-time percentiles meet a chosen device target without moving mutable Godot/native state unsafely between threads or changing deterministic outcomes.

### F16 — P2: Finish Empire's existing performance work

**Evidence: Source; impact unmeasured.** [Empire world](../../empire_icon/scripts/world/ei_world.gd) already uses threaded scatter planning, batched instantiation, resource/unit spatial hashes, and a projectile pool. [EIForest](../../empire_icon/scripts/world/ei_forest.gd) already batches trees with MultiMesh. Recommending a new forest batcher would duplicate completed work.

Remaining candidates are specific: [model thumbnails](../../empire_icon/scripts/ui/ei_model_thumbnail.gd) use `UPDATE_ALWAYS` and MSAA for static 128×128 icons; [fog](../../empire_icon/scripts/world/ei_fog_of_war.gd) stamps/uploads a full 160×160 texture at 5 Hz, while world visibility visits all resource nodes; aura/building and screen-hover queries retain linear work; some tooltip/popup binding runs every frame. Whole-forest batches also merit visibility/granularity measurement after broad exploration.

**Refactor:** Render static thumbnails once and cache them when reliable; retain controlled refresh for model/theme changes. Consider dirty fog cells/visibility updates, cached faction/building indexes, and event-based UI updates after profiling. Keep fog knowledge and selection semantics intact.

**Acceptance:** Profile fully explored, multi-faction, high-unit scenes and thumbnail-heavy menus, including paused frames and Android thermal behavior.

### F17 — P1: Extend quality controls to 3D effects and mobile budgets

**Evidence: Source.** TCG/TD/Elements have working independent [ParticleQuality](../../shared/vfx/particle_quality.gd) scopes, with Off retaining readable feedback. [ImpactBurst](../../shared/vfx/impact_burst.gd) and [ProjectileFx3D](../../shared/vfx/projectile_fx_3d.gd) allocate CPU particle nodes per effect and clamp density to positive minimum counts; zero density cannot mean Off. Arena/Brawl call them without a quality context. `ElementPalette.density_scale()` refers to legacy keys rather than this current quality contract.

**Refactor:** Apply the existing tier contract to 3D emitters with game context, early Off suppression, bounded simultaneous effects, and cheap fallback hit/tracer feedback. Empire's mesh/tween sparks and floating text need the same decorative-cost policy. Pool effects only where measurements justify lifecycle complexity. Offer explicit low-cost presets; current 2D High defaults and fixed artwork-cache budgets are not Android measurements.

**Acceptance:** Off suppresses decorative allocation as well as emission, live changes retire effects safely, and settings alter no gameplay RNG, damage, visibility knowledge, or result.

### F18 — P2: Unify gameplay suspension and asynchronous lifetime rules

**Evidence: Source.** Games pause different objects: TD sets simulation time scale, Arena disables its world/input, Brawl disables its SubViewport, and Empire disables its world while its camera/controller continue. [Arena respawn](../../icon_arena/scripts/sim/ia_world.gd), `_schedule_respawn()`, uses a default SceneTreeTimer and a callback checking victim validity, not match suspension; disabling the world does not freeze that tree timer. Empire's self-driven camera continues polling keys while pause/settings are open. These are lifecycle seams, not reasons to copy one genre's entire engine.

**Refactor:** Define host suspension, input-context ownership, match-local timers, and cancellation on scene/profile change. Test Android focus loss/background/resume and clear held inputs. Preserve the intentional distinction between local pause and authoritative LAN clocks in TCG/Elements.

**Acceptance:** Opening settings cannot issue gameplay commands; match-owned timers obey their pause contract; stale callbacks cannot affect a replacement match; resume neither bursts unwanted actions nor loses required elapsed simulation time.

### F19 — P1: Establish Arena's minimum complete match contract

**Evidence: Source.** [IAGameMode](../../icon_arena/scripts/sim/ia_game_mode.gd) defines setup/tick/kill/result methods, but Deathmatch's `is_over()` always returns false and CTF/Control only store marker data. [IAWorld](../../icon_arena/scripts/sim/ia_world.gd) ticks modes without driving a terminal result into the controller. Match `_ended` state has no normal completion path; exiting pause reports a loss. Dummies have no input driver.

**Refactor:** Complete one bounded playable mode with explicit terminal signaling, opponent behavior, once-only settlement, and shared result presentation before generalizing mode plugins. Keep other prototype modes visibly identified until their loops exist. This is implementation groundwork for later refactors, not a proposal to treat the prototype as finished.

**Acceptance:** A normal match reaches a real win/loss, freezes relevant work, presents results, and returns exactly once without using the quit path as its only outcome.

### F20 — P2: Add help, device evidence, and contract-accurate documentation

**Evidence: Source + checked coverage limits.** The trusted TCG descriptor provides a Help scene; TD and the three 3D descriptors do not. Shared pause correctly hides missing Help. Keyboard/control hints therefore carry too much onboarding, especially for prototypes with less discoverable actions. [UITouch](../../shared/ui/touch_input.gd)'s 48-pixel floor is in canvas pixels; [project stretch](../../project.godot) uses a 1920×1080 canvas with keep-height behavior. Logical containment does not establish physical target size, safe-area handling, soft-keyboard behavior, or comfort on a dense phone.

Documentation has concrete drift: [settings documentation](../systems/settings.md) says only TCG/TD use PauseOverlay despite all five integrations; it also describes left-stick direction through built-in actions although TCG's handler deliberately excludes motion events. The [Empire page](../games/empire-icon/README.md) still recommends forest MultiMesh work that is already implemented. `IMiniGame.get_save_version()` comments imply migration dispatch, but [SaveOrchestrator](../../core/save_orchestrator.gd) restores data without inspecting envelope versions.

**Refactor:** Add descriptor-owned help and device-sensitive action prompts. Update each current owner document when the discrepancy is resolved. Extend contract CI/fixtures to 3D gameplay, render settings, modal routing, and geometry; the existing rebind check proves selected action consumption, not pad or touch completeness.

**Acceptance:** Use an actual Android build and a real controller for the complete journey: launch, choose roster, inspect, play, cancel, pause/settings, results, and return. Record device/build, physical resolution, transformed target size, safe areas, rotation, and keyboard occlusion. Keep these observations distinct from desktop/headless checks.

## Suggested sequence by game

| Game | First work | Follow-up extraction/optimization |
| --- | --- | --- |
| Icons TCG | Preserve current rules/presentation checks; fix shared Settings geometry; measure full controller journey | Promote existing generic grids/artwork/shell contracts; profile dense AI/Instant work |
| IconicElements | Battle action/navigation parity and pending-target cancellation | Trusted provider registry; measure JSON/native boundaries; retain compact snapshots and causal presentation |
| IconsTD | Controller field targeting and device-independent hotkeys | Supported effect adapter; import validation; dense/overlapping-wave and UI work budgets |
| Empire Icon | Compact contained HUD, command/camera adapters, working graphics settings, progress/roster ownership | Static thumbnail cache; measured fog/visibility and remaining linear queries; build entries for registered content |
| Icon Brawl | Complete controller/touch intent, profile/roster contracts, device help | Authored move resources and simulation-to-presentation events; keep hit arbitration and knockback local; avoid broad-phase complexity for the current two-fighter workload |
| Icon Arena | One complete match mode, aim/fire adapters, pause-timer correctness | Shared results, profile/roster contracts, supported mode registration; optimize only measured costs in the small current arena |

A practical cross-game order is: fix shared geometry and misleading settings; complete input/lifecycle contracts; establish authoritative roster/progress/mod boundaries; then optimize the measured high-cost workloads. Adopt TCG/TD standards through adapters and compatibility paths so the polished games remain the regression baseline.

## Verification performed

Environment: Linux, Godot `4.7.2.stable.arch_linux.ed1daf0bf`, headless, baseline commit above. The source tree began clean. Each existing runner check required exit zero, its completion marker, and no engine/script error or failed assertion. Both runners reported no executable-source drift.

```sh
python3 tools/run_tcg_contract_checks.py --checks mini_game_ui minigame_rebinding \
  particle_runtime_quality ui_consistency asset_picker_filters card_browser_artwork \
  iconic_elements_refresh_work iconic_elements_collection_layout \
  --timeout 90 --output /tmp/festquest-cross-mini-audit-2026-10-14

python3 tools/run_td_contract_checks.py --checks hover_work battle \
  --timeout 90 --output /tmp/festquest-cross-mini-td-audit-2026-10-14
```

| Check | Result | What it establishes here |
| --- | --- | --- |
| `mini_game_ui` | PASS | Descriptor-driven shared discovery/capabilities |
| `minigame_rebinding` | PASS | Existing Arena movement and selected Brawl action consumption |
| `particle_runtime_quality` | PASS | Working 2D quality isolation, fallback, and bounded live previews |
| `ui_consistency` | PASS | Exercised core/TD deck/shop geometry at 1024×600 and 600×900 |
| `asset_picker_filters` | PASS | Existing filters, selector geometry, and picker lifetime; not catalogue virtualization |
| `card_browser_artwork` | PASS | Exercised async artwork, cancellation/cache, and production-browser behavior |
| `iconic_elements_refresh_work` | PASS | Repeated unchanged collection detail refresh coalesces without output drift |
| `iconic_elements_collection_layout` | PASS | Exercised Elements collection geometry |
| TD `hover_work` | PASS | 500 pinned refreshes with 400 creeps avoid redundant field hit tests |
| TD `battle` | PASS | Exercised battle input, blocking overlays, results/settlement, and particle-preview integration |

Full logs/results are in the two `/tmp` evidence directories above. Layout probe source and final completed log are under `/tmp/festquest-cross-mini-layout-audit-2026-10-14/`. The supplemental probe used actual 3D menu scenes, `MiniGameSettingsPopup.open("tcg")`, and `EIHud.build()` at three SubViewport sizes with isolated XDG storage and `--no-mods`; it did not run a full Empire simulation. Initial diagnostic-only attempts were discarded after correcting early class loading and teardown order in the temporary harness. The final probe exited zero, emitted its completion marker, and had no script/engine errors. Its out-of-bounds measurements are findings, not a passing geometry gate.

No Android device, rendered screenshots, controller hardware, LAN session, export acceptance, full native rule suite, sustained thermal test, or GPU/FPS benchmark was run. Performance recommendations above are source-backed candidates, not claimed speedups. Current contract owners remain the [TCG docs](../games/icons-tcg/README.md), [TD docs](../games/icons-td/README.md), [shared UI standards](../systems/ui/themes.md), [shared mini-game contracts](../systems/shared-mini-game-ui.md), and [mod schema](../modding/mod_json_schema.md).
