## CampaignMainController — the Campaign menu, reached from the Icons & Minions splash.
## A clone of the splash layout: an identical ProfileBar top bar, a large "CAMPAIGN" title,
## and one button per rarity tier (plus Tournament), each with its own cell background color.
##
## Rarity tiers are gated by the Campaign win track owned by StatsMgr: Common is always
## playable, while Odd/Rare/Exotic stay greyed out (with their win prerequisite shown
## alongside) until earned. Tournament is greyed out as "Under Development" until wired in.
## Hosted as a child of TCGMainController, which shows/hides its menu and listens for
## back_requested — it never frees itself or touches the parent layer directly.
class_name CampaignMainController
extends PanelContainer

signal back_requested
## Emitted when a playable tier is chosen. multiplier scales the doubloon reward
## for winning that tier's match. The host (TCGMainController) launches the battle.
signal tier_selected(tier_id: String, multiplier: float)

## Campaign tiers, top-to-bottom, each with its themed cell background color and the
## doubloon-reward multiplier applied to a win. Tiers with multiplier <= 0 (Tournament)
## are stubs for now and are not yet wired to a match.
const TIERS: Array[Dictionary] = [
	{"id": "common", "label": "Common", "color": Color("#CD7F32"), "multiplier": 0.5},  # bronze
	{"id": "odd", "label": "Odd", "color": Color("#AAB2BD"), "multiplier": 1.0},         # silver
	{"id": "rare", "label": "Rare", "color": Color("#E8B923"), "multiplier": 1.5},       # gold
	{"id": "exotic", "label": "Exotic", "color": Color("#8E44AD"), "multiplier": 2.5},   # purple
	{"id": "tournament", "label": "Tournament", "color": Color("#C0392B"), "multiplier": 0.0},  # red (stub)
]

## Container holding one row per tier — rebuilt whenever stats change so newly met
## unlock prerequisites flip a locked button to playable without leaving the menu.
var _tiers_box: VBoxContainer = null

func _ready() -> void:
	MenuStyle.apply_black_background(self)
	_build_ui()
	# Winning a Campaign match advances the unlock track; rebuild the tier rows so the
	# menu reflects it immediately, even while this screen is hidden behind a match.
	StatsMgr.stats_changed.connect(_populate_tiers)

func _build_ui() -> void:
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var column: VBoxContainer = VBoxContainer.new()
	column.custom_minimum_size = Vector2(800, 0)
	column.add_theme_constant_override("separation", 24)
	center.add_child(column)

	var title: Label = Label.new()
	# Tripled splash-title size (36 → 108) so it stands out.
	MenuStyle.style_heading(title, "CAMPAIGN", 108)
	column.add_child(title)

	var spacer: Control = Control.new()
	spacer.custom_minimum_size = Vector2(0, 80)
	column.add_child(spacer)

	_tiers_box = VBoxContainer.new()
	_tiers_box.add_theme_constant_override("separation", 24)
	column.add_child(_tiers_box)
	_populate_tiers()

	var back_btn: Button = Button.new()
	back_btn.text = "Back"
	MenuStyle.style_menu_button(back_btn, 22, 350, 50)
	back_btn.pressed.connect(func() -> void: back_requested.emit())
	column.add_child(back_btn)

	# Identical top bar (profile left, doubloons right) overlaid on top of the menu.
	add_child(ProfileBar.new())

## (Re)builds one row per tier. Common is always playable; the other rarity tiers are
## greyed out until their win prerequisite is met, with the requirement shown alongside.
## Tournament is greyed out with an "Under Development" note until it is wired in.
func _populate_tiers() -> void:
	if _tiers_box == null:
		return
	for child: Node in _tiers_box.get_children():
		_tiers_box.remove_child(child)
		child.queue_free()

	for tier: Dictionary in TIERS:
		var tier_id: String = tier["id"]
		var row: HBoxContainer = HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 16)

		var btn: Button = Button.new()
		btn.text = tier["label"]
		MenuStyle.style_menu_button_colored(btn, tier["color"], 22, 350, 50)
		row.add_child(btn)

		if tier_id == "tournament":
			# Not wired in yet — greyed out with an "Under Development" note.
			_grey_out(btn)
			row.add_child(_make_hint_label("Under Development"))
		elif StatsMgr.is_tier_unlocked(tier_id):
			# Playable tier: launch a match vs a random S25 AI deck using the
			# player's active deck, with this tier's reward multiplier.
			var multiplier: float = tier["multiplier"]
			btn.pressed.connect(func() -> void: tier_selected.emit(tier_id, multiplier))
		else:
			# Locked rarity tier — greyed out with its win prerequisite shown alongside.
			_grey_out(btn)
			row.add_child(_make_hint_label(StatsMgr.get_unlock_requirement_text(tier_id)))

		_tiers_box.add_child(row)

## Disables a tier button and gives it a clearly dimmed "locked" appearance, since the
## shared menu styling only defines the enabled states.
func _grey_out(button: Button) -> void:
	button.disabled = true
	button.focus_mode = Control.FOCUS_NONE
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.18, 0.18, 0.22, 0.6)
	style.border_color = Color(0.3, 0.3, 0.35, 0.6)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	style.content_margin_left = 20
	style.content_margin_right = 20
	button.add_theme_stylebox_override("disabled", style)
	button.add_theme_color_override("font_disabled_color", Color(0.55, 0.55, 0.6))

## Builds the dim helper label shown to the right of a locked tier button.
func _make_hint_label(text: String) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 16)
	lbl.add_theme_color_override("font_color", Color(0.7, 0.7, 0.75))
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return lbl
