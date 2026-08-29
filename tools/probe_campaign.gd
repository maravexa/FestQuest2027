extends Node

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var c := CampaignMainController.new()
	get_tree().root.add_child(c)
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for i in range(8):
		await get_tree().process_frame
	var l: Button = c._arrow_left
	var r: Button = c._arrow_right
	print("CAMPAIGN pages=%d visible=%s L(pos=%s size=%s vis=%s dis=%s) R(pos=%s size=%s vis=%s dis=%s)" % [
		c._season_pages.size(), str(c._visible_seasons),
		str(l.global_position.round()), str(l.size.round()), l.visible, l.disabled,
		str(r.global_position.round()), str(r.size.round()), r.visible, r.disabled])
	# The arrows must sit in the 48 px outer margin, not over the board.
	var screen_w: float = c.get_viewport_rect().size.x
	print("CAMPAIGN screen_w=%.0f leftArrowRight=%.0f rightArrowLeft=%.0f margin=48 %s" % [
		screen_w, l.global_position.x + l.size.x, r.global_position.x,
		"IN MARGIN" if (l.global_position.x + l.size.x) <= 48.0 and r.global_position.x >= screen_w - 48.0 else "OVERLAPS BOARD"])
	# The arrows must also LINE UP with the bounty posters: same top, same bottom, same height.
	_report_alignment(c, l, r, "page 0")
	if c._season_pages.size() > 1:
		c._change_season(1)
		await get_tree().process_frame
		print("CAMPAIGN after page->1: active=%d L.disabled=%s R.disabled=%s" % [
			c._active_page, l.disabled, r.disabled])
		# Paging must carry the alignment across — each page builds its own poster row.
		for i in range(4):
			await get_tree().process_frame
		_report_alignment(c, l, r, "page 1")
	get_tree().quit()

## Prints the arrows' vertical rect against the active page's bounty poster row, and whether they
## match. Sub-pixel drift is expected from container rounding, so the tolerance is 1 px.
func _report_alignment(c: CampaignMainController, l: Button, r: Button, label: String) -> void:
	var row: Control = c._active_poster_row()
	if row == null:
		print("CAMPAIGN align %s: no poster row" % label)
		return
	var poster: Button = null
	for child: Node in row.get_children():
		poster = child as Button
		if poster != null:
			break
	var row_top: float = row.global_position.y
	var row_bot: float = row_top + row.size.y
	var ok: bool = true
	for btn: Button in [l, r]:
		if absf(btn.global_position.y - row_top) > 1.0 or absf(btn.global_position.y + btn.size.y - row_bot) > 1.0:
			ok = false
	print("CAMPAIGN align %s: row top=%.0f bottom=%.0f h=%.0f | poster h=%.0f | L top=%.0f bottom=%.0f h=%.0f | R top=%.0f bottom=%.0f h=%.0f -> %s" % [
		label, row_top, row_bot, row.size.y,
		(poster.size.y if poster != null else -1.0),
		l.global_position.y, l.global_position.y + l.size.y, l.size.y,
		r.global_position.y, r.global_position.y + r.size.y, r.size.y,
		"ALIGNED" if ok else "MISALIGNED"])
