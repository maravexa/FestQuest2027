## TutorialDemoBoard — the looping mini board embedded in a TutorialPopup.
##
## Ranks of five REAL CardSlots loaded with real TCGCardInstances and driven through a scripted
## step list that replays one mechanic over and over — an animated-gif demonstration rendered by
## the live game widgets, so a burn pip, a stance flip or a tracer looks exactly like it will on
## the real board. Attack tracers reuse AttackArrowsOverlay (shape AUTO, so melee/ranged/spell draw
## their real silhouettes) and numbers reuse FloatingCombatText.
##
## TWO SHAPES, chosen by whether the scenario sets `enemy_face`:
##
##   two ranks   — enemy row over ally row. The default, and all a mechanic between two creatures
##                 needs.
##   three ranks — enemy BACK row over enemy FRONT row over ally row, mirroring the real board read
##                 outward from the player: your line, their line, and behind it the backline you
##                 are trying to reach. The enemy identity square sits in the CENTRE cell of that
##                 back rank, exactly where the real board puts it, and is a real IdentitySquare
##                 carrying the trainer's own profile picture — not a stand-in tile. This is what
##                 "attack the player" is actually asking the player to look at, so it has to look
##                 like the thing.
##
## The scenario/step vocabulary is documented on TutorialLevels (the only author of these
## dictionaries). Slot addresses: "e0".."e4" (enemy front rank), "a0".."a4" (ally rank),
## "b0","b1","b3","b4" (enemy back rank, three-rank shape only — "b2" is the identity square and
## is addressed as "eface" instead).
##
## Purely presentational: instances here belong to no match, no board state, and no manager —
## mutating their HP/stacks/stance only repaints the demo. When the step list runs out the
## scenario is rebuilt from scratch and the loop restarts.
class_name TutorialDemoBoard
extends Control

## Seconds a step holds when it carries no "t" of its own, and the hold between loops.
const DEFAULT_STEP_SECONDS: float = 1.0
const LOOP_PAUSE_SECONDS: float = 1.6

## Square side bounds for the demo slots (the real board floors at CardSlot.MIN_SLOT_PX).
const MIN_SQUARE: float = 64.0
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
## The trainer's identity square (three-rank shape only), addressed in steps as "eface".
var _face: IdentitySquare = null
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

	# Top to bottom: the enemy BACK rank (only in the three-rank shape), the enemy front rank, then
	# yours — the real board's reading order, so a demo of "reach past their line" points the way
	# the player will actually be looking.
	if _has_back_rank():
		_enemy_back_rank = _build_enemy_back_rank()
		column.add_child(_enemy_back_rank)
	_enemy_rank = _build_rank(false)
	column.add_child(_enemy_rank)
	_ally_rank = _build_rank(true)
	column.add_child(_ally_rank)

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

## Whether this scenario uses the three-rank shape. Driven off `enemy_face` because the identity
## square is the only reason to draw the enemy's back rank at all.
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
	slot.is_front_row = not addr.begins_with("b")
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
## Every rank is SLOTS_PER_RANK cells wide in both shapes: the identity square is one of the five,
## not a sixth tacked on the end, so the ranks stay aligned column for column.
func _apply_square_sizes() -> void:
	if _enemy_rank == null:
		return
	var usable: float = size.x - 20.0 - SLOT_SEPARATION * (SLOTS_PER_RANK - 1)
	var side: float = clampf(usable / SLOTS_PER_RANK, MIN_SQUARE, MAX_SQUARE)
	for addr: String in _slots:
		(_slots[addr] as CardSlot).custom_minimum_size = Vector2(side, side)
	if _face != null:
		_face.custom_minimum_size = Vector2(side, side)
	# The demo's own height follows: every rank, the gaps between them, the caption band and the
	# frame margins.
	var ranks: int = 3 if _has_back_rank() else 2
	custom_minimum_size.y = side * float(ranks) + RANK_SEPARATION * float(ranks - 1) + 52.0

# ---------------------------------------------------------------------------
# Scenario
# ---------------------------------------------------------------------------

## (Re)builds the opening scenario: clears every slot and instantiates the authored creatures
## fresh, so each loop of the steps starts from the same board.
func _populate() -> void:
	_arrows.clear_all()
	for addr: String in _slots:
		var slot: CardSlot = _slots[addr]
		slot.clear_display()
		slot.set_attackable(false)
		slot.set_highlight("none")
	_cards.clear()
	_face_hp = int(_demo.get("face_hp", _face_max_hp))
	_configure_face()
	_caption.text = TutorialLevels.resolve_input_verbs(str(_demo.get("caption", "")))
	for entry: Dictionary in _demo.get("enemy", []):
		_place_entry(entry, "e%d")
	for entry: Dictionary in _demo.get("enemy_back", []):
		_place_entry(entry, "b%d")
	for entry: Dictionary in _demo.get("ally", []):
		_place_entry(entry, "a%d")

## `addr_format` picks the rank ("a%d" ally, "e%d" enemy front, "b%d" enemy back).
func _place_entry(entry: Dictionary, addr_format: String) -> void:
	var addr: String = addr_format % int(entry.get("slot", 0))
	if not _slots.has(addr):
		push_warning("TutorialDemoBoard: no slot '%s' in this scenario's shape" % addr)
		return
	var inst: TCGCardInstance = _make_instance(entry, addr_format == "a%d")
	if inst == null:
		return
	_cards[addr] = inst
	_refresh(addr)

## A display-only card instance for the demo: awake, in the entry's stance (ATTACK by default —
## the upright portrait reads best in a five-wide rank), with optional HP override.
func _make_instance(entry: Dictionary, is_ally: bool) -> TCGCardInstance:
	var def: CardDefinition = CardDatabase.get_card(entry.get("card", &""))
	if def == null:
		push_warning("TutorialDemoBoard: unknown demo card '%s'" % [entry.get("card", &"")])
		return null
	var inst: TCGCardInstance = TCGCardInstance.create_from_definition(def, is_ally)
	inst.creature_state = Constants.CreatureState.AWAKE
	inst.stance = int(entry.get("stance", Constants.Stance.ATTACK)) as Constants.Stance
	if entry.has("hp"):
		inst.max_hp = int(entry["hp"])
		inst.current_hp = inst.max_hp
	if bool(entry.get("undead", false)):
		inst.current_living_type = Constants.LivingType.UNDEAD
	return inst

func _refresh(addr: String) -> void:
	var slot: CardSlot = _slots.get(addr, null)
	if slot == null:
		return
	var inst: TCGCardInstance = _cards.get(addr, null)
	if inst == null:
		slot.clear_display()
	else:
		slot.update_display(inst)

## Screen-space centre of a slot address (or the identity square) for tracers and floating numbers.
func _center_of(addr: String) -> Vector2:
	if addr == "eface" and _face != null:
		return _face.get_global_rect().get_center()
	var slot: CardSlot = _slots.get(addr, null)
	if slot != null:
		return slot.get_global_rect().get_center()
	return get_global_rect().get_center()

# ---------------------------------------------------------------------------
# Step loop
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if _steps.is_empty() or not is_visible_in_tree():
		return
	_step_timer -= delta
	if _step_timer > 0.0:
		return
	if _step_index >= _steps.size():
		# Loop: rebuild the opening scenario and run the beats again.
		_populate()
		_step_index = 0
		_step_timer = DEFAULT_STEP_SECONDS
		return
	var step: Dictionary = _steps[_step_index]
	_step_index += 1
	_execute_step(step)
	_step_timer = float(step.get("t", DEFAULT_STEP_SECONDS))
	# The last beat holds a little longer so the pay-off is readable before the reset.
	if _step_index >= _steps.size():
		_step_timer += LOOP_PAUSE_SECONDS

func _execute_step(step: Dictionary) -> void:
	var at: String = str(step.get("at", ""))
	match str(step.get("do", "")):
		"attack":
			_step_attack(step)
		"heal":
			var inst: TCGCardInstance = _cards.get(at, null)
			var amount: int = int(step.get("amount", 1))
			if inst != null:
				inst.current_hp = mini(inst.current_hp + amount, inst.max_hp)
				_refresh(at)
			_float_at(at, "+%d" % amount, Constants.ELEMENT_COLORS.get(Constants.ElementType.HEAL, Color.GREEN))
		"stacks":
			_step_stacks(step, at)
		"hp":
			_step_hp(step, at)
		"shield":
			var inst: TCGCardInstance = _cards.get(at, null)
			if inst != null:
				inst.current_shield = maxi(inst.current_shield + int(step.get("delta", 0)), 0)
				_refresh(at)
			_float_step_text(step, at)
		"buff":
			var inst: TCGCardInstance = _cards.get(at, null)
			if inst != null:
				match str(step.get("stat", "attack")):
					"attack":
						inst.current_attack = maxi(inst.current_attack + int(step.get("delta", 0)), 0)
					"speed":
						inst.current_speed = maxi(inst.current_speed + int(step.get("delta", 0)), 0)
					"defense":
						inst.current_defense = maxi(inst.current_defense + int(step.get("delta", 0)), 0)
				_refresh(at)
			_float_step_text(step, at)
		"stance":
			var inst: TCGCardInstance = _cards.get(at, null)
			if inst != null:
				inst.stance = int(step.get("stance", Constants.Stance.ATTACK)) as Constants.Stance
				_refresh(at)
		"stun":
			var inst: TCGCardInstance = _cards.get(at, null)
			if inst != null:
				inst.is_stunned = true
				_refresh(at)
			_float_step_text(step, at, "STUNNED", Color("#E8B923"))
		"unstun":
			var inst: TCGCardInstance = _cards.get(at, null)
			if inst != null:
				inst.is_stunned = false
				_refresh(at)
		"wake":
			var inst: TCGCardInstance = _cards.get(at, null)
			if inst != null:
				inst.creature_state = Constants.CreatureState.AWAKE
				_refresh(at)
		"spawn":
			var is_ally: bool = at.begins_with("a")
			var inst: TCGCardInstance = _make_instance(step, is_ally)
			if inst != null:
				# Spawns land asleep like the real thing unless the step wakes them itself.
				if not bool(step.get("awake", false)) and not step.has("stance"):
					inst.creature_state = Constants.CreatureState.SLEEPING
				_cards[at] = inst
				_refresh(at)
		"kill":
			_cards.erase(at)
			_refresh(at)
			_float_at(at, "DESTROYED", Color("#FF6B6B"))
		"float":
			_float_step_text(step, at)
		"caption":
			_caption.text = TutorialLevels.resolve_input_verbs(str(step.get("text", "")))
		"highlight":
			_step_highlight(step, at)
		"wait":
			pass

## A "highlight" beat. `kind` names a CardSlot highlight ("selected" is the pale-yellow ring a
## clicked attacker wears, "valid_target" the red ring its legal targets wear) or "attackable" for
## the slot's own attack indicator. "none" clears both, and an EMPTY `at` clears every slot on the
## board — which is what lets a round-robin script hand the selection from one attacker to the next
## without listing every square it has to un-light.
func _step_highlight(step: Dictionary, at: String) -> void:
	var kind: String = str(step.get("kind", "valid_target"))
	if at.is_empty():
		for addr: String in _slots:
			_apply_highlight(_slots[addr], "none")
		return
	var slot: CardSlot = _slots.get(at, null)
	if slot != null:
		_apply_highlight(slot, kind)


func _apply_highlight(slot: CardSlot, kind: String) -> void:
	slot.set_attackable(kind == "attackable")
	# "attackable" is drawn by the indicator above, not by the panel ring — keep the ring clear so
	# the two never stack into a double outline.
	slot.set_highlight("none" if kind == "attackable" else kind)


## An "attack" beat: real tracer (AUTO shape, so the attack type draws its own silhouette),
## an element-coloured damage number on the target, and the HP/shield mutation behind it.
func _step_attack(step: Dictionary) -> void:
	var from: String = str(step.get("from", "a0"))
	var to: String = str(step.get("to", "e0"))
	var dmg: int = int(step.get("dmg", 1))
	var element: Constants.ElementType = int(step.get("element", Constants.ElementType.PHYSICAL)) as Constants.ElementType
	var attack_type: int = int(step.get("attack_type", -1))
	_arrows.add_flash_arrow(_center_of(from), _center_of(to), dmg, element,
		Vector2.ZERO, 1.0, ProjectileShape.Kind.AUTO, 1.0, attack_type)
	var color: Color = Constants.ELEMENT_COLORS.get(element, Color.WHITE)
	var is_heal_hit: bool = element == Constants.ElementType.HEAL

	if to == "eface":
		_face_hp = maxi(_face_hp - dmg, 0)
		_update_face_hp()
		_float_at(to, "-%d" % dmg, Color.WHITE)
		return

	var inst: TCGCardInstance = _cards.get(to, null)
	if inst != null and dmg > 0:
		# HEAL beats resolve through the shared matrix (Key Invariant #1) rather than a local
		# "not undead" test, so the lesson demonstrates the same rule the live engine applies:
		# Living is healed, Undead is damaged, and Mech is untouched. Read `current_living_type`
		# directly — the demo overrides that field without setting the instance's override flag,
		# so get_effective_living_type() would report the definition's type and miss the undead beat.
		var resolved: int = HealResolver.resolve_heal(dmg, inst.current_living_type) if is_heal_hit else -dmg
		if resolved > 0:
			inst.current_hp = mini(inst.current_hp + resolved, inst.max_hp)
			_float_at(to, "+%d" % resolved, color)
		elif resolved < 0:
			var incoming: int = -resolved
			var absorbed: int = mini(inst.current_shield, incoming)
			# True-damage-style beats (poison, assassinate) are authored against unshielded or
			# already-shredded targets, so the plain shield-first order reads correctly here.
			inst.current_shield -= absorbed
			inst.current_hp = maxi(inst.current_hp - (incoming - absorbed), 0)
			_float_at(to, "-%d" % incoming, color)
		_refresh(to)
	elif dmg > 0:
		_float_at(to, "-%d" % dmg, color)

func _step_stacks(step: Dictionary, at: String) -> void:
	var inst: TCGCardInstance = _cards.get(at, null)
	if inst == null:
		return
	var element: Constants.ElementType = int(step.get("element", Constants.ElementType.FIRE)) as Constants.ElementType
	var delta: int = int(step.get("count", 1))
	var next: int = maxi(int(inst.element_stacks.get(element, 0)) + delta, 0)
	if next == 0:
		inst.element_stacks.erase(element)
	else:
		inst.element_stacks[element] = next
	_refresh(at)
	if delta > 0:
		_float_at(at, "+%s" % Constants.element_pip_label(element, delta),
			Constants.ELEMENT_COLORS.get(element, Color.WHITE))

func _step_hp(step: Dictionary, at: String) -> void:
	var inst: TCGCardInstance = _cards.get(at, null)
	if inst != null:
		var delta: int = int(step.get("delta", 0))
		if bool(step.get("max", false)):
			inst.max_hp = maxi(inst.max_hp + delta, 1)
		inst.current_hp = clampi(inst.current_hp + delta, 0, inst.max_hp)
		_refresh(at)
	_float_step_text(step, at)

## Spawns the step's "float" text (with its "color" hex or "color_element") at an address.
## `fallback_text` covers steps whose float text is implicit (stun).
func _float_step_text(step: Dictionary, at: String, fallback_text: String = "", fallback_color: Color = Color.WHITE) -> void:
	var text: String = str(step.get("float", fallback_text))
	if text.is_empty():
		return
	var color: Color = fallback_color
	if step.has("color_element"):
		color = Constants.ELEMENT_COLORS.get(int(step["color_element"]), Color.WHITE)
	elif step.has("color"):
		color = Color(str(step["color"]))
	elif text.begins_with("-"):
		color = Color("#FF6B6B")
	elif text.begins_with("+"):
		color = Color("#22CC22")
	_float_at(at, text, color)

func _float_at(addr: String, text: String, color: Color) -> void:
	_floats.spawn_text(_center_of(addr), text, color, 1.25)
