# autoloads/dev_tools.gd
extends Node
## DevTools — the developer-tooling singleton. It owns two things:
##
##   1. The ProfileBar dev-console button toggle. The Mods submenu flips this on/off; every
##      ProfileBar across the title screens reads `is_button_visible()` and listens for
##      `button_visible_changed` to show or hide its ">" Developer Console button. Hidden by
##      default so the button only appears once a developer opts in from the Mods menu.
##
##   2. A live in-memory game log. It subscribes to the platform SignalBus and records a
##      timestamped line for each notable event, capped to MAX_LINES. The Developer Console's
##      Log Viewer panel seeds itself from `get_log_text()` and appends every `line_logged`
##      so a developer can watch what the game is doing while playing.
##
## Standalone autoload — it depends only on SignalBus (registered before it), so its global
## identifier resolves cleanly from any script.

## Emitted when the ProfileBar dev-console button is toggled on/off from the Mods submenu.
signal button_visible_changed(button_visible: bool)

## Emitted for every line appended to the game log, so the Log Viewer can append it live.
signal line_logged(line: String)

## Cap on the retained log: older lines are dropped so the buffer never grows unbounded.
const MAX_LINES: int = 500

## Whether the ProfileBar should show its Developer Console button. Hidden by default.
var _button_visible: bool = false

## The retained game-log lines, oldest first.
var _lines: Array[String] = []

func _ready() -> void:
	_connect_signal_bus()
	log_line("DevTools", "Game log started.")

# ---------------------------------------------------------------------------
# ProfileBar dev-console button toggle
# ---------------------------------------------------------------------------

func is_button_visible() -> bool:
	return _button_visible

## Sets the dev-console button's visibility, broadcasting the change so every live ProfileBar
## (and the Mods toggle's ON/OFF indicator) updates. No-op when the state is unchanged.
func set_button_visible(value: bool) -> void:
	if _button_visible == value:
		return
	_button_visible = value
	button_visible_changed.emit(_button_visible)

## Flips the dev-console button's visibility and returns the new state.
func toggle_button_visible() -> bool:
	set_button_visible(not _button_visible)
	return _button_visible

# ---------------------------------------------------------------------------
# Game log
# ---------------------------------------------------------------------------

## Appends one timestamped line to the game log, trimming the oldest line once the buffer
## passes MAX_LINES, and emits `line_logged` so the Log Viewer can append it live.
func log_line(category: String, message: String) -> void:
	var stamp: String = Time.get_time_string_from_system()
	var line: String = "[%s] %s: %s" % [stamp, category, message]
	_lines.append(line)
	if _lines.size() > MAX_LINES:
		_lines.remove_at(0)
	line_logged.emit(line)

## The full retained log as a single newline-joined string — used to seed the Log Viewer.
func get_log_text() -> String:
	return "\n".join(_lines)

# ---------------------------------------------------------------------------
# SignalBus subscriptions — turn platform events into log lines
# ---------------------------------------------------------------------------

## Wires the live game log to the platform SignalBus. Each lambda matches its signal's arity
## and records a concise line. SignalBus is registered before DevTools, so it always resolves.
func _connect_signal_bus() -> void:
	SignalBus.mini_game_started.connect(func(game_id: StringName) -> void:
		log_line("Layer", "mini_game_started: %s" % game_id))
	SignalBus.mini_game_suspended.connect(func(game_id: StringName) -> void:
		log_line("Layer", "mini_game_suspended: %s" % game_id))
	SignalBus.mini_game_resumed.connect(func(game_id: StringName) -> void:
		log_line("Layer", "mini_game_resumed: %s" % game_id))
	SignalBus.layer_became_active.connect(func(layer_id: String, _ctx: Variant) -> void:
		log_line("Layer", "layer_became_active: %s" % layer_id))
	SignalBus.cyber_girl_opened.connect(func() -> void:
		log_line("CyberGIRL", "opened"))
	SignalBus.cyber_girl_closed.connect(func() -> void:
		log_line("CyberGIRL", "closed"))
	SignalBus.save_completed.connect(func(slot: int, success: bool) -> void:
		log_line("Save", "save_completed slot=%d success=%s" % [slot, success]))
	SignalBus.load_completed.connect(func(slot: int, success: bool) -> void:
		log_line("Save", "load_completed slot=%d success=%s" % [slot, success]))
	SignalBus.credits_changed.connect(func(new_total: int) -> void:
		log_line("Currency", "credits=%d" % new_total))
	SignalBus.doubloons_changed.connect(func(new_total_copper: int) -> void:
		log_line("Currency", "doubloons(copper)=%d" % new_total_copper))
	SignalBus.mod_loaded.connect(func(mod_id: StringName) -> void:
		log_line("Mod", "loaded: %s" % mod_id))
	SignalBus.mod_error.connect(func(mod_id: StringName, message: String) -> void:
		log_line("Mod", "error %s: %s" % [mod_id, message]))
	SignalBus.decryption_level_changed.connect(func(new_level: int) -> void:
		log_line("Decrypt", "level=%d" % new_level))
