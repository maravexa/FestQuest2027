# Iconic Elements reuse and adapter audit

All six identified refactor recommendations have been implemented. The review
covered integration boundaries, redundant presentation code, native adapter costs
and persistence contracts. It does not conclude that the pinned upstream engine
is poor quality: source reputation is not evidence. Current contracts remain in
the [mod README](README.md) and [TCG documentation](../../docs/games/icons-tcg/README.md).

## Coverage and retained boundaries

| Area | Current implementation and assessment |
| --- | --- |
| Native rules, AI and generation | `native/src/backend.rs` delegates to pinned Original Rust rules. `scripts/backend.gd` requests compact snapshots; `match.gd` normalizes state and filters private views. Core TCG combat/AI is not interchangeable with Original legality and RNG. |
| Catalogue and artwork | Catalogue/customization/art adapters preserve Original IDs independently of donor art and detached core presentation resources. Donor indexing retains existing selection order and name precedence. |
| Campaign and navigation | `menu.gd` uses shared bounty posters, profile bar, help and preview. Quickplay extends `GuildSelectController`; starter selection extends `ProfileCreatorOverlay`. |
| Deck, Shop and library | `collection_view.gd` uses `DeckShopShell`, virtualized `CardBrowserController`, `HandCard`, shared deck pickers and popups. Campaign CARD LIBRARY uses this same view; the legacy editor path delegates to it. |
| Editing | Card settings use the shared editor shell. The art picker uses `AssetPickerGrid` with pinned filters and its bounded thumbnail scheduler; callbacks guard picker and cell lifetimes. |
| Match presentation | The mod retains its Original square/vertical geometry and reconciles controls by public identity. Log, identities, timers, card flashes, animation timing and tracers use shared components. Quanta reuse shared symbol assets. |
| Detail and card adapters | The mod extends `HandCard`, `CardDetailCreaturePanel` and shared preview controls. Public stat/section APIs and the preview factory replace the identified parent-layout manipulation and panel replacement. |
| LAN | Shared session/lobby services handle transport and roles. Mod bridges retain Original legality, private views and bounded event validation. Clock corrections remain separate small packets. Native observations are filtered before public logs or LAN presentation. |
| Economy and persistence | Original inventory/decks remain separate from core cards. Shared currency, postgame/reels and the profile JSON transaction journal coordinate purchases, sales, fees, rewards and achievements. |
| Packaging and evidence | Native build/vendor verification, import tooling, export plugin and focused native/Godot/network checks retain distinct responsibilities. Rules-specific fixtures are not redundant UI implementations. |

## Resolved findings

1. **Board reconstruction replaced by retained controls.** Fixed sections,
   identities, resource displays, support scrolls and hands persist. Field/hand
   cards reconcile by public UID; concealed hands use positions without exposing
   identity. Only removed cards lose their controls. Updates clear stale hidden
   data and preserve focus, hover and scrolling. Shared flash/tracer lifecycles
   handle public events and retain prior endpoints when a target dies. See
   [ADR 0044](../../docs/architecture/decisions/0044-iconic-elements-retained-board.md).

2. **AI turns yield between actions.** Campaign schedules individual native steps
   through the shared pacing seam and Elements' three-speed timing. Every action yields a frame; each
   continuation verifies its generation, match, view and profile, and local AI
   waits while the pause/settings overlay is open. Native rules
   and authoritative clocks remain independent of speed. One native search still
   runs synchronously; whole-turn batching is removed. See
   [ADR 0045](../../docs/architecture/decisions/0045-shared-mod-presentation-apis.md).

3. **Native snapshots avoid unnecessary presentation work.** Godot requests deck
   UID/code entries instead of complete deck-card presentations. Live fields and
   the complete default API remain available. Candidate targets are collected
   once from live zones in UID order; native targeting remains authoritative.
   Proven read-only requests avoid rollback clones; mutations retain recovery.
   Rules text is computed once for its two compatibility fields. Authoritative
   death/ability observations use a separate channel, preserving existing effect
   IDs/order, hashes and RNG. See
   [ADR 0043](../../docs/architecture/decisions/0043-iconic-elements-native-observations.md).

4. **Identified shared-UI seams have public APIs.** Results expose reward source
   configuration, summary rows and empty-spoils messaging. Card details expose
   named stat controls and section proportions. Asset pickers construct scrolling
   grids with pinned filters. Preview construction uses a detail-panel factory
   instead of constructing and replacing unused panels. Core defaults remain.
   These changes address the identified coupling without claiming every protected
   subclass control has been eliminated. See ADRs
   [0040](../../docs/architecture/decisions/0040-card-preview-detail-factory.md) and
   [0045](../../docs/architecture/decisions/0045-shared-mod-presentation-apis.md).

5. **Economy writes recover as transactions.** The shared profile JSON journal
   records before/after images and currency transaction identities. Purchases,
   sales and reward/achievement settlement replay idempotently; interrupted fee
   commits restore a refund image. Services recover before access and reject
   malformed/conflicting state. Customization edits reload disk state before
   merging, preserving other editors' changes. Fixed challenge fees/payouts are
   documented in [ADR 0041](../../docs/architecture/decisions/0041-iconic-elements-fixed-challenge-economy.md);
   journal ownership and limits are in
   [ADR 0042](../../docs/architecture/decisions/0042-profile-economy-transactions.md).

6. **Dormant code classified and redundant paths retired.** `card_editor.gd`
   is a compatibility shim for the active shared collection browser. Unreachable
   campaign loadout construction and dependent state were removed. `hand_area.gd`
   is explicitly dormant; `hand_card.gd` remains active in the shared browser.
   Converted catalogue/editor paths, saved mapping formats and card identities
   remain intentionally preserved for the documented future mode.

## Additional requested fixes

Campaign rewards use shared doubloon circles with gold amounts, unchanged FREE
labels, white SPINS, green HP and light-gray separators. Deferred poster sizing
uses weak references to tolerate rapid menu replacement. Profile lifecycle and
mod-context routing fixes, active-profile deletion fallback, and mod-defined
achievement tabs have their own shared-system checks.

## Verification and measured results

The final stable-tree run passed all 20 selected suites without engine errors:
`mod_presentation_api`, `profile_lifecycle`, `mod_achievements`,
`iconic_elements_catalogue`, `iconic_elements`, `iconic_elements_editing`,
`iconic_elements_interactions`, `iconic_elements_collection`,
`iconic_elements_flow`, `iconic_elements_rewards`, `iconic_elements_ui`,
`iconic_elements_privacy`, `iconic_elements_symbols`,
`iconic_elements_onboarding`, `illustrated_log`, `presentation`, `menu_layout`,
`menu_standards`, `tournament` and `docs`. The isolated runner recorded matching
source hashes before/after. All 947 scanned GDScripts passed the parser check;
the working-tree whitespace check was clean. Additional ENet `ui_flow` and
`disconnect` scenarios passed.

The separate core stance lesson now teaches the current flat Defense shield
bonus. Its Royal Guard demonstration checks shield 0 in Attack, 2 immediately
on returning to Defense, and 2 after upkeep. The focused `tutorial`, `lessons`,
`bars` and `docs` suites all passed after updating the lesson, caption and
assertion; combat mechanics were not changed.

- Native validation passed 24 Original integration fixtures, one adapter unit
  fixture and 31 upstream tests. The adapter fixture compares cached targets
  with an independent native UID scan and verifies positive-damage activation
  metadata.
- All 65 usable imported decks completed 130 deterministic terminal duels with
  effects enabled/disabled, covering 294 played codes. Action/hash equality held;
  focused observation fixtures also compare subsequent RNG. Death tests separate
  damage, poison and attacks from bounce, transformation, cloning and predeath
  vetoes.
- Vendor verification passed 37 pinned files and seven reviewed patches. The
  Linux x86_64 extension was rebuilt and its Godot smoke check passed; other
  platform libraries were not rebuilt or exercised.
- Godot privacy passed 71 assertions, including native Devour source attribution,
  paid/free ability element choice, hidden identity redaction and malformed LAN
  rejection. Actual ENet `events`, `ability_events` and `custom_cards` passed,
  including repeated-snapshot event identity.
- Board checks retained 1,078 controls across 20 dense-board refreshes. The 470
  UI and 34 interaction checks passed, with rendered captures at 1280×720 and
  1600×900. Campaign tables were separately inspected at 1920×1080.
- Transaction recovery passed separate-process restart fixtures at all twelve
  replacement boundaries across purchases, sales, rewards/achievements and fees.

The reproducible `benchmark_snapshots` example compared complete and compact
responses for the same seeded AI4 state after 35 actions. Across 1,000 calls per
mode, serialized size fell from 72,941 to 12,223 bytes; local snapshot-plus-JSON
encoding time averaged 1,324.6 versus 213.6 microseconds. Both returned hash
312722118. This compares API modes on this host, not end-to-end frame rates or
cross-platform speed. Artwork indexing and retained controls also remove repeated
work, but no global gameplay performance claim follows.

These checks do not certify every skill, export target or LAN sequence. Recovery
covers process interruption at the exercised boundaries; simultaneous processes
sharing a profile, power-loss durability and filesystem damage remain outside the
transaction guarantee. A single native AI search can still take a frame's time;
threading was not required to fix the synchronous whole-turn loop.
