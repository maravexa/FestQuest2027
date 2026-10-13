## verify_battle_overlay_order.gd — headless checks for the Icons TCG match screen's overlay layering
## and for the hand row staying inside the window.
##
## Two bugs under test, both caused by the hand panel:
##
##  1. The hand panel is anchored across the bottom of the screen at z 10. Every modal opened over a
##     match — the pause menu, its Settings popup, the theme editor, the graveyard/conjure viewer,
##     the sandbox debug menus — sat at the default z 0 and so had its lowest rows painted away by
##     the cards. (The 3D Object Editor was the one that always worked, because it opens on its own
##     CanvasLayer.)
##  2. Hand card tiles were sized from the panel HEIGHT alone. A tile's size is a MINIMUM and an
##     HBoxContainer never shrinks below one, so a full hand overflowed the row and pushed the END
##     box off the right-hand edge of the window, where it could not be pressed.
##
##   godot --headless tools/verify_battle_overlay_order.tscn
extends Node

var _failures: int = 0

const REQUIRED_SECTIONS: Array[String] = ["z order", "end button", "peek target"]
var _completed: Array[String] = []

var _battle: Control = null


func _ready() -> void:
	get_viewport().size = Vector2i(1920, 1080)
	await get_tree().process_frame
	await _boot_match()
	if _battle != null:
		_check_z_order()
		await _check_end_button()
		await _check_peek_target()
	for section: String in REQUIRED_SECTIONS:
		if section not in _completed:
			_failures += 1
			print("  FAIL section '%s' did not run to completion" % section)
	print("\n%d checks failed" % _failures)
	print("RESULT: %s" % ("FAIL" if _failures > 0 else "PASS"))
	get_tree().quit(1 if _failures > 0 else 0)


func _ok(label: String, condition: bool, detail: String = "") -> void:
	if condition:
		print("  ok   %s" % label)
	else:
		_failures += 1
		print("  FAIL %s%s" % [label, ("  <- " + detail) if detail != "" else ""])


func _boot_match() -> void:
	_battle = load("res://icons_tcg/scenes/card_battle.tscn").instantiate()
	_battle.opening_presentation_overrides = {"spin_duration": 0.0, "result_duration": 0.0, "flip_count": 0}
	add_child(_battle)
	var deck: DeckDefinition = load("res://shared/data/decks/exotic/imperial_legion_legion_bulwark.tres")
	var foe: DeckDefinition = load("res://shared/data/decks/exotic/shadow_legion_dark_shadows.tres")
	_battle.setup_match(deck, foe, AIPersonality.new(), [Constants.Season.S25])
	await get_tree().process_frame
	await get_tree().process_frame


## Every modal the match can raise must sit above the hand panel. Compared against the panel's own
## z rather than against a literal, so moving the hand keeps the assertion honest.
func _check_z_order() -> void:
	print("\n-- overlay z order --")
	var hand_z: int = _battle._hand_panel.z_index
	_ok("the hand panel still owns a raised z (%d)" % hand_z, hand_z > 0)

	_battle._show_pause_overlay()
	var pause: PauseOverlay = _battle._pause_overlay
	_ok("the pause overlay opens", pause != null)
	if pause == null:
		return
	_ok("pause menu draws over the hand (%d > %d)" % [pause.z_index, hand_z], pause.z_index > hand_z)

	# The Settings popup is a CHILD of the overlay, so it inherits that z and only has to beat its
	# parent on tree order. Checking it here is what pins that relationship down.
	pause._on_settings()
	var popup: MiniGameSettingsPopup = pause._settings_popup
	_ok("the settings popup opens", popup != null)
	if popup != null:
		_ok("settings popup rides the overlay's z (%d + %d)" % [pause.z_index, popup.z_index],
			pause.z_index + popup.z_index > hand_z)
		_ok("settings popup is drawn after the panel it covers",
			popup.get_index() > 1)
		popup.queue_free()
		pause._settings_popup = null
	_ok("theme editor opens above the pause menu (%d > %d)"
			% [ThemeEditor.OVERLAY_Z_INDEX, pause.z_index],
		ThemeEditor.OVERLAY_Z_INDEX > pause.z_index)
	# The tree is NOT paused while the pause menu is up, so the AI can finish the match underneath
	# it. The results screen has to win that race on z as well as on tree order.
	_ok("post-game results draw over the pause menu (%d > %d)"
			% [_battle._post_game.z_index, pause.z_index],
		_battle._post_game.z_index > pause.z_index)
	_battle._close_pause_overlay()

	# The graveyard / conjure viewer and the sandbox debug menus are plain children of the battle
	# screen, so they carry their own z.
	_battle._graveyard_menus.setup_conjure_menu()
	_ok("conjure menu draws over the hand (%d > %d)"
			% [GraveyardMenusController.MENU_Z_INDEX, hand_z],
		GraveyardMenusController.MENU_Z_INDEX > hand_z)
	_battle._sandbox._ensure_sandbox_menus()
	_ok("sandbox debug menus draw over the hand (%d > %d)"
			% [BattleSandboxController.MENU_Z_INDEX, hand_z],
		BattleSandboxController.MENU_Z_INDEX > hand_z)
	# ...and stay under the hover card preview, which has to float over them to show their cards.
	_ok("both stay under the hover card preview (%d)" % _battle._card_preview.z_index,
		GraveyardMenusController.MENU_Z_INDEX < _battle._card_preview.z_index
			and BattleSandboxController.MENU_Z_INDEX < _battle._card_preview.z_index)
	_completed.append("z order")


## A full hand must leave the END box inside the window, at every window the game supports.
##
## The hand area is hosted STANDALONE at each size rather than by resizing the root viewport: the
## project pins the root window to 1920x1080 and a headless resize is a no-op, so a loop over the
## real battle screen silently re-measured the same 1920 layout four times and proved nothing. The
## host below reproduces exactly what CardBattleController gives the hand — the full window width
## less the panel's 4px side margins, by HAND_PANEL_HEIGHT_RATIO of its height.
func _check_end_button() -> void:
	print("\n-- END button containment --")
	var body: CardDefinition = CardDatabase.get_card(&"sl_pirate_grunt")
	var hand: Array[TCGCardInstance] = []
	for i: int in range(Constants.MAX_HAND_SIZE):
		hand.append(TCGCardInstance.create_from_definition(body, true))

	for window: Vector2i in [Vector2i(1920, 1080), Vector2i(1600, 900), Vector2i(1366, 768),
			Vector2i(1280, 720), Vector2i(1024, 600)]:
		var host := Control.new()
		host.size = Vector2(float(window.x) - 8.0,
			float(window.y) * CardBattleController.HAND_PANEL_HEIGHT_RATIO)
		add_child(host)
		var area := HandAreaController.new()
		area.set_anchors_preset(Control.PRESET_FULL_RECT)
		host.add_child(area)
		await get_tree().process_frame
		area.set_collapsed(false)
		area.update_hand(hand, Constants.TurnPhase.PLAY, 8, true, true, 2)
		await area.hand_rebuilt
		await get_tree().process_frame
		await get_tree().process_frame

		var end_plate: Control = area._end_button.get_parent() as Control
		var right_edge: float = end_plate.position.x + end_plate.size.x
		var card: Vector2 = area._hand_cards[0].custom_minimum_size
		var row_min: float = area._hand_container.get_combined_minimum_size().x
		_ok("%dx%d: END box inside the panel (right edge %.0f <= %.0f, cards %.0fx%.0f)"
				% [window.x, window.y, right_edge, host.size.x, card.x, card.y],
			right_edge <= host.size.x + 0.5,
			"END box runs %.0f px past the panel" % (right_edge - host.size.x))
		_ok("%dx%d: the card row fits the strip (%.0f <= %.0f)"
				% [window.x, window.y, row_min, area._hand_container.size.x],
			row_min <= area._hand_container.size.x + 0.5)
		_ok("%dx%d: DRAW matches the hand-card outline (%.0fx%.0f)" % [
			window.x, window.y, area._draw_card.size.x, area._draw_card.size.y],
			area._draw_card.custom_minimum_size == card)
		_ok("%dx%d: DRAW sits directly right of SP/HIDE" % [window.x, window.y],
			area._draw_card.position.x > area._collapse_button.get_parent().get_parent().position.x)
		_ok("%dx%d: the cards are still a legible size (%.0f wide)" % [window.x, window.y, card.x],
			card.x > 20.0)
		host.queue_free()
		await get_tree().process_frame
	_completed.append("end button")


func _check_peek_target() -> void:
	print("\n-- half-raised hand touch target --")
	_battle.set_hand_expanded(true)
	_battle._set_hand_peek(true)
	_ok("peek exposes a panel-sized expand target", _battle._hand_peek_catcher.visible
		and _battle._hand_peek_catcher.size.is_equal_approx(_battle._hand_panel.size))
	_battle._hand_peek_catcher.pressed.emit()
	await get_tree().process_frame
	_ok("tapping the target fully raises the hand", not _battle._hand_peeking
		and not _battle._hand_peek_catcher.visible)
	_completed.append("peek target")
