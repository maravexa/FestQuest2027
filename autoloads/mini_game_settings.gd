## MiniGameSettings — per-mini-game registry and persistence for the controls (key rebinds)
## and video options edited from MiniGameSettingsPopup. Audio is global and owned by AudioMgr.
##
## The unifying rule is ISOLATION: every setting is scoped to a single mini-game (identified by
## its short id — "tcg", "td", "empire", "arena", "brawl"), and changing one game's binding or
## graphics option never touches another's. That isolation holds on three layers:
##   1. State is stored per game (a separate _bindings/_video bucket and a separate save file).
##   2. Rebind conflict resolution (action_using / displacement) only looks within one game.
##   3. The InputMap actions a game's controls map to are namespaced to that game (e.g.
##      "arena_move_forward", "brawl_attack_weak"), so no two games share an action — the empire
##      abilities reuse the pre-existing real "ei_ability_1..8" actions, which only empire reads.
##
## Mirrors the shape of the overworld's KeybindManager + VideoSettings (a const-driven registry,
## seeded from defaults, overlaid with per-user overrides, persisted on every change, signalled to
## any open panel) — but every public call takes a `game` id so one manager serves all mini-games.
##
## CONTROLS are real InputMap actions: this manager seeds them into InputMap on startup and rewrites
## them on rebind, so a mini-game can read its bindings with Input.is_action_pressed(&"<action>")
## the moment it adopts them. The empire abilities are already consumed by EIMatchController; the
## Icons TD, Icon Arena, Icon Brawl and the TCG consume these namespaced actions directly. A row is
## added only when the game implements the corresponding action; the UI never advertises a no-op bind.
##
## VIDEO settings are plain per-game values (enum index or bool) with a typed read API; each game's
## renderer pulls the value it cares about through video_value() / the `video_changed` signal.
##
## Persisted to:  user://settings/minigame/<game>.json  → { "controls": {...}, "video": {...} }
extends Node

## Emitted when a control binding changes (rebind, reset, or reset-all) so an open Controls tab can
## refresh the affected row(s). An empty `action` (&"") means "every row in that game changed".
signal controls_changed(game: StringName, action: StringName)

## Emitted when a video setting changes. An empty `key` (&"") means "every row in that game changed".
signal video_changed(game: StringName, key: StringName)

const SETTINGS_DIR: String = "user://settings/minigame/"

## Keycode sentinel meaning "no key bound" (Godot's KEY_NONE is 0).
const UNBOUND: int = 0

## Sentinel meaning "this control declares no fixed gamepad button". Not a JoyButton value.
const NO_JOY: int = -1

## Display names for the JoyButton constants a control may declare, in the Xbox-style lettering
## Godot's own JoyButton constants are named after. Only buttons CONTROLS can carry need an entry:
## an unmapped value renders as no hint at all rather than as a raw integer, so adding a `joy` the
## table below doesn't know about degrades to silence instead of showing the player "Pad 11".
const JOY_BUTTON_LABELS: Dictionary = {
	JOY_BUTTON_A: "A",
	JOY_BUTTON_B: "B",
	JOY_BUTTON_X: "X",
	JOY_BUTTON_Y: "Y",
	JOY_BUTTON_BACK: "Back",
	JOY_BUTTON_GUIDE: "Guide",
	JOY_BUTTON_START: "Start",
	JOY_BUTTON_LEFT_STICK: "L3",
	JOY_BUTTON_RIGHT_STICK: "R3",
	JOY_BUTTON_LEFT_SHOULDER: "LB",
	JOY_BUTTON_RIGHT_SHOULDER: "RB",
	JOY_BUTTON_DPAD_UP: "D-Pad Up",
	JOY_BUTTON_DPAD_DOWN: "D-Pad Down",
	JOY_BUTTON_DPAD_LEFT: "D-Pad Left",
	JOY_BUTTON_DPAD_RIGHT: "D-Pad Right",
}

## Trusted alternate rulesets that own settings but are not standalone IMiniGame plugins. Ordinary
## games are discovered from PluginLoader descriptors and therefore have no duplicate name table.
const EXTRA_SETTINGS_GAMES: Array[Dictionary] = [
	{"id": &"iconic_elements", "name": "Iconic Elements", "sort_order": 25},
]

## Per-game rebindable controls, in display order. Each entry is a real InputMap action namespaced
## to its game (empire reuses the pre-existing "ei_ability_*" actions). `default` is the keycode the
## action ships with; `category` groups the rows in the Controls tab.
const CONTROLS: Dictionary = {
	# Labels and action ids describe what CardBattleController._input actually does with each key
	# today (hand panel toggle, combat-log expand, end phase) — they used to read "End Turn" /
	# "Inspect Card" / "Confirm Selection", which named three behaviours the TCG has never had.
	# `joy` or signed `joy_axis` declare controller defaults; overrides are independent of keys.
	&"tcg": [
		# Select is the battle's confirm: it picks the hand card under the gold selector, locks that
		# card into the square the selector is on, and — in freeform — opens a square's details.
		# It took SPACE over from the old "Show / Hide Hand" toggle, which the ↑/↓ arrows now do
		# directly (BattleKeyboardNav): a dedicated hand-toggle key alongside them was a third way to
		# do the same thing, and it was sitting on the key confirm needed.
		{"action": &"tcg_select",             "label": "Select / Confirm",   "category": "Battle", "default": KEY_SPACE, "joy": JOY_BUTTON_A},
		# Freeform unpins the arrows from the hand and the current target set so the cursor can read
		# any square on the board. L3 on a pad — a "free look" binding by convention, and clear of the
		# face buttons confirm and cancel use.
		{"action": &"tcg_freeform",           "label": "Freeform Navigation","category": "Battle", "default": KEY_F,     "joy": JOY_BUTTON_LEFT_STICK},
		# Stance is the board's OTHER verb, and until this row existed it had no keyboard or pad path
		# at all: flipping a creature between ATTACK and DEFENSE was reachable only by right-click
		# (or a touch long-press), which left the whole DEFEND / PICKPOCKET counterplay cycle
		# unplayable for anyone not on a mouse. X is the free face button — A confirms, Y expands the
		# log, B is the global ui_cancel.
		{"action": &"tcg_stance",             "label": "Toggle Stance",      "category": "Battle", "default": KEY_R,     "joy": JOY_BUTTON_X},
		{"action": &"tcg_toggle_combat_log",  "label": "Expand Combat Log",  "category": "Battle", "default": KEY_TAB,   "joy": JOY_BUTTON_Y},
		{"action": &"tcg_end_phase",          "label": "End Phase",          "category": "Battle", "default": KEY_ENTER, "joy": JOY_BUTTON_START},
		# Deck Builder rows. Both were keyboard-only behaviours that a controller could not perform at
		# all, so each carries a `joy` default; the two screens never coexist, so sharing TAB / Y with
		# the battle's combat-log row above is not a live conflict (only one of the two controllers is
		# ever in the tree to read them).
		#
		# Swap Grids moved off a raw `event is InputEventKey` test onto a real action. That test was
		# the reason a pad could not move the cursor into the deck grid — and since removing a copy is
		# done by activating a card IN the deck grid, a controller could not remove a card from a deck
		# at all.
		{"action": &"tcg_deck_swap_grid",     "label": "Swap Catalogue / Deck", "category": "Deck Builder", "default": KEY_TAB, "joy": JOY_BUTTON_Y},
		# Focus Toolbar hands the screen to Godot's own focus walk. The grid cursor consumes the arrows
		# and ENTER, so without a way to switch panes the Save button, the deck-name field, the
		# FILTERS / CONTROLS chips, the filter checkboxes and the Shop tab's skin scroller were
		# unreachable by keyboard or pad. ui_cancel (Esc / pad B) returns to the grid.
		{"action": &"tcg_deck_focus_chrome",  "label": "Focus Toolbar",         "category": "Deck Builder", "default": KEY_Q,   "joy": JOY_BUTTON_X},
	],
	&"td": [
		{"action": &"td_start_wave", "label": "Start Wave", "category": "Gameplay", "default": KEY_SPACE, "joy": JOY_BUTTON_BACK},
		{"action": &"td_special_1", "label": "Special 1", "category": "Gameplay", "default": KEY_1},
		{"action": &"td_special_2", "label": "Special 2", "category": "Gameplay", "default": KEY_2},
		{"action": &"td_special_3", "label": "Special 3", "category": "Gameplay", "default": KEY_3},
		{"action": &"td_special_4", "label": "Special 4", "category": "Gameplay", "default": KEY_4},
		{"action": &"td_select", "label": "Place / Target / Select", "category": "Gameplay", "default": KEY_ENTER, "joy": JOY_BUTTON_A},
		{"action": &"td_cancel", "label": "Cancel Selection", "category": "Gameplay", "default": KEY_ESCAPE, "joy": JOY_BUTTON_B},
		{"action": &"td_inspect", "label": "Inspect", "category": "Gameplay", "default": KEY_I, "joy": JOY_BUTTON_X},
		{"action": &"td_stance", "label": "Toggle Stance", "category": "Gameplay", "default": KEY_R, "joy": JOY_BUTTON_Y},
		{"action": &"td_sell", "label": "Sell Selected Tower", "category": "Gameplay", "default": KEY_DELETE, "joy_axis": 5, "joy_value": 1.0},
		{"action": &"td_next_card", "label": "Next Loadout Card", "category": "Gameplay", "default": KEY_E, "joy": JOY_BUTTON_RIGHT_SHOULDER},
		{"action": &"td_previous_card", "label": "Previous Loadout Card", "category": "Gameplay", "default": KEY_Q, "joy": JOY_BUTTON_LEFT_SHOULDER},
		{"action": &"td_pause", "label": "Pause", "category": "Gameplay", "default": KEY_P, "joy": JOY_BUTTON_START},
	],
	&"iconic_elements": [
		{"action": &"ie_select", "label": "Select / Confirm", "category": "Gameplay", "default": KEY_SPACE, "joy": JOY_BUTTON_A},
		{"action": &"ie_cancel", "label": "Cancel Selection", "category": "Gameplay", "default": KEY_ESCAPE, "joy": JOY_BUTTON_B},
		{"action": &"ie_inspect", "label": "Inspect", "category": "Gameplay", "default": KEY_I, "joy": JOY_BUTTON_X},
		{"action": &"ie_freeform", "label": "Freeform Navigation", "category": "Gameplay", "default": KEY_F, "joy": JOY_BUTTON_LEFT_STICK},
		{"action": &"ie_end_turn", "label": "Done / End Turn", "category": "Gameplay", "default": KEY_ENTER, "joy": JOY_BUTTON_START},
		{"action": &"ie_log", "label": "Combat Log", "category": "Gameplay", "default": KEY_TAB, "joy": JOY_BUTTON_Y},
		{"action": &"ie_pause", "label": "Pause", "category": "Gameplay", "default": KEY_P, "joy": JOY_BUTTON_BACK},
	],
	&"empire": [
		{"action": &"ei_pan_left", "label": "Pan Left", "category": "Movement", "default": KEY_A, "joy_axis": 0, "joy_value": -1.0},
		{"action": &"ei_pan_right", "label": "Pan Right", "category": "Movement", "default": KEY_D, "joy_axis": 0, "joy_value": 1.0},
		{"action": &"ei_pan_up", "label": "Pan Up", "category": "Movement", "default": KEY_W, "joy_axis": 1, "joy_value": -1.0},
		{"action": &"ei_pan_down", "label": "Pan Down", "category": "Movement", "default": KEY_S, "joy_axis": 1, "joy_value": 1.0},
		{"action": &"ei_cursor_left", "label": "Cursor Left", "category": "Movement", "default": KEY_LEFT, "joy_axis": 2, "joy_value": -1.0},
		{"action": &"ei_cursor_right", "label": "Cursor Right", "category": "Movement", "default": KEY_RIGHT, "joy_axis": 2, "joy_value": 1.0},
		{"action": &"ei_cursor_up", "label": "Cursor Up", "category": "Movement", "default": KEY_UP, "joy_axis": 3, "joy_value": -1.0},
		{"action": &"ei_cursor_down", "label": "Cursor Down", "category": "Movement", "default": KEY_DOWN, "joy_axis": 3, "joy_value": 1.0},
		{"action": &"ei_ability_1", "label": "God Ability 1", "category": "Gameplay", "default": KEY_1},
		{"action": &"ei_ability_2", "label": "God Ability 2", "category": "Gameplay", "default": KEY_2},
		{"action": &"ei_ability_3", "label": "God Ability 3", "category": "Gameplay", "default": KEY_3},
		{"action": &"ei_ability_4", "label": "God Ability 4", "category": "Gameplay", "default": KEY_4},
		{"action": &"ei_ability_5", "label": "God Ability 5", "category": "Gameplay", "default": KEY_5},
		{"action": &"ei_ability_6", "label": "God Ability 6", "category": "Gameplay", "default": KEY_6},
		{"action": &"ei_ability_7", "label": "God Ability 7", "category": "Gameplay", "default": KEY_7},
		{"action": &"ei_ability_8", "label": "God Ability 8", "category": "Gameplay", "default": KEY_8},
		{"action": &"ei_select", "label": "Select / Place", "category": "Gameplay", "default": KEY_SPACE, "joy": JOY_BUTTON_A},
		{"action": &"ei_command", "label": "Context Command", "category": "Gameplay", "default": KEY_C, "joy": JOY_BUTTON_X},
		{"action": &"ei_cancel", "label": "Cancel Selection", "category": "Gameplay", "default": KEY_ESCAPE, "joy": JOY_BUTTON_B},
		{"action": &"ei_select_next", "label": "Cycle Friendly Selection", "category": "Gameplay", "default": KEY_TAB, "joy": JOY_BUTTON_Y},
		{"action": &"ei_zoom_in", "label": "Zoom In", "category": "Gameplay", "default": KEY_EQUAL, "joy": JOY_BUTTON_RIGHT_SHOULDER},
		{"action": &"ei_zoom_out", "label": "Zoom Out", "category": "Gameplay", "default": KEY_MINUS, "joy": JOY_BUTTON_LEFT_SHOULDER},
		{"action": &"ei_rotate_left", "label": "Rotate Left", "category": "Gameplay", "default": KEY_Q},
		{"action": &"ei_rotate_right", "label": "Rotate Right", "category": "Gameplay", "default": KEY_E},
	],
	&"arena": [
		{"action": &"arena_move_left", "label": "Move Left", "category": "Movement", "default": KEY_A, "joy_axis": 0, "joy_value": -1.0},
		{"action": &"arena_move_right", "label": "Move Right", "category": "Movement", "default": KEY_D, "joy_axis": 0, "joy_value": 1.0},
		{"action": &"arena_move_forward", "label": "Move Forward", "category": "Movement", "default": KEY_W, "joy_axis": 1, "joy_value": -1.0},
		{"action": &"arena_move_backward", "label": "Move Backward", "category": "Movement", "default": KEY_S, "joy_axis": 1, "joy_value": 1.0},
		{"action": &"arena_look_left", "label": "Look Left", "category": "Movement", "default": KEY_LEFT, "joy_axis": 2, "joy_value": -1.0},
		{"action": &"arena_look_right", "label": "Look Right", "category": "Movement", "default": KEY_RIGHT, "joy_axis": 2, "joy_value": 1.0},
		{"action": &"arena_look_up", "label": "Look Up", "category": "Movement", "default": KEY_UP, "joy_axis": 3, "joy_value": -1.0},
		{"action": &"arena_look_down", "label": "Look Down", "category": "Movement", "default": KEY_DOWN, "joy_axis": 3, "joy_value": 1.0},
		{"action": &"arena_jump", "label": "Jump", "category": "Gameplay", "default": KEY_SPACE, "joy": JOY_BUTTON_A},
		{"action": &"arena_sprint", "label": "Sprint", "category": "Gameplay", "default": KEY_SHIFT, "joy": JOY_BUTTON_LEFT_STICK},
		{"action": &"arena_crouch", "label": "Crouch", "category": "Gameplay", "default": KEY_CTRL, "joy": JOY_BUTTON_RIGHT_SHOULDER},
		{"action": &"arena_ability", "label": "Swap Ability", "category": "Gameplay", "default": KEY_Q, "joy": JOY_BUTTON_Y},
		{"action": &"arena_scoreboard", "label": "Scoreboard", "category": "Gameplay", "default": KEY_TAB, "joy": JOY_BUTTON_BACK},
		{"action": &"arena_fire", "label": "Fire", "category": "Gameplay", "default": 0, "mouse": MOUSE_BUTTON_LEFT, "joy_axis": 5, "joy_value": 1.0},
		{"action": &"arena_zoom", "label": "Hold Zoom", "category": "Gameplay", "default": 0, "mouse": MOUSE_BUTTON_RIGHT, "joy_axis": 4, "joy_value": 1.0},
		{"action": &"arena_zoom_in", "label": "Zoom In", "category": "Gameplay", "default": KEY_EQUAL, "mouse": MOUSE_BUTTON_WHEEL_UP, "joy": JOY_BUTTON_DPAD_UP},
		{"action": &"arena_zoom_out", "label": "Zoom Out", "category": "Gameplay", "default": KEY_MINUS, "mouse": MOUSE_BUTTON_WHEEL_DOWN, "joy": JOY_BUTTON_DPAD_DOWN},
		{"action": &"arena_roll", "label": "Dodge Roll", "category": "Gameplay", "default": KEY_C, "joy": JOY_BUTTON_B},
		{"action": &"arena_pause", "label": "Pause", "category": "Gameplay", "default": KEY_ESCAPE, "joy": JOY_BUTTON_START},
	],
	&"brawl": [
		{"action": &"brawl_move_left", "label": "Move Left", "category": "Movement", "default": KEY_A, "joy_axis": 0, "joy_value": -1.0},
		{"action": &"brawl_move_right", "label": "Move Right", "category": "Movement", "default": KEY_D, "joy_axis": 0, "joy_value": 1.0},
		{"action": &"brawl_aim_up", "label": "Aim Up", "category": "Gameplay", "default": KEY_UP, "joy_axis": 1, "joy_value": -1.0},
		{"action": &"brawl_jump", "label": "Jump", "category": "Gameplay", "default": KEY_W, "joy": JOY_BUTTON_A},
		{"action": &"brawl_drop", "label": "Aim Down / Double-tap Drop", "category": "Gameplay", "default": KEY_S, "joy_axis": 1, "joy_value": 1.0},
		{"action": &"brawl_attack_weak", "label": "Weak Attack", "category": "Gameplay", "default": KEY_J, "joy": JOY_BUTTON_X},
		{"action": &"brawl_attack_strong", "label": "Strong Attack", "category": "Gameplay", "default": KEY_K, "joy": JOY_BUTTON_Y},
		{"action": &"brawl_special", "label": "Special", "category": "Gameplay", "default": KEY_L, "joy": JOY_BUTTON_B},
		{"action": &"brawl_shield", "label": "Hold Shield / Tap Tech", "category": "Gameplay", "default": KEY_SPACE, "joy": JOY_BUTTON_RIGHT_SHOULDER},
		{"action": &"brawl_dodge", "label": "Dodge", "category": "Gameplay", "default": KEY_SHIFT, "joy": JOY_BUTTON_LEFT_SHOULDER},
		{"action": &"brawl_grab", "label": "Grab", "category": "Gameplay", "default": KEY_I, "joy_axis": 4, "joy_value": 1.0},
		{"action": &"brawl_taunt_up", "label": "Taunt: Cheer", "category": "Gameplay", "default": KEY_1, "joy": JOY_BUTTON_DPAD_UP},
		{"action": &"brawl_taunt_right", "label": "Taunt: Challenge", "category": "Gameplay", "default": KEY_2, "joy": JOY_BUTTON_DPAD_RIGHT},
		{"action": &"brawl_taunt_down", "label": "Taunt: Bow", "category": "Gameplay", "default": KEY_3, "joy": JOY_BUTTON_DPAD_DOWN},
		{"action": &"brawl_taunt_left", "label": "Taunt: Wave", "category": "Gameplay", "default": KEY_4, "joy": JOY_BUTTON_DPAD_LEFT},
		{"action": &"brawl_pause", "label": "Pause", "category": "Gameplay", "default": KEY_ESCAPE, "joy": JOY_BUTTON_START},
	],
}

## Per-game video settings, in display order. Each spec is { key, label, type, default } plus
## `options` for an enum. `type` is "enum" (value = int index into `options`) or "toggle"
## (value = bool). The set is tailored to each game: the 3D games (empire/arena/brawl) carry the
## shadow/fog/AA knobs and TD a lighter version of them.
##
## A game only earns an entry here once something READS it. The Video tab additionally shows the
## global display settings (resolution / fullscreen, straight off VideoSettings), so a game with no
## per-game knobs still has a usable Video tab — see MiniGameSettingsPopup._build_video_tab.
const VIDEO: Dictionary = {
	# Animation Speed is the pause the battle inserts between one visible move and the next: the AI's
	# pacing between its plays and attacks (TCGMatchManager.ai_action_delay) and the player's own
	# sequential face-attack volley. MatchAnimation owns timing; this table names the settings.
	# Alternate-rules AI still yields between actions at Instant to keep input responsive.
	#
	# It used to carry Card Animations / Board Effects / Particle Density instead; a repo-wide grep
	# found ZERO readers of any of the three (icons_tcg draws no particles at all), so all three were
	# switches wired to nothing. A row belongs here only once something READS it — this one does.
	&"tcg": [
		{"key": &"animation_speed", "label": "Animation Speed", "type": "enum", "options": ["Instant", "Fast", "Slow"], "default": 1},
		# Read by CardPreviewController.hover_info_enabled(): whether hovering (or, on touch,
		# holding) a card/creature pops the floating info preview. The match top bar's "?"
		# toggle writes it; touch detail lasts only for the lifetime of the press.
		{"key": &"hover_info", "label": "Card Hover Info", "type": "enum", "options": ["Off", "Card", "Card + status"], "default": 2},
		# Classic prints four coloured numbers (HP/DMG/SHD/SPD) across the top of every board card;
		# Simple keeps DMG and SPD as numbers at the outer edges and turns HP and SHIELD into stacked
		# segment bars, so "how much is left, and what does this hit take" is a shape rather than
		# arithmetic. Simple is the DEFAULT: the four numbers are the thing new players misread, and
		# Classic stays one setting away for anyone who wants the exact figures back.
		{"key": &"card_display", "label": "Board Card Stats", "type": "enum",
			"options": ["Classic", "Simple"], "default": 1},
		{"key": &"particle_quality", "label": "Particles", "type": "enum",
			"options": ["Off", "Low", "Medium", "High"], "default": 3},
	],
	&"td": [
		{"key": &"particle_quality", "label": "Particles", "type": "enum", "options": ["Off", "Low", "Medium", "High"], "default": 3},
	],
	&"iconic_elements": [
		{"key": &"hover_info", "label": "Card Hover Info", "type": "enum", "options": ["Off", "Card", "Card + status"], "default": 2, "owner": &"tcg"},
		# Elements uses the core match pacing. `owner` keeps one value/save while exposing the row
		# from its independently scoped graphics panel.
		{"key": &"animation_speed", "label": "Animation Speed", "type": "enum",
			"options": ["Instant", "Fast", "Slow"], "default": 1, "owner": &"tcg"},
		{"key": &"particle_quality", "label": "Particles", "type": "enum",
			"options": ["Off", "Low", "Medium", "High"], "default": 3},
	],
	&"empire": [
		{"key": &"particle_quality", "label": "Particles", "type": "enum", "options": ["Off", "Low", "Medium", "High"], "default": 3},
		{"key": &"shadow_quality", "label": "Shadow Quality", "type": "enum",   "options": ["Off", "Low", "High"], "default": 0},
		{"key": &"object_shadows", "label": "Object Shadows", "type": "toggle", "default": false},
		{"key": &"fog",            "label": "Fog",            "type": "toggle", "default": true},
		{"key": &"antialiasing",   "label": "Anti-Aliasing",  "type": "enum",   "options": ["Off", "FXAA", "MSAA 2×", "MSAA 4×"], "default": 1},
		{"key": &"glow",           "label": "Glow / Bloom",   "type": "toggle", "default": false},
	],
	&"arena": [
		{"key": &"sky_clouds", "label": "Sky Clouds", "type": "toggle", "default": true},
		{"key": &"black_sun", "label": "Black Sun Experiment", "type": "enum", "options": ["Off", "Subtle", "Full"], "default": 0},
		{"key": &"mouse_sensitivity", "label": "Mouse Sensitivity", "type": "enum", "options": ["50%", "75%", "100%", "125%", "150%", "200%"], "default": 2, "section": "controls"},
		{"key": &"stick_sensitivity", "label": "Stick Sensitivity", "type": "enum", "options": ["50%", "75%", "100%", "125%", "150%", "200%"], "default": 2, "section": "controls"},
		{"key": &"stick_deadzone", "label": "Look Stick Deadzone", "type": "enum", "options": ["10%", "15%", "20%", "25%", "30%"], "default": 2, "section": "controls"},
		{"key": &"invert_look", "label": "Invert Vertical Look", "type": "toggle", "default": false, "section": "controls"},
		{"key": &"particle_quality", "label": "Particles", "type": "enum", "options": ["Off", "Low", "Medium", "High"], "default": 3},
		{"key": &"shadow_quality", "label": "Shadow Quality", "type": "enum",   "options": ["Off", "Low", "High"], "default": 1},
		{"key": &"object_shadows", "label": "Object Shadows", "type": "toggle", "default": true},
		{"key": &"fog",            "label": "Fog",            "type": "toggle", "default": true},
		{"key": &"antialiasing",   "label": "Anti-Aliasing",  "type": "enum",   "options": ["Off", "FXAA", "MSAA 2×", "MSAA 4×"], "default": 1},
	],
	&"brawl": [
		{"key": &"particle_quality", "label": "Particles", "type": "enum", "options": ["Off", "Low", "Medium", "High"], "default": 3},
		{"key": &"shadow_quality", "label": "Shadow Quality", "type": "enum",   "options": ["Off", "Low", "High"], "default": 1},
		{"key": &"object_shadows", "label": "Object Shadows", "type": "toggle", "default": true},
		{"key": &"fog",            "label": "Fog",            "type": "toggle", "default": false},
		{"key": &"antialiasing",   "label": "Anti-Aliasing",  "type": "enum",   "options": ["Off", "FXAA", "MSAA 2×", "MSAA 4×"], "default": 1},
		{"key": &"glow",           "label": "Glow / Bloom",   "type": "toggle", "default": false},
	],
}

## game(StringName) → { action(StringName) → keycode(int) }. The live control source of truth,
## mirrored into InputMap.
var _bindings: Dictionary = {}

## game(StringName) → { key(StringName) → value(int|bool) }. The live video source of truth.
var _video: Dictionary = {}
## Optional per-action pad overrides; legacy keyboard integers retain their format.
var _pad_bindings: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_seed_defaults()
	_load_all_overrides()
	_apply_all_bindings()


# ---------------------------------------------------------------------------
# Startup
# ---------------------------------------------------------------------------

## Seeds _bindings + _video from the per-game defaults, ensuring every control action exists in
## InputMap. Run before any override load so a missing/partial save file still has every key.
func _seed_defaults() -> void:
	for game: StringName in _game_ids():
		var binds: Dictionary = {}
		for entry: Dictionary in _controls_for(game):
			var action: StringName = entry["action"]
			binds[action] = int(entry["default"])
			if not InputMap.has_action(action):
				InputMap.add_action(action)
		_bindings[game] = binds
		_pad_bindings[game] = {}

		var vid: Dictionary = {}
		for spec: Dictionary in _video_specs(game):
			if spec.has("owner"):
				continue
			vid[spec["key"]] = spec["default"]
		_video[game] = vid


## Overlays each game's saved bindings + video values on top of the defaults. Silently ignores
## unknown games/actions/keys and malformed data so a hand-edited or corrupt file can't crash startup.
func _load_all_overrides() -> void:
	for game: StringName in _game_ids():
		_load_overrides(game)


func _load_overrides(game: StringName) -> void:
	var path: String = _save_path(game)
	if not FileAccess.file_exists(path):
		return
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("MiniGameSettings: cannot read '%s'" % path)
		return
	var text: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return
	var data: Dictionary = parsed as Dictionary

	var saved_controls: Variant = data.get("controls")
	if saved_controls is Dictionary:
		var binds: Dictionary = _bindings[game]
		for key: Variant in (saved_controls as Dictionary):
			var action: StringName = StringName(str(key))
			if binds.has(action):
				binds[action] = int((saved_controls as Dictionary)[key])

	var pads: Variant = data.get("gamepad", {})
	if pads is Dictionary:
		for raw: Variant in pads:
			var action := StringName(str(raw))
			if _bindings[game].has(action) and pads[raw] is Dictionary and _valid_pad(pads[raw]):
				_pad_bindings[game][action] = pads[raw].duplicate()

	var saved_video: Variant = data.get("video")
	if saved_video is Dictionary:
		var vid: Dictionary = _video[game]
		for key: Variant in (saved_video as Dictionary):
			var k: StringName = StringName(str(key))
			if vid.has(k):
				vid[k] = _coerce_video(game, k, (saved_video as Dictionary)[key])


## Coerces a loaded video value to the type its spec declares (toggles stay bools; enums become
## ints clamped to the option range), so a JSON-roundtripped or hand-edited file lands back safely.
func _coerce_video(game: StringName, key: StringName, value: Variant) -> Variant:
	# Preserve the saved key and the meaning of legacy on/off preferences.
	if key == &"hover_info" and value is bool: return 2 if value else 0
	var spec: Dictionary = _video_spec(game, key)
	if spec.is_empty():
		return value
	if spec["type"] == "toggle":
		return bool(value)
	var options: Array = spec.get("options", [])
	return clampi(int(value), 0, maxi(0, options.size() - 1))


## Rewrites every game's control actions into InputMap from _bindings.
func _apply_all_bindings() -> void:
	for game: StringName in _game_ids():
		for action: StringName in (_bindings[game] as Dictionary):
			_apply_binding(game, action)


## Rewrites the current independent keyboard and controller bindings, clearing prior events.
func _apply_binding(game: StringName, action: StringName) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	InputMap.action_erase_events(action)
	var keycode: int = int((_bindings[game] as Dictionary).get(action, UNBOUND))
	if keycode != UNBOUND:
		var event := InputEventKey.new()
		event.keycode = keycode as Key
		InputMap.action_add_event(action, event)
	for spec: Dictionary in _controls_for(game):
		if spec.action == action and spec.has("mouse"):
			var mouse := InputEventMouseButton.new()
			mouse.button_index = int(spec.mouse) as MouseButton
			InputMap.action_add_event(action, mouse)
	var pad := get_pad_binding(game, action)
	if pad.get("type", "") == "button":
		var joy := InputEventJoypadButton.new()
		joy.button_index = int(pad.button) as JoyButton
		InputMap.action_add_event(action, joy)
	elif pad.get("type", "") == "axis":
		var joy := InputEventJoypadMotion.new()
		joy.axis = int(pad.axis) as JoyAxis
		joy.axis_value = float(pad.value)
		InputMap.action_set_deadzone(action, 0.2)
		InputMap.action_add_event(action, joy)


# ---------------------------------------------------------------------------
# Registry queries
# ---------------------------------------------------------------------------

## The mini-games this manager serves (deep copy — safe to keep and iterate), scoped to the games
## the running build ships so a menu listing them never offers a game that isn't there. The CONTROLS
## / VIDEO tables stay whole: has_game() and every per-game getter still answer for any id, so a
## settings file written by the full game round-trips through the standalone unchanged.
func get_games() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen: Dictionary = {}
	for descriptor: Dictionary in PluginLoader.get_ui_descriptors(false):
		var settings_id: StringName = descriptor.settings_game_id
		if settings_id == &"" or not has_game(settings_id):
			continue
		out.append({
			"id": settings_id,
			"name": str(descriptor.display_name),
			"sort_order": int(descriptor.sort_order),
		})
		seen[settings_id] = true
	for entry: Dictionary in EXTRA_SETTINGS_GAMES:
		if seen.has(entry.id):
			continue
		if BuildProfile.is_game_available(entry["id"]):
			out.append(entry.duplicate(true))
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("sort_order", 0)) < int(b.get("sort_order", 0)))
	for entry: Dictionary in out:
		entry.erase("sort_order")
	return out

## True when `game` is a managed mini-game id.
func has_game(game: StringName) -> bool:
	return CONTROLS.has(game) or VIDEO.has(game)

## Display name for `game` ("" when unknown).
func game_name(game: StringName) -> String:
	for descriptor: Dictionary in PluginLoader.get_ui_descriptors(false):
		if descriptor.settings_game_id == game:
			return str(descriptor.display_name)
	for entry: Dictionary in EXTRA_SETTINGS_GAMES:
		if entry["id"] == game:
			return str(entry["name"])
	return ""

## The control descriptors for `game`, in display order (deep copy — safe to iterate and keep). Each
## element is a Dictionary; the Array is untyped because it is sliced out of an untyped const map.
func controls_for(game: StringName) -> Array:
	return _controls_for(game).duplicate(true)

## The video setting specs for `game`, in display order (deep copy — safe to iterate and keep). Each
## element is a Dictionary; the Array is untyped because it is sliced out of an untyped const map.
func video_specs_for(game: StringName) -> Array:
	var specs: Array = _video_specs(game).duplicate(true)
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		specs = specs.filter(func(spec: Dictionary) -> bool: return spec.key != &"glow")
		for spec: Dictionary in specs:
			if spec.key == &"antialiasing": spec.options[1] = "Compatibility AA (2×)"
	return specs


# ---------------------------------------------------------------------------
# Controls — read
# ---------------------------------------------------------------------------

## Current keycode bound to `action` in `game` (UNBOUND when none / unmanaged).
func get_keycode(game: StringName, action: StringName) -> int:
	return int((_bindings.get(game, {}) as Dictionary).get(action, UNBOUND))

## Human-readable label for the key currently bound to `action` ("Unbound" when none).
func get_key_label(game: StringName, action: StringName) -> String:
	var key := get_keycode(game, action)
	var label := keycode_label(key)
	for spec: Dictionary in _controls_for(game):
		if spec.action == action and spec.has("mouse"):
			var mouse: String = {MOUSE_BUTTON_LEFT: "Left Mouse", MOUSE_BUTTON_RIGHT: "Right Mouse", MOUSE_BUTTON_WHEEL_UP: "Wheel Up", MOUSE_BUTTON_WHEEL_DOWN: "Wheel Down"}.get(int(spec.mouse), "Mouse")
			return mouse if key == UNBOUND else mouse + " / " + label
	return label

## Human-readable label for any keycode ("Unbound" for UNBOUND / 0).
static func keycode_label(keycode: int) -> String:
	if keycode == UNBOUND:
		return "Unbound"
	return OS.get_keycode_string(keycode as Key)

## Current controller override or declared default, returned as a detached data record.
func get_pad_binding(game: StringName, action: StringName) -> Dictionary:
	if (_pad_bindings.get(game, {}) as Dictionary).has(action):
		return _pad_bindings[game][action].duplicate()
	for spec: Dictionary in _controls_for(game):
		if spec.get("action") != action: continue
		if spec.has("joy"): return {"type": "button", "button": int(spec.joy)}
		if spec.has("joy_axis"): return {"type": "axis", "axis": int(spec.joy_axis), "value": float(spec.get("joy_value", 1.0))}
	return {}

func get_joy_button(game: StringName, action: StringName) -> int:
	var pad := get_pad_binding(game, action)
	return int(pad.button) if pad.get("type") == "button" else NO_JOY

func get_joy_label(game: StringName, action: StringName) -> String:
	var pad := get_pad_binding(game, action)
	if pad.get("type") == "button": return joy_button_label(int(pad.button))
	if pad.get("type") == "axis":
		var axis := int(pad.axis)
		if axis == 4: return "LT"
		if axis == 5: return "RT"
		return "%s %s" % ["Left Stick" if axis < 2 else "Right Stick", ("Right" if float(pad.value) > 0 else "Left") if axis % 2 == 0 else ("Down" if float(pad.value) > 0 else "Up")]
	return "Unbound"

static func joy_button_label(button: int) -> String:
	return str(JOY_BUTTON_LABELS.get(button, ""))

func has_joy_bindings(game: StringName) -> bool:
	for spec: Dictionary in _controls_for(game):
		if not get_pad_binding(game, spec.action).is_empty(): return true
	return false

static func _pad_integer(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) == floorf(float(value))

static func _valid_pad(value: Dictionary) -> bool:
	if value.is_empty(): return true
	if value.get("type") == "button":
		return _pad_integer(value.get("button")) and int(value.button) >= 0 and int(value.button) < JOY_BUTTON_MAX
	if value.get("type") == "axis":
		return _pad_integer(value.get("axis")) and int(value.axis) >= 0 and int(value.axis) < JOY_AXIS_MAX and (value.get("value") == -1.0 or value.get("value") == 1.0)
	return false

func rebind_pad(game: StringName, action: StringName, event: InputEvent) -> void:
	if not (_bindings.get(game, {}) as Dictionary).has(action): return
	var value: Dictionary = {}
	if event is InputEventJoypadButton:
		value = {"type": "button", "button": int(event.button_index)}
	elif event is InputEventJoypadMotion and absf(event.axis_value) >= 0.65:
		value = {"type": "axis", "axis": int(event.axis), "value": signf(event.axis_value)}
	if not _valid_pad(value) or value.is_empty(): return
	# Defaults intentionally share controls between disjoint screens. Explicit rebinds do not.
	for spec: Dictionary in _controls_for(game):
		if spec.action != action and get_pad_binding(game, spec.action) == value:
			_pad_bindings[game][spec.action] = {}
			_apply_binding(game, spec.action)
			controls_changed.emit(game, spec.action)
	_pad_bindings[game][action] = value
	_apply_binding(game, action)
	_save(game)
	controls_changed.emit(game, action)

## The action within `game` (other than `except`) that currently holds `keycode`, or &"" when none.
## Scoped to one game so a key used in another mini-game is never treated as a conflict here.
func action_using(game: StringName, keycode: int, except: StringName = &"") -> StringName:
	if keycode == UNBOUND:
		return &""
	for action: StringName in (_bindings.get(game, {}) as Dictionary):
		if action != except and int((_bindings[game] as Dictionary)[action]) == keycode:
			return action
	return &""


# ---------------------------------------------------------------------------
# Controls — write
# ---------------------------------------------------------------------------

## Binds `keycode` to `action` in `game`. If another action in the SAME game already holds that key,
## that other action is unbound first so a key is never double-assigned within one game (the
## displaced row then reads "Unbound" until rebound). Persists and signals every affected action.
func rebind(game: StringName, action: StringName, keycode: int) -> void:
	var binds: Dictionary = _bindings.get(game, {})
	if not binds.has(action):
		return
	var displaced: StringName = action_using(game, keycode, action)
	if displaced != &"":
		binds[displaced] = UNBOUND
		_apply_binding(game, displaced)
	binds[action] = keycode
	_apply_binding(game, action)
	_save(game)
	if displaced != &"":
		controls_changed.emit(game, displaced)
	controls_changed.emit(game, action)

## Clears `action`'s binding (sets it Unbound). Persists and signals.
func unbind(game: StringName, action: StringName) -> void:
	var binds: Dictionary = _bindings.get(game, {})
	if not binds.has(action):
		return
	binds[action] = UNBOUND
	_apply_binding(game, action)
	_save(game)
	controls_changed.emit(game, action)

## Restores a single action to its shipped default. Persists and signals.
func reset_action(game: StringName, action: StringName) -> void:
	var default: int = _control_default(game, action)
	if default < 0:
		return
	(_bindings[game] as Dictionary)[action] = default
	(_pad_bindings[game] as Dictionary).erase(action)
	_apply_binding(game, action)
	_save(game)
	controls_changed.emit(game, action)

## Restores every control in `game` to its shipped default. Persists, then signals once with an
## empty action so a listening Controls tab rebuilds every row in one pass.
func reset_controls(game: StringName) -> void:
	if not CONTROLS.has(game):
		return
	var binds: Dictionary = _bindings[game]
	_pad_bindings[game] = {}
	for entry: Dictionary in _controls_for(game):
		binds[entry["action"]] = int(entry["default"])
		_apply_binding(game, entry["action"])
	_save(game)
	controls_changed.emit(game, &"")


# ---------------------------------------------------------------------------
# Video — read
# ---------------------------------------------------------------------------

## Current value for `key` in `game` (an enum's int index or a toggle's bool); null when unmanaged.
func video_value(game: StringName, key: StringName) -> Variant:
	var spec := _video_spec(game, key)
	var owner: StringName = spec.get("owner", game)
	if owner != game:
		return (_video.get(owner, {}) as Dictionary).get(key, null)
	return (_video.get(game, {}) as Dictionary).get(key, null)

## Convenience bool read for a toggle setting (false when unmanaged / not a toggle).
func video_enabled(game: StringName, key: StringName) -> bool:
	return bool(video_value(game, key))

## Convenience int read for an enum setting, clamped to its option range (0 when unmanaged).
func video_index(game: StringName, key: StringName) -> int:
	var spec: Dictionary = _video_spec(game, key)
	if spec.is_empty() or spec["type"] != "enum":
		return 0
	var options: Array = spec.get("options", [])
	return clampi(int(video_value(game, key)), 0, maxi(0, options.size() - 1))

## Human label shown for a video row.
func video_label(game: StringName, key: StringName) -> String:
	var spec: Dictionary = _video_spec(game, key)
	return str(spec.get("label", str(key)))

## The current value rendered for a video row's button.
func video_display(game: StringName, key: StringName) -> String:
	var spec: Dictionary = _video_spec(game, key)
	if spec.is_empty():
		return str(video_value(game, key))
	if spec["type"] == "toggle":
		return "On" if bool(video_value(game, key)) else "Off"
	var options: Array = spec.get("options", [])
	if key == &"antialiasing" and RenderingServer.get_current_rendering_method() == "gl_compatibility":
		options = options.duplicate()
		if options.size() > 1: options[1] = "Compatibility AA (2×)"
	var idx: int = clampi(int(video_value(game, key)), 0, maxi(0, options.size() - 1))
	return str(options[idx]) if not options.is_empty() else ""


# ---------------------------------------------------------------------------
# Video — write
# ---------------------------------------------------------------------------

## Sets `key` to `value` in `game` (coerced to the spec's type), persists and signals. No-op for an
## unmanaged key or a value that doesn't change anything.
func set_video(game: StringName, key: StringName, value: Variant) -> void:
	var spec := _video_spec(game, key)
	var owner: StringName = spec.get("owner", game)
	if owner != game:
		set_video(owner, key, value)
		return
	var vid: Dictionary = _video.get(game, {})
	if not vid.has(key):
		return
	value = _coerce_video(game, key, value)
	if vid[key] == value:
		return
	vid[key] = value
	_save(game)
	_emit_video_changed(game, key)

## Advances `key` to its next option (enums wrap; toggles flip) — the one interaction a video row offers.
func cycle_video(game: StringName, key: StringName) -> void:
	var spec: Dictionary = _video_spec(game, key)
	if spec.is_empty():
		return
	if spec["type"] == "toggle":
		set_video(game, key, not bool(video_value(game, key)))
		return
	var options: Array = spec.get("options", [])
	if options.is_empty():
		return
	set_video(game, key, (int(video_value(game, key)) + 1) % options.size())

## Restores every video setting in `game` to its shipped default. Persists, then signals once with
## an empty key so a listening Video tab rebuilds every row in one pass.
func reset_video(game: StringName) -> void:
	if not VIDEO.has(game):
		return
	var vid: Dictionary = _video[game]
	for spec: Dictionary in _video_specs(game):
		var owner: StringName = spec.get("owner", game)
		if owner == game:
			vid[spec["key"]] = spec["default"]
		else:
			set_video(owner, spec["key"], spec["default"])
	_save(game)
	_emit_video_changed(game, &"")

## Notify settings slices that expose an owner-backed row as well as the owner itself. This keeps
## an open Elements popup in sync when the TCG speed button changes the shared pacing value.
func _emit_video_changed(owner: StringName, key: StringName) -> void:
	video_changed.emit(owner, key)
	for alias_game: StringName in _game_ids():
		if alias_game == owner:
			continue
		for spec: Dictionary in _video_specs(alias_game):
			if spec.get("owner", alias_game) == owner and (key == &"" or spec["key"] == key):
				video_changed.emit(alias_game, StringName(spec["key"]) if key != &"" else &"")
				break


# ---------------------------------------------------------------------------
# Internal registry helpers
# ---------------------------------------------------------------------------

func _game_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for key: Variant in CONTROLS.keys():
		var id := StringName(key)
		if id not in ids:
			ids.append(id)
	for key: Variant in VIDEO.keys():
		var id := StringName(key)
		if id not in ids:
			ids.append(id)
	return ids

func _controls_for(game: StringName) -> Array:
	return CONTROLS.get(game, [])

func _video_specs(game: StringName) -> Array:
	return VIDEO.get(game, [])

## The shipped default keycode for a control, or -1 when it isn't a managed action.
func _control_default(game: StringName, action: StringName) -> int:
	for entry: Dictionary in _controls_for(game):
		if entry["action"] == action:
			return int(entry["default"])
	return -1

## The video spec dictionary for `key` in `game`, or an empty dictionary when unmanaged.
func _video_spec(game: StringName, key: StringName) -> Dictionary:
	for spec: Dictionary in _video_specs(game):
		if spec["key"] == key:
			return spec
	return {}


# ---------------------------------------------------------------------------
# Persistence
# ---------------------------------------------------------------------------

func _save_path(game: StringName) -> String:
	return SETTINGS_DIR + str(game) + ".json"

## Writes one game's full state ({ controls, video }) to its own file. Small file, fully rewritten
## each save, so the on-disk copy is always the complete current state for that game.
func _save(game: StringName) -> void:
	DirAccess.make_dir_recursive_absolute(SETTINGS_DIR)
	var path: String = _save_path(game)
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("MiniGameSettings: cannot write '%s'" % path)
		return
	var controls_out: Dictionary = {}
	for action: StringName in (_bindings.get(game, {}) as Dictionary):
		controls_out[str(action)] = int((_bindings[game] as Dictionary)[action])
	var video_out: Dictionary = {}
	for key: StringName in (_video.get(game, {}) as Dictionary):
		video_out[str(key)] = (_video[game] as Dictionary)[key]
	file.store_string(JSON.stringify({"controls": controls_out, "gamepad": _pad_bindings.get(game, {}), "video": video_out}, "\t"))
	file.close()
