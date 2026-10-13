## verify_touch_ui.gd — focused runtime checks for the shared touch-scroll contract and the Icons
## TCG graveyard short-press paths.
##
##     godot --headless --path . tools/verify_touch_ui.tscn
extends Node

var _failures: int = 0


func _ready() -> void:
	await _check_single_finger_scroll()
	await _check_graveyard_square_short_press()
	_check_graveyard_card_preview_request()
	await _check_graveyard_preview_panel()
	print("\n%d checks failed" % _failures)
	print("RESULT: %s" % ("FAIL" if _failures > 0 else "PASS"))
	get_tree().quit(1 if _failures > 0 else 0)


func _ok(label: String, condition: bool) -> void:
	print(("  ok   " if condition else "  FAIL ") + label)
	if not condition:
		_failures += 1


func _check_single_finger_scroll() -> void:
	print("\n-- shared single-finger scrolling --")
	var scroll := ScrollContainer.new()
	scroll.size = Vector2(200.0, 200.0)
	add_child(scroll)
	var content := Control.new()
	content.custom_minimum_size = Vector2(600.0, 600.0)
	scroll.add_child(content)
	var touch_scroll: Node = load("res://shared/ui/touch_scroll.gd").new()
	add_child(touch_scroll)
	await get_tree().process_frame
	await get_tree().process_frame

	scroll.scroll_horizontal = 100
	scroll.scroll_vertical = 100
	touch_scroll._active_touch_index = 3
	touch_scroll._pan_target = scroll
	touch_scroll._pan_target_resolved = true
	var drag := InputEventScreenDrag.new()
	drag.index = 3
	drag.relative = Vector2(14.0, 20.0)
	touch_scroll._input(drag)
	_ok("the first finger pans at full delta", scroll.scroll_horizontal == 86
		and scroll.scroll_vertical == 80)

	var before_secondary := Vector2i(scroll.scroll_horizontal, scroll.scroll_vertical)
	var secondary_drag := InputEventScreenDrag.new()
	secondary_drag.index = 4
	secondary_drag.relative = Vector2(40.0, 40.0)
	touch_scroll._input(secondary_drag)
	_ok("a second finger cannot alter the shared gesture",
		Vector2i(scroll.scroll_horizontal, scroll.scroll_vertical) == before_secondary)

	var release := InputEventScreenTouch.new()
	release.index = 3
	release.pressed = false
	touch_scroll._input(release)
	_ok("lifting the first finger ends the gesture",
		touch_scroll._active_touch_index == -1 and touch_scroll._pan_target == null
		and not touch_scroll._pan_target_resolved)
	touch_scroll.queue_free()
	scroll.queue_free()
	await get_tree().process_frame


func _check_graveyard_square_short_press() -> void:
	print("\n-- graveyard square short press --")
	var graveyard := GraveyardSquare.new()
	add_child(graveyard)
	await get_tree().process_frame
	# Headless runs are not touch devices, so inject the same tracker _ready installs on Android.
	graveyard._tap_tracker = UITouch.LongPressTracker.new()
	var clicks: Array[bool] = []
	graveyard.graveyard_clicked.connect(func(is_player: bool) -> void: clicks.append(is_player))
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.global_position = Vector2(20.0, 20.0)
	graveyard._on_gui_input(press)
	_ok("touch-down does not open a modal beneath a live finger", clicks.is_empty())
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.global_position = press.global_position
	graveyard._on_gui_input(release)
	_ok("a short release opens the graveyard", clicks == [true])
	graveyard.queue_free()
	await get_tree().process_frame


func _check_graveyard_card_preview_request() -> void:
	print("\n-- graveyard card short press --")
	var menu := ConjureSelectMenu.new()
	var requested: Array[CardDefinition] = []
	menu.card_preview_requested.connect(
		func(card_def: CardDefinition) -> void: requested.append(card_def))
	menu._view_only = true
	var card_def := CardDefinition.new()
	menu._on_browser_card_selected(card_def)
	_ok("a read-only card tap requests its detail preview",
		requested.size() == 1 and requested[0] == card_def)
	menu.free()


func _check_graveyard_preview_panel() -> void:
	print("\n-- graveyard preview integration --")
	var battle: CardBattleController = load("res://icons_tcg/scenes/card_battle.tscn").instantiate()
	battle.opening_presentation_overrides = {"spin_duration": 0.0, "result_duration": 0.0, "flip_count": 0}
	add_child(battle)
	var deck: DeckDefinition = load(
		"res://shared/data/decks/exotic/imperial_legion_legion_bulwark.tres")
	var foe: DeckDefinition = load(
		"res://shared/data/decks/exotic/shadow_legion_dark_shadows.tres")
	battle.setup_match(deck, foe, AIPersonality.new(), [Constants.Season.S25])
	await get_tree().process_frame
	await get_tree().process_frame
	var card_def: CardDefinition = CardDatabase.get_card(&"sl_pirate_grunt")
	var grave_card: TCGCardInstance = TCGCardInstance.create_from_definition(card_def, true)
	battle.match_manager.board_state.player_graveyard.append(grave_card)
	battle._graveyard_menus._open_graveyard_view_menu(true)
	await get_tree().process_frame
	battle._graveyard_menus._conjure_menu._on_browser_card_selected(card_def)
	_ok("the short-press request opens the full preview panel",
		battle._card_preview.is_preview_visible())
	battle._graveyard_menus._on_conjure_card_hover_exited()
	_ok("touch hover-exit does not erase a pinned short-press preview",
		battle._card_preview.is_preview_visible())
	battle._graveyard_menus.close_conjure_menu()
	_ok("closing the graveyard also closes its pinned preview",
		not battle._card_preview.is_preview_visible())
	battle.queue_free()
	await get_tree().process_frame
