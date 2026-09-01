extends Node

## Does the Icons TCG title screen still FIT its viewport?
##
## Guards the regression that shipped with the symbol-font fallbacks: a fallback face with taller
## vertical metrics inflates every Label, every Label inflates its container's minimum size, and a
## root column whose minimum exceeds 1080 px overflows — content crushed toward the centre with the
## ProfileBar pushed off the top edge. It looks like a broken window-scale setting and is nothing of
## the kind, so this asserts the geometry rather than the cause.

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var main: Node = (load("res://icons_tcg/scenes/tcg_main.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(main)
	for i in range(20):
		await get_tree().process_frame

	var view: Vector2 = get_viewport().get_visible_rect().size
	var bar: Control = null
	var worst_name: String = ""
	var worst_over: float = 0.0
	for node: Node in _all(main):
		if node is ProfileBar:
			bar = node as Control
		var c: Control = node as Control
		if c == null:
			continue
		var over: float = c.get_combined_minimum_size().y - view.y
		if over > worst_over:
			worst_over = over
			worst_name = c.name
	var bar_top: float = bar.global_position.y if bar != null else -9999.0
	var bar_visible: bool = bar != null and bar_top >= -1.0 and bar_top < view.y

	print("viewport=%.0fx%.0f" % [view.x, view.y])
	print("ProfileBar present=%s  top=%.0f  on-screen=%s" % [bar != null, bar_top, bar_visible])
	print("worst control minimum height over viewport: %s by %.0f px" % [
		worst_name if worst_over > 0.0 else "(none)", worst_over])
	var ok: bool = bar_visible and worst_over <= 0.0
	print("RESULT: %s" % ("PASS — menu fits, top bar reachable" if ok else "FAIL — layout overflows"))
	get_tree().quit(0 if ok else 1)


func _all(root: Node) -> Array[Node]:
	var out: Array[Node] = [root]
	for c: Node in root.get_children():
		out.append_array(_all(c))
	return out
