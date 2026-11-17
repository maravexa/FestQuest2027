# Decks, editors, and history

Authored deck lists use [`DeckDefinition`](../../../shared/types/deck_definition.gd), which stores card IDs rather than mutable match instances. `CardDatabase` resolves those IDs; [`DeckMgr`](../../../autoloads/06_deck_mgr.gd) owns saved player decks, active choices, name migration, and portrait preferences. Collection ownership belongs to `CardCollectionMgr`, not to the match engine.

## Validation and authoring boundaries

`DeckDefinition.validate(mode, card_db)` checks size, valid IDs, guild count, rarity copy caps, and Icon uniqueness. `is_legal(min, max)` only checks size. Neither function proves ownership or a prescribed creature/Gear/Special ratio, and `TCGMatchManager.setup_match()` does not enforce full deck validation. Tutorial and test decks deliberately use this flexibility.

| Mode | Size | Guild limit | Copy multiplier |
| --- | --- | --- | --- |
| Standard | 40 | 1 | 1 |
| XL | 80 | 6 | 2 |
| Rainbow | 40 or 80 | 6 | 1 or 2 by size |
| Test | 10 | 6 | 1 |

These values come from [`TCGConstants.DECK_RULES`](../../../autoloads/constants/tcg_constants.gd). In [`CoreEnums`](../../../autoloads/constants/core_enums.gd), the base Common/Odd/Rare/Exotic caps are 5/3/1/1 for non-Minions and 10/10/1/1 for Minions. Icons are additionally limited to one copy per Standard component, or two in XL. A shipped archetype's composition is content data, not a universal legality rule.

[`DeckBuilderController`](../../../icons_tcg/scripts/deck_builder_controller.gd) hosts several workflows with different authority:

- **Deck Builder / DeckXL:** edit the player's lists using the owned collection; persist through `DeckMgr`. Standard and XL lists and active selections are separate.
- **Shop:** buy, sell, and individual Exotic unlocks commit currency with the collection or stats entitlement through the recoverable profile journal, respecting season and tier visibility. Runtime state and signals publish only after commit. Viewing a resource in an authoring tool does not unlock it. Prices and the existing sale policy are unchanged; see [ADR 0070](../../architecture/decisions/0070-recoverable-core-shop-transactions.md).
- **Deck Editor:** developer tooling over shipped `.tres` lists and the full authored catalogue. Generated S25 lists have a separate protected workflow; follow the editor's rejection message and simulator tooling instead of overwriting generated output.
- **Card Editor:** [`CardEditorController`](../../../icons_tcg/scripts/card_editor_controller.gd) edits authored fields and custom-card JSON. Each ability can independently choose a shared particle preset for its travel tracer, another for its target impact, and a registered hit sound; empty values retain the owning game's automatic presentation, while **None** explicitly suppresses that layer. Iconic Elements places its tuning form in the wide center panel and its card preview on the right, with live particle-profile squares opening an animated grid; automatic tracers use the card's matching quanta beam. Save-to-core is gated by build/editor capability; player custom cards/mods use their own persistence path. Public formats belong to the [mod schema](../../modding/mod_json_schema.md). See [ADR 0068](../../architecture/decisions/0068-authored-ability-presentation.md) and [ADR 0069](../../architecture/decisions/0069-live-particle-profiles-and-quanta-beams.md).
- **Particle Editor:** the shared Dev Settings tool previews reusable particle presets alone or over a production field-card rendering. Its centered preview canvas can be dragged to pan the card/backdrop and emitter together; preview and tuning each own half of the split editor. Preset selection loads immediately, inline Edit changes the display name, and dirty work is guarded before another preset, New or Close replaces it. Authors can choose rectangle, circle, point or ring emission; nine procedural textures; straight, curved, imploding or orbital motion; lifetime scale profiles; and dedicated tunable electricity composites for scatter, spell-ball and coherent bolt effects. The shipped catalogue covers every Icons TCG and Iconic Elements element plus common explosions, smoke, impacts, auras, teleports, buffs, debuffs and weather. A context-specific quick palette uses Icons TCG faction colors or Iconic Elements quanta orbs, with a core-authorable default-color mapping and a separate full-width Rainbow action. Icons TCG saves project resources to core when the build permits; Iconic Elements supplies its field tile and saves future context-local mod overrides. The preset browser loads both and a matching mod ID shadows its shipped default. See [ADR 0058](../../architecture/decisions/0058-shared-particle-presets-and-editor.md), [ADR 0060](../../architecture/decisions/0060-particle-editor-authoring-workflow.md), [ADR 0061](../../architecture/decisions/0061-contextual-particle-color-mappings.md), [ADR 0064](../../architecture/decisions/0064-particle-shape-and-motion-templates.md), [ADR 0065](../../architecture/decisions/0065-composite-lightning-particle-presets.md), [ADR 0066](../../architecture/decisions/0066-performant-electricity-composites.md), and [ADR 0067](../../architecture/decisions/0067-comprehensive-element-particle-catalogue.md).

The Particle Editor's equal-width split applies to wide windows. Below 1100 logical
pixels it stacks the preview above a scroll-owned form; below 700 it also stacks
the header. Preview height adapts to available height so the tuning form remains
usable at 1024×600. Preview controls wrap, and New/Save/Close stay visible.

The profile-bar developer screen pages left from **DEV CONSOLE** to **EDITORS**. That page lists the
top-level editors available to the current mini-game and enabled mod context, while retaining every
existing title-menu, pause-menu, and editor-to-editor shortcut. Resource-stripped tools are omitted;
live-match object inspectors remain in their owning match workflow. See [ADR 0063](../../architecture/decisions/0063-contextual-editor-catalog.md).

The core **Faction Editor** shares the Iconic Elements gradient/sigil controls and stores
profile-local overrides in `tcg_factions.json`. All twenty factions start with CC0 PNG
placeholder sigils and their existing faction palettes. Catalogue filters, card-detail
footers and the card editor's faction selector resolve through the core orb provider.
See [ADR 0105](../../architecture/decisions/0105-core-tcg-faction-orbs.md).

Mini-games can supply an optional named roster library through `ProfileBar.configure_roster`. [`roster_deck_workflow.gd`](../../../icons_tcg/scripts/editor/roster_deck_workflow.gd) then uses the same saved-deck picker and portrait header with that game's limits and persistence. IconsTD uses this for four Icons plus four Specials; its decks and portrait preferences stay separate from TCG Standard/XL decks, including same-named records. Existing flat-roster callers retain their callback-based save flow. See [ADR 0017](../../architecture/decisions/0017-named-mini-game-decks.md).

`DeckMgr` migrates shipped names, handles collisions with numbered suffixes, and preserves active selection. Shared deck picker/header widgets consume its portrait preferences. A portrait choice saves independently of pending composition changes, with distinct Standard/XL preferences; [ADR 0009](../../architecture/decisions/0009-live-deck-portrait-preferences.md) owns that durable contract. Developer-seeded lists retain provenance and can be hidden when developer tools are disabled without deleting the record or awarding unlocks.

[`card_save_workflow.gd`](../../../icons_tcg/scripts/editor/card_save_workflow.gd) prepares detached core resources and persists custom-card packs; malformed existing packs are rejected before replacement. [`deck_save_workflow.gd`](../../../icons_tcg/scripts/editor/deck_save_workflow.gd) owns builder save blockers, deck construction and core-deck persistence. Controllers retain forms, selections and user feedback. These helpers do not replace `DeckDefinition` legality or the profile managers.

[`player_deck_editing_session.gd`](../../../icons_tcg/scripts/editor/player_deck_editing_session.gd) owns the detached player draft, Standard/XL format, dirty/loaded identity, mutation and combine operations, validation/build delegation, and format-specific `DeckMgr` save routing. Roster persistence and shipped-resource authoring retain their separate workflows. Portrait actions still persist immediately; this session does not turn them into deferred draft edits. `deck_edit_session` checks this ownership boundary without writing player saves.

When Iconic Elements is enabled, the TCG profile bar routes Deck/Shop to its
EtG collection adapter. Both hosts instantiate the shared
[`DeckShopShell`](../../../icons_tcg/ui/deck_shop_shell.gd): collapsible
filters at left, the virtualized `CardBrowserController` inventory in
the middle, and the deck grid or card detail/Buy/Sell area at right. Optional
browser tile and copy-count callbacks supply mod presentation and ownership;
core defaults retain their presentation and ownership rules. Artwork scheduling/cache and tile
cleanup belong to core; adapters provide metadata and source references. Inactive deck/editor
panes mount on first use. [The browser adapter contract](presentation-and-input.md) defines the
shared loading and release lifecycle. Original cards remain outside `CardDatabase`; player
30–60-card lists, ownership, mark and portrait choices live in per-profile
`iconic_elements_collection.json`. First entry uses the shared profile creator’s
starter-menu layout to choose one Original starter without creating another core
profile. Confirmation grants its cards once; existing mod collections remain
intact. Core Standard/XL saves stay separate. See
[the mod workflow](../../../mods/iconic_elements/README.md#deck-shop-and-developer-tools)
and [ADR 0034](../../architecture/decisions/0034-iconic-elements-onboarding-and-readable-previews.md).

Core TCG and Icons TD opt their inventory catalogue into the shell's responsive allocation:
cards retain their authored ratio and shed columns at the 1024×600 and narrow floors. This applies
only to the inventory/shop catalogue. Standard and XL deck panes retain their exact four-column
docked and eight-column expanded layouts, including Icons TD's roster form.

Compact titled filter groups use
[`FilterChipLayout`](../../../shared/ui/filter_chip_layout.gd) for their grid, touch target and
active/tinted chrome. Filter IDs and callbacks remain owned by each catalogue. The browser's public
filter-construction methods are compatibility wrappers; detached catalogues should use the shared
component directly rather than depending on browser internals.

Detached catalogues may supply a `CardPresentationModel` provider. The Elements Bazaar uses its
already-redacted native dictionary for the detail panel and scaled catalogue tile without creating
a gameplay card instance. Browser filtering and selection retain stable definition identities;
hand, floating-preview, reward and editor display surfaces also bind this model directly. Legacy
shared APIs that require a `CardDefinition`, plus non-display collection conversion, remain on the
compatibility bridge during incremental migration.
See [ADR 0071](../../architecture/decisions/0071-public-card-presentation.md) and
[ADR 0075](../../architecture/decisions/0075-display-only-card-model-migration.md).

The Elements Shop opens on a **BUY** tab grouped to one tile per offered card identity. Its **SELL**
tab shows the owned inventory ungrouped, so every physical copy is visible; copies reserved by saved
decks may be sold after a confirmation warning. Affected lists remain saved and move to the
**INCOMPLETE DECKS** picker group until their missing copies are reacquired. Structurally legal target
lists can be saved before every card is owned, and the editor reports their missing-copy total and
shopping summary. Deck inventory and the current deck also stay ungrouped so every owned or included
copy is visible. Inventory views can filter to upgraded cards.
With Dev Tools enabled, its green **ALL CARDS** filter exposes the complete Original catalogue for
inspection while unavailable identities retain disabled purchase actions and their normal economy rules.
Touch users create, choose and rename saved decks through explicit Controls-page actions; naming uses
the shared text prompt and selecting a saved deck loads that record for editing.
Its card gear opens a full menu on the shared Shop shell rather than a popup. That menu links to the
profile-local Faction Editor for per-element orb and Mark colors, gradient direction, uploaded sigils,
selectable gradient stops (Primary and Alt by default), sigil tint/scale, and global plus per-element
fallback toggles.

The Faction Editor binds its draft and file-picker callbacks to the profile that opened it. A profile
switch makes that editor stale: saving or importing a sigil is rejected until the editor is reopened,
so an old draft cannot create files or replace theme settings in the newly active profile. Successful
theme saves use the shared atomic profile JSON writer and publish the cached theme only after commit.

## Shared achievements

The profile lists Core and game-owned milestones while retaining stable unlock and avatar IDs.
See the [achievement contract](../../systems/achievements.md) for eligibility, earned Doubloons,
art provenance and persistence boundaries.

## Profile and save scope

[`ProfileMgr`](../../../autoloads/profile_manager.gd) supplies per-profile paths and reloads dependent managers on profile changes. Decks persist as profile `decks.json`; collection, currency, stats, and custom cards have separate owners. Save-slot serialization is not the only persistence mechanism. `DeckMgr._save_to_disk()` writes a temporary JSON document and atomically replaces that single profile file. This does not provide a transaction across managers or a power-loss durability guarantee. Backup/restore uses [`ProfileArchive`](../../../shared/util/profile_archive.gd); review its inclusion rules before promising a complete backup.

Standard/XL player drafts are bound to the profile that opened them and are discarded when the
active profile changes. Composition, format, and name-field edits mark the session dirty. The
format-specific `DeckMgr` save APIs return an `Error`; a failed atomic replacement restores the
previous in-memory deck/active selection, emits no success signal, and leaves the draft dirty so
the UI cannot report a false save. Portrait preferences remain independent immediate writes with
their existing rollback-on-failure behavior.

Core Shop exchanges are the narrow exception to those independent writes:
[`ShopTransactionService`](../../../icons_tcg/scripts/shop_transaction_service.gd)
coordinates `currency.json` with `collection.json` or `stats.json` under the shared
profile journal. Each request is bound to the active profile, retries preserve the
same identity, and a committed after-image is published before balance observers are
notified. This contract does not make unrelated collection grants, rewards, cheats,
or deck saves transactional. See [ADR 0070](../../architecture/decisions/0070-recoverable-core-shop-transactions.md).

Deleting the selected profile adopts the most recently used remaining profile and
reloads its managers before announcing the switch. Markers retain the readable
`last_played` timestamp and add `last_played_usec` to order selections within one
second; older markers fall back to their existing timestamp. Deleting the final
profile opens the shared creator, and creating or selecting a profile clears
first-run prompts from all live bars. Profile listeners that dismiss whole screen
trees defer dismissal until signal dispatch completes, so other shared controls
can finish refreshing. `profile_lifecycle` checks these transitions with the real
Iconic Elements campaign, collection and profile manager in disposable storage.

Season gating narrows what menus expose at read boundaries; it must not delete owned IDs or rewrite saved decks simply because a narrower build/profile cannot display all content. Unknown IDs remain a validation concern, not permission to silently substitute cards.

`IconsSaveManager` owns current jukebox preferences and delegates old save-slot history/sandbox fields to [`legacy_plugin_state.gd`](../../../icons_tcg/scripts/persistence/legacy_plugin_state.gd). Compatibility methods and payload keys remain loadable, but they do not record into or restore the active profile's `MatchHistoryMgr` history.

Saved match, tournament and pending reward recovery is offered within existing play
flows. Recovery state does not add top-level menu buttons. Pending rewards must
finish before a new match can replace them; unreadable saves are preserved and
block replacement. See [ADR 0189](../../architecture/decisions/0189-inventory-upgrade-validation-and-menu-entrypoints.md).

## Match history and replay

[`MatchReplayRecorder`](../../../icons_tcg/scripts/match/match_replay_recorder.gd) records spectator-perspective snapshots, rendered log lines, and structured combat events. Its version-1 record is `{header, log, events, snapshots}`; the header includes build/version/result and timing. Replay IDs come from a private map rather than mutating LAN IDs. Playback renders snapshots and is not engine resimulation or a resumable match save.

[`MatchHistoryMgr`](../../../autoloads/match_history_manager.gd) stores an index in `match_history.json` and gzip replay blobs in `match_history/`. It retains at most **40** records, deleting the oldest overflow records and their blobs. AI history rows show the opponent portrait card’s name above its deck name; LAN rows retain the human player name. New matches snapshot the selected bounty portrait, and old duplicate name/deck captions resolve through their saved portrait or deck without rewriting the record. The profile UI currently displays the newest five; that display limit is separate from retention. Missing/undecodable replay blobs can leave an entry without playable replay data.

`CardBattleController._save_match_history()` skips viewer mode, tutorials without a recorder, and matches touched by sandbox. History is excluded from save-slot rollback and from `.iconsprofile` export, including both index and replay directory. Cross-version replay fidelity depends on snapshot consumers and available card definitions/assets; a stored build label is not a compatibility guarantee.

Match history binds a finished record to the profile that started the match. Deferred finalization
after a profile switch is rejected rather than written into the newly active profile. Index commits
use the shared atomic JSON writer; a failed commit restores the in-memory list, removes only the new
unreferenced replay blob, emits no history-changed signal, and postpones retention deletion. An
unreadable or partially malformed index is preserved and blocks new records until a later reload
can read repaired data. A caller-triggered retry reuses the first finalized record; it does not
re-finalize the recorder or mix later events into frozen snapshots. There is no automatic retry loop.
Matches and faction editors opened without a profile owner cannot later save into a new profile.
Replay compression may still fail independently; in that case a successfully committed summary row
is retained with `has_replay = false`, matching the existing summary-only behavior.

Card display snapshots use [`card_view_codec.gd`](../../../icons_tcg/scripts/presentation/card_view_codec.gd) through `TCGCardInstance.to_net_view/from_net_view`. Decoding uses host-computed values without applying equipment bonuses again, defaults omitted additive fields, and rejects unknown base card IDs. Snapshot builders still own seat perspective and hidden-hand filtering.

The deck migration/selection/portrait and replay probes linked from [verification](verification.md) cover specific workflows. Complete save recovery, custom-mod round trips, and old-release replay compatibility require separate fixtures.

Iconic Elements uses isolated Electrum, original rarity-based Bazaar eligibility and seven-quest progression. Base/upgraded copies share the six-copy player limit; generated tokens are unavailable for player decks. Legacy invalid decks remain editable. The mod editor imports/exports wiki deck codes and upgrades individual owned copies after quest completion. [The mod README](../../../mods/iconic_elements/README.md) owns exact policy and [the currency API](../../modding/mod_json_schema.md) owns registration, custom symbols and persistence.

## Elements deck configuration

Click anywhere on the scrollable deck header to configure the deck. Its unified popup contains the existing save/rename/new/import controls, saved decks, mark choices and portraits. The picture fills the left side; the selected mark colors the header gradient. The separate Controls tab is removed. Inventory sorts by quanta without changing ownership counts or physical-copy grouping. Click the profile currency widget to open the tracker on Currency; Back returns to the same menu.

Original IconsTCG abilities additionally expose an Auto/Splash/Sweep/Fan damage footprint, radius, Sweep additional-cell distance and decay, and odd Fan width. JSON imports clamp ranges and normalize even Fan widths downward to the nearest odd width. Auto retains existing authored behavior. These fields do not change delivery type or IconicElements rules.


Player deck edits stay in memory until an explicit save, exit or application background.
Legal lists save through the existing deck manager. Unfinished lists survive in profile-local
`tcg_deck_draft.json` / `iconic_elements_deck_draft.json` records without replacing a playable deck.
Reopening restores that draft; an explicit successful save clears it. Core resource authoring
remains explicit. See [ADR 0152](../../architecture/decisions/0152-android-save-boundaries.md).

## Named S25 identity and persistence

The [named balance decks](balance-playtest.md) retain resource paths, card IDs,
leader portraits and explicit difficulty while using flavorful tier-prefixed titles.
Standard/XL profile JSON optionally stores `campaign_difficulty` (integral zero–four);
missing/invalid metadata uses zero/name fallback. Integral JSON floats are accepted.
Player editing preserves loaded difficulty even when the title changes. Legacy
name migration is limited to the three known Mage-pillar aliases/canonical names;
it does not remove arbitrary user tier prefixes. Existing player decks are retained.
