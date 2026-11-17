# Shared mini-game UI contracts

Use these seams when a screen presents engine-owned state or when multiple mini-games need the same
interaction. Rules, scoring arithmetic and save ownership stay in the game or trusted ruleset.

## Resolved two-face presentation

`CoinFlipOverlay` presents an outcome; it never chooses one. Resolve the opening in the engine, keep
the semantic identity separate from translated copy, and configure exactly two faces before adding
the control to the tree.

```gdscript
var toss := CoinFlipOverlay.new()
var accepted := toss.configure({
	"result_index": 0,
	"result_id": &"seat_a",
	"result_text": tr("SEAT A GOES FIRST"),
	"faces": [
		{"id": &"seat_a", "label": "I", "accessible_name": "Seat A"},
		{"id": &"seat_b", "label": "II", "accessible_name": "Seat B"},
	],
})
if accepted:
	add_child(toss)
	await toss.finished
```

Optional request keys include `heading`, per-face `texture`, `spin_duration`, `result_duration`,
`flip_count`, `reduced_motion`, `allow_skip`, and palette colors. Cancellation emits completion once
with `shown == false`. Authoritative hosts must keep input and clocks gated until completion. LAN
hosts additionally wait for seated-client readiness; spectators and late joins never hold the match.
TCG-family callers use `CoinFlipOverlay.tcg_opening_request()`: absolute side 0 is Living and side 1
is Undead on every peer, while result text may still be localized to “you” and “opponent.”

## Score and rating history

The score stack has three independent layers:

- `ScoreHistory` normalizes legacy entries into versioned samples with stable IDs, represented
  ranges, OHLC values, deltas and opaque game details.
- `ScoreHistoryRetention` applies detailed/point/archive windows without knowing how a game scores.
- `ScoreHistoryOverlay` and `ScoreHistoryChart` render the normalized data and accept callbacks for
  game-specific prose and portraits.

```gdscript
var series := ScoreHistory.from_legacy(saved_matches, current_elo, &"elo")
var overlay := ScoreHistoryOverlay.new()
if overlay.set_series(series, {
	"title": "RATING HISTORY",
	"value_label": "Elo",
	"theme_context": &"my_game_play",
}, _describe_sample, _portrait_for_sample) == OK:
	add_child(overlay)
```

Keep the normalized schema at the UI boundary. A game may preserve its existing save shape through
an adapter, as Iconic Elements does, and place arbitrary read-only detail data under `details`.
Selection works with pointer, touch, keyboard and controller; represented ranges make compacted
rollups occupy proportional horizontal space.

The general-purpose `BarChart`, `HBarChart`, `LineChart`, `DonutChart`, `SegmentBar`,
`WindroseChart` and `ChartLegend` implementations also live in `shared/ui/charts/`. Their former
`icons_tcg/ui/charts/` paths are compatibility adapters; new consumers should use the shared paths.

## Trusted mini-game descriptors

`IMiniGame.get_ui_descriptor()` is the single data-first source for Icons Mini, CyberGIRL and shared
pause capabilities. `PluginLoader` validates, normalizes and sorts it. A minimal reviewed plugin can
return only:

```gdscript
func get_ui_descriptor() -> Dictionary:
	return {
		"display_name": "My Mini-game",
		"icon_hint": "MY",
		"dimension_tag": "2D",
		"sort_order": 60,
	}

func get_description() -> String:
	return "Current player-facing progress: %d" % current_progress()
```

A full first-party entry can also declare:

```gdscript
return {
	"display_name": "My Mini-game",
	"icon_hint": "MY",
	"dimension_tag": "3D",
	"sort_order": 60,
	"achievement_game_id": &"my_game",
	"settings_game_id": &"my",
	"mod_game_id": &"my_game",
	"pause_context_ids": [&"my_play"],
	"help_scene_path": "res://my_game/ui/help.gd",
	"credits_scene_path": "res://my_game/ui/credits.gd",
	"theme_contexts": [&"my_menu", &"my_play"],
	# A new dev context requires a reviewed DevCheats enum addition; omit it otherwise.
	"dev_game_context": DevCheats.Game.ICONS_TD,
}

func get_description() -> String:
	return get_live_description()
```

`game_id` always comes from `get_game_id()` and cannot be overridden. Missing values receive safe
defaults. The scene-path capabilities belong only to trusted executable plugins registered with
`PluginLoader`; ordinary `mod.json` content packs cannot register code or inject UI. Registration
and removal emit signals so open launchers refresh without owning a game list.

Keep structural metadata in `get_ui_descriptor()` and live progress copy in `get_description()`.
Pause capability lookup deliberately skips live copy, so opening a pause menu does not query card,
save or achievement systems.

Launchers call `PluginLoader.start_game()` with a `GameContext`. CyberGIRL uses `launch_mode =
"menu"`; a root launcher uses `"standalone"` and supplies its return scene. The plugin entry remains
the only owner of its playable scene route; `GameLayerMgr.push_layer()` selects layer-stack or
standalone navigation from the context.

## Verification examples

- `tools/verify_coin_flip_contract.tscn` checks presentation gating and RNG/event preservation.
- `tools/verify_score_history.tscn` checks normalization, retention, selection and responsive layout.
- `tools/verify_menu_standards.tscn` checks descriptor-driven launcher ordering and layout.

See [ADR 0102](../architecture/decisions/0102-authoritative-opening-presentation.md) and
[ADR 0103](../architecture/decisions/0103-mini-game-ui-descriptors.md) for the authority boundaries.

## Owned overlay scopes

TCG and Elements overlays use `shared/ui/overlay_host.gd`; see
[ADR 0198](../architecture/decisions/0198-owned-ui-overlay-scopes.md).
Register a full-viewport modal with `own(surface)` after mounting it. For an external
launcher, pass its actual lifetime owner as the third argument. Embedded editor panels
are content, not independently registered scopes. Register passive backdrops with
`own(backdrop, false)` and let the associated modal own focus. Card inspection uses
passive registration with retirement on the next modal. Keep game pause/clock decisions
in the existing match controller.

Run the `owned_ui_overlays` selector for shared scope behavior. Its synthetic Back and
mouse checks are separate from physical Android acceptance.

## Icons Mini game covers

The carousel keeps the existing selection, launch, swipe and Mods/Back routes.
Each square contains its name, live descriptor progress and game-owned achievement
count on a translucent black panel. Core progress continues to come from trusted
plugin descriptions. The reviewed Iconic Elements provider offers a read-only
`launcher_progress()` summary of its owned profile document; the launcher never
loads a season/native catalogue or repairs an account to render a cover.

Original generated cover art and prompt provenance live in
`icons_mini/assets/game_tiles/`. Existing card, mod and character assets are not
replaced. PNG originals are retained; Godot imports cap these cover textures at
512 pixels. Missing artwork on a newly registered plugin still leaves a named,
selectable tile with progress metadata.

## Primary menus, Mods and editors

First-party menus use Campaign, Quickplay, Multiplayer and Mods; IconsTD omits
Multiplayer. ProfileBar owns game exit. Empire, Arena and Brawl use the shared
informational mode screen for Campaign and LAN Multiplayer until those modes exist.
These routes create no network peer or reward entitlement. Quickplay retains the
game's playable setup and eligibility.

UnifiedMods filters through `ModLoader.get_mods_for_game(game_id)`. Its fixed utility
row keeps Dev Tools and a green Editors action above the scrolling pack list.
Editors is visible and callable only with Dev Tools enabled. The original contextual
ProfileBar owns the catalogue and editor launches, retaining roster/ruleset context.
Closing an editor returns to the catalogue, then Mods and its originating main action.
Unsaved-change guards stay in the editors. Brawl's Fighter Editor is included alongside
its Stage/Card editors; TD retains Map/Card and its actual tower Particle preview.

Standard-economy campaign rewards use `shared/progression/core_reward_policy.gd`
and `core_campaign_rewards.gd`. Game adapters own qualification, durable plans and
receipt cursors. `shared/ui/reel_timing.gd` contains only cadence, shared with
Elements; it never chooses or awards loot. See
[ADR 0206](../architecture/decisions/0206-shared-mini-game-menus-and-rewards.md).

## Opt-in action-game menu geometry

Arena uses `shared/ui/mini_game_menu_shell.gd` for a bounded content column,
scroll-owned body and persistent action row below ProfileBar clearance. Hosts
supply controls and retain navigation, eligibility, stable selection identities
and match ownership. MenuActionButton/MenuStyle and UITextStandard remain the
style/text owners. Title menus also use its bounded geometry; game-specific setup screens remain opt-in. See [ADR 0204](../architecture/decisions/0204-arena-quickplay-foundation.md).
