extends Node
## Mounted contract check for shared filter-chip layout and CardBrowser compatibility wrappers.

const FilterChips = preload("res://shared/ui/filter_chip_layout.gd")
var _failures := 0


func check(condition: bool, message: String) -> void:
	print(("  ok   " if condition else "  FAIL ") + message)
	if not condition:
		_failures += 1


func _ready() -> void:
	var host := VBoxContainer.new()
	host.custom_minimum_size = Vector2(228, 420)
	add_child(host)
	var cleared := [false]
	var section: Array = FilterChips.create_section(host, "Kinds", func() -> void: cleared[0] = true, 2)
	var title: Button = section[0]
	var grid: GridContainer = section[1]
	var first := FilterChips.create_button(grid, "Creature", func() -> void: pass)
	var second := FilterChips.create_button(grid, "Permanent", func() -> void: pass)
	FilterChips.tint(second, Color.ORANGE)
	FilterChips.set_active(second, true)
	await get_tree().process_frame
	check(title.get_parent() == grid.get_parent() and grid.columns == 2,
		"parameterized section keeps title and two-column chip grid together")
	check(first.clip_text and second.clip_text and grid.size.x <= host.size.x,
		"mounted narrow filter chips clip within their parent")
	check((second.get_theme_stylebox("normal") as StyleBoxFlat).border_width_left == 2,
		"active tinted chip preserves shared selection chrome")
	check(second.get_theme_color("font_color") == Color.ORANGE,
		"shared tint preserves semantic text color for direct consumers")
	FilterChips.tint(null, Color.ORANGE)
	title.pressed.emit()
	check(cleared[0], "heading preserves the consumer-owned clear callback")

	var icon := CardDefinition.new()
	icon.id = &"filter_fixture_icon"
	icon.card_name = "Fixture Icon"
	icon.card_class = Constants.CardClass.ICON
	var minion := CardDefinition.new()
	minion.id = &"filter_fixture_minion"
	minion.card_name = "Fixture Minion"
	minion.card_class = Constants.CardClass.MINION
	var browser: CardBrowserController = preload("res://icons_tcg/ui/card_browser.tscn").instantiate()
	browser.set_card_source([icon, minion])
	browser.custom_minimum_size = Vector2(320, 480)
	add_child(browser)
	await get_tree().process_frame
	var external := VBoxContainer.new()
	host.add_child(external)
	var compatibility: Array = browser.create_filter_section(external, "External", func() -> void: pass)
	var chip := browser.create_filter_button(compatibility[1], "Long compatibility label", func() -> void: pass)
	browser.set_filter_button_active(chip, true)
	check(compatibility[1] is GridContainer and chip.clip_text,
		"CardBrowser public filter factory remains compatible for external hosts")
	check((chip.get_theme_stylebox("normal") as StyleBoxFlat).border_width_left == 2,
		"CardBrowser compatibility wrapper delegates active state")
	browser.apply_filter_state({"type": Constants.CardClass.ICON, "sort": "name", "ascending": true})
	check(browser._visible_cards.size() == 1 and browser._visible_cards[0].id == icon.id,
		"mounted CardBrowser retains filtering semantics through the consolidated chrome")

	print("RESULT: " + ("PASS" if _failures == 0 else "FAIL"))
	AudioMgr.request_quit(_failures)
