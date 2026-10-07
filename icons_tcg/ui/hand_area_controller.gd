## HandAreaController — the player's hand, and (collapsed) the match's only bottom bar.
##
## There is no separate BottomBarController any more. The hand panel owns both states:
##
##   EXPANDED — [SP box][cards, centred][END box]. The two flanking boxes are the SAME width, so a
##              full hand sits centred on the screen rather than pushed right by the SP column.
##              The SP box is split in half: pressing the TOP half peeks, the BOTTOM half collapses.
##              The spawn-point number lives in the top half deliberately — a peek slides the panel
##              half off the bottom of the screen, and the number you are spending has to survive it.
##   COLLAPSED — a slim bar: "HAND" + the live spawn-point count on the left, the same red END on
##              the right. This IS the bottom bar; the old one is gone.
##
## The host (CardBattleController) owns the panel geometry and the slide; this script owns what is
## inside it and reports intent through signals rather than moving itself.
class_name HandAreaController
extends PanelContainer

signal hand_card_clicked(hand_index: int)
signal hand_card_right_clicked(hand_index: int)
signal hand_card_hovered(hand_index: int)
signal hand_card_hover_exited()
## Emitted once the card tiles have actually been rebuilt. update_hand() awaits a frame before it can
## size the cards, so anything holding a reference INTO the hand (the keyboard cursor) has to wait for
## this rather than for update_hand() to return — the tiles do not exist yet when it does.
signal hand_rebuilt()
## The END button, in either mode. The host runs the actual end-of-phase flow.
signal end_phase_pressed()
## The card-shaped DRAW control beside the SP/HIDE plate.
signal paid_draw_pressed()
## Drop to the half-height peek (SP box top half).
signal peek_requested()
## Collapse to the bar (SP box bottom half).
signal collapse_requested()
## Return to full height (the collapsed bar's HAND side).
signal expand_requested()

## Amber, matching the "Spawn Cost" tile in the card summary panel so the same resource is the same
## colour everywhere it is shown.
const SP_COLOR: Color = Color("#FFC23B")
## The END control's red, used for its text AND its border in both modes so the button reads the
## same whether it is a tall block or a bar chip.
const END_COLOR: Color = Color("#E5484D")

## Width of the two flanking boxes. They are equal by construction — see the class note.
##
## Sized to what these boxes need and no more. At 150 the END box was two thirds empty around a
## one-glyph-wide column of letters, and both boxes together took 300px out of the row that the cards
## then had to overflow. The width is NOT retuned for the caption now reading "SP" rather than
## "SPAWN PTS": the two boxes are equal by construction (see the class note), so shrinking this to
## fit the shorter caption would shrink the END box with it, and END is the one that still needs the
## room. The caption is centred, so the spare width costs nothing visually.
const SIDE_BOX_WIDTH: float = 104.0
## Separation between the SP box, the card strip and the END box.
const ROOT_SEPARATION: float = 10.0
## Separation between hand cards.
const CARD_SEPARATION: float = 6.0

## Which layout is showing. The host drives this through set_collapsed().
enum Mode { EXPANDED, COLLAPSED }

var _hand_container: HBoxContainer = null
var _hand_cards: Array[HandCard] = []
var _selected_index: int = -1
var _mode: int = Mode.EXPANDED

## EXPANDED subtree.
var _expanded_root: HBoxContainer = null
var _sp_value_label: Label = null
var _sp_caption_label: Label = null
var _peek_button: Button = null
var _collapse_button: Button = null
var _end_button: Button = null
var _draw_card: PanelContainer = null
var _draw_button: Button = null
var _draw_cost_label: Label = null

## COLLAPSED subtree.
var _collapsed_root: HBoxContainer = null
var _bar_sp_label: Label = null
var _bar_end_button: Button = null
var _bar_expand_button: Button = null

## Live spawn points, kept so a mode switch can repaint the other layout's readout without waiting
## for the next update_hand().
var _spawn_points: int = 0
## Whether END is offered at all (hidden outside the acting player's PLAY/COMBAT, and for viewers).
var _end_visible: bool = true

## Monotonic rebuild ticket. update_hand() parks on an `await` before it can size and build the card
## tiles, so two calls landing in the same frame both get past the clear at the top and then BOTH
## build a full row on the far side — leaving a container of 14 tiles for a 7-card hand, the second
## batch a mirror of the first and every one of its `hand_index` values a duplicate of an earlier
## tile's. Clicking one of those mirrors played whatever card sat at the repeated index, and the
## repaint that followed collapsed the row back to 7, reading as several cards vanishing at once.
## Each call takes a ticket; on the far side of the await, a call whose ticket is no longer the
## latest drops out and lets the newest one own the row.
var _rebuild_ticket: int = 0


## Height of the collapsed bar. Touch-aware, matching what the old bottom bar reserved so the board
## above it keeps the same resting size.
static func collapsed_height() -> float:
	return 12.0 + float(UITouch.button_height(24))


func _ready() -> void:
	_build_ui()

func _build_ui() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	# Transparent style — outer _hand_panel already provides the visible panel styling.
	var style: StyleBoxEmpty = StyleBoxEmpty.new()
	add_theme_stylebox_override("panel", style)

	# Both layouts live in the tree at once; only one is visible. Swapping visibility is instant,
	# so the bar is already painted while the panel is still travelling to its collapsed height.
	var stack := Control.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.clip_contents = false
	add_child(stack)

	_build_expanded(stack)
	_build_collapsed(stack)
	_apply_mode()

# ---------------------------------------------------------------------------
# EXPANDED layout
# ---------------------------------------------------------------------------

func _build_expanded(parent: Control) -> void:
	_expanded_root = HBoxContainer.new()
	_expanded_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_expanded_root.add_theme_constant_override("separation", int(ROOT_SEPARATION))
	_expanded_root.clip_contents = false
	parent.add_child(_expanded_root)

	_expanded_root.add_child(_build_sp_box())
	_expanded_root.add_child(_build_draw_card())

	_hand_container = HBoxContainer.new()
	_hand_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hand_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_hand_container.add_theme_constant_override("separation", int(CARD_SEPARATION))
	_hand_container.alignment = BoxContainer.ALIGNMENT_CENTER
	_hand_container.clip_contents = false
	_expanded_root.add_child(_hand_container)

	_expanded_root.add_child(_build_end_box())


## Neutral card-shaped paid-draw action. It occupies the first card slot immediately beside the
## SP/HIDE plate, uses no art or card detail, and disappears with the expanded hand panel.
func _build_draw_card() -> Control:
	_draw_card = PanelContainer.new()
	_draw_card.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_draw_card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.18, 0.18, 0.21, 0.96)
	style.border_color = Color(0.48, 0.48, 0.54)
	style.set_border_width_all(2)
	style.set_corner_radius_all(3)
	style.set_content_margin_all(2)
	_draw_card.add_theme_stylebox_override("panel", style)

	_draw_button = _flat_button()
	_draw_button.set_anchors_preset(Control.PRESET_FULL_RECT)
	_draw_button.disabled = true
	_draw_button.tooltip_text = "Spend SP to draw another card"
	_draw_button.pressed.connect(func() -> void: paid_draw_pressed.emit())
	_draw_card.add_child(_draw_button)

	var title := Label.new()
	title.set_anchors_preset(Control.PRESET_FULL_RECT)
	title.text = "DRAW"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", UITouch.font_px(24))
	title.add_theme_color_override("font_color", Color(0.88, 0.88, 0.91))
	title.add_theme_color_override("font_outline_color", Color.BLACK)
	title.add_theme_constant_override("outline_size", 4)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_draw_button.add_child(title)

	_draw_cost_label = Label.new()
	_draw_cost_label.anchor_left = 0.45
	_draw_cost_label.anchor_top = 0.78
	_draw_cost_label.anchor_right = 0.94
	_draw_cost_label.anchor_bottom = 0.96
	_draw_cost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_draw_cost_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_draw_cost_label.add_theme_font_size_override("font_size", UITouch.font_px(18))
	_draw_cost_label.add_theme_color_override("font_color", SP_COLOR)
	_draw_cost_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_draw_cost_label.add_theme_constant_override("outline_size", 3)
	_draw_cost_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_draw_button.add_child(_draw_cost_label)
	return _draw_card


## The far-left spawn-point box: a bordered plate split into two pressable halves.
##
## Top half — the live number over its caption, and the PEEK control. The number is here rather than
## centred because a peek slides the panel half off the bottom of the screen; anything in the lower
## half is gone exactly when the player is looking at the board to spend it.
## Bottom half — the COLLAPSE control, labelled, so "put the hand away" is a visible affordance
## instead of a keypress players have to be told about.
func _build_sp_box() -> Control:
	var plate := PanelContainer.new()
	plate.custom_minimum_size = Vector2(SIDE_BOX_WIDTH, 0)
	plate.size_flags_vertical = Control.SIZE_EXPAND_FILL
	plate.add_theme_stylebox_override("panel", _side_box_style(Color(0.55, 0.45, 0.18, 0.85)))

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 0)
	plate.add_child(col)

	# --- top half: SP readout, press to peek ---
	_peek_button = _flat_button()
	_peek_button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_peek_button.size_flags_stretch_ratio = 1.0
	_peek_button.tooltip_text = "Peek — drop the hand halfway to see the board"
	_peek_button.pressed.connect(func() -> void: peek_requested.emit())
	col.add_child(_peek_button)

	var sp_col := VBoxContainer.new()
	sp_col.set_anchors_preset(Control.PRESET_FULL_RECT)
	sp_col.alignment = BoxContainer.ALIGNMENT_CENTER
	sp_col.add_theme_constant_override("separation", 0)
	sp_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_peek_button.add_child(sp_col)

	_sp_value_label = Label.new()
	_sp_value_label.text = "0"
	_sp_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sp_value_label.add_theme_font_size_override("font_size", 72)
	_sp_value_label.add_theme_color_override("font_color", SP_COLOR)
	_sp_value_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_sp_value_label.add_theme_constant_override("outline_size", 8)
	_sp_value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sp_col.add_child(_sp_value_label)

	_sp_caption_label = Label.new()
	_sp_caption_label.text = "SP"
	_sp_caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sp_caption_label.add_theme_font_size_override("font_size", UITouch.font_px(14))
	_sp_caption_label.add_theme_color_override("font_color", Color(0.78, 0.78, 0.84))
	_sp_caption_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sp_col.add_child(_sp_caption_label)

	# --- bottom half: press to collapse ---
	_collapse_button = _flat_button()
	_collapse_button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_collapse_button.size_flags_stretch_ratio = 1.0
	_collapse_button.text = "▼ HIDE"
	_collapse_button.tooltip_text = "Hide the hand down to the bar"
	_collapse_button.add_theme_font_size_override("font_size", UITouch.font_px(15))
	_collapse_button.add_theme_color_override("font_color", Color(0.78, 0.78, 0.84))
	_collapse_button.add_theme_color_override("font_hover_color", Color.WHITE)
	_collapse_button.pressed.connect(func() -> void: collapse_requested.emit())
	col.add_child(_collapse_button)

	return plate


## The far-right END box. Mirrors SIDE_BOX_WIDTH exactly so the card strip between the two boxes is
## centred on the panel — that symmetry is the whole reason this box exists rather than the button
## simply being pinned to the right edge.
func _build_end_box() -> Control:
	var plate := PanelContainer.new()
	plate.custom_minimum_size = Vector2(SIDE_BOX_WIDTH, 0)
	plate.size_flags_vertical = Control.SIZE_EXPAND_FILL
	plate.add_theme_stylebox_override("panel", _side_box_style(END_COLOR))

	_end_button = _flat_button()
	_end_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_end_button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# One glyph per line, so the word reads as a single-character-wide column down the box rather
	# than a wide word across it. clip_text is off here: a clipped vertical stack would silently
	# drop letters instead of shrinking.
	_end_button.text = "E\nN\nD"
	_end_button.clip_text = false
	_end_button.tooltip_text = "End your phase"
	_end_button.add_theme_font_size_override("font_size", UITouch.font_px(34))
	_end_button.add_theme_color_override("font_color", END_COLOR)
	_end_button.add_theme_color_override("font_hover_color", Color.WHITE)
	_end_button.pressed.connect(func() -> void: end_phase_pressed.emit())
	plate.add_child(_end_button)
	return plate

# ---------------------------------------------------------------------------
# COLLAPSED layout — the match's bottom bar
# ---------------------------------------------------------------------------

func _build_collapsed(parent: Control) -> void:
	_collapsed_root = HBoxContainer.new()
	_collapsed_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_collapsed_root.add_theme_constant_override("separation", 8)
	parent.add_child(_collapsed_root)

	# Left: HAND + the live spawn-point count, which is the one number worth carrying down here.
	_bar_expand_button = _flat_button()
	_bar_expand_button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_bar_expand_button.custom_minimum_size = Vector2(SIDE_BOX_WIDTH, 0)
	_bar_expand_button.tooltip_text = "Show your hand"
	_bar_expand_button.pressed.connect(func() -> void: expand_requested.emit())
	_collapsed_root.add_child(_bar_expand_button)

	var left := HBoxContainer.new()
	left.set_anchors_preset(Control.PRESET_FULL_RECT)
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	left.add_theme_constant_override("separation", 8)
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar_expand_button.add_child(left)

	var hand_word := Label.new()
	hand_word.text = "HAND"
	hand_word.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hand_word.add_theme_font_size_override("font_size", UITouch.font_px(18))
	hand_word.add_theme_color_override("font_color", Color(0.86, 0.86, 0.90))
	hand_word.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(hand_word)

	_bar_sp_label = Label.new()
	_bar_sp_label.text = "0"
	_bar_sp_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_bar_sp_label.add_theme_font_size_override("font_size", UITouch.font_px(22))
	_bar_sp_label.add_theme_color_override("font_color", SP_COLOR)
	_bar_sp_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_bar_sp_label.add_theme_constant_override("outline_size", 4)
	_bar_sp_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(_bar_sp_label)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_collapsed_root.add_child(spacer)

	# Right: the same END, shrunk to bar height.
	var end_plate := PanelContainer.new()
	end_plate.size_flags_vertical = Control.SIZE_EXPAND_FILL
	end_plate.custom_minimum_size = Vector2(96, 0)
	end_plate.add_theme_stylebox_override("panel", _side_box_style(END_COLOR))
	_collapsed_root.add_child(end_plate)

	_bar_end_button = _flat_button()
	_bar_end_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar_end_button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_bar_end_button.text = "END"
	_bar_end_button.tooltip_text = "End your phase"
	_bar_end_button.add_theme_font_size_override("font_size", UITouch.font_px(18))
	_bar_end_button.add_theme_color_override("font_color", END_COLOR)
	_bar_end_button.add_theme_color_override("font_hover_color", Color.WHITE)
	_bar_end_button.pressed.connect(func() -> void: end_phase_pressed.emit())
	end_plate.add_child(_bar_end_button)

# ---------------------------------------------------------------------------
# Shared styling helpers
# ---------------------------------------------------------------------------

## A flanking box's plate: near-black fill with a coloured border, so the box reads as a framed
## control rather than as more hand-panel background.
func _side_box_style(border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.07, 0.09, 0.85)
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(4)
	return sb


## A transparent button — the plate behind it carries the visuals, the button only carries the press
## target and the hover cursor.
func _flat_button() -> Button:
	var btn := Button.new()
	btn.flat = true
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.clip_text = true
	return btn


func _apply_mode() -> void:
	if _expanded_root != null:
		_expanded_root.visible = _mode == Mode.EXPANDED
	if _collapsed_root != null:
		_collapsed_root.visible = _mode == Mode.COLLAPSED
	_apply_end_visible()

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Switches between the full hand and the bar. The host tweens the panel's height to match; this only
## swaps what is drawn inside it.
func set_collapsed(collapsed: bool) -> void:
	var want: int = Mode.COLLAPSED if collapsed else Mode.EXPANDED
	if _mode == want:
		return
	_mode = want
	_apply_mode()
	set_spawn_points(_spawn_points)


func is_collapsed() -> bool:
	return _mode == Mode.COLLAPSED


## Whether the END control is offered. Hidden outside the acting player's own phases and for LAN
## spectators, in both layouts at once.
func set_end_phase_visible(visible_now: bool) -> void:
	_end_visible = visible_now
	_apply_end_visible()


func _apply_end_visible() -> void:
	if _end_button != null:
		var plate: Node = _end_button.get_parent()
		if plate is Control:
			(plate as Control).visible = _end_visible
	if _bar_end_button != null:
		var bar_plate: Node = _bar_end_button.get_parent()
		if bar_plate is Control:
			(bar_plate as Control).visible = _end_visible


## Repaints the spawn-point readout in whichever layout is showing. Dimmed to grey at zero so
## "nothing left to spend" reads at a glance without relying on the colour alone — the number is
## still the primary channel.
func set_spawn_points(spawn_points: int) -> void:
	_spawn_points = spawn_points
	var tint: Color = SP_COLOR if spawn_points > 0 else Color(0.55, 0.55, 0.6)
	if _sp_value_label != null:
		_sp_value_label.text = str(spawn_points)
		_sp_value_label.add_theme_color_override("font_color", tint)
	if _bar_sp_label != null:
		_bar_sp_label.text = str(spawn_points)
		_bar_sp_label.add_theme_color_override("font_color", tint)


func update_hand(hand: Array[TCGCardInstance], current_phase: Constants.TurnPhase, spawn_points: int,
		paid_draw_visible: bool = false, paid_draw_enabled: bool = false,
		paid_draw_cost: int = 0, card_costs: PackedInt32Array = PackedInt32Array()) -> void:
	set_spawn_points(spawn_points)
	if _draw_card != null:
		_draw_card.visible = paid_draw_visible
		_draw_card.modulate = Color.WHITE if paid_draw_enabled else Color(0.55, 0.55, 0.58, 0.85)
	if _draw_button != null:
		_draw_button.disabled = not paid_draw_enabled
	if _draw_cost_label != null:
		_draw_cost_label.text = "%d SP" % paid_draw_cost
	_rebuild_ticket += 1
	var ticket: int = _rebuild_ticket
	# Clear existing hand cards — remove_child first so the container is empty
	# before the await, so the row is never presented holding tiles for a hand that has moved on.
	for child: Node in _hand_container.get_children():
		_hand_container.remove_child(child)
		child.queue_free()
	_hand_cards.clear()
	_selected_index = -1

	if hand.is_empty() and not paid_draw_visible:
		hand_rebuilt.emit()
		return

	# Wait one frame so the panel has its final size after becoming visible.
	await get_tree().process_frame

	# Superseded while parked: a later update_hand() has taken the ticket, already cleared the row
	# and will build the current hand itself. Building ours now would append a second batch of tiles
	# to the same container with a second run of hand_index values — the duplicated-hand bug. Bail
	# without emitting hand_rebuilt, since the winning call emits it for the row that survives.
	if ticket != _rebuild_ticket:
		return
	# The battle can be torn down across the await (match end, layer pop).
	if not is_inside_tree() or _hand_container == null or not is_instance_valid(_hand_container):
		return

	# Cards fill the available height of the hand panel minus its outer padding, which is 2px at the
	# top and none at the bottom (the cards border the screen edge). While collapsed the panel is only
	# bar-high, so the tiles are sized against the height the panel WILL have when it expands —
	# otherwise a hand dealt behind the bar comes back as a row of slivers.
	#
	# The live rect is not trusted below that expanded height either. A multiplayer turn start is
	# driven by RPC delivery, which the SceneTree polls BEFORE this frame's process_frame signal —
	# so the await above resumes in the SAME frame it parked, before the deferred layout pass has
	# applied the panel's freshly-set expanded minimum. The panel is still bar-high at that instant
	# even though _mode already says EXPANDED, and every card in the just-opened hand came back as
	# an unreadable sliver at the start of each LAN turn (host and guest alike). The expanded height
	# is deterministic — the panel always opens to 30% of the viewport (CardBattleController's
	# HAND_PANEL_HEIGHT_RATIO) — so it is the floor; a settled, larger rect still wins.
	const CARD_ASPECT_RATIO: float = 5.0 / 7.0  # width / height (standard card)
	var expanded_height: float = get_viewport_rect().size.y * 0.30 - 4.0
	var available_height: float = size.y - 2.0
	if _mode == Mode.COLLAPSED or available_height < expanded_height:
		available_height = expanded_height
	var card_height: float = available_height
	var card_width: float = card_height * CARD_ASPECT_RATIO

	# ...but height alone is not the whole constraint. A card tile's size is a MINIMUM, and an
	# HBoxContainer never shrinks a child below its minimum: it overflows instead. So a full hand
	# sized purely off the panel height ran wider than the strip between the two flanking boxes and
	# shoved the END box clean off the right-hand edge of the screen, where it could not be pressed.
	# Cap the width at the strip's real share per card and let the height follow, keeping the card
	# aspect — a hand of small cards beats a hand with the END button pushed out of the window.
	var panel_width: float = size.x
	if panel_width <= 0.0:
		panel_width = get_viewport_rect().size.x
	var visual_count: int = hand.size() + (1 if paid_draw_visible else 0)
	var root_gaps: int = 3 if paid_draw_visible else 2
	var strip_width: float = panel_width - 2.0 * SIDE_BOX_WIDTH \
		- float(root_gaps) * ROOT_SEPARATION
	# FLOORED, not just clamped: a Control's minimum size is reported as an integer, so a fractional
	# tile width is rounded UP once per card. Seven cards at x.7 px each are 7px wider than the strip
	# they were measured against, which is enough to put the END box back over the edge.
	var per_card: float = floorf(
		(strip_width - CARD_SEPARATION * float(maxi(hand.size() - 1, 0))) / float(visual_count))
	if per_card > 0.0 and per_card < card_width:
		card_width = per_card
		card_height = card_width / CARD_ASPECT_RATIO
	if _draw_card != null and paid_draw_visible:
		_draw_card.custom_minimum_size = Vector2(card_width, card_height)

	for i: int in range(hand.size()):
		var card: TCGCardInstance = hand[i]
		var hand_card: HandCard = _create_hand_card()
		_hand_container.add_child(hand_card)
		# Set size AFTER add_child so _build_ui() (called from _ready()) doesn't overwrite it.
		hand_card.custom_minimum_size = Vector2(card_width, card_height)
		hand_card.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		hand_card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var display_cost: int = card_costs[i] if i < card_costs.size() else card.get_spawn_cost()
		hand_card.setup(card, i, display_cost)
		hand_card.hand_card_clicked.connect(_on_card_clicked)
		hand_card.hand_card_right_clicked.connect(_on_card_right_clicked)
		hand_card.hand_card_hovered.connect(_on_card_hovered)
		hand_card.hand_card_hover_exited.connect(_on_card_hover_exited)

		# Dim logic. PLAY is the only phase a card is ever playable in — COMBAT no longer exists as
		# a separate phase, so anything that is not PLAY dims wholesale.
		var should_dim: bool = current_phase != Constants.TurnPhase.PLAY
		if not should_dim and display_cost > spawn_points:
			# Gear and Specials spend from the same pool as bodies, so the unaffordable dim applies
			# to every class rather than only to creatures.
			should_dim = true

		hand_card.set_dimmed(should_dim)
		_hand_cards.append(hand_card)

	hand_rebuilt.emit()

## Presentation variants can retain the hand's sizing/input lifecycle with a specialized card face.
func _create_hand_card() -> HandCard:
	return HandCard.new()

## How many card tiles are currently built. Not the same as the logical hand size during the frame
## between update_hand() clearing the row and its await rebuilding it — callers that drive a cursor
## want the tiles that actually exist.
func card_count() -> int:
	return _hand_cards.size()

## The card tile at `hand_index`, for anything that needs to point at it (the keyboard cursor frames
## this control). Null when the index is out of range.
func get_card_control(hand_index: int) -> Control:
	if hand_index >= 0 and hand_index < _hand_cards.size():
		return _hand_cards[hand_index]
	return null

## Returns the global center position of the card at hand_index (for preview positioning).
func get_card_global_position(hand_index: int) -> Vector2:
	if hand_index >= 0 and hand_index < _hand_cards.size():
		return _hand_cards[hand_index].get_global_rect().get_center()
	return Vector2.ZERO

func select_card(index: int) -> void:
	deselect_all()
	_selected_index = index
	if index >= 0 and index < _hand_cards.size():
		_hand_cards[index].set_selected(true)

func deselect_all() -> void:
	_selected_index = -1
	for card_ui: HandCard in _hand_cards:
		card_ui.set_selected(false)

# ---------------------------------------------------------------------------
# Signal routing
# ---------------------------------------------------------------------------

func _on_card_clicked(hand_index: int) -> void:
	hand_card_clicked.emit(hand_index)

func _on_card_right_clicked(hand_index: int) -> void:
	hand_card_right_clicked.emit(hand_index)

func _on_card_hovered(hand_index: int) -> void:
	hand_card_hovered.emit(hand_index)

func _on_card_hover_exited() -> void:
	hand_card_hover_exited.emit()
