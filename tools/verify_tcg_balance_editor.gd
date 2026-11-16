extends Control
var failures := 0
func check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ")+label)
	if not ok: failures += 1
func frames(count: int = 12) -> void:
	for i in range(count): await get_tree().process_frame
func _ready() -> void:
	await frames()
	var editor = load("res://icons_tcg/scenes/card_editor.tscn").instantiate()
	add_child(editor)
	await frames(40)
	editor._load_core_card_for_editing(CardDatabase.get_card(&"mg_ice_mage_ram"))
	editor._show_edit_mode(editor.EditMode.STATS)
	await frames()
	check("editor shows authored four-SP Ram", editor._extra_fields.spawn_point_cost.value == 4)
	editor._extra_fields.spawn_point_cost.value = 5
	await frames()
	check("actual control updates draft cost", editor._preview_definition.spawn_point_cost == 5)
	var json := CustomCardCodec.definition_to_json(editor._preview_definition, "frost_tuner")
	editor._load_card_for_editing(json)
	await frames()
	check("editor reopens user tuned cost", editor._extra_fields.spawn_point_cost.value == 5)
	for size: Vector2i in [Vector2i(1440,900), Vector2i(1024,600), Vector2i(600,900)]:
		get_window().size = size
		await frames(30)
		var path := OS.get_environment("TCG_BALANCE_CAPTURE_DIR").path_join("editor-%dx%d.png" % [size.x,size.y])
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(path)
		check("editor control remains in form at %s" % size, editor._extra_fields.spawn_point_cost.is_inside_tree())
	editor.queue_free()
	await frames()
	print("TCG BALANCE EDITOR: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)
