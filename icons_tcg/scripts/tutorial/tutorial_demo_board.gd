## Tutorial popup board: real CardSlots backed by a private production match.
## Scenario data supplies a starting position and actions. The manager supplies every outcome.
class_name TutorialDemoBoard
extends Control

const DemoMatch = preload("res://icons_tcg/scripts/tutorial/tutorial_demo_match.gd")
var simulation = DemoMatch.new()

## Seconds a step holds when it carries no "t" of its own, and the hold between loops.
const DEFAULT_STEP_SECONDS: float = 1.0
const LOOP_PAUSE_SECONDS: float = 1.6

## Square side bounds for the demo slots (the real board floors at CardSlot.MIN_SLOT_PX).
const MIN_SQUARE: float = CardSlot.MIN_SLOT_PX
const MAX_SQUARE: float = 170.0

## Gap between slots inside a rank, and between ranks.
const SLOT_SEPARATION: int = 6
const RANK_SEPARATION: int = 10

const SLOTS_PER_RANK: int = 5
## Which cell of the enemy BACK rank the identity square occupies. Centre of five, matching the
## real board's back row (`[Icon][Icon][Identity][Icon][Icon]`).
const FACE_CELL: int = 2

## Dark table felt behind the two ranks so the demo reads as a board, not floating cards.
const BOARD_BG: Color = Color(0.05, 0.07, 0.05)

var _demo: Dictionary = {}

## Slot address ("e0", "a3") → CardSlot. The face square is tracked separately.
var _slots: Dictionary = {}
## Slot address → TCGCardInstance currently displayed (absent = empty).
var _cards: Dictionary = {}

var _enemy_back_rank: HBoxContainer = null
var _enemy_rank: HBoxContainer = null
var _ally_rank: HBoxContainer = null
## Identity squares sit between Icon slots whenever that side's back row is shown.
var _face: IdentitySquare = null
var _ally_face: IdentitySquare = null
var _face_hp: int = 20
var _face_max_hp: int = 20
var _caption: Label = null

var _arrows: AttackArrowsOverlay = null
var _floats: FloatingCombatText = null

var _steps: Array = []
var _step_index: int = 0
var _step_timer: float = 0.0

## Configures and starts the loop. `demo` is a TutorialLevels demo dictionary.
## The opening scenario is only populated once this board is INSIDE the tree: a CardSlot builds
## its internals in _ready, so displaying a card on a detached slot dereferences null children.
func setup(demo: Dictionary) -> void:
	_demo = demo
	_build_ui()
	_steps = demo.get("steps", [])
	_step_index = 0
	_step_timer = DEFAULT_STEP_SECONDS
	if is_inside_tree():
		_populate()
	else:
		# ready fires after the children's own _ready, so the slots are built by then.
		ready.connect(_populate, CONNECT_ONE_SHOT)

func _build_ui() -> void:
	var frame: PanelContainer = PanelContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = BOARD_BG
	style.border_color = Color(0.28, 0.32, 0.28)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 10
	style.content_margin_bottom = 8
	frame.add_theme_stylebox_override("panel", style)
	add_child(frame)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", RANK_SEPARATION)
	frame.add_child(column)

	# Preserve match-board row order; include back rows only when the scenario needs them.
	if _has_back_rank():
		_enemy_back_rank = _build_enemy_back_rank()
		column.add_child(_enemy_back_rank)
	_enemy_rank = _build_rank(false)
	column.add_child(_enemy_rank)
	_ally_rank = _build_rank(true)
	column.add_child(_ally_rank)
	if not _demo.get("ally_back", []).is_empty():
		var back := _empty_rank()
		for i: int in SLOTS_PER_RANK:
			if i == FACE_CELL:
				_ally_face = IdentitySquare.new()
				_ally_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
				back.add_child(_ally_face)
			else:
				back.add_child(_make_slot(i, true, "c%d" % i))
		column.add_child(back)

	# Caption under the board: what this beat of the loop is showing. Restated by "caption" steps.
	_caption = Label.new()
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITextStandard.attach(_caption, UITextStandard.Role.CAPTION,
		{"base_size": UITouch.font_px(18), "color": Color(0.82, 0.78, 0.55)})
	column.add_child(_caption)

	# Overlays over the whole demo: tracers below numbers, both mouse-transparent.
	_arrows = AttackArrowsOverlay.new()
	_arrows.set_anchors_preset(Control.PRESET_FULL_RECT)
	_arrows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_arrows.z_index = 5
	add_child(_arrows)

	_floats = FloatingCombatText.new()
	_floats.set_anchors_preset(Control.PRESET_FULL_RECT)
	_floats.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_floats.z_index = 6
	add_child(_floats)

	# Square the slots to the width they end up with, and again on every resize.
	resized.connect(_apply_square_sizes)
	_apply_square_sizes.call_deferred()

## The scenario registry enables this for enemy Icons or a direct-player attack example.
func _has_back_rank() -> bool:
	return bool(_demo.get("enemy_face", false))


## One rank of five square CardSlots, centred in the board.
func _build_rank(is_ally: bool) -> HBoxContainer:
	var rank: HBoxContainer = _empty_rank()
	for i: int in SLOTS_PER_RANK:
		rank.add_child(_make_slot(i, is_ally, ("a%d" if is_ally else "e%d") % i))
	return rank


## The enemy BACK rank: four Icon slots around the identity square in the centre cell, laid out
## exactly as the real board's back row is. Its slots are addressed "b0","b1","b3","b4" — "b2" is
## the identity square, which steps reach as "eface".
func _build_enemy_back_rank() -> HBoxContainer:
	var rank: HBoxContainer = _empty_rank()
	for i: int in SLOTS_PER_RANK:
		if i == FACE_CELL:
			rank.add_child(_build_face_square())
		else:
			rank.add_child(_make_slot(i, false, "b%d" % i))
	return rank


func _empty_rank() -> HBoxContainer:
	var rank: HBoxContainer = HBoxContainer.new()
	rank.add_theme_constant_override("separation", SLOT_SEPARATION)
	rank.alignment = BoxContainer.ALIGNMENT_CENTER
	return rank


func _make_slot(index: int, is_ally: bool, addr: String) -> CardSlot:
	var slot: CardSlot = CardSlot.new()
	# A demo shows the SAME card in both stances to explain the difference between them, so its
	# content must not resize when the stance flips — see CardSlot.stance_locked_scale.
	slot.stance_locked_scale = true
	slot.slot_index = index
	slot.is_front_row = addr.begins_with("a") or addr.begins_with("e")
	slot.is_player = is_ally
	# Display-only: the demo never routes clicks/hovers, so the slot must not eat the
	# popup's mouse events (its signals are unconnected anyway).
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_slots[addr] = slot
	return slot

## The trainer's identity square — a REAL IdentitySquare, the same widget the match board uses,
## carrying the trainer's guild colours, its profile picture and its live HP bar. It was a
## hand-rolled red tile with a "TRAINER" caption on it, which taught the player to look for
## something the game never shows them. Addressable in steps as "eface".
##
## Built BARE here and dressed in _configure_face() from _populate(): an IdentitySquare assembles
## its own children in `_ready`, so anything set on it before it is in the tree writes to nulls and
## is then overwritten by the build it beat.
func _build_face_square() -> IdentitySquare:
	_face_max_hp = int(_demo.get("face_max_hp", _demo.get("face_hp", 20)))
	_face_hp = int(_demo.get("face_hp", _face_max_hp))
	_face = IdentitySquare.new()
	# Display-only, like the slots: no clicks, no hovers, nothing to route.
	_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return _face


## Guild colours, profile picture, name strip and HP bar. Safe to re-run — _populate() calls it on
## every loop of the demo, which is also what resets the HP bar between passes.
func _configure_face() -> void:
	if _ally_face != null:
		_ally_face.setup(Constants.GuildFaction.IMPERIAL_LEGION, simulation.manager.board_state.player_max_hp, true)
		_ally_face.set_bottom_label("YOU")
	if _face == null or not _face.is_inside_tree():
		return
	_face.setup(int(_demo.get("face_guild", Constants.GuildFaction.IMPERIAL_LEGION)) as Constants.GuildFaction,
		maxi(_face_max_hp, 1), false)
	var profile_id: StringName = StringName(str(_demo.get("face_profile", "")))
	if profile_id != &"":
		_face.set_profile_texture(CardDatabase.get_card_texture(profile_id))
	if _demo.has("face_name"):
		_face.set_bottom_label(str(_demo["face_name"]))
	_update_face_hp()

func _update_face_hp() -> void:
	if _face != null and _face.is_inside_tree():
		_face.update_hp(maxi(_face_hp, 0), maxi(_face_max_hp, 1))

## Pins every slot (and the identity square) to one shared square side derived from the rank width,
## mirroring the real board's square-height pass — a CardSlot's height is not self-supporting.
## Every rank is SLOTS_PER_RANK cells wide: the identity square is one of the five,
## not a sixth tacked on the end, so the ranks stay aligned column for column.
func _apply_square_sizes() -> void:
	if _enemy_rank == null:
		return
	var usable: float = size.x - 20.0 - SLOT_SEPARATION * (SLOTS_PER_RANK - 1)
	var ranks: int = 2 + int(_has_back_rank()) + int(not _demo.get("ally_back", []).is_empty())
	var height_limit: float = (get_viewport_rect().size.y * 0.46 - 52.0) / float(ranks)
	var side: float = clampf(minf(usable / SLOTS_PER_RANK, height_limit), MIN_SQUARE, MAX_SQUARE)
	for addr: String in _slots:
		(_slots[addr] as CardSlot).custom_minimum_size = Vector2(side, side)
	if _face != null:
		_face.custom_minimum_size = Vector2(side, side)
	if _ally_face != null:
		_ally_face.custom_minimum_size = Vector2(side, side)
	# The demo's own height follows: every rank, the gaps between them, the caption band and the
	# frame margins.
	custom_minimum_size.y = side * float(ranks) + RANK_SEPARATION * float(ranks - 1) + 52.0

func _populate() -> void:
	_arrows.clear_all()
	for slot: CardSlot in _slots.values():
		slot.clear_display()
		slot.set_attackable(false)
		slot.set_highlight("none")
	simulation.setup(_demo)
	_cards = simulation.cards
	_face_hp = simulation.manager.board_state.opponent_hp
	_configure_face()
	_caption.text = _caption_text(str(_demo.get("caption", "")))
	_refresh_all()

func _exit_tree() -> void:
	simulation.close()

func _caption_text(text: String) -> String:
	return TutorialLevels.resolve_input_verbs(text).replace("{SP}", str(simulation.manager.active_spawn_points))

func _refresh_all() -> void:
	for address: String in _slots:
		var slot: CardSlot = _slots[address]
		if _cards.has(address):
			slot.update_display(_cards[address])
		else:
			slot.clear_display()
	_face_hp = simulation.manager.board_state.opponent_hp
	_update_face_hp()

func _center_of(address: String) -> Vector2:
	if address == "eface" and _face != null:
		return _face.get_global_rect().get_center()
	if _slots.has(address):
		return (_slots[address] as CardSlot).get_global_rect().get_center()
	return get_global_rect().get_center()

func _process(delta: float) -> void:
	if _steps.is_empty() or not is_visible_in_tree():
		return
	_step_timer -= delta
	if _step_timer > 0.0:
		return
	if _step_index >= _steps.size():
		_populate()
		_step_index = 0
		_step_timer = DEFAULT_STEP_SECONDS
		return
	var step: Dictionary = _steps[_step_index]
	_step_index += 1
	_execute_step(step)
	_step_timer = float(step.get("t", DEFAULT_STEP_SECONDS))
	if _step_index >= _steps.size():
		_step_timer += LOOP_PAUSE_SECONDS

## Only captions and selection highlights are authored presentation. Gameplay is delegated.
func _execute_step(step: Dictionary) -> bool:
	var op: String = str(step.get("do", ""))
	if op == "caption":
		_caption.text = _caption_text(str(step.get("text", "")))
		return true
	if op == "highlight":
		var at: String = str(step.get("at", ""))
		if at.is_empty():
			for slot: CardSlot in _slots.values():
				slot.set_highlight("none")
		else:
			(_slots[at] as CardSlot).set_highlight(str(step.get("kind", "none")))
		return true
	var before: Dictionary = {}
	for address: String in _cards:
		var card: TCGCardInstance = _cards[address]
		before[address] = {"hp": card.current_hp, "shield": card.current_shield,
			"attack": card.get_effective_attack(), "speed": card.get_effective_speed()}
	var ok: bool = simulation.execute(step)
	_cards = simulation.cards
	_refresh_all()
	var hit_addresses: Array[String] = []
	for event: Dictionary in simulation.events:
		var to: String = str(event["to"])
		hit_addresses.append(to)
		_arrows.add_flash_arrow(_center_of(str(event["from"])), _center_of(to),
			int(event["damage"]), int(event["element"]) as Constants.ElementType,
			Vector2.ZERO, 1.0, ProjectileShape.Kind.AUTO, 1.0, int(event["attack_type"]))
		_float_at(to, str(event["text"]), Constants.ELEMENT_COLORS.get(event["element"], Color.WHITE))
	# Equip, upkeep and aura changes use before/after state, including exact caps and decay.
	for address: String in before:
		if not _cards.has(address):
			if address not in hit_addresses:
				_float_at(address, "DEFEATED", Color("#FF6B6B"))
			continue
		if address in hit_addresses:
			continue
		var card: TCGCardInstance = _cards[address]
		var changes: Array[String] = []
		for field: String in ["hp", "shield", "attack", "speed"]:
			var value: int = card.current_hp if field == "hp" else card.current_shield if field == "shield" else card.get_effective_attack() if field == "attack" else card.get_effective_speed()
			var difference: int = value - int(before[address][field])
			if difference != 0:
				var label: String = {"hp": "HP", "shield": "SHD", "attack": "DMG", "speed": "SPD"}[field]
				changes.append("%+d %s" % [difference, label])
		if not changes.is_empty():
			_float_at(address, " / ".join(changes), Color.WHITE)
	if op in ["cast", "equip", "spawn"]:
		var definition: CardDefinition = CardDatabase.get_card(StringName(step["card"]))
		_caption.text = definition.card_name
	return ok

func _float_at(address: String, text: String, color: Color) -> void:
	_floats.spawn_text(_center_of(address), text, color, 1.25)
