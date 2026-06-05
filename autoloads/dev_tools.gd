# autoloads/dev_tools.gd
extends Node
## DevTools — the developer-tooling singleton. It owns three things:
##
##   1. The ProfileBar dev-console button toggle. The Mods submenu flips this on/off; every
##      ProfileBar across the title screens reads `is_button_visible()` and listens for
##      `button_visible_changed` to show or hide its ">_" Dev Console button. Hidden by
##      default so the button only appears once a developer opts in from the Mods menu.
##
##   2. The Deck Editor / Card Editor mod toggles. The Mods submenu flips these on/off; the
##      shared EditorNavBar (mounted on the Shop, Deck Builder, Deck Editor, and Card Editor
##      screens) reads `is_deck_editor_enabled()` / `is_card_editor_enabled()` and listens for
##      the matching `*_enabled_changed` signal to show or hide its DECK EDITOR / CARD EDITOR
##      navigation buttons. Both hidden by default — the editors are developer tools surfaced
##      only once opted in from the Mods menu.
##
##   3. A live in-memory game log. It subscribes to the platform SignalBus and records a
##      timestamped line for each notable event, capped to MAX_LINES. The Dev Console's
##      Log Viewer panel seeds itself from `get_log_text()` and appends every `line_logged`
##      so a developer can watch what the game is doing while playing.
##
## Standalone autoload — it depends only on SignalBus (registered before it), so its global
## identifier resolves cleanly from any script.

## Emitted when the ProfileBar dev-console button is toggled on/off from the Mods submenu.
signal button_visible_changed(button_visible: bool)

## Emitted when the Deck Editor mod toggle is flipped on/off from the Mods submenu.
signal deck_editor_enabled_changed(enabled: bool)

## Emitted when the Card Editor mod toggle is flipped on/off from the Mods submenu.
signal card_editor_enabled_changed(enabled: bool)

## Emitted for every line appended to the game log, so the Log Viewer can append it live.
signal line_logged(line: String)

## Cap on the retained log: older lines are dropped so the buffer never grows unbounded.
const MAX_LINES: int = 500

## Whether the ProfileBar should show its Dev Console button. Hidden by default.
var _button_visible: bool = false

## Whether the shared EditorNavBar should show its DECK EDITOR / CARD EDITOR buttons. Both
## hidden by default until enabled from the Mods submenu.
var _deck_editor_enabled: bool = false
var _card_editor_enabled: bool = false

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
# Deck Editor / Card Editor mod toggles (EditorNavBar button visibility)
# ---------------------------------------------------------------------------

func is_deck_editor_enabled() -> bool:
	return _deck_editor_enabled

## Sets whether the EditorNavBar shows its DECK EDITOR button, broadcasting the change so every
## live nav bar (and the Mods toggle's ON/OFF indicator) updates. No-op when unchanged.
func set_deck_editor_enabled(value: bool) -> void:
	if _deck_editor_enabled == value:
		return
	_deck_editor_enabled = value
	deck_editor_enabled_changed.emit(_deck_editor_enabled)

## Flips the Deck Editor toggle and returns the new state.
func toggle_deck_editor_enabled() -> bool:
	set_deck_editor_enabled(not _deck_editor_enabled)
	return _deck_editor_enabled

func is_card_editor_enabled() -> bool:
	return _card_editor_enabled

## Sets whether the EditorNavBar shows its CARD EDITOR button, broadcasting the change so every
## live nav bar (and the Mods toggle's ON/OFF indicator) updates. No-op when unchanged.
func set_card_editor_enabled(value: bool) -> void:
	if _card_editor_enabled == value:
		return
	_card_editor_enabled = value
	card_editor_enabled_changed.emit(_card_editor_enabled)

## Flips the Card Editor toggle and returns the new state.
func toggle_card_editor_enabled() -> bool:
	set_card_editor_enabled(not _card_editor_enabled)
	return _card_editor_enabled

# ---------------------------------------------------------------------------
# Consolidated dev-tools toggle (Mods submenu "DEV TOOLS" button)
# ---------------------------------------------------------------------------
# The Mods submenu surfaces a single DEV TOOLS toggle that gates all three developer tools
# at once — the ProfileBar dev console button plus the EditorNavBar's DECK EDITOR / CARD
# EDITOR buttons. These helpers drive the three underlying flags as a unit; each setter
# still emits its own *_changed signal, so EditorNavBar and ProfileBar keep reacting exactly
# as before.

## True only when ALL three developer tools are enabled — the state the DEV TOOLS toggle
## reports as "on".
func is_dev_tools_enabled() -> bool:
	return _button_visible and _deck_editor_enabled and _card_editor_enabled

## Enables or disables all three developer tools together. Each underlying setter is a no-op
## when its flag is already at value, so only the flags that actually change emit a signal.
func set_dev_tools_enabled(value: bool) -> void:
	set_button_visible(value)
	set_deck_editor_enabled(value)
	set_card_editor_enabled(value)

## Flips all three developer tools as a unit and returns the new combined state. Turns the
## whole set off when fully on; otherwise turns it on (so a partial state resolves to on).
func toggle_dev_tools_enabled() -> bool:
	var target: bool = not is_dev_tools_enabled()
	set_dev_tools_enabled(target)
	return target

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
