## probe_editor_fullscreen — headless gate for the Card Editor's asset FULLSCREEN overlay.
##
## Run: `godot --headless tools/probe_editor_fullscreen.tscn`
##
## THE BUG THIS GUARDS. `card_editor.tscn`'s root is a **PanelContainer** — a Container — and a
## Container lays out every Control child into its own content rect, overriding whatever anchors the
## child asked for. The fullscreen overlay is parented to a CanvasLayer to escape that, which works
## only while the CanvasLayer is reached directly; the moment the overlay (or its layer) ends up as
## an ordinary Control child of the editor, the "full screen" panel is squeezed into whatever slot
## the container hands it — which is how it ended up drawn inside the top bar's strip.
##
## The check is empirical and layout-based: enlarge each asset box, then require the overlay to
## actually cover the viewport (within a pixel) and the enlarged box to be far bigger than it was
## docked. Restoring must put the box back in its home slot at its home size.
extends Node

var _failures: int = 0
var _checks: int = 0


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String, detail: String = "") -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("%s  %s%s" % ["PASS" if ok else "FAIL", label, ("  — " + detail) if detail != "" else ""])


func _run() -> void:
	print("--- probe_editor_fullscreen ---")
	var editor: Control = load("res://icons_tcg/scenes/card_editor.tscn").instantiate()
	get_tree().root.add_child(editor)
	await get_tree().process_frame
	await get_tree().process_frame

	var view: Vector2 = Vector2(get_tree().root.get_visible_rect().size)
	print("  viewport %s" % str(view))

	for mode: int in [0, 1]:
		var label: String = "2D" if mode == 0 else "3D"
		var box: PanelContainer = editor._box_2d if mode == 0 else editor._box_3d
		_check(box != null, "%s asset box exists" % label)
		if box == null:
			continue
		var home_parent: Node = box.get_parent()
		var home_size: Vector2 = box.size

		editor._open_asset_fullscreen(mode)
		await get_tree().process_frame
		await get_tree().process_frame

		var overlay: Control = editor._fullscreen_overlay
		_check(overlay != null and overlay.visible, "%s overlay is shown" % label)
		if overlay == null:
			continue
		# The overlay must cover the whole viewport — the actual regression: a Container-parented
		# overlay is squeezed into a strip instead.
		var rect: Rect2 = Rect2(overlay.global_position, overlay.size)
		_check(absf(rect.position.x) <= 1.0 and absf(rect.position.y) <= 1.0
				and absf(rect.size.x - view.x) <= 1.0 and absf(rect.size.y - view.y) <= 1.0,
			"%s overlay covers the viewport" % label, "got %s" % str(rect))
		# And the box itself must actually be bigger than it was docked (it is the thing the player
		# came to look at). Height is the honest axis: the docked boxes share a row.
		_check(box.size.y > home_size.y * 1.5,
			"%s box is enlarged" % label, "docked %s -> full %s" % [str(home_size), str(box.size)])

		editor._close_asset_fullscreen()
		await get_tree().process_frame
		_check(box.get_parent() == home_parent, "%s box returns to its home parent" % label)
		_check(not overlay.visible, "%s overlay hides on close" % label)

	editor.queue_free()
	print("--- probe_editor_fullscreen: %d/%d passed ---" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)
