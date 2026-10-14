extends Node
const ProfileGuard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Jobs = preload("res://shared/util/job_system.gd")
const Artwork = preload("res://shared/ui/artwork_service.gd")
const OldArtwork = preload("res://icons_tcg/scripts/presentation/card_artwork_service.gd")
const Shell = preload("res://shared/ui/catalogue_shell.gd")
const OldShell = preload("res://icons_tcg/ui/deck_shop_shell.gd")
var failures := 0

class FixturePicker extends ImagePickerGrid:
	var entries: Array[AssetEntry] = []
	func _row_entries() -> Array[AssetEntry]:
		return entries

func check(value: bool, message: String) -> void:
	print(("  ok   " if value else "  FAIL ") + message)
	if not value: failures += 1

func frames(count := 4) -> void:
	for _i: int in range(count): await get_tree().process_frame

func _ready() -> void:
	if not ProfileGuard.require_isolated("Asset picker virtualization"):
		get_tree().quit(2)
		return
	var host := MarginContainer.new()
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(host)
	var picker := FixturePicker.new()
	picker.pin_filters = true
	picker.use_threads = false
	picker.configure([], "", "", false)
	for i: int in range(10000):
		var entry := AssetEntry.new()
		entry.path = "fixture://%d" % i
		entry.name = "Fixture %d" % i
		picker.entries.append(entry)
	host.add_child(picker)
	await frames()
	var cell_limit := picker._grid._columns * (int(ceilf(picker._grid_scroll.size.y / (picker.thumb_size.y + 6))) + 4)
	check(picker._grid._items.size() == 10000 and picker._cells.size() > 0 and picker._grid.live_cell_count() <= cell_limit,
		"10,000 logical rows retain only viewport cells and overscan")
	var first_button: Button = picker._cells[0].button
	var first_token := int(first_button.get_meta("asset_token"))
	picker.get_grid_scroll_container().scroll_vertical = 20000
	await frames()
	check(picker._grid.live_cell_count() <= cell_limit and (not first_button.visible or int(first_button.get_meta("asset_token")) != first_token),
		"scrolling reuses bounded cells and invalidates previous bindings")
	var bound_indices: Array = picker._grid._bound.keys()
	bound_indices.sort()
	var last_index: int = int(bound_indices[-1])
	var last_button: Button = picker._grid._bound[last_index]
	last_button.grab_focus()
	var down := InputEventAction.new()
	down.action = "ui_down"
	down.pressed = true
	picker._grid._navigate(down, last_button)
	var expected_index := mini(last_index + picker._grid._columns, 9999)
	await frames()
	check(picker._grid._bound.has(expected_index) and picker._grid._bound[expected_index].has_focus(),
		"controller focus crosses the virtual window using stable logical identity")
	var visible_button: Button = picker._cells[0].button
	var asset_picker := AssetPickerGrid.new()
	var stale_apply := asset_picker._model_apply(visible_button)
	visible_button.set_meta("asset_token", -1)
	var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	var texture := ImageTexture.create_from_image(image)
	stale_apply.call(texture)
	check(visible_button.icon == null, "late model thumbnail cannot paint a rebound cell")
	asset_picker.free()
	picker.set_selected_path("pending identity")
	picker.entries = []
	picker._fill_grid()
	check(picker._selected_path == "pending identity" and picker._cells.is_empty(),
		"filtering preserves logical selection while releasing visible bindings")
	picker.hide()
	await frames()
	check(picker._loader.pending() == 0, "hidden/released cells discard unnecessary queued decode work")
	picker.queue_free()
	host.queue_free()
	await frames()

	var loader := LazyLoader.new()
	loader.use_threads = false
	add_child(loader)
	var applied: Array[int] = []
	loader.enqueue(func() -> Variant: return 1, func(result: Variant) -> void: applied.append(int(result)))
	var old_job: Dictionary = loader._queue[0]
	loader.reset()
	loader._complete(-1, old_job, 1)
	check(applied.is_empty(), "reset discards late completion even when target still exists")
	for i: int in range(10000):
		loader.enqueue(func() -> Variant: return i, func(_result: Variant) -> void: pass)
	check(loader.pending() == LazyLoader.MAX_QUEUED, "large callers receive bounded local queue admission")
	loader.reset()
	loader.queue_free()

	# No workers are started in this fixture; queue capacity and cancellation can be asserted
	# deterministically without blocking a worker on scene-owned state.
	var jobs: Node = Jobs.new()
	var cancelled: Array[int] = []
	for i: int in range(10000):
		jobs.try_submit_streaming(func() -> Variant: return i, func(_result: Variant) -> void: cancelled.append(1))
	check(jobs.streaming_outstanding() == Jobs.STREAMING_OUTSTANDING_LIMIT,
		"aggregate streaming admission includes all outstanding catalogue requests")
	jobs.cancel_streaming()
	check(jobs.streaming_outstanding() == 0 and cancelled.size() == Jobs.STREAMING_OUTSTANDING_LIMIT,
		"lane cancellation releases loader accounting through explicit cancellation deliveries")
	jobs.free()
	check(Artwork.shared() == OldArtwork.shared(), "legacy artwork path shares the exact cache/service owner")
	var shell: Control = Shell.new()
	var old_shell: Control = OldShell.new()
	check(shell.header_clearance == 0 and old_shell.header_clearance == ProfileBar.BAR_BOTTOM,
		"generic shell has independent header policy and TCG adapter preserves profile clearance")
	shell.free()
	old_shell.free()
	print("ASSET PICKER VIRTUALIZATION: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)
