## DeckBuilderController — card browser + stub deck panel.
## Launched from the Icons TCG main menu. Back button returns to the menu.
## Uses CardBrowserController as the left 80% panel.
class_name DeckBuilderController
extends PanelContainer

signal back_requested

# UI references
var _top_bar: HBoxContainer = null
var _title_label: Label = null
var _count_label: Label = null
var _back_button: Button = null
var _main_content: HBoxContainer = null
var _card_browser: CardBrowserController = null
var _deck_panel: PanelContainer = null
var _deck_title: Label = null
var _placeholder_label: Label = null

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	MenuStyle.apply_black_background(self)
	_build_ui()

# ---------------------------------------------------------------------------
# UI construction
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	var root_vbox: VBoxContainer = VBoxContainer.new()
	root_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_theme_constant_override("separation", 0)
	add_child(root_vbox)

	_setup_top_bar(root_vbox)
	_setup_main_content(root_vbox)

func _setup_top_bar(parent: VBoxContainer) -> void:
	_top_bar = HBoxContainer.new()
	_top_bar.custom_minimum_size.y = 40
	_top_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_bar.add_theme_constant_override("separation", 12)

	var left_margin: Control = Control.new()
	left_margin.custom_minimum_size.x = 12
	_top_bar.add_child(left_margin)

	_title_label = Label.new()
	_title_label.text = "Deck Builder"
	_title_label.add_theme_font_size_override("font_size", 22)
	_title_label.add_theme_color_override("font_color", Color.WHITE)
	_title_label.add_theme_constant_override("outline_size", 2)
	_title_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_top_bar.add_child(_title_label)

	_count_label = Label.new()
	_count_label.add_theme_font_size_override("font_size", 14)
	_count_label.add_theme_color_override("font_color", Color(0.5, 0.5, 0.6))
	_count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_top_bar.add_child(_count_label)

	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_bar.add_child(spacer)

	_back_button = Button.new()
	_back_button.text = "Back"
	MenuStyle.style_menu_button(_back_button, 16, 100, 36)
	_back_button.pressed.connect(_on_back_pressed)
	_top_bar.add_child(_back_button)

	var right_margin: Control = Control.new()
	right_margin.custom_minimum_size.x = 12
	_top_bar.add_child(right_margin)

	parent.add_child(_top_bar)

func _setup_main_content(parent: VBoxContainer) -> void:
	_main_content = HBoxContainer.new()
	_main_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_main_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_main_content.add_theme_constant_override("separation", 0)
	parent.add_child(_main_content)

	_setup_card_browser()
	_setup_deck_panel()

func _setup_card_browser() -> void:
	var browser_scene: PackedScene = preload("res://icons_tcg/ui/card_browser.tscn")
	_card_browser = browser_scene.instantiate()
	_card_browser.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_browser.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_card_browser.size_flags_stretch_ratio = 4.0
	_card_browser.card_selected.connect(_on_browser_card_selected)
	_card_browser.grid_refreshed.connect(_on_browser_grid_refreshed)
	_main_content.add_child(_card_browser)
	# Hide the browser's built-in count label since we show it in the top bar
	_card_browser.get_count_label().visible = false

func _on_browser_grid_refreshed(count: int) -> void:
	_count_label.text = "%d cards" % count

func _setup_deck_panel() -> void:
	_deck_panel = PanelContainer.new()
	_deck_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deck_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_deck_panel.size_flags_stretch_ratio = 1.0

	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.1, 0.15, 0.9)
	style.border_color = Color(0.3, 0.3, 0.4, 0.6)
	style.border_width_left = 2
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	style.content_margin_left = 10
	style.content_margin_right = 10
	_deck_panel.add_theme_stylebox_override("panel", style)

	var deck_content: VBoxContainer = VBoxContainer.new()
	deck_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	deck_content.add_theme_constant_override("separation", 8)
	_deck_panel.add_child(deck_content)

	_deck_title = Label.new()
	_deck_title.text = "Deck Builder"
	_deck_title.add_theme_font_size_override("font_size", 16)
	_deck_title.add_theme_color_override("font_color", Color.WHITE)
	_deck_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	deck_content.add_child(_deck_title)

	_placeholder_label = Label.new()
	_placeholder_label.text = "Coming soon\n\nDrag cards from the\nbrowser to build\nyour deck"
	_placeholder_label.add_theme_font_size_override("font_size", 12)
	_placeholder_label.add_theme_color_override("font_color", Color(0.4, 0.4, 0.5))
	_placeholder_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_placeholder_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	deck_content.add_child(_placeholder_label)

	_main_content.add_child(_deck_panel)

# ---------------------------------------------------------------------------
# Card selection stub — will add to deck in the future
# ---------------------------------------------------------------------------

func _on_browser_card_selected(_card_def: CardDefinition) -> void:
	pass

# ---------------------------------------------------------------------------
# Navigation
# ---------------------------------------------------------------------------

func _on_back_pressed() -> void:
	back_requested.emit()
