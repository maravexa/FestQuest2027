## CampaignMainController — the Campaign menu, reached from the Icons & Minions splash.
## A clone of the splash layout: an identical ProfileBar top bar, a large "CAMPAIGN" title,
## and one button per rarity tier (plus Tournament), each with its own cell background color.
##
## The tier buttons are stubs for now; they will be wired to their own scenes in a later run.
## Hosted as a child of TCGMainController, which shows/hides its menu and listens for
## back_requested — it never frees itself or touches the parent layer directly.
class_name CampaignMainController
extends PanelContainer

signal back_requested

## Campaign tiers, top-to-bottom, each with its themed cell background color.
const TIERS: Array[Dictionary] = [
	{"label": "Common", "color": Color("#CD7F32")},   # bronze
	{"label": "Odd", "color": Color("#AAB2BD")},       # silver
	{"label": "Rare", "color": Color("#E8B923")},      # gold
	{"label": "Exotic", "color": Color("#8E44AD")},    # purple
	{"label": "Tournament", "color": Color("#C0392B")},# red
]

func _ready() -> void:
	MenuStyle.apply_black_background(self)
	_build_ui()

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

	for tier: Dictionary in TIERS:
		var btn: Button = Button.new()
		btn.text = tier["label"]
		MenuStyle.style_menu_button_colored(btn, tier["color"], 22, 350, 50)
		# Stub: tiers will be wired to their own scenes in a later run.
		column.add_child(btn)

	var back_btn: Button = Button.new()
	back_btn.text = "Back"
	MenuStyle.style_menu_button(back_btn, 22, 350, 50)
	back_btn.pressed.connect(func() -> void: back_requested.emit())
	column.add_child(back_btn)

	# Identical top bar (profile left, doubloons right) overlaid on top of the menu.
	add_child(ProfileBar.new())
