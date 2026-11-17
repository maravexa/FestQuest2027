## HandCard — a card in the player's hand, portrait-oriented for the drop-up panel.
##
## StyleBox caching: art panel, type row, and stance cell StyleBoxes are shared across
## all instances via static dictionaries. Cards of the same guild/rarity/element share
## the same StyleBox object — safe for static display, never modify after setup.
class_name HandCard
extends PanelContainer

## The single-node scene's runtime defaults, without a nested scene preload.
static func create_view() -> HandCard:
	var view := HandCard.new()
	view.name = "HandCard"
	view.custom_minimum_size = Vector2(120, 80)
	view.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	return view


const ArtworkService = preload("res://icons_tcg/scripts/presentation/card_artwork_service.gd")
var browser_art_managed := false
var _art_subscription := 0
var _art_generation := 0

func apply_browser_artwork(texture: Texture2D) -> void:
	_art_rect.texture = texture
	_art_rect.visible = texture != null
	_guild_fallback.visible = texture == null

func _apply_loaded_art(texture: Texture2D, generation: int) -> void:
	if generation == _art_generation and _card != null:
		apply_browser_artwork(texture)

# Shared StyleBox caches — created once per unique key, reused across all HandCard instances.
static var _shared_art_styles: Dictionary = {}        # faction int -> StyleBoxFlat

signal hand_card_clicked(hand_index: int)
signal hand_card_double_clicked(hand_index: int)
signal hand_card_right_clicked(hand_index: int)
signal hand_card_hovered(hand_index: int)
signal hand_card_hover_exited()

var hand_index: int = -1

## When true this tile prints the card's PRINTED stats straight off its CardDefinition instead of
## the instance's live effective ones. Set by the catalogue browsers (card browser, deck builder,
## shop), where a tile is a listing rather than a card in play.
##
## The two differ because a fresh TCGCardInstance spawns in ATTACK stance, so its effective attack
## already carries `attack_ability.damage_modifier` — a Recruit would list DMG 3 in the shop while
## its card face and every printed reference say 2. Stance-modified values belong on the detail
## panel, which shows both stances as an explicit "(AS/DF)" pair; a small tile has room for one
## number, so it prints the one the card is actually printed with.
##
## Left false for cards in hand and on the board, where the live value IS the useful one.
var show_base_stats: bool = false

var _card: TCGCardInstance = null
var _dimmed: bool = false

## Shop lock state — see set_locked. The banner is built on first use and reused after that.
var _locked: bool = false
var _locked_banner: PanelContainer = null

## Grey applied to a locked tile, and the washed-gold its LOCKED banner is drawn in.
const LOCKED_TINT: Color = Color(0.42, 0.42, 0.48, 0.85)
const LOCKED_LABEL_COLOR: Color = Color("#E8D9A0")

# Tile width (px) the hard-coded font / icon / margin sizes below were authored against: the width
# the WIDEST card in the catalogue needs to draw its face unscaled. Measured at 190 px over all 492
# cards (il_gem_and_zozo — two modifier pills plus an attack-type icon in one stance cell); the rest
# is headroom for the panel margins and for font metrics, which do not round linearly with the
# scale. Below this width every authored size shrinks by the same factor. Content is never scaled
# UP, so at this width and above the tile looks exactly as authored.
#
# WHY this exists at all: the deck builder sizes its tiles to fit 4 across a 40%-wide panel, and
# `keep_height` shrinks the logical width on any non-16:9 panel (1440 logical at 4:3, 1350 at 5:4),
# which drops the tile to ~134/125 px. Unscaled content that wide simply refused to fit, and — see
# the plain-Control host in _build_ui — used to drag the tile's own minimum size out with it, so the
# FlowContainer wrapped early and the "4 equal columns" grid came out ragged at 2–3 uneven ones.
# Verified headless over 400 cards: at tile widths 100/125/134/162/185/240 px no card's face
# exceeds its tile, and no tile exceeds the width its host asked for.
const REF_TILE_WIDTH: float = 205.0
const MIN_CONTENT_SCALE: float = 0.45
# Hysteresis on the content scale: ignore changes smaller than this so dragging the window edge
# doesn't re-render every tile's stance cells on every frame.
const CONTENT_SCALE_EPSILON: float = 0.02

## Index of each stat in _stat_num / _stat_dot, in the order they read across the tile's stats bar.
const STAT_HP: int = 0
const STAT_DMG: int = 1
const STAT_SHD: int = 2
const STAT_SPD: int = 3
## The Constants.STAT_COLORS keys for those four, in the same order.
const STAT_ORDER: Array[String] = ["hp", "dmg", "shd", "spd"]

var _selected: bool = false

## Deck-builder rule violation — see set_violation. Painted as a RED border, and it OUTRANKS the
## selection glow: an illegal card has to stay obvious while the cursor is sitting on it.
var _violation: bool = false

## Border colour for a tile the deck builder has flagged as breaking a deck-building rule, and the
## translucent wash laid over its face.
##
## The wash is not decoration. Imperial Legion's own guild accent is Color(1.0, 0.4, 0.4) — a coral
## red — so a red BORDER alone is nearly the border an Imperial card wears when nothing is wrong,
## and the S26 palette has more of the same. The wash is the part that cannot be mistaken for a
## guild colour, and it survives the tile being small, selected, or scrolled past at speed.
const VIOLATION_BORDER_COLOR: Color = Color("#E5484D")
const VIOLATION_WASH_COLOR: Color = Color(0.90, 0.15, 0.18, 0.20)

## Lazily built red wash — most tiles never need one. See _build_violation_wash.
var _violation_wash: ColorRect = null

var _guild_color: Color = Color.GRAY
var _guild_accent: Color = Color.GRAY

## Current font/icon scale (see REF_TILE_WIDTH), driven by this tile's live width.
var _content_scale: float = 1.0

## Plain Control (NOT a Container) hosting everything drawn on the tile. See _build_ui.
var _content_host: Control = null

var _base_style: StyleBoxFlat = null
var _stats_panel: PanelContainer = null
var _stats_panel_style: StyleBoxFlat = null
var _art_panel: PanelContainer = null
var _art_rect: TextureRect = null
var _guild_fallback: ColorRect = null
var _fallback_name_label: Label = null
## The four stat cells (HP / DMG / SHD / SPD). Each holds TWO pre-styled Labels stacked on top of
## each other — the number, and the empty-stat dot — of which exactly one is visible.
##
## Two labels rather than one restyled label, because restyling is what costs. Changing a Label's
## font size, outline or colour writes a theme override, and a theme override re-shapes the label's
## text synchronously: measured at ~1.6 ms per write while scrolling the catalogue grid. A card
## whose SHD is 0 followed by one whose SHD is 3 flipped four overrides on that stat alone, and
## across the four stats that was 95% of the cost of binding a tile. Both labels are styled once
## here and restyled only when the content scale moves, so showing a number where a dot was is now
## a text assignment and a visibility flip — no theme writes at all.
##
## Indexed by STAT_HP / STAT_DMG / STAT_SHD / STAT_SPD.
var _stat_num: Array[Label] = []
var _stat_dot: Array[Label] = []
var _type_row_panel: PanelContainer = null
var _type_label: Label = null
var _spawn_cost_label: Label = null
var _display_spawn_cost: int = -1
var _stance_row: HBoxContainer = null
var _name_panel: PanelContainer = null
var _name_panel_style: StyleBoxFlat = null
var _name_label: Label = null
var _atk_cell: PanelContainer = null
var _atk_mod_container: HBoxContainer = null
var _def_cell: PanelContainer = null
var _def_mod_container: HBoxContainer = null
var _gear_type_label: Label = null
var _locked_label: Label = null

## Touch-only long-press tracker (the right-click stand-in); null on mouse-driven desktops.
var _long_press: UITouch.LongPressTracker = null

func _ready() -> void:
	_build_ui()
	mouse_filter = Control.MOUSE_FILTER_STOP
	gui_input.connect(_on_gui_input)
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	# This one tile is the card everywhere it appears — the battle hand, the deck builder's grid, the
	# card browser, the conjure / graveyard viewer, the sandbox picker. Making it focusable here is
	# what puts every one of those grids on the keyboard's directional focus walk in a single place;
	# ui_accept then reports the same click the mouse does.
	#
	# It does NOT collide with the battle's own gold cursor: CardBattleController consumes the arrow
	# keys and Tab in _input(), so Godot's focus walk never sees them during a match, and the hand's
	# tiles are only reachable this way from the screens that do not consume them.
	PanelButtonFocus.attach(self, _activate)
	focus_entered.connect(_on_mouse_entered)
	focus_exited.connect(_on_mouse_exited)
	# Touchscreens have no right button, so press-and-hold stands in for it: the tracker fires
	# the same right-click signal, and _on_gui_input defers the tap to the release so a
	# long-press is never also a click. Null on mouse-driven desktops — that path is unchanged.
	if UITouch.is_touch_device():
		_long_press = UITouch.LongPressTracker.new()
		_long_press.on_long_press = func() -> void: hand_card_right_clicked.emit(hand_index)
	# The width the HOST asked for is the content scale's authority — and it is a HONEST width only
	# because _content_host severs the minimum-size chain (see _build_ui), so the tile's own size
	# follows what the host asked for instead of being clamped back up to the content's own minimum.
	resized.connect(_sync_content_scale)
	PanelButtonFocus.make_children_mouse_passthrough(self)
	_update_font_sizes()

## Scales an authored pixel size (font size, outline, icon side, margin) by the current content
## scale, never below 1 px.
func _scaled(px: int) -> int:
	return maxi(1, int(round(float(px) * _content_scale)))

## Recomputes the content scale from the tile's width and re-renders the face when it moved
## meaningfully. Width only: a tile is always laid out at the standard 240:340 card proportions
## (card_browser_controller._recompute_card_size) or the hand's 5:7, so height tracks width and a
## second term would only ever re-derive the same number.
func _sync_content_scale() -> void:
	if _resolve_content_scale():
		_apply_content_scale()

## Updates _content_scale from the tile's current width and reports whether it actually moved,
## WITHOUT re-rendering. Split out of _sync_content_scale so setup() can settle the scale before it
## draws the face: setup renders everything immediately afterwards, and letting the sync render
## first made every catalogue tile build its stance cells twice — node teardown and all — which was
## the single largest cost of filling the SHOP / DECK grid.
func _resolve_content_scale() -> bool:
	# The width to scale against is the LARGER of the live width and the requested minimum — never
	# `size.x` alone. A tile that has not been laid out since its host set custom_minimum_size still
	# reports the placeholder size _build_ui gave it (100 px), and a container never lays a child out
	# narrower than its minimum, so the minimum is the better estimate whenever it is the bigger of
	# the two. Reading the stale `size.x` here is what made every catalogue tile render its face
	# twice: once at 100/REF_TILE_WIDTH, then again when the real width arrived.
	var width: float = maxf(size.x, custom_minimum_size.x)
	if width <= 0.0:
		return false
	var target: float = clampf(width / REF_TILE_WIDTH, MIN_CONTENT_SCALE, 1.0)
	if absf(target - _content_scale) < CONTENT_SCALE_EPSILON:
		return false
	_content_scale = target
	return true

## Re-applies every scale-dependent size. The stats bar, the type row and the stance cells write
## their own font sizes and margins as they render, so all three are re-rendered rather than patched.
func _apply_content_scale() -> void:
	_update_font_sizes()
	if _card == null:
		return
	_update_stat_labels(_card)
	_update_type_row(_card)
	_update_bottom_row(_card)

func _update_font_sizes() -> void:
	if _stat_num.is_empty():
		return
	# The two label sets carry the sizes the old single label used to switch between on every render.
	for lbl: Label in _stat_num:
		_set_font_size(lbl, _scaled(26))
		_set_constant(lbl, &"outline_size", _scaled(5))
		_set_color(lbl, &"font_outline_color", Color(0, 0, 0, 0.9))
	for lbl: Label in _stat_dot:
		_set_font_size(lbl, _scaled(13))
		_set_constant(lbl, &"outline_size", _scaled(3))
	# Gaps count toward the content's width just like the glyphs do, so they scale with it.
	if _stance_row != null:
		_set_constant(_stance_row, &"separation", _scaled(2))
# modifier pills use per-pill Label font overrides set in _add_modifier_pill
	if _gear_type_label != null:
		_set_font_size(_gear_type_label, _scaled(24))
		_set_constant(_gear_type_label, &"outline_size", _scaled(4))
		_set_color(_gear_type_label, &"font_color", UITextStandard.COLOR_MUTED)
		_set_color(_gear_type_label, &"font_outline_color", Color(0, 0, 0, 0.9))
	if _type_label != null:
		_set_font_size(_type_label, _scaled(26))
		_set_constant(_type_label, &"outline_size", _scaled(4))
		_set_color(_type_label, &"font_outline_color", Color.BLACK)
	if _spawn_cost_label != null:
		_set_font_size(_spawn_cost_label, _scaled(22))
		_set_constant(_spawn_cost_label, &"outline_size", _scaled(3))
		_set_color(_spawn_cost_label, &"font_color", Color.WHITE)
		_set_color(_spawn_cost_label, &"font_outline_color", Color.BLACK)
	if _name_label != null:
		_set_font_size(_name_label, _scaled(22))
		_set_constant(_name_label, &"outline_size", _scaled(4))
	if _name_panel_style != null:
		_name_panel_style.content_margin_left = _scaled(3)
		_name_panel_style.content_margin_right = _scaled(3)
		_name_panel_style.content_margin_top = _scaled(1)
		_name_panel_style.content_margin_bottom = _scaled(1)
	if _fallback_name_label != null:
		_set_font_size(_fallback_name_label, _scaled(12))
		_set_constant(_fallback_name_label, &"outline_size", _scaled(3))
	if _locked_label != null:
		_set_font_size(_locked_label, _scaled(18))
		_set_constant(_locked_label, &"outline_size", _scaled(4))

func _build_ui() -> void:
	custom_minimum_size = Vector2(100, 130)
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# Backstop for the scale floor: content that still cannot fit at MIN_CONTENT_SCALE is trimmed at
	# the tile edge rather than spilling over its neighbours in the grid.
	clip_contents = true

	_base_style = StyleBoxFlat.new()
	_base_style.bg_color = Color("#2A2A3E")
	_base_style.set_border_width_all(2)
	_base_style.border_color = Color("#444466")
	_base_style.set_corner_radius_all(3)
	_base_style.set_content_margin_all(2)
	add_theme_stylebox_override("panel", _base_style)

	# ---------------------------------------------------------------------
	# THE TILE-SIZING INVARIANT — read before reparenting anything below.
	#
	# A tile's size must be decided by whoever lays the tile out (the deck builder / card browser
	# grid via custom_minimum_size, the hand panel via the same), never by what card it happens to
	# be showing. Godot containers propagate a child's minimum size upward, and a PanelContainer's
	# own minimum IS its children's — so the widest cards (~190 px of content) used to push this
	# tile out to that width no matter how narrow a tile the grid asked for. The FlowContainer then
	# wrapped early and the deliberate 4-equal-column grid came out as 2–3 uneven ones.
	#
	# A plain Control is NOT a Container: it reports no minimum size for its children and does not
	# resize them (they ride its rect via anchors). Hosting the whole card face under one severs
	# that chain, so this tile's minimum is exactly the custom_minimum_size its host set, and the
	# content is fitted to it by scaling instead (see REF_TILE_WIDTH) with clip_contents as the
	# backstop. Mirrors CardSlot's `_card_body`, which exists for the same reason.
	# ---------------------------------------------------------------------
	_content_host = Control.new()
	_content_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_content_host)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 1)
	_content_host.add_child(vbox)

	# Stats bar (top) — PanelContainer with guild dark color, 4 bold numbers: HP/D/S/T
	_stats_panel = PanelContainer.new()
	_stats_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stats_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stats_panel.size_flags_stretch_ratio = 1.0
	_stats_panel_style = StyleBoxFlat.new()
	_stats_panel_style.bg_color = Color(0.08, 0.08, 0.12)
	_stats_panel_style.set_content_margin_all(0)
	_stats_panel.add_theme_stylebox_override("panel", _stats_panel_style)
	vbox.add_child(_stats_panel)

	var stats_row: HBoxContainer = HBoxContainer.new()
	stats_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats_row.add_theme_constant_override("separation", 0)
	_stats_panel.add_child(stats_row)

	for i: int in range(STAT_ORDER.size()):
		stats_row.add_child(_make_stat_cell(Constants.STAT_COLORS.get(STAT_ORDER[i], Color.WHITE)))

	# Art panel (middle, fills remaining space)
	_art_panel = PanelContainer.new()
	_art_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_art_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_art_panel.size_flags_stretch_ratio = 6.0
	var art_style: StyleBoxFlat = StyleBoxFlat.new()
	art_style.bg_color = Color(0.2, 0.2, 0.3, 0.5)
	art_style.set_corner_radius_all(2)
	_art_panel.add_theme_stylebox_override("panel", art_style)
	vbox.add_child(_art_panel)

	_guild_fallback = ColorRect.new()
	_guild_fallback.set_anchors_preset(Control.PRESET_FULL_RECT)
	_guild_fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_guild_fallback.color = Color(0.2, 0.2, 0.3, 0.3)
	_art_panel.add_child(_guild_fallback)

	_fallback_name_label = Label.new()
	_fallback_name_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fallback_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fallback_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_fallback_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_fallback_name_label.add_theme_font_size_override("font_size", 12)
	_fallback_name_label.add_theme_color_override("font_color", Color.WHITE)
	_fallback_name_label.add_theme_constant_override("outline_size", 3)
	_fallback_name_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_fallback_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_guild_fallback.add_child(_fallback_name_label)

	_art_rect = TextureRect.new()
	_art_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_art_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art_rect.visible = false
	_art_panel.add_child(_art_rect)

	# Name cell (below art, above stance row) — guild-colored background, bold white text
	_name_panel = PanelContainer.new()
	_name_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_name_panel.size_flags_stretch_ratio = 1.0
	_name_panel_style = StyleBoxFlat.new()
	_name_panel_style.bg_color = Color(0.08, 0.08, 0.12)
	_name_panel_style.set_border_width_all(1)
	_name_panel_style.border_color = Color("#444466")
	_name_panel_style.content_margin_left = 3
	_name_panel_style.content_margin_right = 3
	_name_panel_style.content_margin_top = 1
	_name_panel_style.content_margin_bottom = 1
	_name_panel.add_theme_stylebox_override("panel", _name_panel_style)
	vbox.add_child(_name_panel)

	_name_label = Label.new()
	_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_name_label.add_theme_color_override("font_color", Color.WHITE)
	_name_label.add_theme_constant_override("outline_size", 4)
	_name_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_name_panel.add_child(_name_label)

	# Stance row (bottom — two element-colored cells with modifier numbers)
	_stance_row = HBoxContainer.new()
	_stance_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stance_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stance_row.size_flags_stretch_ratio = 1.0
	_stance_row.add_theme_constant_override("separation", 2)
	vbox.add_child(_stance_row)

	_atk_cell = PanelContainer.new()
	_atk_cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stance_row.add_child(_atk_cell)

	_atk_mod_container = HBoxContainer.new()
	_atk_mod_container.alignment = BoxContainer.ALIGNMENT_CENTER
	_atk_mod_container.add_theme_constant_override("separation", 3)
	_atk_mod_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_atk_mod_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_atk_cell.add_child(_atk_mod_container)

	_def_cell = PanelContainer.new()
	_def_cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stance_row.add_child(_def_cell)

	_def_mod_container = HBoxContainer.new()
	_def_mod_container.alignment = BoxContainer.ALIGNMENT_CENTER
	_def_mod_container.add_theme_constant_override("separation", 3)
	_def_mod_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_def_mod_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_def_cell.add_child(_def_mod_container)

	_gear_type_label = Label.new()
	_gear_type_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gear_type_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_gear_type_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gear_type_label.visible = false
	_stance_row.add_child(_gear_type_label)

	# Type row (bottom — rarity-colored panel with card type and spawn cost)
	_type_row_panel = PanelContainer.new()
	_type_row_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_type_row_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_type_row_panel.size_flags_stretch_ratio = 1.0
	vbox.add_child(_type_row_panel)

	var type_row_content: HBoxContainer = HBoxContainer.new()
	type_row_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_type_row_panel.add_child(type_row_content)

	_type_label = Label.new()
	_type_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_type_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	type_row_content.add_child(_type_label)

	_spawn_cost_label = Label.new()
	_spawn_cost_label.size_flags_horizontal = Control.SIZE_SHRINK_END
	_spawn_cost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	type_row_content.add_child(_spawn_cost_label)


# ---------------------------------------------------------------------------
# Idempotent theme-override setters
#
# Writing a theme override on a Label is NOT free when the value is unchanged: it invalidates the
# label's layout, which re-shapes the text through the TextServer synchronously. On the virtualised
# catalogue grid every tile bind re-applied the four stat labels' font size, colour and outline —
# sixteen re-shapes for a card whose numbers were usually the same size as the last card's. Measured
# over a scroll of the whole catalogue that was 97% of the entire cost of binding a tile.
#
# So every per-bind override goes through these: check first, write only on a real change.
# ---------------------------------------------------------------------------

static func _set_font_size(label: Label, px: int) -> void:
	if label.has_theme_font_size_override("font_size") and label.get_theme_font_size("font_size") == px:
		return
	label.add_theme_font_size_override("font_size", px)

static func _set_constant(node: Control, key: StringName, value: int) -> void:
	if node.has_theme_constant_override(key) and node.get_theme_constant(key) == value:
		return
	node.add_theme_constant_override(key, value)

static func _set_color(node: Control, key: StringName, value: Color) -> void:
	if node.has_theme_color_override(key) and node.get_theme_color(key) == value:
		return
	node.add_theme_color_override(key, value)


## Shows `value` in stat cell `index`, or the empty-stat dot when it is the field's default.
##
## Writes no theme overrides and toggles no visibility — both looks are pre-styled and both labels
## stay visible, so this is two text assignments, one of which is usually a no-op (Label early-outs
## on equal text). See _stat_num for why that matters and _make_stat_cell for why nothing hides.
func _set_stat(index: int, value: int, default_value: int) -> void:
	if index < 0 or index >= _stat_num.size():
		return
	if value == default_value:
		_stat_num[index].text = ""
		_stat_dot[index].text = "●"
	else:
		_stat_dot[index].text = ""
		_stat_num[index].text = str(value)

## One stat cell: a MarginContainer holding the number label and the empty-stat dot label stacked on
## top of each other, registered into _stat_num / _stat_dot. See those for why there are two.
##
## A CONTAINER, not a bare Control, and both labels stay VISIBLE with the unused one emptied rather
## than hidden. Both details exist to keep the stats bar's height honest: the bar is sized by its
## content's minimum height, so a cell that reports none (a bare Control) let the bar shrink until
## the numbers overflowed it into the card art, and a cell whose min came and went with a hidden
## child would make the bar's height jitter from card to card. A container over two always-visible
## labels reports the taller label's height, always — which is exactly what the single label it
## replaced used to report.
func _make_stat_cell(stat_color: Color) -> Control:
	var cell: MarginContainer = MarginContainer.new()
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cell.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cell.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var num: Label = _make_stat_label()
	num.add_theme_color_override("font_color", stat_color)
	cell.add_child(num)
	_stat_num.append(num)

	var dot: Label = _make_stat_label()
	dot.add_theme_color_override("font_color", stat_color)
	dot.add_theme_color_override("font_outline_color", Color.WHITE)
	cell.add_child(dot)
	_stat_dot.append(dot)
	return cell

func _make_stat_label() -> Label:
	var lbl: Label = Label.new()
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return lbl

func setup(card: TCGCardInstance, index: int, display_spawn_cost: int = -1) -> void:
	_card = card
	hand_index = index
	_display_spawn_cost = display_spawn_cost
	if card == null:
		return

	# Settle the content scale before anything renders — `resized` may not have fired yet for the
	# tile size the host just set. Deliberately NOT _sync_content_scale(): that re-renders the face,
	# and this function renders it in full below anyway, so every tile would build its stance cells
	# twice. _update_font_sizes carries the scale to the labels that only it writes.
	if _resolve_content_scale():
		_update_font_sizes()

	var guild_fill: Color = Constants.GUILD_FILL_COLORS.get(card.definition.faction, Color.GRAY)
	var guild_accent: Color = Constants.GUILD_ALT_COLORS.get(card.definition.faction, guild_fill)
	var guild_dark: Color = Constants.GUILD_COLORS.get(card.definition.faction, Color(0.08, 0.08, 0.12))
	_guild_color = guild_accent
	_guild_accent = guild_accent

	# Stats bar: mid-translucent blend — brighter than full guild_dark but not full fill
	var stats_bg: Color = guild_dark.lerp(guild_fill, 0.35)
	stats_bg.a = 0.55
	_stats_panel_style.bg_color = stats_bg
	_stats_panel_style.border_color = guild_accent
	_stats_panel_style.set_border_width_all(1)

	_update_stat_labels(card)

	# Accent-colored border, fill-tinted card background. This repaints over any selection glow, so
	# the flag has to follow — set_selected early-outs on an unchanged flag, and a re-bound tile that
	# still claimed to be selected could never be re-highlighted.
	_base_style.border_color = guild_accent
	_base_style.bg_color = Color("#2A2A3E").lerp(guild_fill, 0.1)
	_base_style.set_border_width_all(2)
	_selected = false
	_violation = false
	if _violation_wash != null:
		_violation_wash.visible = false

	# Art panel: minimal tint overlay + guild accent border (cached per faction)
	var faction_key: int = card.definition.faction
	var art_style: StyleBoxFlat
	if not _shared_art_styles.has(faction_key):
		art_style = StyleBoxFlat.new()
		art_style.bg_color = guild_fill * Color(1, 1, 1, 0.05)
		art_style.set_corner_radius_all(2)
		art_style.set_border_width_all(1)
		_shared_art_styles[faction_key] = art_style
	else:
		art_style = _shared_art_styles[faction_key]
	art_style.border_color = guild_accent
	_art_panel.add_theme_stylebox_override("panel", art_style)
	_guild_fallback.color = guild_fill * Color(1, 1, 1, 0.3)

	# Card art — resolves the player's active variant theme (DEFAULT == base art). A cache hit
	# applies synchronously; a miss loads on the ResourceLoader's background thread and swaps
	# in when it lands (the guild-colored fallback shows meanwhile), so a grid full of
	# first-seen cards never stalls the frame on art loads. The id check drops a stale
	# delivery when this pooled card is re-bound to a different card mid-load.
	_bind_card_art(card)

	# Name cell: same guild-colored bg as stats bar and type row
	var name_bg: Color = guild_dark.lerp(guild_fill, 0.35)
	name_bg.a = 0.55
	_name_panel_style.bg_color = name_bg
	_name_panel_style.border_color = guild_accent
	_name_label.text = card.definition.card_name

	_update_type_row(card)
	_update_bottom_row(card)

## Art binding is separate from layout so alternate rules can reuse this tile for generated cards.
func _bind_card_art(card: TCGCardInstance) -> void:
	_art_generation += 1
	ArtworkService.shared().cancel(_art_subscription)
	_art_rect.visible = false
	# Drop the previous card's art rather than merely hiding it. A recycled tile that kept the
	# reference would hold that texture resident for as long as the grid is open — see release_art.
	_art_rect.texture = null
	_guild_fallback.visible = true
	_fallback_name_label.text = card.definition.card_name
	if not browser_art_managed:
		_art_subscription = ArtworkService.shared().subscribe(
			CardDatabase.get_active_card_artwork_reference(card.definition.id), self,
			_apply_loaded_art.bind(_art_generation), 10)
		if _art_subscription < 0:
			get_tree().process_frame.connect(_retry_art_subscription, CONNECT_ONE_SHOT)

func _retry_art_subscription() -> void:
	if _art_subscription < 0 and _card != null and not browser_art_managed:
		_bind_card_art(_card)

## Stats bar: HP (green), D/attack (red), S/shield (blue), T/speed (purple).
##
## Which numbers depends on why this tile exists (see show_base_stats): a card in play prints its
## LIVE values, a card in a catalogue prints the PRINTED ones off its definition. SPD is mapped
## through StatDisplay either way — Gear and Specials have no speed at all, so the field's
## default of 1 collapses to the empty-stat circle instead of reading as a real value.
func _update_stat_labels(card: TCGCardInstance) -> void:
	var d: CardDefinition = card.definition
	if show_base_stats:
		_set_stat(STAT_HP, d.hp, 0)
		_set_stat(STAT_DMG, d.attack, 0)
		_set_stat(STAT_SHD, d.defense, 0)
		_set_stat(STAT_SPD, StatDisplay.speed_display_value(d.card_class, d.speed), 0)
	else:
		_set_stat(STAT_HP, card.current_hp, 0)
		_set_stat(STAT_DMG, card.get_effective_attack(), 0)
		_set_stat(STAT_SHD, card.current_shield, 0)
		_set_stat(STAT_SPD, StatDisplay.speed_display_value(d.card_class, card.get_effective_speed()), 0)

func _update_type_row(card: TCGCardInstance) -> void:
	var type_str: String = Constants.CardClass.keys()[card.definition.card_class]
	var rarity_color: Color = Constants.RARITY_COLORS.get(card.definition.rarity, Color("#835220"))
	var guild_dark_col: Color = Constants.GUILD_COLORS.get(card.definition.faction, Color(0.08, 0.08, 0.12))
	var guild_fill_col: Color = Constants.GUILD_FILL_COLORS.get(card.definition.faction, Color.GRAY)

	# Rarity footer: same translucent bg as stats bar so both sections share identical styling
	var type_row_bg: Color = guild_dark_col.lerp(guild_fill_col, 0.35)
	type_row_bg.a = 0.55
	var rarity_style := StyleBoxFlat.new()
	rarity_style.bg_color = type_row_bg
	rarity_style.border_color = _guild_accent
	rarity_style.set_border_width_all(1)
	rarity_style.corner_radius_bottom_left = 2
	rarity_style.corner_radius_bottom_right = 2
	rarity_style.content_margin_left = _scaled(4)
	rarity_style.content_margin_right = _scaled(4)
	rarity_style.content_margin_top = _scaled(1)
	rarity_style.content_margin_bottom = _scaled(1)
	_type_row_panel.add_theme_stylebox_override("panel", rarity_style)

	_type_label.text = type_str
	_set_color(_type_label, &"font_color", rarity_color)
	_set_font_size(_type_label, _scaled(26))

	# Every class costs spawn points now, so every card shows its price — except a free (Common
	# Gear/Special) one, where a "0" badge would read as a stat rather than as "costs nothing".
	var cost: int = _display_spawn_cost if _display_spawn_cost >= 0 else card.get_spawn_cost()
	_spawn_cost_label.text = str(cost)
	_spawn_cost_label.visible = cost > 0

func _update_bottom_row(card: TCGCardInstance) -> void:
	if card.definition.card_class == Constants.CardClass.GEAR:
		_atk_cell.visible = false
		_def_cell.visible = false
		_gear_type_label.visible = true
		_gear_type_label.text = _get_gear_subtype_name(card.definition)
	elif card.definition.card_class == Constants.CardClass.SPECIAL:
		_atk_cell.visible = false
		_def_cell.visible = false
		_gear_type_label.visible = true
		# Show the Special's subclass (e.g. "SCROLL" in S25; later seasons use other
		# subclasses), falling back to the generic "SPECIAL" when none is authored.
		var subclass: String = card.definition.subclass
		_gear_type_label.text = subclass.to_upper() if subclass != "" else "SPECIAL"
	else:
		_atk_cell.visible = true
		_def_cell.visible = true
		_gear_type_label.visible = false
		_update_stance_cells(card)

func _get_gear_subtype_name(definition: CardDefinition) -> String:
	# Check card_class FIRST — Special cards have their own class
	if definition.card_class == Constants.CardClass.SPECIAL:
		return "SPECIAL"
	if definition.get("gear_subtype") != null:
		var key: String = Constants.GearSubtype.keys()[definition.gear_subtype]
		if key == "CONSUMABLE":
			return "POTION"
		return key
	var subclass: String = definition.subclass.to_upper() if definition.subclass != "" else ""
	if "WEAPON" in subclass or "SWORD" in subclass or "BOW" in subclass:
		return "WEAPON"
	elif "SHIELD" in subclass:
		return "SHIELD"
	elif "ARMOR" in subclass:
		return "ARMOR"
	elif "AMULET" in subclass:
		return "AMULET"
	elif "POTION" in subclass or "CONSUMABLE" in subclass:
		return "POTION"
	elif "SPECIAL" in subclass:
		return "SPECIAL"
	return "GEAR"

func _update_stance_cells(card: TCGCardInstance) -> void:
	var atk_element: Constants.ElementType = Constants.ElementType.PHYSICAL
	var atk_ability: CardAbility = null
	if card.definition.attack_ability != null:
		atk_element = card.definition.attack_ability.element
		atk_ability = card.definition.attack_ability

	var def_element: Constants.ElementType = Constants.ElementType.PHYSICAL
	var def_ability: CardAbility = null
	if card.definition.defense_ability != null:
		def_element = card.definition.defense_ability.element
		def_ability = card.definition.defense_ability

	var atk_color: Color = Constants.ELEMENT_COLORS.get(atk_element, Color("#947A66"))
	var def_color: Color = Constants.ELEMENT_COLORS.get(def_element, Color("#947A66"))
	_style_cell(_atk_cell, _atk_mod_container, atk_color, atk_ability, true)
	_style_cell(_def_cell, _def_mod_container, def_color, def_ability, false)

func _style_cell(cell: PanelContainer, mod_container: HBoxContainer, element_color: Color, ability: CardAbility, is_attack_cell: bool) -> void:
	# Element bg + guild accent border (fresh per call — border varies per guild)
	var style := StyleBoxFlat.new()
	style.bg_color = element_color
	style.border_color = _guild_color
	style.set_border_width_all(1)
	style.corner_radius_top_left = 2
	style.corner_radius_top_right = 2
	style.corner_radius_bottom_left = 2
	style.corner_radius_bottom_right = 2
	style.content_margin_top = _scaled(2)
	style.content_margin_bottom = _scaled(2)
	style.content_margin_left = _scaled(2)
	style.content_margin_right = _scaled(2)
	cell.add_theme_stylebox_override("panel", style)

	# Unparent before freeing: a queued node keeps its place in this HBoxContainer's layout until the
	# end of the frame, so re-rendering a card twice in one frame would leave two expand-fill rows
	# splitting the cell and overflowing it. Mirrors CardSlot._style_cell, where board repaints made
	# that visible as icons and pills flickering out during an attack.
	for child: Node in mod_container.get_children():
		mod_container.remove_child(child)
		child.queue_free()

	# Attack-type icon followed by one bordered pill per modified stat. Each pill
	# is tinted to match its stat type (HP green, DMG red, SHD blue, SPD purple);
	# unmodified stats are omitted entirely.
	var inner := HBoxContainer.new()
	inner.alignment = BoxContainer.ALIGNMENT_CENTER
	inner.add_theme_constant_override("separation", _scaled(2))
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mod_container.add_child(inner)

	if ability != null:
		_add_attack_type_icon(inner, ability, is_attack_cell)
		if ability.damage_modifier != 0:
			_add_modifier_pill(inner, ability.damage_modifier, "dmg")
		if ability.shield_modifier != 0:
			_add_modifier_pill(inner, ability.shield_modifier, "shd")
		if ability.speed_modifier != 0:
			_add_modifier_pill(inner, ability.speed_modifier, "spd")
		if ability.health_modifier != 0:
			_add_modifier_pill(inner, ability.health_modifier, "hp")

func _add_attack_type_icon(container: HBoxContainer, ability: CardAbility, is_attack_cell: bool) -> void:
	var tex: Texture2D = Constants.get_attack_type_icon(ability.attack_type)
	if tex == null:
		return
	# Bordered background matching the stat-modifier pills: always red in the
	# attack cell, always blue in the defense cell, with a black border.
	var bg := PanelContainer.new()
	var bg_style := StyleBoxFlat.new()
	bg_style.bg_color = Constants.STAT_COLORS.dmg if is_attack_cell else Constants.STAT_COLORS.shd
	bg_style.set_corner_radius_all(3)
	bg_style.set_border_width_all(1)
	bg_style.border_color = Color.BLACK
	bg_style.content_margin_top = _scaled(1)
	bg_style.content_margin_bottom = _scaled(1)
	bg_style.content_margin_left = _scaled(2)
	bg_style.content_margin_right = _scaled(2)
	bg.add_theme_stylebox_override("panel", bg_style)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	container.add_child(bg)

	var icon := TextureRect.new()
	icon.texture = tex
	icon.custom_minimum_size = Vector2(_scaled(20), _scaled(20))
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.add_child(icon)

## Adds one signed-value pill (e.g. "+2") tinted to `stat_key`'s colour.
##
## The pill carries the VALUE; which stat it belongs to is carried by its colour and by its fixed
## position in the run (DMG, SHD, SPD, HP). It briefly also carried a one-letter stat tag, so colour
## was not the sole channel for readers who cannot separate SHD blue from SPD purple — but on a tile
## this small the letter crowded the number it exists to qualify. That information lives on the card
## DETAIL panel instead, which spells each modifier out in full ("+2 DMG", "+1 SHD") beside the same
## colour, and which is what the hover and shop previews show.
func _add_modifier_pill(container: HBoxContainer, value: int, stat_key: String) -> void:
	var pill := PanelContainer.new()
	var pill_style := StyleBoxFlat.new()
	pill_style.bg_color = Constants.STAT_COLORS.get(stat_key, Color.GRAY)
	pill_style.set_corner_radius_all(3)
	pill_style.set_border_width_all(1)
	pill_style.border_color = Color.BLACK
	pill_style.content_margin_top = _scaled(1)
	pill_style.content_margin_bottom = _scaled(1)
	pill_style.content_margin_left = _scaled(4)
	pill_style.content_margin_right = _scaled(4)
	pill.add_theme_stylebox_override("panel", pill_style)
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	container.add_child(pill)

	var num_label := Label.new()
	num_label.text = "%s%d" % ["+" if value > 0 else "", value]
	num_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	num_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	num_label.add_theme_font_size_override("font_size", _scaled(24))
	num_label.add_theme_color_override("font_color", Color.WHITE)
	num_label.add_theme_constant_override("outline_size", _scaled(3))
	num_label.add_theme_color_override("font_outline_color", Color.BLACK)
	num_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(num_label)

func set_dimmed(dimmed: bool) -> void:
	_dimmed = dimmed
	_apply_tint()

## Marks this tile as LOCKED — listed in the shop but not yet buyable. Greys the whole card and
## stamps a "LOCKED" banner across it, so a locked card reads as unavailable at a glance while
## still showing what it IS (the player can still click it to price its unlock).
##
## Kept separate from set_dimmed, which is the transient "can't play this right now" state used
## in-match: a card can be both, and the two must not fight over `modulate` — see _apply_tint.
func set_locked(locked: bool) -> void:
	if _locked == locked:
		return
	_locked = locked
	if _locked_banner == null:
		_build_locked_banner()
	_locked_banner.visible = locked
	_apply_tint()

## Resolves the card's overall tint from both greying states at once. Locked wins where they
## overlap: it is the stronger statement, and a locked card is never playable anyway.
func _apply_tint() -> void:
	if _locked:
		modulate = LOCKED_TINT
	elif _dimmed:
		modulate = Color(0.5, 0.5, 0.5, 0.7)
	else:
		modulate = Color.WHITE

## Builds the LOCKED banner lazily — most tiles never need one. A centred label over a translucent
## black band across the card's middle, mouse-transparent so it never eats the tile's own clicks.
func _build_locked_banner() -> void:
	_locked_banner = PanelContainer.new()
	_locked_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_locked_banner.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	_locked_banner.anchor_right = 1.0
	_locked_banner.anchor_top = 0.42
	_locked_banner.anchor_bottom = 0.58
	_locked_banner.offset_left = 0.0
	_locked_banner.offset_right = 0.0
	_locked_banner.offset_top = 0.0
	_locked_banner.offset_bottom = 0.0
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0.72)
	style.border_color = LOCKED_LABEL_COLOR
	style.set_border_width_all(1)
	_locked_banner.add_theme_stylebox_override("panel", style)

	var label: Label = Label.new()
	label.text = "LOCKED"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", _scaled(18))
	label.add_theme_color_override("font_color", LOCKED_LABEL_COLOR)
	label.add_theme_constant_override("outline_size", _scaled(4))
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_locked_banner.add_child(label)
	_locked_label = label
	# Parented to the anchor-driven host, not to this PanelContainer: a container would fit the
	# banner to the whole card rect and its anchors (the 42%–58% middle band) would be ignored.
	_content_host.add_child(_locked_banner)

## The CardDefinition this tile is currently showing, or null when it is parked. A recycled
## catalogue tile shows a different card over its life, so its signal handlers must ask rather than
## capture — see CardBrowserController._make_card_tile.
func get_card_def() -> CardDefinition:
	return _card.definition if _card != null else null

## The live instance behind the tile, for the hover preview. Null while parked.
func get_card_instance() -> TCGCardInstance:
	return _card

## Drops the tile's card art and unbinds it, for a virtualised grid parking the tile off screen.
##
## Releasing the TEXTURE is the point: a tile holds a hard reference to its art, and card art decodes
## to ~1.1 MiB apiece, so tiles that kept the art of every card ever scrolled past were what made
## CardDatabase's texture cache cap unenforceable on a grid bigger than the cap.
func release_art() -> void:
	_art_generation += 1
	ArtworkService.shared().cancel(_art_subscription)
	_art_subscription = 0
	_card = null
	if _art_rect != null:
		_art_rect.texture = null
		_art_rect.visible = false
	if _guild_fallback != null:
		_guild_fallback.visible = true

func set_selected(selected: bool) -> void:
	# Writing the stylebox marks it changed and redraws the tile, so a no-op call is not free —
	# and the grid re-asserts the selection on every refresh.
	if _selected == selected:
		return
	_selected = selected
	_apply_border()

## Flags this tile as breaking a deck-building rule — a copy over its rarity cap, an off-guild card
## in a mono-guild deck, a class over its slot cap, a card the player does not own enough of.
##
## Deliberately NOT a lock: the tile stays fully lit and fully interactive, because removing the
## copy is exactly the action the player is being asked to take. Compare set_locked, which greys a
## card OUT of reach.
func set_violation(flagged: bool) -> void:
	if _violation == flagged:
		return
	_violation = flagged
	# The overlay is built on the first flag and reused after that — a tile that is never flagged
	# never pays for one.
	if flagged and _violation_wash == null:
		_build_violation_wash()
	if _violation_wash != null:
		_violation_wash.visible = flagged
	_apply_border()

## Builds the red wash lazily. A mouse-transparent ColorRect over the whole face, parented to the
## anchor-driven content host for the same reason the LOCKED banner is: a Container parent would
## fit it to the card rect and ignore its anchors.
##
## A ColorRect rather than `modulate`, because modulate is already spoken for — _apply_tint owns it
## for the locked and dimmed states, and a flagged card in a shop grid has to be able to be both.
func _build_violation_wash() -> void:
	_violation_wash = ColorRect.new()
	_violation_wash.color = VIOLATION_WASH_COLOR
	_violation_wash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_violation_wash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_content_host.add_child(_violation_wash)

## Resolves the tile's border from both states at once. The violation wins the COLOUR — it is the
## alarm, and it has to survive the cursor moving onto the card — while the selection still thickens
## the border, so a selected illegal card reads as both at once rather than as neither.
func _apply_border() -> void:
	if _violation:
		_base_style.border_color = VIOLATION_BORDER_COLOR
	elif _selected:
		_base_style.border_color = Color.GOLD
	else:
		_base_style.border_color = _guild_color
	var width: int = 2
	if _violation and _selected:
		width = 5
	elif _violation:
		width = 4
	elif _selected:
		width = 3
	_base_style.set_border_width_all(width)

func _on_mouse_entered() -> void:
	if not UITouch.is_touch_device():
		hand_card_hovered.emit(hand_index)

func _on_mouse_exited() -> void:
	if _preview_touch_index >= 0:
		return
	if _long_press != null:
		_long_press.cancel()
	hand_card_hover_exited.emit()

## The tile's primary action, independent of what triggered it — the keyboard path (PanelButtonFocus,
## on ui_accept) reports the same single click a left mouse button does.
func _activate() -> void:
	hand_card_clicked.emit(hand_index)

var _preview_touch_index := -1

func _input(event: InputEvent) -> void:
	# Global input receives releases even after the pointer leaves this control.
	if _preview_touch_index < 0:
		return
	if event is InputEventScreenTouch and event.index == _preview_touch_index and (not event.pressed or event.canceled):
		_preview_touch_index = -1
		if _long_press != null and (event.canceled or not get_global_rect().has_point(event.position)):
			_long_press.cancel()
		hand_card_hover_exited.emit()
	elif event is InputEventScreenDrag and event.index == _preview_touch_index and not get_global_rect().has_point(event.position):
		_preview_touch_index = -1
		_on_mouse_exited()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _preview_touch_index >= 0:
		_preview_touch_index = -1
		_on_mouse_exited()

func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and event.pressed and _preview_touch_index < 0:
		_preview_touch_index = event.index
		hand_card_hovered.emit(hand_index)

	if _long_press != null and event is InputEventMouseMotion:
		_long_press.handle_motion((event as InputEventMouseMotion).global_position)
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and _long_press != null:
			if mb.pressed:
				hand_card_hovered.emit(hand_index)
			else:
				hand_card_hover_exited.emit()
			# Touch path: the tap commits on RELEASE, so a press-and-hold can become the
			# right-click stand-in instead of a click. A double-tap still lands as
			# double_click on its second press (Godot's touch emulation carries it through).
			if mb.pressed:
				if mb.double_click:
					_long_press.cancel()
					hand_card_double_clicked.emit(hand_index)
				else:
					_long_press.handle_press(mb.global_position)
			elif not _long_press.handle_release():
				hand_card_clicked.emit(hand_index)
			accept_event()
			return
		if not mb.pressed:
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			# Godot delivers the second press of a double click as a separate event with
			# double_click set; route it to its own signal so listeners (e.g. the deck
			# builder's add/remove) can act on double clicks without the single-click path.
			if mb.double_click:
				hand_card_double_clicked.emit(hand_index)
			else:
				hand_card_clicked.emit(hand_index)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			hand_card_right_clicked.emit(hand_index)
			accept_event()
