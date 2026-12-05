## KeybindManager — central registry and persistence for the FF27 overworld's
## remappable controls. Owns the set of player-facing input actions, seeds their default
## key bindings into Godot's InputMap on startup, and overlays any per-user overrides loaded
## from disk. The Overworld pause menu's Controls panel reads and rewrites bindings through
## this manager; nothing else touches these actions' InputMap events directly.
##
## Bindings are stored globally (per machine/user), not per profile — keyboard layout is a
## device preference, so it survives profile switches and a fresh first-run. Persisted to:
##   user://settings/keybinds.json   → { "<action>": <keycode int>, ... }   (0 = Unbound)
##
## One key per action, matching the rest of the project's one-event-per-action input setup.
## Arrow-key movement stays available through Godot's built-in ui_* actions and is not
## remapped here. Registered as an autoload (it only needs InputMap, no other manager), so
## every action exists before the overworld scene's _ready runs.
extends Node

## Emitted whenever a binding changes (rebind, reset, or reset-all) so an open Controls panel
## can refresh the affected row(s). An empty action (&"") means "all rows changed".
signal binding_changed(action: StringName)

const SETTINGS_DIR: String = "user://settings/"
const KEYBINDS_FILE: String = "user://settings/keybinds.json"

## Keycode sentinel meaning "no key bound" (Godot's KEY_NONE is 0).
const UNBOUND: int = 0

## The managed actions, in display order, grouped by category. `default` is the keycode the
## action ships with. The two camera_rotate actions ship UNBOUND on purpose: the old hard-wired
## Q/E orbit collided with Interact (E) and the CyberGIRL tab keys (Q/E), so they start unbound
## and the player opts in from the Controls panel. The order here is the order the panel lists.
const ACTIONS: Array[Dictionary] = [
	{"action": &"move_forward",        "label": "Move Forward",          "category": "Movement",   "default": KEY_W},
	{"action": &"move_backward",       "label": "Move Backward",         "category": "Movement",   "default": KEY_S},
	{"action": &"move_left",           "label": "Move Left",             "category": "Movement",   "default": KEY_A},
	{"action": &"move_right",          "label": "Move Right",            "category": "Movement",   "default": KEY_D},
	{"action": &"sprint",              "label": "Sprint",                "category": "Movement",   "default": KEY_SHIFT},
	{"action": &"jump",                "label": "Jump",                  "category": "Movement",   "default": KEY_SPACE},
	{"action": &"crouch",              "label": "Crouch",                "category": "Movement",   "default": KEY_CTRL},
	{"action": &"dodge_roll",          "label": "Dodge Roll",            "category": "Movement",   "default": KEY_C},
	# Climb defaults to X — it overlaps build-mode's "Rotate Object Right" (also X) only across modes
	# that never read input at the same time (build mode owns its own input path); both are rebindable.
	{"action": &"climb",               "label": "Climb (Palms)",         "category": "Movement",   "default": KEY_X},
	{"action": &"reload",              "label": "Reload Weapon",         "category": "Combat",     "default": KEY_R},
	{"action": &"drop_weapon",         "label": "Drop Weapon",           "category": "Combat",     "default": KEY_G},
	{"action": &"toggle_camera_mode",  "label": "Cycle Camera View",     "category": "Camera",     "default": KEY_V},
	{"action": &"camera_rotate_left",  "label": "Rotate Camera Left",    "category": "Camera",     "default": UNBOUND},
	{"action": &"camera_rotate_right", "label": "Rotate Camera Right",   "category": "Camera",     "default": UNBOUND},
	{"action": &"interact",            "label": "Interact",              "category": "World",      "default": KEY_E},
	{"action": &"open_inventory",      "label": "Open CyberGIRL",        "category": "World",      "default": KEY_I},
	{"action": &"open_character",      "label": "Character Level",       "category": "World",      "default": KEY_P},
	{"action": &"toggle_favorites",    "label": "Quick Favorites",       "category": "World",      "default": KEY_Q},
	{"action": &"favorites_cycle_tab", "label": "Favorites: Next Tab",    "category": "World",      "default": KEY_TAB},
	{"action": &"emote_wave",          "label": "Wave (Emote)",          "category": "World",      "default": KEY_T},
	{"action": &"rochester_autopilot", "label": "Waypoint Autopilot (Rochester)", "category": "Driving", "default": KEY_K},
	{"action": &"rochester_vehicle_radio", "label": "Next Vehicle Radio Station", "category": "Driving", "default": KEY_U},
	{"action": &"rochester_cruise_cap", "label": "Cruise Cap (Rochester)", "category": "Driving", "default": KEY_J},
	{"action": &"build_toggle",        "label": "Toggle Build Mode",     "category": "Build Mode", "default": KEY_B},
	{"action": &"build_fly_toggle",    "label": "Toggle Fly (Build)",    "category": "Build Mode", "default": KEY_SPACE},
	{"action": &"fly_up",              "label": "Fly Up (Build)",        "category": "Build Mode", "default": KEY_R},
	{"action": &"fly_down",            "label": "Fly Down (Build)",      "category": "Build Mode", "default": KEY_F},
	{"action": &"build_rotate_left",   "label": "Rotate Object Left",    "category": "Build Mode", "default": KEY_Z},
	{"action": &"build_rotate_right",  "label": "Rotate Object Right",   "category": "Build Mode", "default": KEY_X},
	{"action": &"build_overlay_cycle", "label": "Cycle Mask Overlays",   "category": "Build Mode", "default": KEY_G},
]

## action(StringName) → current keycode(int). The live source of truth, mirrored into InputMap.
var _current: Dictionary = {}

func _ready() -> void:
	_seed_defaults()
	_load_overrides()
	_apply_all()


# ---------------------------------------------------------------------------
# Startup
# ---------------------------------------------------------------------------

## Seeds _current from the action defaults, ensuring every managed action exists in InputMap.
func _seed_defaults() -> void:
	for entry: Dictionary in ACTIONS:
		var action: StringName = entry["action"]
		_current[action] = int(entry["default"])
		if not InputMap.has_action(action):
			InputMap.add_action(action)


## Overlays the saved per-user keycodes on top of the defaults. Silently ignores unknown
## actions and malformed data so a hand-edited or corrupt file can never crash startup.
func _load_overrides() -> void:
	if not FileAccess.file_exists(KEYBINDS_FILE):
		return
	var file: FileAccess = FileAccess.open(KEYBINDS_FILE, FileAccess.READ)
	if file == null:
		push_warning("KeybindManager: cannot read '%s'" % KEYBINDS_FILE)
		return
	var text: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return
	var data: Dictionary = parsed as Dictionary
	for key: Variant in data:
		var action: StringName = StringName(str(key))
		if _current.has(action):
			_current[action] = int(data[key])


## Rewrites every managed action's InputMap events from _current.
func _apply_all() -> void:
	for action: StringName in _current:
		_apply(action)


## Rewrites a single action's InputMap event to the keycode held in _current, clearing any prior
## events. An UNBOUND action is left with no events so it never fires.
func _apply(action: StringName) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	InputMap.action_erase_events(action)
	var keycode: int = int(_current.get(action, UNBOUND))
	if keycode != UNBOUND:
		var event := InputEventKey.new()
		event.keycode = keycode as Key
		InputMap.action_add_event(action, event)


# ---------------------------------------------------------------------------
# Public API (Controls panel)
# ---------------------------------------------------------------------------

## The managed action descriptors, in display order. Deep copy — safe to iterate and keep.
func get_actions() -> Array[Dictionary]:
	return ACTIONS.duplicate(true)

## Current keycode bound to `action` (UNBOUND when none, or when the action isn't managed).
func get_keycode(action: StringName) -> int:
	return int(_current.get(action, UNBOUND))

## Human-readable label for the key currently bound to `action` ("Unbound" when none).
func get_key_label(action: StringName) -> String:
	return keycode_label(get_keycode(action))

## Human-readable label for any keycode ("Unbound" for UNBOUND / 0).
static func keycode_label(keycode: int) -> String:
	if keycode == UNBOUND:
		return "Unbound"
	return OS.get_keycode_string(keycode as Key)

## The managed action (other than `except`) that currently holds `keycode`, or &"" when none.
func action_using(keycode: int, except: StringName = &"") -> StringName:
	if keycode == UNBOUND:
		return &""
	for action: StringName in _current:
		if action != except and int(_current[action]) == keycode:
			return action
	return &""

## Binds `keycode` to `action`. If another managed action already holds that key, that other
## action is unbound first so a key is never double-assigned (the displaced row then reads
## "Unbound" until the player rebinds it). Persists and signals every affected action. No-op for
## an unmanaged action.
func rebind(action: StringName, keycode: int) -> void:
	if not _current.has(action):
		return
	var displaced: StringName = action_using(keycode, action)
	if displaced != &"":
		_current[displaced] = UNBOUND
		_apply(displaced)
	_current[action] = keycode
	_apply(action)
	_save()
	if displaced != &"":
		binding_changed.emit(displaced)
	binding_changed.emit(action)

## Clears `action`'s binding (sets it to Unbound). Persists and signals.
func unbind(action: StringName) -> void:
	if not _current.has(action):
		return
	_current[action] = UNBOUND
	_apply(action)
	_save()
	binding_changed.emit(action)

## Restores a single action to its shipped default. Persists and signals. No-op when unmanaged.
func reset_action(action: StringName) -> void:
	var default: int = _default_for(action)
	if default < 0:
		return
	_current[action] = default
	_apply(action)
	_save()
	binding_changed.emit(action)

## Restores every managed action to its shipped default. Persists, then signals once with an
## empty action so a listening panel rebuilds every row in one pass.
func reset_all() -> void:
	for entry: Dictionary in ACTIONS:
		_current[entry["action"]] = int(entry["default"])
	_apply_all()
	_save()
	binding_changed.emit(&"")

## The shipped default keycode for `action`, or -1 when it isn't a managed action.
func _default_for(action: StringName) -> int:
	for entry: Dictionary in ACTIONS:
		if entry["action"] == action:
			return int(entry["default"])
	return -1


# ---------------------------------------------------------------------------
# Persistence
# ---------------------------------------------------------------------------

## Writes the full set of managed bindings to disk as { action_string: keycode }. Defaults are
## written too, so an explicit reset-to-default still records the choice and the file is the
## complete current state. Small file, fully rewritten each save.
func _save() -> void:
	DirAccess.make_dir_recursive_absolute(SETTINGS_DIR)
	var file: FileAccess = FileAccess.open(KEYBINDS_FILE, FileAccess.WRITE)
	if file == null:
		push_warning("KeybindManager: cannot write '%s'" % KEYBINDS_FILE)
		return
	var out: Dictionary = {}
	for action: StringName in _current:
		out[str(action)] = int(_current[action])
	file.store_string(JSON.stringify(out, "\t"))
	file.close()
