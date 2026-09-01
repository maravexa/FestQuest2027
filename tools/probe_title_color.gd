extends Node

## The BOUNTY BOARD title must be gold, and must STAY gold across a resize — UITextStandard
## re-applies a label's colour on every layout pass, so a theme override set after attach() is
## silently reverted the first time the window changes size.

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var c := CampaignMainController.new()
	get_tree().root.add_child(c)
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for i in range(10):
		await get_tree().process_frame
	var title: Label = null
	for n: Node in _all(c):
		if n is Label and String((n as Label).text) == "BOUNTY BOARD":
			title = n as Label
			break
	if title == null:
		print("RESULT: FAIL — no title"); get_tree().quit(1); return
	var before: Color = title.get_theme_color(&"font_color")
	get_window().size = Vector2i(1280, 720)
	for i in range(10):
		await get_tree().process_frame
	var after: Color = title.get_theme_color(&"font_color")
	var gold: Color = MenuStyle.COIN_GOLD
	var ok: bool = before.is_equal_approx(gold) and after.is_equal_approx(gold)
	print("title colour before=%s after resize=%s want=%s -> %s" % [before, after, gold,
		"PASS" if ok else "FAIL"])
	print("RESULT: %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)

func _all(root: Node) -> Array[Node]:
	var out: Array[Node] = [root]
	for ch: Node in root.get_children():
		out.append_array(_all(ch))
	return out
