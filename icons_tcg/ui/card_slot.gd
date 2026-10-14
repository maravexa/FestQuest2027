## CardSlot — a single board slot that displays an empty state or a creature card.
## Supports portrait (attack stance) and landscape (defense stance) layouts.
## Emits signals for click interactions. Used by GameBoardController.
class_name CardSlot
extends PanelContainer

signal slot_clicked(slot_index: int, is_front_row: bool, is_player: bool)
signal slot_right_clicked(slot_index: int, is_front_row: bool, is_player: bool)
signal slot_hovered(slot_index: int, is_front_row: bool, is_player: bool)
signal slot_hover_exited(slot_index: int, is_front_row: bool, is_player: bool)

## Slot identity — set by parent board controller.
var slot_index: int = 0
var is_front_row: bool = true
var is_player: bool = true

## Currently displayed card (null = empty).
var _card: TCGCardInstance = null

## Visual state tracking.
var _highlight_type: String = "none"
var _can_attack: bool = false
var _tween: Tween = null
## Signature of the last rendered card state; lets update_display() skip rebuilds when nothing changed.
var _last_display_sig: Dictionary = {}



# ---------------------------------------------------------------------------
# Design constants
# ---------------------------------------------------------------------------

const EMPTY_BG := Color(0.133, 0.133, 0.133, 0.35)
const EMPTY_BORDER := Color(0.2, 0.2, 0.2, 0.3)
const STUN_OVERLAY := Color(0.2, 0.2, 0.2, 0.5)
const FROZEN_COLOR := Color("#44DDFF")
# Card frame aspect ratios (width / height) fed to the frame's AspectRatioContainer.
# ATTACK is a portrait card (taller than wide); DEFENSE is the same card laid on its side.
const PORTRAIT_RATIO := 5.0 / 7.0   # ATTACK stance (tall)
const LANDSCAPE_RATIO := 7.0 / 5.0  # DEFENSE stance (wide)
# Minimum square side (px) every board square is floored to. DO NOT REMOVE.
# A slot's height is NOT self-supporting: it is driven by the AspectRatioContainer wrapper
# (GameBoardController._wrap_slot_in_arc), which does NOT report a width-driven minimum height.
# So an empty or content-light slot can collapse to ~0 px on exported builds — observed
# repeatedly on Linux x86_64: empty slots become un-droppable, occupied ones go tiny/squished.
# This floor guarantees a usable square even before the first squaring pass runs; the proper
# per-layout square height is then pinned by GameBoardController._apply_slot_square_heights().
# See docs/games/icons-tcg/presentation-and-input.md → "Board sizing invariant".
const MIN_SLOT_PX: float = 48.0

# Card-frame width (px) the hard-coded font / icon sizes below were authored against. When a board
# square gives the frame LESS width than this, every one of those sizes is scaled down by the same
# factor so the stats row and the stance cells always fit inside the card. Content is never scaled
# UP, so at the reference width (and wider) the card looks exactly as authored.
const REF_FRAME_WIDTH: float = 150.0
const MIN_CONTENT_SCALE: float = 0.45
# Hysteresis on the content scale: ignore changes smaller than this so dragging the window edge
# doesn't rebuild every slot's stance cells on every frame.
const CONTENT_SCALE_EPSILON: float = 0.02

# ---------------------------------------------------------------------------
# UI references — card frame (aspect-ratio card rectangle inside square slot)
# ---------------------------------------------------------------------------

## Plain Control (NOT a Container) hosting the whole card. See _build_ui for why this matters.
var _content_host: Control = null
var _frame_arc: AspectRatioContainer = null
## Plain Control the frame arc actually sizes; the card frame rides its rect via anchors.
## This is the AUTHORITY on the card frame's geometry — see _sync_content_scale().
var _frame_host: Control = null
var _card_frame: PanelContainer = null
## Plain Control hosting everything drawn inside the card frame. See _build_ui for why this
## third host exists (a PanelContainer clamps its OWN rect up to its children's minimum size).
var _card_body: Control = null
var _card_frame_style: StyleBoxFlat = null

## When true, this slot scales its content off the PORTRAIT frame width in BOTH stances, so flipping
## stance changes the card's shape without changing the size of anything drawn inside it. Off by
## default: the live board wants the stance-dependent scale. Set by the Help screen's demo board —
## see _sync_content_scale().
var stance_locked_scale: bool = false

## Current font/icon scale (see REF_FRAME_WIDTH), driven by the card frame's live width.
var _content_scale: float = 1.0

# ---------------------------------------------------------------------------
# UI references — portrait layout (ATTACK stance)
# ---------------------------------------------------------------------------

var _portrait_layout: VBoxContainer = null
# Stats bar — PanelContainer wrapper (receives guild dark color) + HBox inside
var _portrait_title_panel: PanelContainer = null
var _portrait_title_panel_style: StyleBoxFlat = null
var _portrait_title_row: HBoxContainer = null
var _portrait_hp_label: Label = null
var _portrait_d_label: Label = null
var _portrait_s_label: Label = null
var _portrait_t_label: Label = null
## SIMPLE mode row (see _build_simple_stats_row): DMG | [HP bar / SHIELD bar] | SPD.
var _simple_row: HBoxContainer = null
var _simple_d_label: Label = null
var _simple_t_label: Label = null
var _simple_hp_bar: StatSegmentBar = null
var _simple_shd_bar: StatSegmentBar = null
## Live hover-damage split for this square, as shield-then-HP. Both zero when no attack is being
## previewed onto it. Only SIMPLE mode renders it — the classic numbers have nowhere to put it.
var _preview_shield_loss: int = 0
var _preview_hp_loss: int = 0
# Art
var _portrait_art_panel: PanelContainer = null
var _portrait_art_rect: TextureRect = null
var _portrait_guild_fallback: ColorRect = null
var _portrait_fallback_name_label: Label = null
# Stance row — two element-colored cells side by side
var _portrait_stance_row: HBoxContainer = null
var _portrait_atk_cell: PanelContainer = null
var _portrait_atk_mod_container: HBoxContainer = null
var _portrait_def_cell: PanelContainer = null
var _portrait_def_mod_container: HBoxContainer = null
var _portrait_gear_type_label: Label = null

# Current stance — used to determine card frame aspect ratio.
# The portrait VBoxContainer layout is used for BOTH stances.
# Defense stance just makes the card frame wider (landscape shape).
var _current_stance: Constants.Stance = Constants.Stance.ATTACK

# ---------------------------------------------------------------------------
# UI references — overlays
# ---------------------------------------------------------------------------

var _overlay_container: Control = null
var _overlay_bg: ColorRect = null
var _overlay_label: Label = null
var _spawn_orbit: CPUParticles2D = null
var _spawn_orbit_extent: float = 0.0
var _sleeping_card_back: PanelContainer = null
var _attack_indicator: Panel = null

# ---------------------------------------------------------------------------
# UI references — pip overlay
# ---------------------------------------------------------------------------

var _pip_overlay: Control = null
## One HBoxContainer per element that currently has stacks, stacked and CENTRED on the card art.
## See _build_pip_overlay.
var _pip_column: VBoxContainer = null

const _PIP_SCENE := preload("res://icons_tcg/ui/element_pip.tscn")
const _SPAWN_ORBIT_PRESET := preload("res://shared/data/particles/core_spawn_rainbow_orbit.tres")
const _PARTICLE_QUALITY := preload("res://shared/vfx/particle_quality.gd")

## Height of one element's pip row. ElementPip asks for PIP_SIZE + 2 px; this is that plus a hair of
## breathing room so adjacent rows do not look like one blob. The column carries only the elements
## actually stacked, so a creature under one element is one row tall and stays centred.
const PIP_ROW_HEIGHT: float = 13.0

# ---------------------------------------------------------------------------
# Style
# ---------------------------------------------------------------------------

var _base_style: StyleBoxFlat = null
var _guild_accent: Color = Color.GRAY

## Touch-only long-press tracker (the right-click stand-in — stance toggle in battle); null on
## mouse-driven desktops.
var _long_press: UITouch.LongPressTracker = null

func _ready() -> void:
	_build_ui()
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	gui_input.connect(_on_gui_input)
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	# Touchscreens have no right button, so press-and-hold stands in for it — in battle that is
	# the stance toggle. The tap itself then commits on release (see _on_gui_input).
	if UITouch.is_touch_device():
		_long_press = UITouch.LongPressTracker.new()
		_long_press.on_long_press = func() -> void: slot_right_clicked.emit(slot_index, is_front_row, is_player)
	# Classic/Simple is a live setting: repaint this square when it changes rather than waiting for
	# the card on it to do something.
	MiniGameSettings.video_changed.connect(_on_video_setting_changed)
	# The card frame is sized by its AspectRatioContainer (_frame_arc), which re-fits it to the
	# slot's current square automatically on every layout pass — no manual re-fit on resize needed.
	# _frame_host's width additionally drives the content scale so the card's text/icons always fit
	# inside it. Track _frame_host, NOT _card_frame: _frame_host is the arc's ratio-fit rect by
	# construction, while _card_frame merely rides it (see _sync_content_scale).
	_frame_host.resized.connect(_sync_content_scale)
	clear_display()
	# Make all child nodes ignore mouse so only the root CardSlot catches clicks.
	_set_children_mouse_passthrough(self)
	_update_font_sizes()

## Scales an authored pixel size (font size, outline, icon side, margin) by the current content
## scale, never below 1 px.
func _scaled(px: int) -> int:
	return maxi(1, int(round(float(px) * _content_scale)))

## Recomputes the content scale from the card frame's INTENDED width and re-applies it when it moved
## meaningfully.
##
## The width is read off `_frame_host` — the plain Control the AspectRatioContainer fits — and never
## off `_card_frame`. That distinction is the whole fix for the ATTACK-stance blow-up: `_card_frame`
## is a PanelContainer, and `Control::_size_changed()` clamps ANY control's anchored rect up to its
## own combined minimum size. So a frame narrower than the card's content (which is exactly the
## portrait/ATTACK case — a portrait frame is only ~0.71x the square's width, where a landscape /
## DEFENSE frame gets the full width) was silently widened to the content's minimum and grew to the
## right, out of its square. Worse, scaling off that clamped width was self-defeating: a frame
## widened to ~145 px reported "plenty of room", the content stayed full size, and the scale settled
## at the wrong value instead of shrinking to fit. `_frame_host` carries no minimum size, so its
## width is the true ratio-fit width and the loop can't form.
##
## WIDTH ONLY is deliberate, and adding a height term would be a regression. `_frame_arc` fits the
## frame to the slot square at the stance's ratio, so the two stances see different widths for the
## same square and the landscape/DEFENSE frame is the shorter one — which looks like it should also
## be measured vertically. It doesn't need to be: `_portrait_layout`'s vertical minimum is roughly
## `64 * _content_scale + 2` px (stat-bar line height + the 24 px attack-type icon and its margins;
## the art panel carries no minimum), and against a landscape frame height of `0.714 * slot` that
## leaves headroom at every size down to MIN_SLOT_PX — ~30.7 px needed vs ~34.3 px available at the
## 48 px floor, and a wider margin everywhere above it. Taking min(width, height) instead would have
## rendered DEFENSE content at ~71% of ATTACK content and made cards visibly shrink on every stance
## flip, to prevent a clip that cannot occur.
func _sync_content_scale() -> void:
	if _frame_host == null or _frame_host.size.x <= 0.0:
		return
	# A slot in stance_locked_scale mode measures the PORTRAIT frame width for its square whatever
	# stance it is actually in, so a stance flip does not resize the card's content.
	#
	# On the real board the stance-dependent scale is correct and deliberate (see the long note
	# above): a landscape frame genuinely has more room, and shrinking it to portrait size would make
	# every card visibly shrink on a stance flip. In a STATIC PREVIEW nothing is being played, the
	# same card is shown in both stances to explain the difference between them, and content jumping
	# ~40% between the two reads as the preview rescaling itself. So the Help screen's demo board
	# opts in and the board does not. Portrait is the smaller of the two, so nothing can clip.
	var frame_width: float = _frame_host.size.x
	if stance_locked_scale:
		frame_width = minf(size.x, size.y) * PORTRAIT_RATIO
	var target: float = clampf(frame_width / REF_FRAME_WIDTH, MIN_CONTENT_SCALE, 1.0)
	if absf(target - _content_scale) < CONTENT_SCALE_EPSILON:
		return
	_content_scale = target
	_apply_content_scale()

## Re-applies every scale-dependent size. The stats bar and the stance cells write their own font
## sizes as they render, so both are re-rendered rather than patched in place.
func _apply_content_scale() -> void:
	_update_font_sizes()
	if _card == null:
		return
	_update_stats_bar(_card, _portrait_hp_label, _portrait_d_label, _portrait_s_label, _portrait_t_label)
	_update_bottom_row(_card)

func _update_font_sizes() -> void:
	if _portrait_hp_label == null:
		return
	for lbl: Label in [_portrait_hp_label, _portrait_d_label, _portrait_s_label, _portrait_t_label,
			_simple_d_label, _simple_t_label]:
		if lbl == null:
			continue
		lbl.add_theme_font_size_override("font_size", _scaled(26))
		lbl.add_theme_constant_override("outline_size", _scaled(5))
		lbl.add_theme_color_override("font_outline_color", Color.WHITE)
	# The bars' internal gaps are authored px too, so they track the same scale.
	for bar: StatSegmentBar in [_simple_hp_bar, _simple_shd_bar]:
		if bar != null:
			bar.px_scale = _content_scale
			bar.queue_redraw()
	# Gaps count toward the content's width just like the glyphs do, so they scale with it.
	if _portrait_stance_row != null:
		_portrait_stance_row.add_theme_constant_override("separation", _scaled(2))
	# modifier pills use per-pill Label font overrides set in _add_modifier_pill
	if _portrait_gear_type_label != null:
		_portrait_gear_type_label.add_theme_font_size_override("font_size", _scaled(24))
		_portrait_gear_type_label.add_theme_constant_override("outline_size", _scaled(4))
		_portrait_gear_type_label.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
		_portrait_gear_type_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	if _portrait_fallback_name_label != null:
		_portrait_fallback_name_label.add_theme_font_size_override("font_size", _scaled(12))
		_portrait_fallback_name_label.add_theme_constant_override("outline_size", _scaled(3))
	if _overlay_label != null:
		_overlay_label.add_theme_font_size_override("font_size", _scaled(UITouch.font_px(13)))


## Sets the card frame's aspect ratio for a stance. The frame's AspectRatioContainer then fits it
## to the slot's current square automatically — no imperative width/height math, no stale geometry.
func _apply_stance_ratio(stance: Constants.Stance) -> void:
	if _frame_arc == null:
		return
	_frame_arc.ratio = PORTRAIT_RATIO if stance == Constants.Stance.ATTACK else LANDSCAPE_RATIO

func _build_ui() -> void:
	# Slot background — plain square, no content margin, slot-level highlights go here
	_base_style = StyleBoxFlat.new()
	_base_style.bg_color = EMPTY_BG
	_base_style.border_color = EMPTY_BORDER
	_base_style.set_border_width_all(1)
	_base_style.set_corner_radius_all(3)
	add_theme_stylebox_override("panel", _base_style)

	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# Permanent height floor so the slot can never collapse to 0 px before the board's squaring
	# pass pins its real square height (see MIN_SLOT_PX). Width stays driven by EXPAND_FILL.
	custom_minimum_size.y = MIN_SLOT_PX

	# ---------------------------------------------------------------------
	# THE CENTERING INVARIANT — read before restructuring this subtree.
	#
	# A board square's geometry must be decided by the BOARD alone (row width → wrapper
	# AspectRatioContainer → slot), never by what a card happens to be showing. Godot Containers
	# propagate their children's minimum sizes upward AND clamp their children back up to it
	# (`fit_child_in_rect` / AspectRatioContainer's `child_size.max(child_minsize)`), so a card whose
	# stats row or stance cells are naturally wider than its square used to push that minimum out
	# through the frame, the slot, and its wrapper into the board's HBox row. Once the row's summed
	# minimum exceeded the board width the HBox laid every cell out at its minimum and the whole row
	# spilled to the RIGHT, cards straddling their neighbours — and it only snapped back on the next
	# board resize (e.g. the hand panel auto-closing at the start of the player's turn), which is
	# exactly the "shifts right mid-combat, resets on my turn" report.
	#
	# The fix is three plain Controls. A Control is NOT a Container: it reports no minimum size for
	# its children and does not resize them (they follow its rect via anchors). Putting one at each
	# boundary severs the minimum-size chain in both directions:
	#
	#   CardSlot (PanelContainer, clip_contents)
	#    └ _content_host : Control          ← slot/row/board can never see the card's minimum size
	#       └ _frame_arc : AspectRatioContainer (ratio = stance, STRETCH_FIT)
	#          └ _frame_host : Control      ← the arc's min-size clamp has nothing to clamp to,
	#             └ _card_frame             ←   so the frame is EXACTLY the ratio-fit centered rect
	#                └ _card_body : Control ← the frame's OWN min-size clamp likewise has nothing
	#                   └ portrait layout + overlays          to clamp to
	#
	# _card_body is the third sever and is NOT optional. Severing the chain at the arc is not enough,
	# because `Control::_size_changed()` clamps a control's anchored rect up to its own combined
	# minimum size — and a PanelContainer's minimum size is its children's. So `_card_frame` used to
	# be widened past `_frame_host` by the very content it was supposed to bound, growing rightward
	# (default GROW_DIRECTION_END) out of its square. It only bit in ATTACK stance: a portrait frame
	# gets ~0.71x the square's width, where the landscape DEFENSE frame gets the full width and stayed
	# wider than its content. Hosting the content under a plain Control drops the frame's minimum size
	# to zero, so the frame is the ratio-fit rect in both stances.
	#
	# Content that still cannot fit is handled by scaling it down (see REF_FRAME_WIDTH) and, as a
	# backstop, by clipping it inside the card frame. Neither can move the card out of its square.
	# ---------------------------------------------------------------------
	_content_host = Control.new()
	_content_host.set_anchors_preset(Control.PRESET_FULL_RECT)
	_content_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_content_host)

	# AspectRatioContainer fills the slot and sizes the card frame to the card's aspect ratio,
	# centered. The board lays each slot out as a square (GameBoardController._wrap_slot_in_arc),
	# so STRETCH_FIT reproduces the old portrait/landscape sizing reactively on every layout pass —
	# no imperative sizing, no deferred fit, no stale geometry for the frame to drift off-center.
	_frame_arc = AspectRatioContainer.new()
	_frame_arc.set_anchors_preset(Control.PRESET_FULL_RECT)
	_frame_arc.ratio = PORTRAIT_RATIO
	_frame_arc.stretch_mode = AspectRatioContainer.STRETCH_FIT
	_frame_arc.alignment_horizontal = AspectRatioContainer.ALIGNMENT_CENTER
	_frame_arc.alignment_vertical = AspectRatioContainer.ALIGNMENT_CENTER
	_frame_arc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content_host.add_child(_frame_arc)

	# The zero-minimum-size stand-in the arc actually fits. SIZE_FILL (Control's default) makes
	# fit_child_in_rect hand it the computed ratio rect verbatim.
	_frame_host = Control.new()
	_frame_host.size_flags_horizontal = Control.SIZE_FILL
	_frame_host.size_flags_vertical = Control.SIZE_FILL
	_frame_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame_arc.add_child(_frame_host)

	# CardFrame is the actual card rectangle with guild-colored border. It rides _frame_host's rect
	# via anchors, and clips so oversized content is trimmed at the card edge instead of spilling
	# into (or past) the square.
	_card_frame = PanelContainer.new()
	_card_frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	_card_frame.clip_contents = true
	_card_frame_style = StyleBoxFlat.new()
	_card_frame_style.bg_color = Color("#1E1E2E")
	_card_frame_style.border_color = EMPTY_BORDER
	_card_frame_style.set_border_width_all(2)
	_card_frame_style.set_corner_radius_all(4)
	_card_frame.add_theme_stylebox_override("panel", _card_frame_style)
	_frame_host.add_child(_card_frame)

	# The zero-minimum-size body every card visual lives under (see the invariant above). The frame
	# is a PanelContainer, so it fits this to its content rect (inset by the border) automatically.
	_card_body = Control.new()
	_card_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_frame.add_child(_card_body)

	_build_portrait_layout()
	_build_overlays()
	_build_pip_overlay()

func _build_portrait_layout() -> void:
	_portrait_layout = VBoxContainer.new()
	# _card_body is a plain Control, so the layout rides its rect via anchors rather than being
	# fitted by a container. Overflow (if the content scale bottoms out) is clipped by _card_frame.
	_portrait_layout.set_anchors_preset(Control.PRESET_FULL_RECT)
	_portrait_layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_layout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_portrait_layout.add_theme_constant_override("separation", 1)
	_card_body.add_child(_portrait_layout)

	# Stats bar: PanelContainer with guild dark color, fixed height strip
	_portrait_title_panel = PanelContainer.new()
	_portrait_title_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_title_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_portrait_title_panel.size_flags_stretch_ratio = 1.0
	_portrait_title_panel_style = StyleBoxFlat.new()
	_portrait_title_panel_style.bg_color = Color(0.08, 0.08, 0.12)
	_portrait_title_panel_style.set_content_margin_all(0)
	_portrait_title_panel.add_theme_stylebox_override("panel", _portrait_title_panel_style)
	_portrait_layout.add_child(_portrait_title_panel)

	_portrait_title_row = HBoxContainer.new()
	_portrait_title_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_title_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_portrait_title_row.add_theme_constant_override("separation", 0)
	_portrait_title_panel.add_child(_portrait_title_row)

	# SIMPLE mode's replacement row, built alongside the four numbers and swapped by visibility.
	# Both live in the tree at once so flipping the setting is a repaint, not a rebuild.
	_build_simple_stats_row()

	_portrait_hp_label = _make_stat_label()
	_portrait_d_label = _make_stat_label()
	_portrait_s_label = _make_stat_label()
	_portrait_t_label = _make_stat_label()
	_portrait_title_row.add_child(_portrait_hp_label)
	_portrait_title_row.add_child(_portrait_d_label)
	_portrait_title_row.add_child(_portrait_s_label)
	_portrait_title_row.add_child(_portrait_t_label)

	# Art panel: direct VBoxContainer child, takes 6x the space of stats/stance rows.
	_portrait_art_panel = PanelContainer.new()
	_portrait_art_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_art_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_portrait_art_panel.size_flags_stretch_ratio = 6.0
	var portrait_art_style: StyleBoxFlat = StyleBoxFlat.new()
	portrait_art_style.bg_color = Color(0.2, 0.2, 0.3, 0.3)
	portrait_art_style.set_corner_radius_all(2)
	_portrait_art_panel.add_theme_stylebox_override("panel", portrait_art_style)
	_portrait_layout.add_child(_portrait_art_panel)

	_portrait_guild_fallback = ColorRect.new()
	_portrait_guild_fallback.set_anchors_preset(Control.PRESET_FULL_RECT)
	_portrait_guild_fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait_guild_fallback.color = Color(0.2, 0.2, 0.3, 0.3)
	_portrait_art_panel.add_child(_portrait_guild_fallback)

	_portrait_fallback_name_label = Label.new()
	_portrait_fallback_name_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_portrait_fallback_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_portrait_fallback_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_portrait_fallback_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_portrait_fallback_name_label.add_theme_font_size_override("font_size", 12)
	_portrait_fallback_name_label.add_theme_color_override("font_color", Color.WHITE)
	_portrait_fallback_name_label.add_theme_constant_override("outline_size", 3)
	_portrait_fallback_name_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_portrait_fallback_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait_guild_fallback.add_child(_portrait_fallback_name_label)

	_portrait_art_rect = TextureRect.new()
	_portrait_art_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_portrait_art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_portrait_art_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait_art_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait_art_rect.visible = false
	_portrait_art_panel.add_child(_portrait_art_rect)

	# Stance row: proportional strip — two element-colored cells with 2px gap
	_portrait_stance_row = HBoxContainer.new()
	_portrait_stance_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_stance_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_portrait_stance_row.size_flags_stretch_ratio = 1.0
	_portrait_stance_row.add_theme_constant_override("separation", 2)
	_portrait_layout.add_child(_portrait_stance_row)

	_portrait_atk_cell = PanelContainer.new()
	_portrait_atk_cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_atk_cell.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_portrait_stance_row.add_child(_portrait_atk_cell)

	_portrait_atk_mod_container = HBoxContainer.new()
	_portrait_atk_mod_container.alignment = BoxContainer.ALIGNMENT_CENTER
	_portrait_atk_mod_container.add_theme_constant_override("separation", 3)
	_portrait_atk_mod_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_atk_mod_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_portrait_atk_cell.add_child(_portrait_atk_mod_container)

	_portrait_def_cell = PanelContainer.new()
	_portrait_def_cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_def_cell.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_portrait_stance_row.add_child(_portrait_def_cell)

	_portrait_def_mod_container = HBoxContainer.new()
	_portrait_def_mod_container.alignment = BoxContainer.ALIGNMENT_CENTER
	_portrait_def_mod_container.add_theme_constant_override("separation", 3)
	_portrait_def_mod_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_def_mod_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_portrait_def_cell.add_child(_portrait_def_mod_container)

	_portrait_gear_type_label = Label.new()
	_portrait_gear_type_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_portrait_gear_type_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_portrait_gear_type_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_gear_type_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_portrait_gear_type_label.visible = false
	_portrait_stance_row.add_child(_portrait_gear_type_label)


func _build_overlays() -> void:
	# Sleeping card back — covers the card frame (portrait orientation)
	_sleeping_card_back = PanelContainer.new()
	_sleeping_card_back.visible = false
	_sleeping_card_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sleeping_card_back.set_anchors_preset(Control.PRESET_FULL_RECT)
	var sleep_style: StyleBoxFlat = StyleBoxFlat.new()
	sleep_style.bg_color = Color(0.3, 0.3, 0.3, 0.8)
	sleep_style.set_border_width_all(2)
	sleep_style.border_color = Color(0.5, 0.5, 0.5, 0.6)
	sleep_style.set_corner_radius_all(3)
	_sleeping_card_back.add_theme_stylebox_override("panel", sleep_style)
	var sleep_label: Label = Label.new()
	sleep_label.text = "ZZZ"
	sleep_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sleep_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sleep_label.add_theme_font_size_override("font_size", UITouch.font_px(14))
	# Near-opaque: this label is the only signal the creature cannot act, and at the old 0.5
	# alpha it was grey-on-grey over the sleep plate.
	sleep_label.add_theme_color_override("font_color", Color(0.85, 0.85, 0.88, 0.95))
	sleep_label.add_theme_constant_override("outline_size", 2)
	sleep_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	sleep_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sleep_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_sleeping_card_back.add_child(sleep_label)
	_card_body.add_child(_sleeping_card_back)

	# Stun/frozen overlay — covers the card frame contents
	_overlay_container = Control.new()
	_overlay_container.visible = false
	_overlay_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	_card_body.add_child(_overlay_container)

	_overlay_bg = ColorRect.new()
	_overlay_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_container.add_child(_overlay_bg)

	# SPAWNING uses the same orbital motion language as Aether Orbit, but with a full rainbow
	# palette. It loops only while this plate is active and follows the per-game particle tier.
	_spawn_orbit = CPUParticles2D.new()
	_spawn_orbit.visible = false
	_spawn_orbit.emitting = false
	_spawn_orbit.local_coords = true
	_spawn_orbit.z_index = 1
	_overlay_container.add_child(_spawn_orbit)
	_overlay_container.resized.connect(_configure_spawn_orbit)

	_overlay_label = Label.new()
	_overlay_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_overlay_label.add_theme_font_size_override("font_size", 13)
	_overlay_label.add_theme_color_override("font_color", Color.WHITE)
	_overlay_label.z_index = 2
	_overlay_container.add_child(_overlay_label)

	# Attack indicator — subtle glow strip at bottom of the slot (not the card frame)
	_attack_indicator = Panel.new()
	_attack_indicator.visible = false
	_attack_indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_attack_indicator.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_attack_indicator.custom_minimum_size = Vector2(0, 2)
	var atk_style: StyleBoxFlat = StyleBoxFlat.new()
	atk_style.bg_color = Color(1.0, 0.9, 0.2, 0.8)
	_attack_indicator.add_theme_stylebox_override("panel", atk_style)
	add_child(_attack_indicator)

func _build_pip_overlay() -> void:
	# Pip overlay laid over the CARD ART, centred in it.
	#
	# It used to hang off the bottom edge of the SLOT, straddling the border — which put the pips
	# outside the card, over the gap between squares, where on a packed board they read as belonging
	# to the row rather than to any one creature. Parented to the art panel they sit on the portrait
	# they describe, and they travel with it: the frame is re-fitted on every stance flip, and a
	# child of the art follows that for free where a slot-anchored overlay did not.
	_pip_overlay = Control.new()
	_pip_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pip_overlay.z_index = 1
	_pip_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_portrait_art_panel.add_child(_pip_overlay)

	# One ROW PER ELEMENT, stacked bottom-up. Every stack used to go into a single row, which meant
	# "3 red, 2 green, 1 purple" arrived as six touching circles the player had to count and sort by
	# colour in their head. Split by element, each row is one colour and its length IS that element's
	# stack count — the two questions a player actually asks ("which elements am I under?" and "how
	# many of each?") are both answered by looking, not counting.
	_pip_column = VBoxContainer.new()
	# Centred in the art, growing symmetrically as elements are added, rather than stacking up from
	# an edge. One element sits in the middle of the portrait; five still fit inside it.
	_pip_column.alignment = BoxContainer.ALIGNMENT_CENTER
	_pip_column.add_theme_constant_override("separation", 0)
	_pip_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pip_column.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pip_overlay.add_child(_pip_column)

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func update_display(card_instance: TCGCardInstance) -> void:
	_card = card_instance
	if _card == null:
		clear_display()
		return

	# Re-sync the content scale before deciding anything: `resized` may not have fired for the
	# square this card is landing in yet. Cheap and idempotent — it early-outs unless the scale
	# actually moved.
	_sync_content_scale()

	# Skip the (expensive) rebuild when this slot already shows this exact card state.
	# refresh_full_board() re-displays all 18 slots on every action; most are unchanged.
	var sig: Dictionary = _compute_display_sig(_card)
	if sig == _last_display_sig:
		return
	_last_display_sig = sig

	# Priority 1: Portal — show card-back only, no pips
	if _card.creature_state == Constants.CreatureState.PORTAL:
		_card_frame.visible = true
		_portrait_layout.visible = false
		_sleeping_card_back.visible = true
		_overlay_container.visible = false
		_set_spawn_orbit_active(false)
		_update_pips(null)
		# Face-down portal cards always read as a portrait card-back.
		_apply_stance_ratio(Constants.Stance.ATTACK)
		return

	_sleeping_card_back.visible = false

	# Switch stance — portrait layout is used for both stances.
	# Only the card frame aspect ratio changes (portrait = tall, landscape = wide).
	var new_stance: Constants.Stance = _card.stance
	if new_stance != _current_stance and _portrait_layout.visible:
		_animate_stance_switch(new_stance)
	else:
		_current_stance = new_stance
		_apply_stance_ratio(new_stance)

	# Portrait layout always visible
	_portrait_layout.visible = true

	# Build shared data
	var guild_fill: Color = Constants.GUILD_FILL_COLORS.get(_card.definition.faction, Color.GRAY)
	var guild_accent: Color = Constants.GUILD_ALT_COLORS.get(_card.definition.faction, guild_fill)
	var guild_dark: Color = Constants.GUILD_COLORS.get(_card.definition.faction, Color(0.08, 0.08, 0.12))
	var texture: Texture2D = CardDatabase.get_active_card_texture(_card.definition.id)
	_guild_accent = guild_accent

	# Card frame border color = guild accent color
	_card_frame_style.border_color = guild_accent

	# Stats bar: dark bg + guild accent border
	_portrait_title_panel_style.bg_color = guild_dark
	_portrait_title_panel_style.border_color = guild_accent
	_portrait_title_panel_style.set_border_width_all(1)

	_card_frame.visible = true

	# Update layout — single portrait VBoxContainer used for all stances
	_update_stats_bar(_card, _portrait_hp_label, _portrait_d_label, _portrait_s_label, _portrait_t_label)
	_update_art_panel(_portrait_art_panel, _portrait_art_rect, _portrait_guild_fallback, texture, guild_fill)
	_portrait_fallback_name_label.text = _card.definition.card_name

	# Bottom row: the stance cells for a creature, the type label for gear/special. _update_bottom_row
	# already calls _update_stance_cells on the creature branch — this used to call it a second time
	# straight after, which doubled the cell rebuild on every repaint and, for gear/special, repopulated
	# the two cells it had just hidden.
	_update_bottom_row(_card)

	# Overlays
	_update_overlays(_card)

	# Element pip counters
	_update_pips(_card)


## Builds a comparable snapshot of every mutable field that affects this slot's rendering.
## Definition-derived fields (name, faction, abilities, art) are constant per instance, so the
## card reference itself stands in for them.
func _compute_display_sig(card: TCGCardInstance) -> Dictionary:
	return {
		# WHICH card, by VALUE — never the instance reference.
		#
		# This used to be `card` itself, which works only while the same object stays in the slot.
		# The viewer paths rebuild every creature from scratch on every board update
		# (TCGBoardState.apply_display_side → TCGCardInstance.from_net_view), so the reference was
		# different every time, the signature never matched, and the early-out below never fired:
		# a REPLAY (and a LAN spectator) repainted all 18 slots in full on every single snapshot.
		# Measured at 12.65 ms per step average and 44.8 ms at worst, headless, before any rendering
		# — which is the replay "freeze". By value it early-outs the way live play always did.
		#
		# Two different creatures that share an id AND every stat below render identically, so
		# collapsing them is correct rather than merely tolerable.
		"card": card.definition.id if card.definition != null else &"",
		"state": card.creature_state,
		"stance": card.stance,
		"hp": card.current_hp,
		"atk": card.get_effective_attack(),
		"shield": card.current_shield,
		"spd": card.get_display_speed(),  # attacks LEFT this turn once it has swung
		"stunned": card.is_stunned,
		"lost_turns": card.lost_turn_count,
		"frozen": card.is_frozen,
		"untargetable": card.is_untargetable(),
		# By value for the same reason as "card" above — a rebuilt board hands over a new gear
		# instance every update, so an instance reference here defeated the early-out on its own.
		"weapon": card.equipped_weapon.definition.id if card.equipped_weapon != null \
			and card.equipped_weapon.definition != null else &"",
		"stacks": card.element_stacks.duplicate(),
		# The DERIVED maxima, not just the current values. SIMPLE mode sizes each bar's segment count
		# from get_effective_max_hp() / get_effective_shield(), which fold in aura bonuses,
		# bonus_shield, spellweave and the stance ability — terms no other key here covers. Without
		# them, a modifier that raises a creature's ceiling WITHOUT moving its current value left the
		# signature unchanged, update_display early-outed, and the bar kept the old cell count until
		# something else happened to repaint it. That read as "the count is wrong after a stance
		# switch", because a stance flip moves current_shield and so was often the thing that
		# eventually corrected it.
		"max_hp_eff": card.get_effective_max_hp(),
		"shield_eff": card.get_effective_shield(),
		# The two upkeep projections the bars mark with regeneration dashes. Both are derived state
		# rather than stored stats — the heal one is board-wide (a MENDING singer three squares away
		# moves it) — so neither is covered by any other key here, and without them a bar would keep
		# showing last turn's forecast.
		"regen_hp": card.projected_upkeep_heal,
		"regen_shd": card.projected_upkeep_shield,
		"blocked_regen_shd": card.projected_upkeep_shield_blocked,
		# Not a property of the card at all — but the signature is what decides whether this slot
		# repaints, and flipping Classic/Simple has to repaint every square that is otherwise
		# unchanged. Cheaper than invalidating all 18 slots from the settings signal.
		"simple": simple_stats_enabled(),
	}

## Repaints when the board-card display mode flips under a live match.
func _on_video_setting_changed(game: StringName, key: StringName) -> void:
	if game != &"tcg":
		return
	if key == &"particle_quality":
		_configure_spawn_orbit()
		_set_spawn_orbit_active(_card != null and _card.is_spawning())
		return
	if key != &"card_display":
		return
	if _card == null:
		return
	_last_display_sig = {}  # force the early-out in update_display to miss
	update_display(_card)


func clear_display() -> void:
	# Already empty — nothing below would change a pixel. Worth the guard because
	# refresh_full_board() clears every unoccupied slot on EVERY board update, and most of the 18
	# are empty for most of a match: without it a replay repainted ~14 empty squares per snapshot
	# (styleboxes, visibility flags and a full pip rebuild each) to no effect.
	if _card == null and _last_display_sig.is_empty() and not _card_frame.visible:
		return
	_card = null
	_last_display_sig = {}
	_current_stance = Constants.Stance.DEFENSE
	_card_frame.visible = false
	_portrait_layout.visible = false
	_sleeping_card_back.visible = false
	_overlay_container.visible = false
	_set_spawn_orbit_active(false)
	_attack_indicator.visible = false

	_base_style.bg_color = EMPTY_BG
	_base_style.border_color = EMPTY_BORDER
	_base_style.set_border_width_all(1)
	_update_pips(null)

func set_highlight(highlight_type: String) -> void:
	_highlight_type = highlight_type
	var style := StyleBoxFlat.new()
	match highlight_type:
		"spawn_valid":
			style.bg_color = Color(1.0, 1.0, 0.0, 0.25)
			style.border_color = Color(1.0, 1.0, 0.0, 0.6)
			style.set_border_width_all(2)
		"attackable":
			style.bg_color = Color(1.0, 1.0, 0.0, 0.15)
			style.border_color = Color(1.0, 1.0, 0.0, 0.4)
			style.set_border_width_all(2)
		"has_ability":
			# Light blue — a selectable attacker that also has a non-damage combat action (heal,
			# conjure/resurrect, recycle). Distinguishes "does more than attack" from plain "attackable"
			# yellow, and flags the creatures that can hold up the auto-attack-the-face transition.
			style.bg_color = Color(0.3, 0.75, 1.0, 0.18)
			style.border_color = Color(0.3, 0.75, 1.0, 0.55)
			style.set_border_width_all(2)
		"selected":
			style.bg_color = Color(1.0, 0.95, 0.7, 0.3)
			style.border_color = Color(1.0, 0.95, 0.7, 0.7)
			style.set_border_width_all(3)
		"valid_target":
			style.bg_color = Color(0.8, 0.1, 0.1, 0.25)
			style.border_color = Color(0.8, 0.1, 0.1, 0.6)
			style.set_border_width_all(2)
		"invalid_target":
			# A protected enemy is still part of the targeting picture, just not a legal click yet.
			# Keep the same red vocabulary at a deliberately quiet opacity so BURROW and screened
			# back-row Icons read as unavailable rather than as absent targets.
			style.bg_color = Color(0.8, 0.1, 0.1, 0.07)
			style.border_color = Color(0.8, 0.1, 0.1, 0.22)
			style.set_border_width_all(1)
		"gear_valid":
			# Legacy/tutorial gear marker. Live equip targeting uses gear_empty / gear_replace below.
			style.bg_color = Color(0.9, 0.8, 0.0, 0.25)
			style.border_color = Color(0.9, 0.8, 0.0, 0.6)
			style.set_border_width_all(2)
		"gear_empty":
			style.bg_color = Color(0.1, 0.8, 0.1, 0.25)
			style.border_color = Color(0.1, 0.8, 0.1, 0.7)
			style.set_border_width_all(2)
		"gear_replace":
			style.bg_color = Color(0.95, 0.75, 0.05, 0.25)
			style.border_color = Color(0.95, 0.75, 0.05, 0.75)
			style.set_border_width_all(2)
		"heal_living":
			style.bg_color = Color(0.1, 0.8, 0.1, 0.25)
			style.border_color = Color(0.1, 0.8, 0.1, 0.6)
			style.set_border_width_all(2)
		"heal_undead":
			style.bg_color = Color(0.8, 0.1, 0.1, 0.25)
			style.border_color = Color(0.8, 0.1, 0.1, 0.6)
			style.set_border_width_all(2)
		_:
			style.bg_color = EMPTY_BG
			style.border_color = EMPTY_BORDER
			style.set_border_width_all(1)
			if _card != null:
				var _fill: Color = Constants.GUILD_FILL_COLORS.get(_card.definition.faction, EMPTY_BORDER)
				_card_frame_style.border_color = Constants.GUILD_ALT_COLORS.get(
					_card.definition.faction, _fill
				)
	style.corner_radius_top_left = 3
	style.corner_radius_top_right = 3
	style.corner_radius_bottom_left = 3
	style.corner_radius_bottom_right = 3
	add_theme_stylebox_override("panel", style)
	_base_style = style

func set_attackable(can_attack: bool) -> void:
	_can_attack = can_attack
	_attack_indicator.visible = can_attack

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _get_card_background_color() -> Color:
	return _card_frame_style.bg_color

## SIMPLE mode's stat row: DMG at the far left, SPD at the far right, and between them the HP and
## SHIELD bars stacked vertically. The two numbers keep the outer quarters the classic row gives
## them, so the eye finds damage and speed in the same place in either mode; only the middle half
## changes from two numbers into two bars.
func _build_simple_stats_row() -> void:
	_simple_row = HBoxContainer.new()
	_simple_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_simple_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_simple_row.add_theme_constant_override("separation", 0)
	_simple_row.visible = false
	_portrait_title_panel.add_child(_simple_row)

	_simple_d_label = _make_stat_label()
	_simple_row.add_child(_simple_d_label)

	var bars := VBoxContainer.new()
	bars.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bars.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Two of the row's four quarters, matching the two middle numbers it replaces.
	bars.size_flags_stretch_ratio = 2.0
	bars.add_theme_constant_override("separation", 1)
	_simple_row.add_child(bars)

	# SHIELD on TOP, HP beneath it — damage is spent top-down through the pair, so the bars are
	# stacked in the order they are actually consumed.
	_simple_shd_bar = StatSegmentBar.new()
	_simple_shd_bar.fill_color = Constants.STAT_COLORS.shd
	_simple_shd_bar.blocked_color = Constants.ELEMENT_COLORS[Constants.ElementType.STORM]
	_simple_shd_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_simple_shd_bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bars.add_child(_simple_shd_bar)

	_simple_hp_bar = StatSegmentBar.new()
	_simple_hp_bar.fill_color = Constants.STAT_COLORS.hp
	_simple_hp_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_simple_hp_bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bars.add_child(_simple_hp_bar)

	_simple_t_label = _make_stat_label()
	_simple_row.add_child(_simple_t_label)


## Whether the board draws cards in SIMPLE mode. Read live from the per-game video setting so the
## pause menu's toggle applies without a match restart.
static func simple_stats_enabled() -> bool:
	return MiniGameSettings.video_index(&"tcg", &"card_display") == 1


func _make_stat_label() -> Label:
	var lbl: Label = Label.new()
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	return lbl


func _update_stats_bar(
	card_instance: TCGCardInstance,
	hp_label: Label, d_label: Label, s_label: Label, t_label: Label
) -> void:
	var simple: bool = simple_stats_enabled()
	if _portrait_title_row != null:
		_portrait_title_row.visible = not simple
	if _simple_row != null:
		_simple_row.visible = simple
	if simple:
		_update_simple_stats(card_instance)
		return

	_set_stat_label(hp_label, card_instance.current_hp, 0, Constants.STAT_COLORS.hp)
	_set_stat_label(d_label, card_instance.get_effective_attack(), 0, Constants.STAT_COLORS.dmg)
	_set_stat_label(s_label, card_instance.current_shield, 0, Constants.STAT_COLORS.shd)
	# SPD shows its number (including 1) for creatures; Gear and Specials have no speed at all, so
	# StatDisplay maps them to 0 and they collapse to the stat circle like any other empty stat.
	_set_stat_label(t_label, StatDisplay.speed_display_value(
		card_instance.definition.card_class, card_instance.get_display_speed()), 0, Constants.STAT_COLORS.spd)


## SIMPLE mode's half of _update_stats_bar. DMG and SPD reuse the classic number styling; HP and
## SHIELD become segment counts. Each bar's segment total is the larger of the stat's current value
## and its maximum, so an overhealed or overshielded creature grows its bar instead of pinning it
## full.
##
## The two bars are handed a COMMON denominator (the larger of the two segment counts), which is what
## makes one segment mean the same width in both: a creature with 1 shield over 5 HP draws a shield
## bar a fifth as long, rather than one box stretched to the width of five.
##
## Each bar is also told how much of its empty run comes BACK at the next upkeep, which it marks with
## a dash per cell (see StatSegmentBar). Both numbers come from the engine's own projections rather
## than from arithmetic here — TCGCardInstance.project_shield_upkeep() shares regeneration's
## signed calculation, and TCGUpkeepResolver.project_upkeep_heal() is built from the helpers
## that pay the healing out — so what the card promises and what the turn delivers cannot drift.
func _update_simple_stats(card_instance: TCGCardInstance) -> void:
	_set_stat_label(_simple_d_label, card_instance.get_effective_attack(), 0, Constants.STAT_COLORS.dmg)
	_set_stat_label(_simple_t_label, StatDisplay.speed_display_value(
		card_instance.definition.card_class, card_instance.get_display_speed()), 0, Constants.STAT_COLORS.spd)
	var hp_max: int = card_instance.get_effective_max_hp() + card_instance.overheal
	var shd_max: int = card_instance.get_effective_shield() + card_instance.overshield
	var span: int = maxi(
		StatSegmentBar.segment_count(card_instance.current_hp, hp_max),
		StatSegmentBar.segment_count(card_instance.current_shield, shd_max))
	if _simple_hp_bar != null:
		_simple_hp_bar.px_scale = _content_scale
		_simple_hp_bar.set_scale_total(span)
		_simple_hp_bar.set_values(card_instance.current_hp, hp_max,
			card_instance.projected_upkeep_heal, card_instance.get_sanguine_blocked_hp())
		_simple_hp_bar.set_preview(_preview_hp_loss)
	if _simple_shd_bar != null:
		_simple_shd_bar.px_scale = _content_scale
		_simple_shd_bar.set_scale_total(span)
		_simple_shd_bar.set_values(card_instance.current_shield, shd_max,
			card_instance.projected_upkeep_shield - card_instance.current_shield,
			card_instance.projected_upkeep_shield_blocked)
		_simple_shd_bar.set_preview(_preview_shield_loss)


## Flashes the segments an incoming hit would remove. Damage takes shield before HP, so the caller
## splits the landed amount and this only has to paint it. Harmless in classic mode, which has no
## segments to flash.
func set_damage_preview(shield_loss: int, hp_loss: int) -> void:
	if _preview_shield_loss == shield_loss and _preview_hp_loss == hp_loss:
		return
	_preview_shield_loss = maxi(0, shield_loss)
	_preview_hp_loss = maxi(0, hp_loss)
	if _simple_shd_bar != null:
		_simple_shd_bar.set_preview(_preview_shield_loss)
	if _simple_hp_bar != null:
		_simple_hp_bar.set_preview(_preview_hp_loss)


func clear_damage_preview() -> void:
	set_damage_preview(0, 0)

func _set_stat_label(label: Label, value: int, default_value: int, stat_color: Color) -> void:
	if value == default_value:
		label.text = "●"
		label.add_theme_font_size_override("font_size", _scaled(13))
		label.add_theme_color_override("font_color", stat_color)
		label.add_theme_constant_override("outline_size", _scaled(3))
		label.add_theme_color_override("font_outline_color", Color.WHITE)
	else:
		label.text = str(value)
		label.add_theme_font_size_override("font_size", _scaled(26))
		label.add_theme_color_override("font_color", stat_color)
		label.add_theme_constant_override("outline_size", _scaled(5))
		label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

func _update_bottom_row(card: TCGCardInstance) -> void:
	if card.definition.card_class == Constants.CardClass.GEAR:
		_portrait_atk_cell.visible = false
		_portrait_def_cell.visible = false
		_portrait_gear_type_label.visible = true
		_portrait_gear_type_label.text = _get_gear_subtype_name(card.definition)
	elif card.definition.card_class == Constants.CardClass.SPECIAL:
		_portrait_atk_cell.visible = false
		_portrait_def_cell.visible = false
		_portrait_gear_type_label.visible = true
		_portrait_gear_type_label.text = "SPECIAL"
	else:
		_portrait_atk_cell.visible = true
		_portrait_def_cell.visible = true
		_portrait_gear_type_label.visible = false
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

func _update_stance_cells(card_instance: TCGCardInstance) -> void:
	var atk_element: Constants.ElementType = Constants.ElementType.PHYSICAL
	var atk_ability: CardAbility = null
	if card_instance.definition.attack_ability != null:
		atk_element = card_instance.definition.attack_ability.element
		atk_ability = card_instance.definition.attack_ability

	# Equipped weapon with a non-PHYSICAL element overrides the attack cell color
	if card_instance.equipped_weapon != null:
		var weapon_def: CardDefinition = card_instance.equipped_weapon.definition
		if weapon_def != null:
			var weapon_ability: CardAbility = weapon_def.get_gear_ability()
			if weapon_ability != null \
					and weapon_ability.element != Constants.ElementType.PHYSICAL \
					and weapon_ability.element != Constants.ElementType.NONE:
				atk_element = weapon_ability.element

	var def_element: Constants.ElementType = Constants.ElementType.PHYSICAL
	var def_ability: CardAbility = null
	if card_instance.definition.defense_ability != null:
		def_element = card_instance.definition.defense_ability.element
		def_ability = card_instance.definition.defense_ability

	var atk_color: Color = Constants.ELEMENT_COLORS.get(atk_element, Color("#947A66"))
	var def_color: Color = Constants.ELEMENT_COLORS.get(def_element, Color("#947A66"))

	_style_cell(_portrait_atk_cell, _portrait_atk_mod_container, atk_color, atk_ability, true)
	_style_cell(_portrait_def_cell, _portrait_def_mod_container, def_color, def_ability, false)

func _style_cell(cell: PanelContainer, mod_container: HBoxContainer, element_color: Color, ability: CardAbility, is_attack_cell: bool) -> void:
	# Element bg + guild accent border
	var style := StyleBoxFlat.new()
	style.bg_color = element_color
	style.border_color = _guild_accent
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

	# remove_child BEFORE queue_free, not queue_free alone: a queued node stays PARENTED — and so stays
	# in this container's layout — until the end of the frame, while its replacement is added below
	# immediately.
	#
	# One attack repaints this slot MANY times inside a single frame: every combat signal
	# (attack_resolved, element_stack_applied, creature_stunned, creature_killed, shield_reset, …) lands
	# on a BattleResultsPresenter handler that ends in _refresh_all() -> refresh_full_board(), and those
	# signals are synchronous. The _last_display_sig memo can't collapse the passes either, because
	# refresh_full_board() re-derives aura shields before repainting, so hp/shield/stacks really have
	# moved between them. Each pass used to leave another expand-fill row parented here; the cell's
	# width was then split N ways and overflowed at those rows' minimum sizes, shoving the live row —
	# always the last child — clean outside the cell, where _card_frame.clip_contents erases it. That
	# is the flicker: the attack-type icon and the modifier pills vanish mid-combat and "come back" a
	# frame later, once the frees land and the container re-sorts.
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

func _update_art_panel(
	art_panel: PanelContainer,
	art_rect: TextureRect,
	fallback: ColorRect,
	texture: Texture2D,
	guild_color: Color
) -> void:
	var art_style: StyleBoxFlat = StyleBoxFlat.new()
	art_style.bg_color = guild_color * Color(1, 1, 1, 0.05)
	art_style.border_color = _guild_accent
	art_style.set_border_width_all(1)
	art_style.set_corner_radius_all(2)
	art_panel.add_theme_stylebox_override("panel", art_style)

	if texture != null:
		art_rect.texture = texture
		art_rect.visible = true
		fallback.visible = false
	else:
		art_rect.visible = false
		fallback.visible = true
		fallback.color = guild_color * Color(1, 1, 1, 0.3)

func _update_pips(card_instance: TCGCardInstance) -> void:
	# Unparent before freeing — same reason as _style_cell: queued-but-still-parented rows would keep
	# taking height in this bottom-aligned column for the rest of the frame, pushing the live rows
	# off the slot on any frame that repaints more than once.
	for child: Node in _pip_column.get_children():
		_pip_column.remove_child(child)
		child.queue_free()

	if card_instance == null:
		return

	# Iterated in STACKING_ELEMENTS order (not dictionary order) so an element always occupies the
	# same row position relative to the others — a player learns "fire is the bottom row" once.
	for element: Constants.ElementType in Constants.STACKING_ELEMENTS:
		var stacks: int = card_instance.element_stacks.get(element, 0)
		if stacks <= 0:
			continue  # no row at all for an element that is not on the creature
		var color: Color = Constants.ELEMENT_COLORS.get(element, Color.WHITE)
		var row: HBoxContainer = HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 1)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.custom_minimum_size.y = PIP_ROW_HEIGHT
		_pip_column.add_child(row)
		# One pip per stack — 4 fire stacks = 4 red circles on the fire row
		for _i: int in range(stacks):
			var pip: ElementPip = _PIP_SCENE.instantiate() as ElementPip
			pip.setup(color, element)
			row.add_child(pip)

func _update_overlays(card_instance: TCGCardInstance) -> void:
	_overlay_container.visible = false
	_set_spawn_orbit_active(false)

	# STUNNED is a "cannot act" plate, so it is only drawn when the stun has actually taken the
	# creature's whole combat. A stun is now a sub-turn tax (TCGCardInstance.get_effective_speed), so
	# a 2-speed body under a 1-turn stun still swings once — greying it out would say the opposite.
	# For that partial case the reduced SPD number on the card carries it, and the preview's Active
	# Effects column names the stun and its remaining turns.
	if card_instance.is_stunned and card_instance.get_effective_speed() <= 0:
		_overlay_container.visible = true
		_overlay_bg.color = STUN_OVERLAY
		_overlay_label.text = "STUNNED (%d)" % card_instance.lost_turn_count
		_overlay_label.add_theme_color_override("font_color", Color.WHITE)
	elif card_instance.is_spawning():
		# SPAWNING: played this turn and cannot act yet. Standard also keeps it out of the enemy's
		# reach; custom match rules may expose either creature class while retaining this plate. It
		# reads with the same plate BURROWED uses, because the default protection is the same idea. It used
		# to say "STUNNED (1 turn)", which named the wrong mechanic — a stun is something done TO
		# you by the opponent, summoning sickness is not, and the two now behave differently.
		_overlay_container.visible = true
		_overlay_bg.color = STUN_OVERLAY
		_overlay_label.text = "SPAWNING"
		_overlay_label.add_theme_color_override("font_color", Color.WHITE)
		_set_spawn_orbit_active(true)
	elif card_instance.is_frozen:
		_overlay_container.visible = true
		_overlay_bg.color = Color(0.1, 0.2, 0.3, 0.5)
		_overlay_label.text = "FROZEN"
		_overlay_label.add_theme_color_override("font_color", FROZEN_COLOR)
	elif card_instance.is_untargetable():
		# UNTARGETABLE: same translucent grey treatment as the stun overlay, signalling nothing can
		# be aimed at this creature while the keyword is live (and that it cannot act itself).
		_overlay_container.visible = true
		_overlay_bg.color = STUN_OVERLAY
		_overlay_label.text = "UNTARGETABLE"
		_overlay_label.add_theme_color_override("font_color", Color.WHITE)

func _configure_spawn_orbit() -> void:
	if _spawn_orbit == null:
		return
	var extent := maxf(24.0, minf(_overlay_container.size.x, _overlay_container.size.y))
	_spawn_orbit.position = _overlay_container.size * 0.5
	if not is_equal_approx(extent, _spawn_orbit_extent):
		_spawn_orbit_extent = extent
		_SPAWN_ORBIT_PRESET.apply_to(_spawn_orbit, extent)
		_spawn_orbit.one_shot = false
		_spawn_orbit.explosiveness = 0.0
	_PARTICLE_QUALITY.apply_to(_spawn_orbit, &"tcg")
	var active := _overlay_container.visible and _card != null and _card.is_spawning() \
		and _PARTICLE_QUALITY.enabled(&"tcg")
	_spawn_orbit.visible = active
	_spawn_orbit.emitting = active

func _set_spawn_orbit_active(active: bool) -> void:
	if _spawn_orbit == null:
		return
	var enabled := active and _PARTICLE_QUALITY.enabled(&"tcg")
	var was_emitting := _spawn_orbit.emitting
	if enabled:
		_configure_spawn_orbit()
	_spawn_orbit.visible = enabled
	if enabled and not was_emitting:
		_spawn_orbit.restart()
	_spawn_orbit.emitting = enabled

func _animate_stance_switch(new_stance: Constants.Stance) -> void:
	if _tween != null and _tween.is_running():
		_tween.kill()

	_current_stance = new_stance

	# Tween the frame's aspect ratio; the AspectRatioContainer re-fits the frame to the slot square
	# at each interpolated ratio, morphing portrait <-> landscape without any imperative sizing.
	var target_ratio: float = PORTRAIT_RATIO if new_stance == Constants.Stance.ATTACK else LANDSCAPE_RATIO
	_tween = create_tween()
	_tween.tween_property(_frame_arc, "ratio", target_ratio, 0.15)

# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

var _preview_touch_index := -1

func _input(event: InputEvent) -> void:
	# Global input receives releases even after the pointer leaves this control.
	if _preview_touch_index < 0:
		return
	if event is InputEventScreenTouch and event.index == _preview_touch_index and (not event.pressed or event.canceled):
		_preview_touch_index = -1
		if _long_press != null and (event.canceled or not get_global_rect().has_point(event.position)):
			_long_press.cancel()
		slot_hover_exited.emit(slot_index, is_front_row, is_player)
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
		slot_hovered.emit(slot_index, is_front_row, is_player)

	if _long_press != null and event is InputEventMouseMotion:
		_long_press.handle_motion((event as InputEventMouseMotion).global_position)
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and _long_press != null:
			if mb.pressed:
				slot_hovered.emit(slot_index, is_front_row, is_player)
			else:
				slot_hover_exited.emit(slot_index, is_front_row, is_player)
			# Touch path: the tap commits on RELEASE, so a press-and-hold can become the
			# right-click stand-in (stance toggle) instead of a click.
			if mb.pressed:
				_long_press.handle_press(mb.global_position)
			elif not _long_press.handle_release():
				slot_clicked.emit(slot_index, is_front_row, is_player)
			accept_event()
			return
		if not mb.pressed:
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			slot_clicked.emit(slot_index, is_front_row, is_player)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			slot_right_clicked.emit(slot_index, is_front_row, is_player)

func _on_mouse_entered() -> void:
	if not UITouch.is_touch_device():
		slot_hovered.emit(slot_index, is_front_row, is_player)

func _on_mouse_exited() -> void:
	if _preview_touch_index >= 0:
		return
	if _long_press != null:
		_long_press.cancel()
	slot_hover_exited.emit(slot_index, is_front_row, is_player)

func _set_children_mouse_passthrough(node: Node) -> void:
	for child: Node in node.get_children():
		if child is Control and child != self:
			(child as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		_set_children_mouse_passthrough(child)
