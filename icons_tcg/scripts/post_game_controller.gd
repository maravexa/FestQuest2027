## PostGameController — Icons TCG's end-of-match screen.
##
## Content only: the layout is VictoryScreenFrame's shared five-band screen (title band, body, action
## bar), which every mini-game layer draws. This layer runs the frame in TABBED mode — one full-width
## body with a tab strip, cycled with Q / E (`cybergirl_tab_left/right`, so the pad shoulders work
## too) — because its review outgrew a third of the screen once the charts landed. See
## `shared/ui/victory_screen_frame.gd`.
##
## The three tabs, in strip order:
##   POST GAME REVIEW — the full match record: the STAT / YOU / OPPONENT table, a damage-by-element
##                      donut per side, board-over-time line charts, and every counter this match
##                      folds into the profile's lifetime stats.
##   SPOILS OF WAR    — the Campaign slot machine (the DEFAULT tab: it is the one thing on this
##                      screen with an action still owed).
##   REWARDS          — the doubloon settlement, then the won-card grid.
##
## The action bar is ONE button doing both jobs: it reads SPIN ALL while the machine still owes
## spins (pressing it jumps to the Spoils tab and spins), and CONTINUE once they are spent. The
## machine's own spin button is suppressed (`show_spin_button = false`) — two buttons meant Continue
## sat next to unspent spins and got pressed by accident.
##
## A match that pays no spins — a defeat, or any non-Campaign match — keeps all three tabs and says
## why they are empty, rather than collapsing the layout: the screen has one shape everywhere.
class_name PostGameController
extends VictoryScreenFrame

signal back_requested

## Theme context for every label here, so a committed tcg_play UITextStyle can retune the screen.
const TEXT_CONTEXT: StringName = &"tcg_play"

const _COLUMN_TITLES: PackedStringArray = ["POST GAME REVIEW", "SPOILS OF WAR", "REWARDS"]
## Tab indices into _COLUMN_TITLES.
const TAB_REVIEW: int = 0
const TAB_SPOILS: int = 1
const TAB_REWARDS: int = 2

## Most columns the grid will use, however many prizes there are. Past this the tiles are postage
## stamps and a second row reads better than a twelfth column.
const _REWARD_COLUMNS_MAX: int = 10
## Gap between reward tiles, on both axes.
const _REWARD_TILE_GAP: int = 12
## Aspect of a reward tile (matches the slot reel: 120 × 168).
const _REWARD_TILE_ASPECT: float = 168.0 / 120.0
## Slack held back from the grid's measured box on each axis, so a rounding error of a pixel or two
## cannot be what pushes the last row out of view.
const _REWARD_GRID_SLACK: float = 4.0
## Hard floor on a tile. Reached only with an implausible number of prizes in a tiny window; below
## it the art stops reading at all, so the grid clips rather than shrinking further.
const _REWARD_TILE_MIN_W: float = 48.0
## Raised from 150 in 0.6.1: the grid now grows its tiles to fill the column (see _on_frame_resized),
## and a 150 px ceiling put that back to a thumbnail the moment there were only one or two prizes.
## 420 is about a third of a 1080p column — big enough to read the art as art, short of a tile so
## tall it needs scrolling on its own.
const _REWARD_TILE_MAX_W: float = 420.0
## Prize preview: 5:7 portrait card aspect, matching CardPreviewController.
const _PREVIEW_CARD_ASPECT: float = 5.0 / 7.0
## Share of the window a previewed prize fills, so the dimmed ground still frames it.
const _PREVIEW_SCREEN_RATIO: float = 0.86
## Fraction of the spoils column the no-spoils message may occupy before it wraps.
const _PLACEHOLDER_WIDTH_RATIO: float = 0.85
## Floor on the slot machine's reel scale. Below this the reel art stops reading as cards, so a
## window too small for even this gets a small machine that overflows rather than an unreadable
## one — the honest failure, and one the player can fix by resizing.
const _SLOT_MIN_SCALE: float = 0.55
const _SPOILS_FLASH_GAP: float = 18.0
## The side readouts yield before the three reward reels. They keep a compact
## readable footprint, but no longer reserve two additional reel-sized columns.
const _SPOILS_AUX_MIN_EDGE: float = 64.0

# --- Review tab -------------------------------------------------------------
## The review is split into two independently scrolling columns: the numbers on the left, every
## chart on the right. Reading a table and reading a chart are different jobs, and interleaving them
## meant a full-width chart shoved the next table a screen down.
const _REVIEW_TABLE_RATIO: float = 0.7
const _REVIEW_VISUAL_RATIO: float = 0.3

## Left column (70%): the headline table and every detail table.
var _review_tables: VBoxContainer = null
## The headline STAT / YOU / OPPONENT table, inside that column.
var _stats_container: VBoxContainer = null
## The detail tables under it — their own container so a rebuild drops exactly them and leaves the
## headline table's fixed furniture (header row, separator) alone.
var _table_sections: VBoxContainer = null
## Right column (30%): the donuts, the small bar charts, the board-over-time lines.
var _review_visuals: VBoxContainer = null
## Charts held for resizing when the tab is revealed (they are built while hidden, where a Control
## has no width to size against). Each entry:
##   { "node": Control, "aspect": float, "floor": float, "width_ratio": float }
## Height follows the node's real width, bounded by _CHART_MAX_HEIGHT_RATIO.
var _review_charts: Array = []
## Floor heights: a line chart, and a donut's ring box.
const _CHART_HEIGHT: float = 150.0
const _DONUT_SIDE: float = 170.0
## **The cap that keeps a chart inside the window.** No single chart may be taller than this share
## of the body's own height, so two are always at least partly on screen together and none of them
## can grow past the viewport it is being read in. Without it a wide window made every chart taller
## than the screen (height followed width unbounded), which is exactly what made the review
## unreadable — you scrolled through one chart at a time with no idea how many were left.
const _CHART_MAX_HEIGHT_RATIO: float = 0.44
## Absolute floor for that cap, so a very short window still draws a chart rather than a sliver.
const _CHART_MIN_HEIGHT: float = 110.0

# Centre column — Spoils of War.
var _slot_machine: SlotMachineController = null
## Shown in place of the machine when the match awards no spins (a defeat, or any non-Campaign
## match) — the column keeps its third of the screen either way.
var _slot_placeholder: Label = null
var _spoils_stage: Control = null
var _spin_counter: PanelContainer = null
var _spin_counter_label: Label = null
var _reward_flash: PanelContainer = null
var _reward_flash_content: Control = null
var _reward_flash_texture: TextureRect = null
var _reward_flash_name: Label = null
var _reward_flash_style: StyleBoxFlat = null
var _reward_flash_tween: Tween = null

# Right column — Rewards.
var _rewards_doubloon_label: Label = null
var _reward_currency_symbol: Control = null
var _rewards_row: HFlowContainer = null
## Shown while no cards have been won, so the column is never blank.
var _rewards_empty_label: Label = null
var _rewards_note_label: Label = null

var _player_guild_color: Color = Color.WHITE
var _opponent_guild_color: Color = Color.WHITE
var _won_cards: Array[CardDefinition] = []
## Every prize this screen has paid, in the order it was won, as the tile grid renders them:
##   {"kind": "card", "card": CardDefinition} | {"kind": "art", "path": String}
## One list rather than two so a tile's grid index IS its entry index, which is what lets the click
## handler open the right preview without the tile carrying the payload itself.
var _reward_entries: Array[Dictionary] = []
## Reward tile footprint for the current window width. Recomputed by _on_frame_resized().
var _reward_tile_size: Vector2 = Vector2(120, 168)
## The full-screen prize preview, while one is open (see _on_reward_tile_pressed).
var _reward_preview: Control = null
## Optional alternate-collection integration. The award callback must return true after a saved
## acquisition; failures never produce a displayed claim. Unset preserves core collection writes.
var award_card: Callable = Callable()
var reward_preview_factory: Callable = Callable()
var _reward_source: Dictionary = {}
var _reward_source_configured := false

## Alternate rules own reward selection and persistence; this screen owns controls and lifecycle.
## May be called before _ready. Omitted hooks use the standard reward behavior.
func configure_reward_source(options: Dictionary) -> void:
	_reward_source = options.duplicate()
	_reward_source_configured = true
	award_card = options.get("award_card", Callable())
	reward_preview_factory = options.get("preview", Callable())

func _apply_reward_source() -> void:
	if not _reward_source_configured:
		return
	_slot_machine.payout_guard = _reward_source.get("guard", Callable())
	_slot_machine.reward_card_filter = _reward_source.get("filter", Callable())
	_slot_machine.custom_spin_provider = _reward_source.get("spin", Callable())
	_slot_machine.spin_timing_profile = _reward_source.get("timing", preload("res://shared/ui/reel_timing.gd").profile())
	_slot_machine.spin_audio_cue = _reward_source.get("audio_cue", Callable())
	_slot_machine.spin_count_override = int(_reward_source.get("spins", -1))
	_slot_machine.reward_card_texture = _reward_source.get("texture", Callable())
	_slot_machine.reward_card_color = _reward_source.get("color", Callable())
	_slot_machine.status_text_provider = _reward_source.get("status", Callable())
	var reel_settled: Callable = _reward_source.get("reel_settled", Callable())
	if reel_settled.is_valid() and not _slot_machine.reel_settled.is_connected(reel_settled):
		_slot_machine.reel_settled.connect(reel_settled)
	if _reward_currency_symbol != null:
		var currency: Dictionary = _reward_source.get("currency", {})
		_reward_currency_symbol.visible = not currency.is_empty()
		if not currency.is_empty():
			_reward_currency_symbol.configure(currency)

## Replace core combat counters with measured alternate-engine values.
func set_summary_rows(rows: Array[Dictionary], clear_details: bool = true) -> void:
	_clear_children(_stats_container)
	for row: Dictionary in rows:
		_add_stat_row(str(row.get("label", "")), str(row.get("player", "")), str(row.get("opponent", "")))
	if clear_details:
		_clear_review_columns()

func set_spoils_note(message: String) -> void:
	_slot_placeholder.text = message

## Host-supplied presentation total; currency writes remain with the reward source.
func set_match_currency_credit(amount: int) -> void:
	_set_doubloon_line("Match credit: +%d Doubloons" % amount, Color("#FFD24A"))

func set_rewards_note(message: String) -> void:
	_rewards_note_label.text = message
	_rewards_note_label.visible = not message.is_empty()

## LAN PLAYER-client view: there is no local match to replay or reconfigure, so the action bar is a
## single "BACK TO MENU" (wired to back_requested). Set before show_results().
var viewer_mode: bool = false

## The one action-bar button (SPIN ALL → CONTINUE), kept so its label and enabled state can follow
## the machine's spin count without rebuilding the bar.
var _action_btn: Button = null
var _save_generation := 0
var _saving := false
var _save_complete := false
var _save_failed := false
var _save_spinner: Label
var _spinner_elapsed := 0.0
var _manual_spin_btn: Button = null


func _ready() -> void:
	preload("res://shared/ui/overlay_host.gd").own(self)
	# Tabbed: this screen's review outgrew a third of the screen. SPOILS OF WAR opens because it is
	# the only tab with an action still owed.
	build_frame(_COLUMN_TITLES, [], true)
	set_active_tab(TAB_SPOILS)
	_build_review_column()
	_build_spoils_column()
	_build_rewards_column()
	# Connects the window hook and runs the first _on_frame_resized().
	super()


## A revealed tab's body has just been given a real size for the first time — re-run the size-
## derived layout so the charts and reward tiles are measured against a width that exists. Deferred
## so it lands after the container sort that the visibility flip queues, not before it.
func _on_tab_changed(_index: int) -> void:
	_on_frame_resized.call_deferred()


func text_context() -> StringName:
	return TEXT_CONTEXT


# ---------------------------------------------------------------------------
# Column construction
# ---------------------------------------------------------------------------

## The review tab: numbers left (70%), pictures right (30%), each scrolling on its own. Both
## columns are rebuilt per match by _build_review(); this only builds the shell.
func _build_review_column() -> void:
	var body: VBoxContainer = column_bodies[TAB_REVIEW]

	var split: HBoxContainer = HBoxContainer.new()
	split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 18)
	body.add_child(split)

	_review_tables = _add_review_column(split, _REVIEW_TABLE_RATIO, 10)
	_review_visuals = _add_review_column(split, _REVIEW_VISUAL_RATIO, 12)

	# The headline table keeps its own container so show_results can rebuild just the rows.
	make_stat_header(_review_tables, ["STAT", "YOU", "OPPONENT"])
	_review_tables.add_child(HSeparator.new())
	_stats_container = VBoxContainer.new()
	_stats_container.add_theme_constant_override("separation", 2)
	_review_tables.add_child(_stats_container)

	_table_sections = VBoxContainer.new()
	_table_sections.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_table_sections.add_theme_constant_override("separation", 14)
	_review_tables.add_child(_table_sections)


## One scrolling review column at the given stretch ratio. The ScrollContainer sits in a plain
## Control cell for the same reason the frame's columns do: a Control reports no minimum size for
## its child, so the HBox splits the row by stretch ratio alone instead of paying the widest
## content first — which a chart, having no minimum size at all, would lose anyway.
func _add_review_column(split: HBoxContainer, ratio: float, separation: int) -> VBoxContainer:
	var cell: Control = Control.new()
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cell.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cell.size_flags_stretch_ratio = ratio
	split.add_child(cell)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	cell.add_child(scroll)

	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", separation)
	scroll.add_child(column)
	return column


func _build_spoils_column() -> void:
	var body: VBoxContainer = column_bodies[TAB_SPOILS]
	_spoils_stage = Control.new()
	_spoils_stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_spoils_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(_spoils_stage)
	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_spoils_stage.add_child(centre)

	var stack: VBoxContainer = VBoxContainer.new()
	stack.add_theme_constant_override("separation", 10)
	centre.add_child(stack)

	_slot_machine = SlotMachineController.new()
	if bool(_reward_source.get("floating_status", false)):
		_slot_machine.status_overlay_host = _spoils_stage
	# The tab above already says SPOILS OF WAR — the machine must not repeat it.
	_slot_machine.show_header = false
	# The action bar owns the spin (see _configure_actions), so the machine's own button is
	# suppressed. Both flags are read in its _ready, so they must be set before it enters the tree.
	_slot_machine.show_spin_button = false
	_slot_machine.card_won.connect(_on_slot_card_won)
	_slot_machine.collectable_won.connect(_on_slot_collectable_won)
	_slot_machine.jackpot_won.connect(_on_slot_jackpot_won)
	_slot_machine.spins_changed.connect(_on_spins_changed)
	# Every spin resolved: the one button stops saying SPIN ALL and becomes the way out.
	_slot_machine.finished.connect(func() -> void:
		_clear_reward_flash()
		if not _spins_pending(): _begin_reward_save()
		_refresh_action_button())
	_slot_machine.visible = false
	stack.add_child(_slot_machine)

	# Width is set from the real column width by _on_frame_resized().
	_slot_placeholder = make_body_line(stack, "", UITextStandard.Role.SUBTITLE,
		Color(0, 0, 0, 0), EMPTY_LINE_PX, true)
	_build_spin_counter()
	_build_reward_flash()


## Alternate reward screens can move the remaining-spin count into the square opposite the latest
## prize, leaving the machine's gold caption available for a live currency balance.
func _build_spin_counter() -> void:
	_spin_counter = PanelContainer.new()
	_spin_counter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#0E0E16")
	style.border_color = Color("#444466")
	style.set_border_width_all(4)
	style.set_corner_radius_all(8)
	_spin_counter.add_theme_stylebox_override("panel", style)
	_spoils_stage.add_child(_spin_counter)
	_spin_counter.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	_spin_counter_label = Label.new()
	_spin_counter_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_spin_counter_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_spin_counter_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_spin_counter.add_child(_spin_counter_label)


func _on_spins_changed(remaining: int) -> void:
	if _spin_counter_label != null:
		_spin_counter_label.text = "SPINS\n%d" % remaining


## The most recently won card sits beside the reels. It remains there through later losing spins,
## is replaced by the next card win, and is cleared when the whole spin sequence finishes.
func _build_reward_flash() -> void:
	_reward_flash = PanelContainer.new()
	_reward_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reward_flash_style = StyleBoxFlat.new()
	_reward_flash_style.bg_color = Color("#0E0E16")
	_reward_flash_style.border_color = Color("#444466")
	_reward_flash_style.set_border_width_all(4)
	_reward_flash_style.set_corner_radius_all(8)
	_reward_flash.add_theme_stylebox_override("panel", _reward_flash_style)
	_spoils_stage.add_child(_reward_flash)
	_reward_flash.set_anchors_preset(Control.PRESET_CENTER_RIGHT)

	_reward_flash_content = Control.new()
	_reward_flash_content.clip_contents = true
	_reward_flash_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reward_flash_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reward_flash_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_reward_flash_content.modulate.a = 0.0
	_reward_flash.add_child(_reward_flash_content)

	_reward_flash_texture = TextureRect.new()
	_reward_flash_texture.set_anchors_preset(Control.PRESET_FULL_RECT)
	_reward_flash_texture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_reward_flash_texture.stretch_mode = TextureRect.STRETCH_SCALE
	_reward_flash_texture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reward_flash_content.add_child(_reward_flash_texture)

	_reward_flash_name = Label.new()
	_reward_flash_name.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_reward_flash_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_reward_flash_name.clip_text = true
	_reward_flash_name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reward_flash_content.add_child(_reward_flash_name)


func _show_reward_flash(card_def: CardDefinition) -> void:
	if card_def == null or _reward_flash == null:
		return
	if _reward_flash_tween != null and _reward_flash_tween.is_valid():
		_reward_flash_tween.kill()
	var texture := _slot_machine.card_texture(card_def)
	_reward_flash_texture.texture = ArtFocus.make_atlas(texture, card_def.art_focus) if texture != null else null
	_reward_flash_name.text = card_def.card_name
	_reward_flash.modulate.a = 1.0
	var settled := _slot_machine._rarity_border(card_def)
	_reward_flash_style.border_color = Color.WHITE
	_reward_flash_content.modulate.a = 0.0
	_reward_flash_tween = create_tween().set_parallel(true)
	_reward_flash_tween.tween_property(_reward_flash_content, "modulate:a", 1.0, 0.18)
	_reward_flash_tween.tween_property(_reward_flash_style, "border_color", settled, SlotMachineController.WIN_FLASH_DURATION)


func _clear_reward_flash() -> void:
	if _reward_flash_tween != null and _reward_flash_tween.is_valid():
		_reward_flash_tween.kill()
	_reward_flash_tween = null
	if _reward_flash_content != null:
		_reward_flash_content.modulate.a = 0.0
	if _reward_flash != null:
		_reward_flash.modulate.a = 0.0
	if _reward_flash_texture != null:
		_reward_flash_texture.texture = null
	if _reward_flash_name != null:
		_reward_flash_name.text = ""


func _build_rewards_column() -> void:
	var body: VBoxContainer = column_bodies[TAB_REWARDS]

	var currency_row := HBoxContainer.new()
	currency_row.add_theme_constant_override("separation", 8)
	body.add_child(currency_row)
	_reward_currency_symbol = preload("res://shared/ui/currency_symbol.gd").new()
	_reward_currency_symbol.custom_minimum_size = Vector2(30, 30)
	_reward_currency_symbol.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_reward_currency_symbol.visible = false
	currency_row.add_child(_reward_currency_symbol)
	_rewards_doubloon_label = make_body_line(currency_row, "", UITextStandard.Role.SUBTITLE,
		Color("#FFD24A"), BODY_LINE_PX)
	_rewards_doubloon_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rewards_doubloon_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rewards_note_label = make_body_line(body, "", UITextStandard.Role.CAPTION,
		Color("#7BD983"), EMPTY_LINE_PX, true)
	_rewards_note_label.visible = false
	_rewards_empty_label = make_body_line(body, "", UITextStandard.Role.CAPTION,
		Color(0, 0, 0, 0), EMPTY_LINE_PX)

	# Won cards render as compact slot-style tiles (art + small name caption), laid out
	# left-to-right and wrapping. THE GRID DOES NOT SCROLL. Every prize this screen has paid is on
	# screen at once, because the tile size is solved against both axes of the box the grid actually
	# has (see _recompute_reward_tile_size) rather than against its width alone. The old
	# ScrollContainer was the symptom of solving for width only: one prize produced a tile taller
	# than the body, and a dozen produced two rows where one fitted.
	_rewards_row = HFlowContainer.new()
	_rewards_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rewards_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_rewards_row.add_theme_constant_override("h_separation", _REWARD_TILE_GAP)
	_rewards_row.add_theme_constant_override("v_separation", _REWARD_TILE_GAP)
	body.add_child(_rewards_row)


## Sizes the two art-driven grids (slot reels, reward tiles) to the width a third actually is.
func _on_frame_resized() -> void:
	if not is_inside_tree():
		return
	var usable: float = column_content_width()

	if _slot_placeholder != null:
		_slot_placeholder.custom_minimum_size.x = usable * _PLACEHOLDER_WIDTH_RATIO

	if _slot_machine != null:
		# Fit BOTH axes, and FILL what is fitted. Width alone was the old rule, and it is why the
		# Spin button could vanish: the body clips, so whenever it was shorter than the machine the
		# bottom of the machine was cropped away with no warning. The binding axis is whichever is
		# tighter — which, on any ordinary window, is height.
		#
		# natural_height is asked WITHOUT a spin button because this screen suppresses the machine's
		# own (the action bar spins). Counting a button that is not there overstated the machine's
		# height by a whole touch-floored button, under-scaled the reels, and left the band of empty
		# felt under them that this fit exists to avoid.
		# Size the three reels first. The spin counter and latest-prize flash get only
		# compact side reserves, then independently consume whatever gutter remains.
		# Height pays the real status+reel composition instead of arbitrarily limiting
		# the reels to half the body.
		var compact_sides: float = (_SPOILS_AUX_MIN_EDGE + _SPOILS_FLASH_GAP) * 2.0
		var width_fit: float = maxf(1.0, usable - compact_sides) / SlotMachineController.natural_width()
		var height_fit: float = column_content_height() / SlotMachineController.natural_height(false)
		var fit: float = minf(width_fit, height_fit)
		var scale := clampf(fit, _SLOT_MIN_SCALE, SlotMachineController.REEL_SCALE_FULL)
		_slot_machine.set_reel_scale(scale)
		var reel_row_width := SlotMachineController.natural_width() * scale
		var side_space := maxf(0.0, (usable - reel_row_width) * 0.5 - _SPOILS_FLASH_GAP)
		var accessory_edge := clampf(side_space, _SPOILS_AUX_MIN_EDGE,
			SlotMachineController.REEL_SIZE.x * scale)
		var accessory_scale := accessory_edge / SlotMachineController.REEL_SIZE.x
		var status_label: Label = _slot_machine._status_label
		if status_label != null and status_label.get_parent() == _spoils_stage:
			var reel_size := SlotMachineController.REEL_SIZE * scale
			var status_gap := 10.0 * scale
			var status_width := SlotMachineController.natural_width() * scale
			status_label.offset_left = -status_width * 0.5
			status_label.offset_right = status_width * 0.5
			status_label.offset_top = -reel_size.y * 0.5 - status_gap - SlotMachineController.STATUS_ROW_H * scale
			status_label.offset_bottom = -reel_size.y * 0.5 - status_gap
		if _spin_counter != null:
			var counter_size := Vector2.ONE * accessory_edge
			_spin_counter.custom_minimum_size = counter_size
			_spin_counter.offset_left = 0.0
			_spin_counter.offset_right = counter_size.x
			_spin_counter.offset_top = -counter_size.y * 0.5
			_spin_counter.offset_bottom = counter_size.y * 0.5
			UITextStandard.attach(_spin_counter_label, UITextStandard.Role.HEADER,
				{"context": TEXT_CONTEXT, "color": Color("#FFD24A"), "scale": accessory_scale})
		if _reward_flash != null:
			var flash_size := Vector2.ONE * accessory_edge
			_reward_flash.custom_minimum_size = flash_size
			_reward_flash.offset_left = -flash_size.x
			_reward_flash.offset_right = 0.0
			_reward_flash.offset_top = -flash_size.y * 0.5
			_reward_flash.offset_bottom = flash_size.y * 0.5
			_reward_flash_name.offset_top = -22.0 * accessory_scale
			UITextStandard.attach(_reward_flash_name, UITextStandard.Role.CAPTION,
				{"context": TEXT_CONTEXT, "color": Color.WHITE, "outlined": true, "scale": accessory_scale})

	# Tiles are sized so a whole number of them spans the body with no slack. The column count is
	# derived (not fixed) because tabbed mode hands this body the full screen width — and it is
	# capped by HOW MANY PRIZES THERE ARE, so a single won card fills the column instead of sitting
	# as one small thumbnail in an otherwise empty third of the screen. Art is the reward; showing it
	# small was throwing away the thing the player just played for.
	if _recompute_reward_tile_size():
		_refresh_rewards_hand()

	_resize_review_charts(usable)


## Derives the reward tile footprint from the box the grid has AND the number of prizes. Returns
## true when it changed, so a caller can decide whether a relayout is owed.
##
## Split out of _on_frame_resized because the answer moves for two independent reasons — the window
## resizing, and a spin paying another prize — and only one of those is a resize.
##
## **The grid must never scroll**: every prize is on screen at once. That makes this a two-axis fit,
## not a width fit. Picking a column count from width alone (what this used to do) is wrong in both
## directions at once — one prize claimed a whole-column tile taller than the body, and a dozen
## prizes at nine columns needed two rows where a tenth column would have fitted them in one. So the
## column count is SOLVED FOR: try every count, and take the one whose resulting tile is largest
## while its row stack still fits the height.
func _recompute_reward_tile_size() -> bool:
	var grid: Vector2 = _rewards_grid_box()
	if grid.x <= 0.0 or grid.y <= 0.0:
		return false
	var have: int = maxi(_reward_entries.size(), 1)
	var gap: float = float(_REWARD_TILE_GAP)
	var best_w: float = 0.0
	for columns: int in range(1, mini(have, _REWARD_COLUMNS_MAX) + 1):
		var rows: int = int(ceilf(float(have) / float(columns)))
		var by_width: float = (grid.x - gap * float(columns - 1)) / float(columns)
		var by_height: float = ((grid.y - gap * float(rows - 1)) / float(rows)) / _REWARD_TILE_ASPECT
		best_w = maxf(best_w, minf(by_width, by_height))
	# The floor is a hard clip, not a target: a tile below it has stopped being readable art, so the
	# grid gives up and overflows rather than shrinking further. The ceiling is the usual one.
	var tile_w: float = clampf(best_w, _REWARD_TILE_MIN_W, _REWARD_TILE_MAX_W)
	var next: Vector2 = Vector2(floorf(tile_w), floorf(tile_w * _REWARD_TILE_ASPECT))
	if next == _reward_tile_size:
		return false
	_reward_tile_size = next
	return true


## The box the grid actually gets: the Rewards body minus everything stacked above it (the doubloon
## settlement line, and the empty-state caption while it shows), minus the VBox separations between
## them, minus a couple of pixels of slack.
##
## Measured off the real siblings rather than assumed, because the doubloon line's height follows a
## responsive font and the empty caption comes and goes with the first prize won.
##
## Deliberately reads each sibling's MINIMUM height, never its laid-out `size`. This runs from
## _refresh_rewards_hand, i.e. mid-relayout, where `size` still holds the previous pass's numbers —
## and the one sibling whose height genuinely swings is the grid itself, which would then feed its
## own stale height back in. (That is exactly what happened: the first prize of a match measured a
## box 76 px tall and drew a 54 px tile.) Every sibling here is one short unwrapped line, so its
## minimum IS its height.
func _rewards_grid_box() -> Vector2:
	var w: float = column_content_width() - _REWARD_GRID_SLACK
	var h: float = column_content_height() - _REWARD_GRID_SLACK
	if _rewards_row != null and is_instance_valid(_rewards_row):
		var body: Node = _rewards_row.get_parent()
		var separation: float = 8.0
		if body is VBoxContainer:
			separation = float((body as VBoxContainer).get_theme_constant(&"separation"))
		for child: Node in body.get_children():
			var sibling: Control = child as Control
			if sibling == null or sibling == _rewards_row or not sibling.visible:
				continue
			h -= sibling.get_combined_minimum_size().y + separation
	return Vector2(w, h)


## Gives every review chart a height derived from the width it actually has, BOUNDED BY THE WINDOW.
##
## Two things force this. A custom-drawn Control reports no minimum size of its own, so without a
## height set here each chart collapses to nothing inside the scrolling column — and they are built
## while the tab is hidden, where the width is zero, which is why this also runs from
## _on_tab_changed. But height must also be CAPPED: derived from width alone, a wide window made
## every chart taller than the viewport it is read in, so the review became a scroll through one
## chart at a time. The cap is a share of the body's own height, so a chart is always bounded by the
## screen showing it.
func _resize_review_charts(usable: float) -> void:
	var cap: float = maxf(_CHART_MIN_HEIGHT, column_content_height() * _CHART_MAX_HEIGHT_RATIO)
	for entry: Dictionary in _review_charts:
		var node: Control = entry.get("node") as Control
		if node == null or not is_instance_valid(node):
			continue
		var width: float = node.size.x
		if width <= 1.0:
			# Not laid out yet (hidden tab): fall back to the share of the body this chart claims.
			width = usable * float(entry.get("width_ratio", 1.0))
		var want: float = width * float(entry.get("aspect", 0.0))
		# The floor yields to the cap on a short window — a chart that cannot fit is drawn small
		# rather than drawn past the edge.
		var floor_h: float = minf(float(entry.get("floor", _CHART_HEIGHT)), cap)
		var height: float = clampf(want, floor_h, cap)
		if bool(entry.get("square", false)):
			# Both axes, so the box is the ring rather than a letterbox around it. Stable under
			# repeat calls: once sized, the node's own width IS the height this derives.
			node.custom_minimum_size = Vector2(height, height)
		else:
			node.custom_minimum_size.y = height


# ---------------------------------------------------------------------------
# Public entry point
# ---------------------------------------------------------------------------

func show_results(
	result: String,
	player_guild: Constants.GuildFaction,
	opponent_guild: Constants.GuildFaction,
	turn_count: int,
	board_state: TCGBoardState,
	p_match_stats: Dictionary,
	doubloons_won: int = 0,
	is_campaign: bool = false,
	campaign_tier: int = Constants.Rarity.COMMON,
	opponent_cards: Array = [],
	tournament_info: Dictionary = {},
	campaign_season: int = -1
) -> void:
	_player_guild_color = _faction_ink(player_guild)
	_opponent_guild_color = _faction_ink(opponent_guild)

	set_result(result == "victory")
	# Winning already has unambiguous green/reward treatment; removing the giant
	# duplicate word gives the tabs and slot presentation the vertical space.
	title_label.visible = result != "victory"

	# Faction vs faction, each name in its own guild's ink. The turn count used to ride along here;
	# it is a match statistic, so it now opens the review table instead.
	set_subtitle_rich("[center]%s  [color=#8A8FA3]vs[/color]  %s[/center]" % [
		_faction_bbcode(player_guild), _faction_bbcode(opponent_guild)])

	# Tournament status is supplied by the settled bracket.
	_refresh_tournament_progress(tournament_info)

	_build_review(turn_count, board_state, p_match_stats)
	_apply_reward_source()

	_setup_slot_machine(result, is_campaign, campaign_tier, opponent_cards, doubloons_won,
		campaign_season, tournament_info)

	_configure_actions()

	visible = true


# ---------------------------------------------------------------------------
# Faction ink
# ---------------------------------------------------------------------------

## A guild's accent colour, lifted to clear the dark backdrop when the printed accent is too dark to
## read (Redfang Armada's is pure black, MercNet's near it). Mirrors the rule the combat log applies
## to creature names (CombatLogController.fmt_creature) so a faction reads the same everywhere.
func _faction_ink(guild: Constants.GuildFaction) -> Color:
	var col: Color = Constants.GUILD_ALT_COLORS.get(guild, Color.WHITE)
	if col.get_luminance() < 0.25:
		col = col.lightened(0.5)
	return col


## `[color=…]Faction Name[/color]` for the rich subtitle.
func _faction_bbcode(guild: Constants.GuildFaction) -> String:
	return "[color=#%s]%s[/color]" % [
		_faction_ink(guild).to_html(false),
		String(Constants.GUILD_DISPLAY_NAMES.get(guild, "?"))]


# ---------------------------------------------------------------------------
# POST GAME REVIEW
# ---------------------------------------------------------------------------

## Rebuilds the whole review tab: the headline table, then a section per family of counters. The
## rule for what belongs here is the one the player would expect — **everything this match folds
## into the profile's lifetime stats** (StatsMgr.record_match_stats) is shown for the match itself,
## in the same buckets, so the two screens can never tell different stories.
func _build_review(turn_count: int, board_state: TCGBoardState, s: Dictionary) -> void:
	_clear_children(_stats_container)
	_clear_review_columns()
	_review_charts.clear()

	# Turns leads the table — it was the subtitle's tail before, which made a match statistic look
	# like part of the screen's heading.
	_add_stat_row("Turns", str(turn_count), "—")
	_add_stat_row("Total Damage Dealt",
		str(s.get("player_damage_dealt", 0)), str(s.get("opponent_damage_dealt", 0)))
	_add_stat_row("Creatures Spawned",
		str(s.get("player_creatures_spawned", 0)), str(s.get("opponent_creatures_spawned", 0)))
	_add_stat_row("Specials Used",
		str(s.get("player_specials_used", 0)), str(s.get("opponent_specials_used", 0)))
	# board_state is optional: a LAN client rebuilds one from its last snapshot, and the headless
	# probe passes none at all. Both still get the rest of the review, which comes from the stats.
	if board_state != null:
		_add_stat_row("Cards Remaining",
			str(board_state.player_deck.size()), str(board_state.opponent_deck.size()))
		_add_stat_row("Final HP",
			str(board_state.player_hp), str(board_state.opponent_hp))

	# Right column: the pictures. Left column: the numbers.
	_add_damage_donuts(s)
	_add_small_bar_charts(s)
	_add_board_timeline_charts(s)
	_add_element_effect_section(s)
	_add_slain_sections(s)
	_add_detail_section(s)


## Drops every per-match section from both review columns. The headline table (its header row,
## separator and _stats_container) is fixed furniture and survives; only the sections below it and
## the whole visuals column are rebuilt.
func _clear_review_columns() -> void:
	_clear_children(_table_sections)
	_clear_children(_review_visuals)


## Two donuts — your damage by element and theirs — each with a legend naming every slice and its
## total. The legend is not decoration: element hues are the game's own fixed identity colours
## (Constants.ELEMENT_COLORS, the same ones the pips and damage numbers wear), so a slice is never
## identified by colour alone. DonutChart's own hover readout prints a slice's value in the hole.
func _add_damage_donuts(s: Dictionary) -> void:
	var mine: Dictionary = s.get("player_damage_by_element", {})
	var theirs: Dictionary = s.get("opponent_damage_by_element", {})
	if _sum_values(mine) <= 0 and _sum_values(theirs) <= 0:
		return
	_add_section_title(_review_visuals, "DAMAGE BY ELEMENT")
	# Stacked, not side by side: this column is 30% of the screen, and two rings sharing that width
	# leave each too small to read a slice off — and their legends narrower still.
	_review_visuals.add_child(_build_donut_cell("You", mine, _player_guild_color))
	_review_visuals.add_child(_build_donut_cell("Opponent", theirs, _opponent_guild_color))


## One donut column: caption, ring, legend.
func _build_donut_cell(caption: String, by_element: Dictionary, ink: Color) -> Control:
	var col: VBoxContainer = VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 6)

	var head: Label = Label.new()
	head.text = caption
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITextStandard.attach(head, UITextStandard.Role.SECTION,
		{"context": TEXT_CONTEXT, "color": ink, "base_size": STAT_HEAD_PX})
	col.add_child(head)

	var entries: Array = _element_entries(by_element)
	var total: int = _sum_values(by_element)

	var donut: DonutChart = DonutChart.new()
	# SQUARE and centred, not width-filling. A ring is drawn against the SMALLER axis, so a box
	# stretched to the column's full width would draw the same ring with dead space either side of
	# it — and, worse, would swallow hover input across that empty band. _resize_review_charts sizes
	# both axes for anything flagged "square".
	donut.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	donut.custom_minimum_size = Vector2(_DONUT_SIDE, _DONUT_SIDE)
	donut.set_data(entries, {"center_text": str(total), "center_color": ink})
	col.add_child(donut)
	_review_charts.append({
		"node": donut, "aspect": 1.0, "floor": _DONUT_SIDE,
		"width_ratio": _REVIEW_VISUAL_RATIO, "square": true})

	if entries.is_empty():
		make_body_line(col, "No damage dealt.", UITextStandard.Role.CAPTION,
			Color(0, 0, 0, 0), EMPTY_LINE_PX, true)
	else:
		var legend: ChartLegend = ChartLegend.new()
		legend.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		legend.set_items(entries, {"vertical": true, "font_size": 15})
		col.add_child(legend)
	return col


## The compact visuals under the donuts: a horizontal bar per named thing on one measure. Horizontal
## is the right form for this column — the rows stack down a narrow width instead of crowding, and
## the labels stay upright (see HBarChart's own note).
func _add_small_bar_charts(s: Dictionary) -> void:
	var killed: Dictionary = s.get("enemy_slain_by_rarity", {})
	if _sum_values(killed) > 0:
		var entries: Array = []
		for rarity: int in _union_keys(killed, {}):
			entries.append({
				"label": _rarity_name(rarity),
				"value": float(int(killed[rarity])),
				"color": Constants.RARITY_COLORS.get(rarity, Color(0.7, 0.7, 0.7)),
			})
		_add_bar_chart("KILLS BY RARITY", entries)

	var inflicted: Dictionary = s.get("elements_inflicted", {})
	if _sum_values(inflicted) > 0:
		var entries: Array = []
		for element: int in _union_keys(inflicted, {}):
			entries.append({
				"label": _element_name(element),
				"value": float(int(inflicted[element])),
				"color": Constants.ELEMENT_COLORS.get(element, Color(0.6, 0.6, 0.6)),
			})
		_add_bar_chart("EFFECTS INFLICTED", entries)


## One titled horizontal bar chart. Its height comes from the ROW COUNT rather than from its width
## (aspect 0): a four-row chart in a tall box would just be four bars adrift in empty space.
func _add_bar_chart(title: String, entries: Array) -> void:
	_add_section_title(_review_visuals, title)
	var chart: HBarChart = HBarChart.new()
	chart.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var rows_h: float = float(entries.size()) * (HBarChart.MAX_BAR_THICKNESS + HBarChart.ROW_GAP) + 12.0
	chart.custom_minimum_size = Vector2(0, rows_h)
	chart.set_data(entries, {"label_width": 78.0})
	_review_visuals.add_child(chart)
	_review_charts.append({
		"node": chart, "aspect": 0.0, "floor": rows_h, "width_ratio": _REVIEW_VISUAL_RATIO})


## The board-over-time charts. Deliberately one chart PER MEASURE rather than one chart with two
## y-scales: total attack and total HP live on different scales, and overlaying them on a shared
## axis would make the smaller series look flat regardless of what it did.
func _add_board_timeline_charts(s: Dictionary) -> void:
	var mine: Array = s.get("player_board_timeline", [])
	var theirs: Array = s.get("opponent_board_timeline", [])
	# One sample is a point, not a trend — a match decided on turn 1 gets no charts.
	if mine.size() < 2 or theirs.size() < 2:
		return
	_add_section_title(_review_visuals, "BOARD OVER TIME")
	var labels: Array = _turn_labels(mine)
	for spec: Array in [
		["Player Health", "face_hp"],
		["Board Attack", "atk"],
		["Board Health", "hp"],
		["Creatures on Board", "count"],
	]:
		_add_line_chart(String(spec[0]), StringName(spec[1]), mine, theirs, labels)


## One titled two-series line chart (you vs opponent) over the per-turn samples.
func _add_line_chart(title: String, key: StringName, mine: Array, theirs: Array,
		labels: Array) -> void:
	var head: Label = Label.new()
	head.text = title
	UITextStandard.attach(head, UITextStandard.Role.SECTION,
		{"context": TEXT_CONTEXT, "base_size": STAT_HEAD_PX})
	_review_visuals.add_child(head)

	var chart: LineChart = LineChart.new()
	chart.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chart.custom_minimum_size = Vector2(0, _CHART_HEIGHT)
	chart.set_series([
		{"label": "You", "color": _player_guild_color, "points": _series_points(mine, key)},
		{"label": "Opponent", "color": _opponent_guild_color, "points": _series_points(theirs, key)},
	], {"x_labels": labels, "show_points": labels.size() <= 20})
	_review_visuals.add_child(chart)
	_review_charts.append({
		"node": chart, "aspect": 0.5, "floor": _CHART_HEIGHT, "width_ratio": _REVIEW_VISUAL_RATIO})

	# Two series always get a legend — identity must never rest on colour alone.
	var legend: ChartLegend = ChartLegend.new()
	legend.set_items([
		{"label": "You", "color": _player_guild_color},
		{"label": "Opponent", "color": _opponent_guild_color},
	], {"vertical": false, "font_size": 15})
	_review_visuals.add_child(legend)


## Elemental effects landed on the enemy vs suffered, by element.
func _add_element_effect_section(s: Dictionary) -> void:
	var inflicted: Dictionary = s.get("elements_inflicted", {})
	var taken: Dictionary = s.get("elements_taken", {})
	if _sum_values(inflicted) <= 0 and _sum_values(taken) <= 0:
		return
	_add_section_title(_table_sections, "ELEMENTAL EFFECTS")
	make_stat_header(_table_sections, ["ELEMENT", "INFLICTED", "SUFFERED"])
	for element: int in _union_keys(inflicted, taken):
		make_stat_row(_table_sections,
			[_element_name(element), str(int(inflicted.get(element, 0))), str(int(taken.get(element, 0)))],
			[_player_guild_color, _opponent_guild_color] as Array[Color])


## Creatures killed vs lost, bucketed by class and by rarity — the same split the profile keeps.
func _add_slain_sections(s: Dictionary) -> void:
	var killed_class: Dictionary = s.get("enemy_slain_by_class", {})
	var lost_class: Dictionary = s.get("ally_slain_by_class", {})
	if _sum_values(killed_class) > 0 or _sum_values(lost_class) > 0:
		_add_section_title(_table_sections, "CREATURES SLAIN — BY CLASS")
		make_stat_header(_table_sections, ["CLASS", "YOU KILLED", "YOU LOST"])
		for card_class: int in _union_keys(killed_class, lost_class):
			make_stat_row(_table_sections,
				[_class_name(card_class), str(int(killed_class.get(card_class, 0))),
					str(int(lost_class.get(card_class, 0)))],
				[_player_guild_color, _opponent_guild_color] as Array[Color])

	var killed_rarity: Dictionary = s.get("enemy_slain_by_rarity", {})
	var lost_rarity: Dictionary = s.get("ally_slain_by_rarity", {})
	if _sum_values(killed_rarity) > 0 or _sum_values(lost_rarity) > 0:
		_add_section_title(_table_sections, "CREATURES SLAIN — BY RARITY")
		make_stat_header(_table_sections, ["RARITY", "YOU KILLED", "YOU LOST"])
		for rarity: int in _union_keys(killed_rarity, lost_rarity):
			make_stat_row(_table_sections,
				[_rarity_name(rarity), str(int(killed_rarity.get(rarity, 0))),
					str(int(lost_rarity.get(rarity, 0)))],
				[Constants.RARITY_COLORS.get(rarity, Color.WHITE), _opponent_guild_color] as Array[Color])

	var raised_own: Dictionary = s.get("ally_resurrected_by_class", {})
	var raised_enemy: Dictionary = s.get("enemy_resurrected_by_class", {})
	if _sum_values(raised_own) > 0 or _sum_values(raised_enemy) > 0:
		_add_section_title(_table_sections, "RAISED FROM THE GRAVE")
		make_stat_header(_table_sections, ["CLASS", "YOURS", "THEIRS"])
		for card_class: int in _union_keys(raised_own, raised_enemy):
			make_stat_row(_table_sections,
				[_class_name(card_class), str(int(raised_own.get(card_class, 0))),
					str(int(raised_enemy.get(card_class, 0)))],
				[_player_guild_color, _opponent_guild_color] as Array[Color])


## The remaining lifetime-stat counters: mitigation, the dodge/stun/steal ledger, and gear worn.
func _add_detail_section(s: Dictionary) -> void:
	_add_section_title(_table_sections, "COMBAT DETAIL")
	make_stat_header(_table_sections, ["STAT", "YOU", "OPPONENT"])
	make_stat_row(_table_sections,
		["HP Healed", str(int(s.get("player_healing", 0))), "—"],
		[_player_guild_color, _opponent_guild_color] as Array[Color])
	make_stat_row(_table_sections,
		["Damage Resisted", str(int(s.get("player_damage_resisted", 0))), "—"],
		[_player_guild_color, _opponent_guild_color] as Array[Color])
	# _self is the player's own side, _enemy the opponent's — the suffixes the stats dict uses.
	for spec: Array in [["Dodges", "dodges"], ["Stuns Inflicted", "stuns"], ["Gear Stolen", "steals"]]:
		make_stat_row(_table_sections,
			[String(spec[0]), str(int(s.get("%s_self" % spec[1], 0))),
				str(int(s.get("%s_enemy" % spec[1], 0)))],
			[_player_guild_color, _opponent_guild_color] as Array[Color])

	var gear: Dictionary = s.get("gear_equipped_by_subclass", {})
	if not gear.is_empty():
		_add_section_title(_table_sections, "GEAR EQUIPPED")
		var keys: Array = gear.keys()
		keys.sort()
		for key: Variant in keys:
			make_stat_row(_table_sections,
				[String(key).capitalize(), str(int(gear[key])), "—"],
				[_player_guild_color, _opponent_guild_color] as Array[Color])


# --- Review helpers ---------------------------------------------------------

func _add_section_title(parent: Node, text: String) -> void:
	var lbl: Label = Label.new()
	lbl.text = text
	UITextStandard.attach(lbl, UITextStandard.Role.SECTION,
		{"context": TEXT_CONTEXT, "color": Color("#FFD24A"), "base_size": COLUMN_HEADER_PX})
	parent.add_child(lbl)
	parent.add_child(HSeparator.new())


## Donut/legend entries for a {ElementType(int) → amount} bucket, biggest slice first so the ring
## reads in magnitude order rather than enum order.
func _element_entries(by_element: Dictionary) -> Array:
	var entries: Array = []
	for key: Variant in by_element:
		var amount: int = int(by_element[key])
		if amount <= 0:
			continue
		entries.append({
			"label": _element_name(int(key)),
			"value": float(amount),
			"color": Constants.ELEMENT_COLORS.get(int(key), Color(0.6, 0.6, 0.6)),
		})
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["value"]) > float(b["value"]))
	return entries


## One series' y-values pulled out of the per-turn samples.
func _series_points(samples: Array, key: StringName) -> Array:
	var points: Array = []
	for sample: Variant in samples:
		points.append(float(int((sample as Dictionary).get(key, 0))))
	return points


## Sparse x labels — one every few turns, so a long match's axis is readable instead of a smear.
func _turn_labels(samples: Array) -> Array:
	var step: int = maxi(1, int(ceilf(float(samples.size()) / 8.0)))
	var labels: Array = []
	for i: int in range(samples.size()):
		labels.append(str(int((samples[i] as Dictionary).get("turn", i))) if i % step == 0 else "")
	return labels


func _clear_children(node: Node) -> void:
	if node == null:
		return
	for child: Node in node.get_children():
		node.remove_child(child)
		child.queue_free()


static func _sum_values(bucket: Dictionary) -> int:
	var total: int = 0
	for key: Variant in bucket:
		total += int(bucket[key])
	return total


## The sorted union of two int-keyed buckets, so a table lists every row either side touched.
static func _union_keys(a: Dictionary, b: Dictionary) -> Array:
	var keys: Dictionary = {}
	for key: Variant in a:
		keys[int(key)] = true
	for key: Variant in b:
		keys[int(key)] = true
	var out: Array = keys.keys()
	out.sort()
	return out


static func _enum_name(keys: Array, value: int) -> String:
	if value >= 0 and value < keys.size():
		return String(keys[value]).capitalize()
	return "?"


static func _element_name(element: int) -> String:
	return _enum_name(Constants.ElementType.keys(), element)


static func _class_name(card_class: int) -> String:
	return _enum_name(Constants.CardClass.keys(), card_class)


static func _rarity_name(rarity: int) -> String:
	return _enum_name(Constants.Rarity.keys(), rarity)


## (Re)builds the action bar: ONE oversized green bar doing both jobs.
##
## It reads **SPIN ALL** while the machine still owes spins and **CONTINUE** once they are spent
## (or BACK TO MENU for a LAN player-client, which has no local match to replay). The two used to be
## separate controls — a Spin button inside the machine and a Continue in the bar — which meant the
## button that ENDS the screen sat next to unspent spins and got pressed by accident, silently
## forfeiting the rewards. There is now no way to leave without first having spun.
##
## Continue emits back_requested; the host routes it: a Tournament match returns to the bracket
## overview, a Campaign match to the bounty board, a Quickplay match to the main menu.
func _configure_actions() -> void:
	_save_generation += 1
	_saving = false
	_save_complete = false
	_save_failed = false
	clear_actions()
	_action_btn = add_action("Continue", true)
	_action_btn.pressed.connect(_on_action_pressed)
	if not _reward_source.get("timing", preload("res://shared/ui/reel_timing.gd").profile()).is_empty():
		_manual_spin_btn = add_action("SPIN", false)
		_manual_spin_btn.pressed.connect(func() -> void:
			if _spins_pending():
				set_active_tab(TAB_SPOILS)
				_slot_machine.spin_once()
				_refresh_action_button())
	_refresh_action_button()
	if not _spins_pending(): _begin_reward_save.call_deferred()


## True while the one button should offer a spin rather than an exit.
func _spins_pending() -> bool:
	return not viewer_mode and _slot_machine != null and _slot_machine.visible \
		and _slot_machine.has_spins_remaining()


func _refresh_action_button() -> void:
	if is_instance_valid(_manual_spin_btn):
		_manual_spin_btn.visible = _spins_pending()
		_manual_spin_btn.disabled = _slot_machine.is_spinning()
	if _action_btn == null or not is_instance_valid(_action_btn):
		return
	if _saving:
		_action_btn.text = "SAVING…"
		_action_btn.disabled = true
		_style_action(_action_btn, false)
		return
	if _save_failed:
		_action_btn.text = "RETRY SAVE"
		_action_btn.disabled = false
		_style_action(_action_btn, false)
		return
	_style_action(_action_btn, not _spins_pending() and _save_complete)
	if _slot_machine != null and _slot_machine.is_spinning():
		_action_btn.text = "SPINNING…"
		_action_btn.disabled = true
		return
	_action_btn.disabled = false
	if _spins_pending():
		_action_btn.text = "SPIN ALL"
	else:
		_action_btn.text = "BACK TO MENU" if viewer_mode else "CONTINUE"


func _on_action_pressed() -> void:
	if _saving: return
	if _spins_pending():
		# Show what the button is about to do: spinning while the Rewards or Review tab is up would
		# rattle reels the player cannot see.
		set_active_tab(TAB_SPOILS)
		# spin_all() is async — it returns at its first await with _spinning already latched, so the
		# refresh below reads the machine as busy and parks the button on SPINNING…. The machine's
		# `finished` signal releases it (see _build_spoils_column).
		_slot_machine.spin_all()
		_refresh_action_button()
		return
	if not _save_complete:
		_begin_reward_save()
		return
	var sound: Callable = _reward_source.get("continue_sound", Callable())
	if sound.is_valid(): sound.call()
	else: AudioMgr.play_sfx(&"ui_confirm")
	back_requested.emit()

func _begin_reward_save() -> void:
	if not is_inside_tree() or _saving or _save_complete or _spins_pending(): return
	_saving = true
	var generation := _save_generation
	_save_failed = false
	if not is_instance_valid(_save_spinner):
		_save_spinner = Label.new()
		_save_spinner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_save_spinner.position = Vector2(18, 8)
		UITextStandard.attach(_save_spinner, UITextStandard.Role.TITLE)
		_action_btn.add_child(_save_spinner)
	_save_spinner.show()
	_refresh_action_button()
	# Paint SAVING before the durable transaction; never advertise success speculatively.
	var tree:=get_tree()
	await tree.process_frame
	if not is_inside_tree() or generation!=_save_generation:return
	await tree.process_frame
	if not is_inside_tree() or generation!=_save_generation:return
	var finish: Callable = _reward_source.get("finish", Callable())
	var saved: bool = bool(await finish.call()) if finish.is_valid() else true
	if not is_inside_tree() or generation != _save_generation: return
	_saving = false
	_save_complete = saved
	_save_failed = not saved
	_save_spinner.hide()
	if not saved: set_rewards_note("Rewards could not be saved. Press Retry Save to try again.")
	_refresh_action_button()

func _process(delta: float) -> void:
	if _saving and is_instance_valid(_save_spinner):
		_spinner_elapsed += delta
		_save_spinner.text = ["◴", "◷", "◶", "◵"][int(_spinner_elapsed * 8) % 4]

func _finish_reward_batch() -> bool:
	var finish: Callable = _reward_source.get("finish", Callable())
	if finish.is_valid() and not bool(finish.call()):
		set_rewards_note("Rewards could not be saved. Press Retry Save to try again.")
		return false
	return true


## Shows the host's settled bracket status; neither path has a fixed win-count target.
func _refresh_tournament_progress(tournament_info: Dictionary) -> void:
	if not tournament_info.get("active", false):
		set_note("")
		return
	# A double-elimination host supplies the exact line (and colour) — there's no single linear
	# "X / Y won" tally that captures the winners/losers split, championship, or elimination.
	var status_text: String = String(tournament_info.get("status_text", ""))
	if not status_text.is_empty():
		set_note(status_text, tournament_info.get("status_color", Color("#FFD24A")))
		return
	set_note("")


func _add_stat_row(label_text: String, player_val: String, opponent_val: String) -> void:
	make_stat_row(_stats_container, [label_text, player_val, opponent_val],
		[_player_guild_color, _opponent_guild_color] as Array[Color])


# ---------------------------------------------------------------------------
# Slot machine (Campaign victories only)
# ---------------------------------------------------------------------------

## Reveals and arms the slot machine after a Campaign win. Otherwise the centre column keeps its
## third of the screen and explains why there is nothing to spin — the layout never collapses.
func _setup_slot_machine(
	result: String,
	is_campaign: bool,
	campaign_tier: int,
	opponent_cards: Array,
	doubloons_won: int,
	campaign_season: int,
	tournament_info: Dictionary = {}
) -> void:
	_won_cards.clear()
	_clear_reward_flash()
	_reward_entries.clear()
	_close_reward_preview()
	set_tab_marker(TAB_REWARDS, false)
	_refresh_rewards_hand()

	# A win always puts something in the Rewards tab (at minimum the doubloon payout), so mark it
	# now rather than waiting for the first prize — the marker says "there is something here", and
	# on a win there already is. Every later prize re-marks it through the same call.
	if result == "victory":
		_mark_rewards_tab()

	var show_slots: bool = is_campaign and result == "victory" and not opponent_cards.is_empty()
	_slot_machine.visible = show_slots
	_spin_counter.visible = show_slots and bool(_reward_source.get("side_spin_counter", false))
	_reward_flash.visible = show_slots
	_slot_placeholder.visible = not show_slots

	if not show_slots:
		# The doubloon delta for this match, settled the moment the match concluded: a reward paid
		# out (Quickplay win) or a Campaign loss penalty charged.
		if doubloons_won > 0:
			_set_doubloon_line("+%d Doubloons" % doubloons_won, Color("#FFD24A"))
		elif doubloons_won < 0:
			_set_doubloon_line("-%d Doubloons" % absi(doubloons_won), LOSE_COLOR)
		else:
			_set_doubloon_line("No doubloons this match.", Color("#FFD24A"))
		if result != "victory":
			_slot_placeholder.text = "No spoils — the defeated leave the field empty-handed."
		elif not is_campaign:
			_slot_placeholder.text = "Spoils are drawn from a Campaign opponent's deck."
		else:
			_slot_placeholder.text = "This opponent's deck left no spoils to spin for."
		_rewards_empty_label.text = "Cards are won on the Spoils of War reels."
		return

	_set_doubloon_line("Doubloons won: +%d" % doubloons_won, Color("#FFD24A"))
	_rewards_empty_label.text = "Spin the reels to claim your spoils."
	_slot_machine.configure(
		opponent_cards, campaign_tier, campaign_season,
		StringName(tournament_info.get("bounty_card_id", &"")),
		bool(tournament_info.get("through_losers", false)))


func _set_doubloon_line(text: String, color: Color) -> void:
	var currency: Dictionary = _reward_source.get("currency", {})
	var currency_name := str(currency.get("name", "Doubloons"))
	_rewards_doubloon_label.text = text.replace("Doubloons", currency_name).replace("doubloons", currency_name.to_lower())
	UITextStandard.attach(_rewards_doubloon_label, UITextStandard.Role.SUBTITLE,
		{"context": TEXT_CONTEXT, "color": color, "base_size": BODY_LINE_PX})


## A spin paid a collectable — the gallery art is already unlocked by the machine, so this only
## reports it. An empty path means every collectable was already owned.
func _on_slot_collectable_won(art_path: String) -> void:
	if art_path == "":
		_rewards_doubloon_label.text += "\nCollectable: all found!"
		return
	_rewards_doubloon_label.text += "\nCollectable unlocked: %s" % \
		art_path.get_file().get_basename().capitalize()
	# Gallery art is a prize like any other, so it gets a tile beside the cards rather than only a
	# line of text — it is the one reward the player could otherwise win without ever seeing.
	_reward_entries.append({"kind": "art", "path": art_path})
	_mark_rewards_tab()
	_refresh_rewards_hand()


## A spin paid the jackpot — the doubloons are already credited by the machine.
func _on_slot_jackpot_won(doubloons: int) -> void:
	_rewards_doubloon_label.text += "\nJACKPOT +%d doubloons!" % doubloons


func _on_slot_card_won(card_def: CardDefinition) -> void:
	if card_def == null:
		return
	if award_card.is_valid():
		if not bool(award_card.call(card_def)):
			return
	else:
		CardCollectionMgr.add_card(card_def.id, "tcg_reward")
	_won_cards.append(card_def)
	_show_reward_flash(card_def)
	_reward_entries.append({"kind": "card", "card": card_def})
	_mark_rewards_tab()
	_refresh_rewards_hand()


## Raises the gold ring on the REWARDS tab. The frame ignores it while that tab is already open and
## clears it the first time the tab is shown, so this only ever has to say "there is something here".
func _mark_rewards_tab() -> void:
	set_tab_marker(TAB_REWARDS, true)


## Rebuilds the rewards view from the cards won so far this screen. Each won card is shown as a
## compact slot-style tile (card art + small name caption) rather than a full hand-card instance,
## which rendered too smushed to read.
func _refresh_rewards_hand() -> void:
	if _rewards_row == null:
		return
	for child: Node in _rewards_row.get_children():
		_rewards_row.remove_child(child)
		child.queue_free()
	# Retired BEFORE the box is measured, not after: the empty caption is one of the siblings
	# _rewards_grid_box() subtracts, so hiding it afterwards meant the first prize of every match was
	# sized against a column that still had room reserved for a message it had just replaced.
	if _rewards_empty_label != null:
		_rewards_empty_label.visible = _reward_entries.is_empty()
	# Tile size depends on how many prizes there are, so re-derive it before laying them out —
	# winning a card changes the answer just as much as resizing the window does.
	_recompute_reward_tile_size()
	for i: int in _reward_entries.size():
		_rewards_row.add_child(_build_reward_tile(_reward_entries[i], i))


## Builds one prize tile — a won CARD or a won piece of gallery ART — sized to `_reward_tile_size`
## and clickable into the matching preview.
##
## Both kinds render the same way on purpose: art filling the tile with a caption along the bottom.
## A prize is a picture, and the grid's job is to show it as large as the column allows.
func _build_reward_tile(entry: Dictionary, index: int) -> Control:
	var is_card: bool = String(entry.get("kind", "card")) == "card"
	var card: CardDefinition = entry.get("card") as CardDefinition
	var art_path: String = String(entry.get("path", ""))

	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = _reward_tile_size
	var accent: Color = Constants.RARITY_COLORS.get(card.rarity, PANEL_BORDER) if is_card and card != null \
		else Color("#FFD24A")  # collectables wear the gallery's gold rather than a rarity
	if is_card and card != null and _slot_machine.reward_card_color.is_valid():
		accent = _slot_machine._rarity_border(card)
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color("#0E0E16")
	style.set_border_width_all(2)
	style.border_color = accent
	style.set_corner_radius_all(6)
	panel.add_theme_stylebox_override("panel", style)

	# A prize is a button now: clicking it opens the detail view. MOUSE_FILTER_STOP plus the
	# touch-floor minimum keeps it pressable on a phone as well as clickable with a mouse.
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	panel.tooltip_text = "View %s" % (card.card_name if is_card and card != null
		else art_path.get_file().get_basename().capitalize())
	panel.gui_input.connect(_on_reward_tile_input.bind(index))
	# ...and a button for the keyboard and the pad too. _on_reward_tile_input reads only the mouse and
	# a touch release, so inspecting a prize was impossible for a player who had just finished the
	# match on a controller — on the one screen every match ends at.
	PanelButtonFocus.attach(panel, _on_reward_tile_pressed.bind(index))

	var root: Control = Control.new()
	root.clip_contents = true
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_child(root)

	var bg: ColorRect = ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.color = accent.darkened(0.55) if not is_card else \
		Constants.RARITY_COLORS.get(card.rarity, Color("#222233")).darkened(0.45)
	if is_card and _slot_machine.reward_card_color.is_valid():
		bg.color = accent.darkened(0.45)
	root.add_child(bg)

	var texture: Texture2D = _reward_texture(entry)
	if is_card and card != null and texture != null:
		texture = ArtFocus.make_atlas(texture, card.art_focus, 1.0 / _REWARD_TILE_ASPECT)
	var tex: TextureRect = TextureRect.new()
	tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	# Card prizes use their authored portrait focus and fill the tile. Gallery art
	# remains uncropped because it has no card framing metadata.
	tex.stretch_mode = TextureRect.STRETCH_SCALE if is_card else TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex.texture = texture
	tex.visible = texture != null
	root.add_child(tex)

	# Caption band tracks the tile, which is itself sized to the column — so it stays proportional
	# instead of shrinking into a hairline as the tiles grow.
	var tile_scale: float = _reward_tile_size.x / 120.0
	var name_label: Label = Label.new()
	name_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_label.offset_top = -24.0 * tile_scale
	name_label.text = card.card_name if is_card and card != null \
		else art_path.get_file().get_basename().capitalize()
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.clip_text = true
	var caption_bg := StyleBoxFlat.new()
	caption_bg.bg_color = Color(0.02, 0.02, 0.04, 0.92)
	caption_bg.content_margin_left = 4
	caption_bg.content_margin_right = 4
	name_label.add_theme_stylebox_override("normal", caption_bg)
	UITextStandard.attach(name_label, UITextStandard.Role.CAPTION,
		{"context": TEXT_CONTEXT, "color": Color.WHITE, "outlined": true, "scale": tile_scale})
	root.add_child(name_label)

	return panel


## The image a prize tile shows: the card's art, or the gallery art itself.
func _reward_texture(entry: Dictionary) -> Texture2D:
	if String(entry.get("kind", "card")) == "card":
		var card: CardDefinition = entry.get("card") as CardDefinition
		return _slot_machine.card_texture(card) if card != null else null
	var path: String = String(entry.get("path", ""))
	if path == "" or not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D


## A tile was pressed — left click, or a touch release inside it.
func _on_reward_tile_input(event: InputEvent, index: int) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_on_reward_tile_pressed(index)
	elif event is InputEventScreenTouch:
		var st: InputEventScreenTouch = event
		if st.pressed:
			_on_reward_tile_pressed(index)


## Opens the full detail for one prize: the real CardDetailCreaturePanel for a card, a full-size
## viewer for gallery art. Both are the same overlay — one thing on a dimmed ground, dismissed by
## clicking anywhere or pressing Escape — so the two prize kinds behave identically.
func _on_reward_tile_pressed(index: int) -> void:
	if index < 0 or index >= _reward_entries.size():
		return
	_close_reward_preview()
	var entry: Dictionary = _reward_entries[index]
	var is_card: bool = String(entry.get("kind", "card")) == "card"

	var overlay: PanelContainer = PanelContainer.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# The overlay is parented to the SCREEN, not the tab body — a Container would lay a FULL_RECT
	# child into its own content rect and the preview would be squeezed into the column.
	overlay.top_level = true
	var dim: StyleBoxFlat = StyleBoxFlat.new()
	dim.bg_color = Color(0, 0, 0, 0.82)
	overlay.add_theme_stylebox_override("panel", dim)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.gui_input.connect(func(e: InputEvent) -> void:
		var clicked: bool = (e is InputEventMouseButton and (e as InputEventMouseButton).pressed) \
			or (e is InputEventScreenTouch and (e as InputEventScreenTouch).pressed)
		if clicked:
			_close_reward_preview())

	var centre: CenterContainer = CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(centre)

	# IN THE TREE BEFORE THE CONTENTS ARE FILLED IN. CardDetailCreaturePanel builds its labels in
	# _ready(), which only runs once the node is actually in the scene tree — populating it while the
	# overlay was still detached assigned text to nulls and threw.
	add_child(overlay)
	_reward_preview = overlay

	var vp: Vector2 = get_viewport_rect().size
	if is_card:
		var card: CardDefinition = entry.get("card") as CardDefinition
		# THE HOLDER IS LOAD-BEARING. CardDetailCreaturePanel is authored to be given a rect (every
		# other caller anchors it into one) and reports a combined minimum size of its own that is
		# far taller than any screen — measured at 512 × 2143 from its wrapping ability cells. Handed
		# straight to the CenterContainer, that minimum propagated all the way out through the
		# overlay, which grew to 1920 × 2143 and put most of the card below the bottom of the window:
		# clicking a prize appeared to do nothing. A PLAIN Control does not propagate its children's
		# minimums, so the holder's own custom_minimum_size is the whole story the centring sees, and
		# the panel is laid into it by anchors.
		var holder: Control = Control.new()
		holder.custom_minimum_size = _preview_card_size(vp)
		holder.clip_contents = true
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		centre.add_child(holder)
		if reward_preview_factory.is_valid():
			reward_preview_factory.call(holder, card)
			return

		var detail: CardDetailCreaturePanel = CardDetailCreaturePanel.new()
		detail.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(detail)
		if card != null:
			detail.update_card(TCGCardInstance.create_from_definition(card, true))
			detail.apply_guild_style(card.faction)
	else:
		var art: TextureRect = TextureRect.new()
		art.texture = _reward_texture(entry)
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# Fills the screen's short axis, leaving a margin so the dimmed ground still reads as an
		# overlay rather than a scene change.
		art.custom_minimum_size = Vector2(vp.x * 0.8, vp.y * 0.8)
		centre.add_child(art)


## The rect a card prize is previewed at: the same 5:7 portrait aspect the in-match
## CardPreviewController uses, as tall as the window allows with a margin left for the dimmed
## ground, and narrowed if a very short/wide window would push it off the sides.
func _preview_card_size(viewport: Vector2) -> Vector2:
	var height: float = maxf(viewport.y * _PREVIEW_SCREEN_RATIO, 200.0)
	var width: float = height * _PREVIEW_CARD_ASPECT
	var max_w: float = viewport.x * _PREVIEW_SCREEN_RATIO
	if width > max_w:
		width = max_w
		height = width / _PREVIEW_CARD_ASPECT
	return Vector2(floorf(width), floorf(height))


## Escape closes an open prize preview, and consumes the press so it does not also reach the frame's
## tab cycling or the battle's leave-confirmation behind this screen.
func _unhandled_input(event: InputEvent) -> void:
	if _reward_preview != null and is_instance_valid(_reward_preview) \
			and event.is_action_pressed(&"ui_cancel"):
		_close_reward_preview()
		get_viewport().set_input_as_handled()
		return
	super(event)


## Dismisses the prize preview if one is open. Safe to call when none is.
func _close_reward_preview() -> void:
	if _reward_preview != null and is_instance_valid(_reward_preview):
		_reward_preview.queue_free()
	_reward_preview = null

## Restores receipt-backed presentation only; resources were committed before any animation.
func restore_committed_rewards(spins: Array) -> void:
	for spin: Dictionary in spins:
		match str(spin.kind):
			"card": _on_slot_card_won(CardDatabase.get_card(StringName(spin.card)))
			"art": _on_slot_collectable_won(str(spin.path))
			"jackpot": _on_slot_jackpot_won(SlotMachineController.JACKPOT_DOUBLOONS)
