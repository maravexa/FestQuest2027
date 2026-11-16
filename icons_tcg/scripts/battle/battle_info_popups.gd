## BattleInfoPopups — the information popups of CardBattleController: the Deck panel
## (opened by clicking either deck square) and the Player panel (opened by clicking either identity
## square while nothing is selected).
##
## Deliberately built to the same modal flow the graveyard viewer already uses — a full-rect click
## catcher under a centred framed panel, Escape or a click outside closes it, and nothing it shows
## can change the match. See GraveyardMenusController, which owns the graveyard half of that flow;
## this class is its sibling for the two squares that had no popup.
##
## One panel serves both popups: only the body between the title and the Close button is rebuilt per
## open, so the two never fight over position, size, or z-order.
class_name BattleInfoPopups
extends RefCounted

## Above the hand panel's z_index (10) so the popup is never drawn behind the cards.
const POPUP_Z_INDEX: int = 20

## Panel widths. The Deck panel is three short rows; the Player panel has to fit DeckPillarStrip's
## five-column grid, which crushes its labels below roughly this width.
## Every dimension and font size in these popups is multiplied by this. They were authored at a
## size that read as a tooltip rather than a panel — at 1080p the player popup occupied about a
## fifth of the width and its pillar rows were unreadable at a glance.
const UI_SCALE: float = 2.0

const DECK_PANEL_WIDTH: float = 420.0 * UI_SCALE
const PLAYER_PANEL_WIDTH: float = 560.0 * UI_SCALE

const LABEL_COLOR: Color = Color(0.68, 0.68, 0.76)
const VALUE_COLOR: Color = Color.WHITE
const TITLE_GOLD: Color = Color("#FFC23B")

var _bc: CardBattleController

## Built lazily on the first open — a match that never opens either popup never pays for them.
var _root: Control = null
var _catcher: ColorRect = null
var _panel: PanelContainer = null
var _title: Label = null
var _body: VBoxContainer = null

func _init(bc: CardBattleController) -> void:
	_bc = bc

## True while either info popup is up (it blocks the battle hotkeys behind it).
func is_open() -> bool:
	return _root != null and _root.visible

func close() -> void:
	if _root != null:
		_root.visible = false

# ---------------------------------------------------------------------------
# Deck panel
# ---------------------------------------------------------------------------

## Deck square popup: remaining cards, the match's draw settings, and the fixed failed-draw penalty.
func open_deck_panel(is_player: bool) -> void:
	if _bc._game_board == null or _bc._game_board.board_state == null:
		return
	_ensure_built()
	_reset_body(is_player, DECK_PANEL_WIDTH)
	_title.text = "Your Deck" if is_player else "Opponent's Deck"

	var remaining: int = _bc.displayed_deck_remaining(is_player)
	var total: int = _bc.starting_deck_size(is_player)
	# Falls back to the live count so the row still reads sensibly if the match was stood up by a
	# path that never recorded a starting size.
	if total <= 0:
		total = remaining
	_body.add_child(_make_stat_row("Cards Left", "%d / %d" % [remaining, total],
		"Cards still in the draw pile, out of the deck this match started with."))
	var rules: TCGMatchRules = _bc.displayed_match_rules()
	_body.add_child(_make_stat_row("Max Hand Size", str(rules.max_hand_size),
		"Draws that would take the hand past this are skipped."))
	var draw_text: String = ("%d card(s)" % rules.cards_drawn_per_turn) \
		if rules.draw_mode == TCGMatchRules.DrawMode.FIXED_PER_TURN \
		else ("refill to %d" % rules.max_hand_size)
	_body.add_child(_make_stat_row("Draw Per Turn", draw_text,
		"The base draw at the start of each side's turn; effects may grant more."))
	_body.add_child(_make_stat_row("Failed Draw HP Loss", str(Constants.DECKOUT_DAMAGE),
		"Direct player HP lost once when the deck cannot satisfy a requested draw. Bypasses shield."))
	if not is_player and not _bc.is_spectator:
		var revealed: TCGCardInstance = _bc._game_board.board_state.get_revealed_enemy_deck_top(true)
		if revealed != null and revealed.definition != null:
			_body.add_child(_make_stat_row("Revealed Top Card", revealed.definition.card_name,
				"Surveillance Network revealed this card. Drawing or shuffling clears the reveal."))
			var inspect := Button.new()
			inspect.text = "Inspect Revealed Card"
			MenuStyle.style_menu_button(inspect, int(16 * UI_SCALE), 0, int(42 * UI_SCALE))
			inspect.pressed.connect(_inspect_revealed_card)
			_body.add_child(inspect)

	# Only a player's own deck offers the action. The button remains visible while unavailable so
	# its SP price is discoverable and its disabled state communicates that the current turn, hand
	# cap, deck contents, or SP bank does not permit the purchase.
	if is_player and not _bc.is_spectator and rules.cards_per_paid_draw > 0:
		var separator := HSeparator.new()
		_body.add_child(separator)
		var draw_button := Button.new()
		var draw_cost: int = _bc.displayed_paid_draw_cost()
		draw_button.text = "DRAW [%d SP]" % draw_cost \
			if rules.cards_per_paid_draw == 1 \
			else "DRAW %d [%d SP]" % [rules.cards_per_paid_draw, draw_cost]
		draw_button.tooltip_text = "Spend SP to draw %d card%s." % [rules.cards_per_paid_draw,
			"" if rules.cards_per_paid_draw == 1 else "s"]
		draw_button.disabled = not _bc.can_purchase_draw_from_deck_popup()
		draw_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		MenuStyle.style_menu_button(draw_button, int(16 * UI_SCALE), 0, int(42 * UI_SCALE))
		draw_button.pressed.connect(_on_paid_draw_pressed)
		_body.add_child(draw_button)

	_show()


## Explicit inspection stays inside this modal, independent of transient board/hand hover.
## The deck may advance while its information panel is open, so read current knowledge again.
func _inspect_revealed_card() -> void:
	if _bc.is_spectator or _bc._game_board == null or _bc._game_board.board_state == null:
		close()
		return
	var revealed: TCGCardInstance = _bc._game_board.board_state.get_revealed_enemy_deck_top(true)
	if revealed == null or revealed.definition == null:
		open_deck_panel(false)
		return
	if _bc._card_preview != null:
		_bc._card_preview.hide_preview()
	var card_height: float = minf(_bc.get_viewport_rect().size.y * 0.68, 760.0)
	var card_width: float = card_height * CardPreviewController.CARD_ASPECT
	_reset_body(false, card_width + 40.0)
	_title.text = "Revealed Top Card"
	var detail := CardDetailCreaturePanel.new()
	detail.custom_minimum_size = Vector2(card_width, card_height)
	_body.add_child(detail)
	detail.update_card(revealed, true)
	detail.apply_guild_style(revealed.definition.faction)
	_show()


func _on_paid_draw_pressed() -> void:
	close()
	_bc.purchase_draw_from_deck_popup()

# ---------------------------------------------------------------------------
# Player panel
# ---------------------------------------------------------------------------

## Identity square popup: who is playing, what deck they brought, and that deck's balance pillars —
## the same DeckPillarStrip the deck builder pins under its deck list, so a deck reads identically
## in the builder and at the table.
func open_player_panel(is_player: bool) -> void:
	_ensure_built()
	_reset_body(is_player, PLAYER_PANEL_WIDTH)
	_title.text = "Player" if is_player else "Opponent"

	var display_name: String = _bc._game_board.get_side_name(is_player) if _bc._game_board != null else ""
	if display_name.is_empty():
		display_name = "Player" if is_player else "Opponent"
	_body.add_child(_make_stat_row("Name", display_name, ""))

	var deck: DeckDefinition = _bc.deck_def_for(is_player)
	var deck_name: String = deck.deck_name if deck != null else ""
	if deck_name.is_empty():
		deck_name = "Unnamed Deck"
	_body.add_child(_make_stat_row("Deck", deck_name, ""))

	var rules: TCGMatchRules = _bc.displayed_match_rules()
	_body.add_child(_make_stat_row("SP / Turn", str(rules.spawn_points_per_turn),
		"Base spawn points added to this side's bank each turn, before active modifiers."))
	var economy_effects: Array = _bc.displayed_player_economy_effects(is_player)
	if not economy_effects.is_empty():
		_body.add_child(_make_section_label("Active Effects"))
		for raw: Variant in economy_effects:
			var effect: Dictionary = raw as Dictionary
			var amount: int = int(effect.get("amount", 0))
			var turns: int = int(effect.get("turns_remaining", 0))
			var duration: String = "active" if turns < 0 else "%d turn%s left" % [
				turns, "" if turns == 1 else "s"]
			var scope: String = String(effect.get("scope", ""))
			var modifier: String = "%+d SP%s / %s" % [
				amount, " " + scope if not scope.is_empty() else "", duration]
			_body.add_child(_make_stat_row(String(effect.get("source", "Effect")), modifier, ""))

	if _deck_is_secret(is_player):
		# A LAN opponent's list is theirs, not the host's to read off the board mid-match. The name
		# rows above are already on screen (the identity square shows both), so only the pillars —
		# which are computed FROM the card list — are withheld.
		_body.add_child(_make_note("Deck contents are hidden for a LAN opponent."))
	elif deck == null:
		_body.add_child(_make_note("No deck information available for this side."))
	else:
		# No separate MinionPillarBars chart here any more — DeckPillarStrip's minion-pillar section
		# below carries the same guild / share / rarity-mix reading, beside the numbers it belongs
		# with. Two readouts of one thing was one too many. (Same call the starter-deck picker made;
		# MinionPillarBars itself is still used there and by tools/verify_deckxl.gd.)
		var strip := DeckPillarStrip.new()
		# Same 2x scale as the rest of the popup — without it the strip rendered its
		# authored 12/13 px labels inside a popup whose every other element is doubled.
		strip.ui_scale = UI_SCALE
		_body.add_child(strip)
		# After add_child: the cells are built in DeckPillarStrip._ready().
		strip.update_from_ids(deck.card_ids)

	var environment: Dictionary = _bc._game_board.board_state.environments.get(is_player, {})
	if not environment.is_empty():
		_body.add_child(_make_section_label("Environment"))
		_body.add_child(_make_stat_row(str(environment.get("name", "Environment")), "%d owner upkeeps left" % int(environment.get("turns_remaining", 0)), ""))

	# Board auras belong to the player SIDE, not to whichever creatures happened to be present at
	# cast time. Keep them at the bottom as requested, after the stable deck/profile information.
	var board_auras: Array = _bc.displayed_player_board_aura_effects(is_player)
	if not board_auras.is_empty():
		_body.add_child(_make_section_label("Board Auras"))
		for raw: Variant in board_auras:
			var aura: Dictionary = raw as Dictionary
			var turns: int = int(aura.get("turns_remaining", 0))
			var detail: String = "%s / %d turn%s left" % [
				str(aura.get("detail", "Active")), turns, "" if turns == 1 else "s"]
			_body.add_child(_make_stat_row(str(aura.get("source", "Board Aura")), detail, ""))

	_show()

## True when this side's deck list must not be shown: it belongs to a REMOTE human. The AI's deck is
## already public (the bounty board shows it) and the local player's is their own, so only a seat
## driven over the network is withheld — including seat one in a both-seats refereed match, where the
## machine running this board is a neutral host rather than either competitor.
func _deck_is_secret(is_player: bool) -> bool:
	if _bc.match_manager == null:
		return false
	if is_player:
		return _bc.match_manager.remote_player_one
	return _bc.match_manager.remote_opponent

# ---------------------------------------------------------------------------
# Shell
# ---------------------------------------------------------------------------

func _ensure_built() -> void:
	if _root != null:
		return

	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.z_index = POPUP_Z_INDEX
	_root.visible = false
	_bc.add_child(_root)
	preload("res://shared/ui/overlay_host.gd").own(_root)

	_catcher = ColorRect.new()
	_catcher.color = Color(0, 0, 0, 0.4)
	_catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	_catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	_catcher.gui_input.connect(_on_catcher_input)
	_root.add_child(_catcher)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)

	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.custom_minimum_size = Vector2(420 * UI_SCALE, 0)
	MenuStyle.apply_popup_panel(_panel)
	center.add_child(_panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", int(10 * UI_SCALE))
	_panel.add_child(column)

	_title = Label.new()
	_title.text = "Deck"
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", int(22 * UI_SCALE))
	_title.add_theme_color_override("font_color", TITLE_GOLD)
	column.add_child(_title)

	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", int(8 * UI_SCALE))
	column.add_child(_body)

	var close_btn := Button.new()
	close_btn.text = "← Close"
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	MenuStyle.style_menu_button(close_btn, int(16 * UI_SCALE), 0, int(36 * UI_SCALE))
	MenuStyle.style_exit_button(close_btn)
	close_btn.pressed.connect(close)
	column.add_child(close_btn)

## Empties the body, sizes the frame for the popup about to fill it, and repaints its border in the
## clicked side's guild colour so the panel carries the same identity the square that opened it does.
##
## remove_child before queue_free: the freed rows are still children until the end of the frame, and
## a Container sizes itself from the children it HAS — leaving them would keep the previous popup's
## height as this one's minimum.
func _reset_body(is_player: bool, panel_width: float) -> void:
	for child: Node in _body.get_children():
		_body.remove_child(child)
		child.queue_free()
	_panel.custom_minimum_size = Vector2(panel_width, 0)
	var guild: Constants.GuildFaction = _bc._player_guild if is_player else _bc._opponent_guild
	MenuStyle.apply_popup_panel(_panel, Constants.GUILD_ALT_COLORS.get(guild, MenuStyle.POPUP_BORDER_GOLD))

func _show() -> void:
	_root.visible = true

## Clicking outside the panel closes the popup (the same dismissal the graveyard viewer offers).
func _on_catcher_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _panel == null or not _panel.get_global_rect().has_point(event.global_position):
			close()
			_bc.accept_event()

# ---------------------------------------------------------------------------
# Row builders
# ---------------------------------------------------------------------------

## One "Label ................ value" row. `hint` becomes the row's tooltip when non-empty — the
## number is the readout, the tooltip is what explains the rule behind it.
func _make_stat_row(label_text: String, value_text: String, hint: String) -> Control:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", int(16 * UI_SCALE))
	if not hint.is_empty():
		row.mouse_filter = Control.MOUSE_FILTER_STOP
		row.tooltip_text = "%s — %s" % [label_text, hint]

	var name_label := Label.new()
	name_label.text = label_text
	name_label.add_theme_font_size_override("font_size", int(15 * UI_SCALE))
	name_label.add_theme_color_override("font_color", LABEL_COLOR)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(name_label)

	var value_label := Label.new()
	value_label.text = value_text
	value_label.add_theme_font_size_override("font_size", int(17 * UI_SCALE))
	value_label.add_theme_color_override("font_color", VALUE_COLOR)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	# clip_text zeroes a Label's MINIMUM width. Without an expand flag the HBox then hands this
	# label exactly that minimum — nothing — and every value on both popups rendered blank while its
	# label sat there looking fine. Expanding alongside the name label gives it half the row to clip
	# inside, which is what the right-alignment was always for.
	value_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value_label.clip_text = true
	value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(value_label)
	return row

func _make_section_label(text: String) -> Control:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", int(15 * UI_SCALE))
	label.add_theme_color_override("font_color", TITLE_GOLD)
	return label

func _make_note(text: String) -> Control:
	var note := Label.new()
	note.text = text
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.autowrap_mode = TextServer.AUTOWRAP_WORD
	note.add_theme_font_size_override("font_size", int(13 * UI_SCALE))
	note.add_theme_color_override("font_color", LABEL_COLOR)
	return note
