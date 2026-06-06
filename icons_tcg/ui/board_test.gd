## BoardTest — test scene for verifying the new shared board UI components.
## Populates the board with test creatures in various states and displays all components.
extends Control

var _board: GameBoardController = null
var _hand_area: HandAreaController = null
var _combat_log: CombatLogController = null
var _bottom_bar: BottomBarController = null
var _board_state: TCGBoardState = null

func _ready() -> void:
	_build_layout()
	_populate_test_data()

func _build_layout() -> void:
	# Full screen dark background
	anchor_right = 1.0
	anchor_bottom = 1.0
	var bg: StyleBoxFlat = StyleBoxFlat.new()
	bg.bg_color = Color("#1A1A2E")

	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	add_child(margin)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 4)
	margin.add_child(vbox)

	# Combat log (top)
	_combat_log = CombatLogController.new()
	vbox.add_child(_combat_log)

	# Game board (middle, expands)
	_board = GameBoardController.new()
	_board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_board)

	# Hand area
	_hand_area = HandAreaController.new()
	vbox.add_child(_hand_area)

	# Bottom bar
	_bottom_bar = BottomBarController.new()
	vbox.add_child(_bottom_bar)

func _populate_test_data() -> void:
	_board_state = TCGBoardState.new()

	# Load card definitions from database
	var embersprite_def: CardDefinition = CardDatabase.get_card(&"embersprite")
	var bonewraith_def: CardDefinition = CardDatabase.get_card(&"bonewraith")
	var ironguard_def: CardDefinition = CardDatabase.get_card(&"ironguard")
	var scraphopper_def: CardDefinition = CardDatabase.get_card(&"scraphopper")
	var flamebrow_def: CardDefinition = CardDatabase.get_card(&"flamebrow")
	var gloomwing_def: CardDefinition = CardDatabase.get_card(&"gloomwing")
	var thornweaver_def: CardDefinition = CardDatabase.get_card(&"thornweaver")
	var cindergolem_def: CardDefinition = CardDatabase.get_card(&"cindergolem")
	var mudcrawler_def: CardDefinition = CardDatabase.get_card(&"mudcrawler")
	var chrome_sentinel_def: CardDefinition = CardDatabase.get_card(&"chrome_sentinel")

	# --- Player side ---

	# Active minion in front row slot 0
	if embersprite_def:
		var c: TCGCardInstance = TCGCardInstance.create_from_definition(embersprite_def, true)
		c.creature_state = Constants.CreatureState.AWAKE
		c.turns_until_active = 0
		_board_state.place_creature(c, Constants.BoardRow.FRONT, 0, true)

	# Stunned minion in front row slot 2
	if bonewraith_def:
		var c: TCGCardInstance = TCGCardInstance.create_from_definition(bonewraith_def, true)
		c.creature_state = Constants.CreatureState.AWAKE
		c.turns_until_active = 0
		c.is_stunned = true
		_board_state.place_creature(c, Constants.BoardRow.FRONT, 2, true)

	# Frozen creature in front row slot 4
	if mudcrawler_def:
		var c: TCGCardInstance = TCGCardInstance.create_from_definition(mudcrawler_def, true)
		c.creature_state = Constants.CreatureState.AWAKE
		c.turns_until_active = 0
		c.is_frozen = true
		_board_state.place_creature(c, Constants.BoardRow.FRONT, 4, true)

	# Active creature with element stacks in front row slot 6
	if scraphopper_def:
		var c: TCGCardInstance = TCGCardInstance.create_from_definition(scraphopper_def, true)
		c.creature_state = Constants.CreatureState.AWAKE
		c.turns_until_active = 0
		c.element_stacks[Constants.ElementType.FIRE] = 3
		c.element_stacks[Constants.ElementType.FROST] = 1
		_board_state.place_creature(c, Constants.BoardRow.FRONT, 6, true)

	# Sleeping Icon in back row slot 0
	if flamebrow_def:
		var c: TCGCardInstance = TCGCardInstance.create_from_definition(flamebrow_def, true)
		c.creature_state = Constants.CreatureState.PORTAL
		c.turns_until_active = 2
		_board_state.place_creature(c, Constants.BoardRow.BACK, 0, true)

	# Awakening Icon in back row slot 2
	if thornweaver_def:
		var c: TCGCardInstance = TCGCardInstance.create_from_definition(thornweaver_def, true)
		c.creature_state = Constants.CreatureState.SLEEPING
		c.turns_until_active = 1
		_board_state.place_creature(c, Constants.BoardRow.BACK, 2, true)

	# --- Opponent side ---

	# Active minion in front row slot 1
	if ironguard_def:
		var c: TCGCardInstance = TCGCardInstance.create_from_definition(ironguard_def, false)
		c.creature_state = Constants.CreatureState.AWAKE
		c.turns_until_active = 0
		c.stance = Constants.Stance.DEFENSE
		_board_state.place_creature(c, Constants.BoardRow.FRONT, 1, false)

	# Active minion in front row slot 3 (damaged)
	if cindergolem_def:
		var c: TCGCardInstance = TCGCardInstance.create_from_definition(cindergolem_def, false)
		c.creature_state = Constants.CreatureState.AWAKE
		c.turns_until_active = 0
		c.current_hp = maxi(c.max_hp / 3, 1)  # Low HP for yellow/red threshold
		_board_state.place_creature(c, Constants.BoardRow.FRONT, 3, false)

	# Active creature with element stacks in front row slot 5
	if gloomwing_def:
		var c: TCGCardInstance = TCGCardInstance.create_from_definition(gloomwing_def, false)
		c.creature_state = Constants.CreatureState.AWAKE
		c.turns_until_active = 0
		c.element_stacks[Constants.ElementType.POISON] = 2
		_board_state.place_creature(c, Constants.BoardRow.FRONT, 5, false)

	# Sleeping Icon in opponent back row slot 1
	if chrome_sentinel_def:
		var c: TCGCardInstance = TCGCardInstance.create_from_definition(chrome_sentinel_def, false)
		c.creature_state = Constants.CreatureState.PORTAL
		c.turns_until_active = 2
		_board_state.place_creature(c, Constants.BoardRow.BACK, 1, false)

	# Set some HP damage for identity squares
	_board_state.player_hp = 30
	_board_state.opponent_hp = 18

	# Put some cards in hands
	var hand_cards: Array[TCGCardInstance] = []
	for card_id: StringName in [&"embersprite", &"bonewraith", &"ironguard", &"scraphopper", &"rusty_blade"]:
		var def: CardDefinition = CardDatabase.get_card(card_id)
		if def:
			hand_cards.append(TCGCardInstance.create_from_definition(def, true))
	_board_state.player_hand = hand_cards

	# Put some cards in deck
	for i: int in range(15):
		var def: CardDefinition = CardDatabase.get_card(&"mudcrawler")
		if def:
			_board_state.player_deck.append(TCGCardInstance.create_from_definition(def, true))
	for i: int in range(10):
		var def: CardDefinition = CardDatabase.get_card(&"mudcrawler")
		if def:
			_board_state.opponent_deck.append(TCGCardInstance.create_from_definition(def, false))

	# Put a card in graveyard
	if embersprite_def:
		var dead: TCGCardInstance = TCGCardInstance.create_from_definition(embersprite_def, true)
		dead.current_hp = 0
		_board_state.player_graveyard.append(dead)

	# --- Setup board display ---
	_board.setup(
		_board_state,
		Constants.GuildFaction.IMPERIAL_LEGION,
		Constants.GuildFaction.SHADOW_LEGION
	)

	# Hand display
	_hand_area.update_hand(
		_board_state.player_hand,
		Constants.TurnPhase.PLAY,
		Constants.SPAWN_POINTS_PER_TURN
	)

	# Bottom bar
	_bottom_bar.update_phase(3, Constants.TurnPhase.PLAY)
	_bottom_bar.update_hand_count(_board_state.player_hand.size())

	# Combat log entries — syslog format: every line carries a `[<turn>:<phase>]` prefix plus a
	# fine-grained action tag; set_turn_context drives the prefix.
	_combat_log.set_turn_context(0, "-")
	_combat_log.add_event("Match started!", "normal", "match")
	_combat_log.set_turn_context(1, "P")
	_combat_log.add_event("You spawned Embersprite in front row slot 1", "combat", "spawn")
	_combat_log.add_event("Embersprite: %s stacks now 3" % CombatLogController.fmt_element(Constants.ElementType.FIRE), "elements", "element")
	_combat_log.set_turn_context(1, "C")
	_combat_log.add_event("Bonewraith stunned!", "combat", "stun")
	_combat_log.set_turn_context(2, "P")
	_combat_log.add_event("Opponent spawned Ironguard in front row slot 2", "combat", "spawn")
