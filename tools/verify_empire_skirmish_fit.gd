extends Node
## Test in logical pixels after keep_height + VideoSettings' handset/UI scale has been applied.
## A SubViewport permits the same layout and GUI hit-test on a headless source checkout.
class AdmissionProbe extends EIMainController:
	var launches := 0
	func _start_match(_config: Dictionary) -> void:
		launches += 1

var failures := 0

func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		get_tree().quit(2)
		return
	_run.call_deferred()

func _settle() -> void:
	for i in 10:
		await get_tree().process_frame

func _button(host: Control, caption: String) -> Button:
	for child in host.find_children("*", "Button", true, false):
		if child.is_visible_in_tree() and child.text == caption:
			return child
	return null

func _tap(view: SubViewport, button: Button) -> void:
	# Inject the click a tap generates rather than directly emitting the Play signal.
	var point := button.get_global_rect().get_center()
	var move := InputEventMouseMotion.new()
	move.position = point
	view.push_input(move, true)
	for down in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.position = point
		click.pressed = down
		view.push_input(click, true)

func _run() -> void:
	ProfileMgr.create_profile("Empire geometry fixture", "res://shared/data/decks/s25_starter_decks/imperial_legion.tres")
	var view := SubViewport.new()
	add_child(view)
	for extent: Vector2i in [Vector2i(1920, 1080), Vector2i(1440, 1080), Vector2i(1600, 720), Vector2i(1200, 720), Vector2i(1200, 540), Vector2i(960, 540), Vector2i(720, 540)]:
		view.size = extent
		UITextStandard._min_physical_px_cache = 12 if extent.y == 1080 else 24
		var menu := AdmissionProbe.new()
		menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		view.add_child(menu)
		await _settle()
		# The actual Quickplay callback switches from the title to skirmish setup.
		var quickplay := _button(menu, "QUICKPLAY")
		if quickplay == null:
			failures += 1
			break
		quickplay.pressed.emit()
		await _settle()
		var play := _button(menu._setup, "PLAY")
		if play == null:
			failures += 1
			break
		var fits := Rect2(Vector2.ZERO, Vector2(extent)).encloses(play.get_global_rect())
		for b: Button in menu._setup.find_children("*", "Button", true, false):
			if b.is_visible_in_tree() and not Rect2(Vector2.ZERO, Vector2(extent)).encloses(b.get_global_rect()):
				print("CLIPPED ", extent, " ", b.text, " ", b.get_global_rect())
				fits = false
		if extent.y < 1000:
			var selectors: Array[OptionButton] = [menu._setup.faction, menu._setup.map, menu._setup.opponents, menu._setup.personality]
			for index in selectors.size():
				var button: Button = menu._setup._compact_values[index]
				var selector := selectors[index]
				var original := selector.selected
				for j in selector.item_count:
					var expected := (selector.selected + 1) % selector.item_count
					_tap(view, button)
					await get_tree().process_frame
					fits = fits and selector.selected == expected and button.tooltip_text == selector.get_item_text(expected) and button.get_global_rect().size.y >= UITouch.MIN_TARGET_PX and button.focus_mode == Control.FOCUS_ALL
					fits = fits and Rect2(Vector2.ZERO, Vector2(extent)).encloses(button.get_global_rect())
				fits = fits and selector.selected == original
			# Rotation/UI-scale changes must not reset a selection or duplicate Play connections.
			var battlefield: Button = menu._setup._compact_values[1]
			_tap(view, battlefield)
			await _settle()
			view.size = Vector2i(1920, 1080)
			await _settle()
			fits = fits and menu._setup._map_buttons[1].button_pressed
			view.size = extent
			await _settle()
			fits = fits and battlefield.tooltip_text == menu._setup.map.get_item_text(1)
		fits = fits and Rect2(Vector2.ZERO, Vector2(extent)).encloses(play.get_global_rect())
		if fits: _tap(view, play)
		await _settle()
		print("EMPIRE_SKIRMISH extent=%s play=%s controls_fit=%s admissions=%d" % [extent,play.get_global_rect(),fits,menu.launches])
		if not fits or menu.launches != 1:
			failures += 1
		menu.queue_free()
		await _settle()
	print("EMPIRE_SKIRMISH failures=%d" % failures)
	AudioMgr.request_quit(0 if failures == 0 else 1)
