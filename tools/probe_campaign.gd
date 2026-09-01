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
	# ...and carry the Q / E key hint, which used to live on the subtitle line.
	_report_hints(c, l, r)
	_report_header(c, "page 0")
	_report_poster_fill(c)
	if c._season_pages.size() > 1:
		c._change_season(c._active_page + 1)
		await get_tree().process_frame
		print("CAMPAIGN after page->1: active=%d L.disabled=%s R.disabled=%s" % [
			c._active_page, l.disabled, r.disabled])
		# Paging must carry the alignment across — each page builds its own poster row.
		for i in range(4):
			await get_tree().process_frame
		_report_alignment(c, l, r, "page 1")
		# The requirement: paging changes the season caption's TEXT and nothing about the title.
		_report_header(c, "page 1")
	get_tree().quit()

## Prints the key hint each paging arrow carries, and checks the subtitle line no longer duplicates
## it. The hint moved onto the buttons it describes.
func _report_hints(c: CampaignMainController, l: Button, r: Button) -> void:
	var texts: Array[String] = []
	for btn: Button in [l, r]:
		for child: Node in btn.get_children():
			if child is Label:
				texts.append(String((child as Label).text))
	var stale: int = 0
	for node: Node in _all(c):
		if node is Label and String((node as Label).text) in ["◄ Q", "E ►"]:
			stale += 1
	print("CAMPAIGN hints on arrows=%s  stale subtitle hints=%d (want 0) -> %s" % [
		str(texts), stale, "OK" if texts == ["Q", "E"] and stale == 0 else "WRONG"])


## How much of a bounty poster's height its content actually occupies, and where the rewards sit in
## the space the card art leaves. A foot-pinned rewards block turns any extra poster height straight
## into a gap between the art and the numbers; centred, that space is split around them.
func _report_poster_fill(c: CampaignMainController) -> void:
	var row: Control = c._active_poster_row()
	if row == null:
		print("POSTER: no row")
		return
	for child: Node in row.get_children():
		var poster: Button = child as Button
		if poster == null:
			continue
		var art: Control = null
		var rewards: Control = null
		for n: Node in _all(poster):
			var ctl: Control = n as Control
			if ctl == null:
				continue
			if ctl is TextureRect and art == null:
				art = ctl
			if ctl is VBoxContainer and ctl.size_flags_vertical == Control.SIZE_EXPAND_FILL \
					and ctl.get_child_count() == 3:
				rewards = ctl
		if art == null or rewards == null:
			print("POSTER %s: art=%s rewards=%s" % [poster.name, art != null, rewards != null])
			continue
		# The box expands to fill what the art leaves; the question is whether its CONTENT sits
		# centred inside it. Compare the slack above the first reward line with the slack below the
		# last — equal means centred, all-at-the-top means it is still pinned to the foot.
		var first: Control = rewards.get_child(0) as Control
		var last: Control = rewards.get_child(rewards.get_child_count() - 1) as Control
		var slack_above: float = first.global_position.y - rewards.global_position.y
		var slack_below: float = (rewards.global_position.y + rewards.size.y) \
			- (last.global_position.y + last.size.y)
		var content: float = (last.global_position.y + last.size.y) - first.global_position.y
		print("POSTER %-16s box %.0f..%.0f (%.0f tall) | content %.0f tall | slack above=%.0f below=%.0f -> %s" % [
			poster.name, rewards.global_position.y, rewards.global_position.y + rewards.size.y,
			rewards.size.y, content, slack_above, slack_below,
			"CENTRED" if absf(slack_above - slack_below) <= 2.0 else "LOPSIDED"])
		return


## Records the BOUNTY BOARD title's rect and the season caption's, so paging can be checked for
## moving the title (it must not) and for centring each label in its own half of the line.
static var _title_rect: Rect2 = Rect2()

func _report_header(c: CampaignMainController, label: String) -> void:
	var title: Label = null
	for node: Node in _all(c):
		if node is Label and String((node as Label).text) == "BOUNTY BOARD":
			title = node as Label
			break
	var cap: Label = c._season_caption
	if title == null or cap == null:
		print("HEADER %s: title=%s caption=%s — MISSING" % [label, title != null, cap != null])
		return
	# Measured against the HEADER LINE's own rect, not the viewport: the screen has 48 px side
	# margins, so viewport quarters are not where the halves are.
	var line: Control = title.get_parent().get_parent() as Control
	var left: float = line.global_position.x
	var width: float = line.size.x
	var title_mid: float = title.global_position.x + title.size.x * 0.5
	var cap_mid: float = cap.global_position.x + cap.size.x * 0.5
	var moved: String = "first sample"
	if _title_rect.size.x > 0.0:
		var d: float = absf(title.global_position.x - _title_rect.position.x) \
			+ absf(title.size.x - _title_rect.size.x)
		moved = "UNMOVED" if d < 0.5 else "MOVED by %.1f px" % d
	_title_rect = Rect2(title.global_position, title.size)
	var want_l: float = left + width * 0.25
	var want_r: float = left + width * 0.75
	print("HEADER %s: title mid=%.0f (want %.0f, off %.1f) | caption \"%s\" mid=%.0f (want %.0f, off %.1f) | title %s" % [
		label, title_mid, want_l, absf(title_mid - want_l),
		cap.text, cap_mid, want_r, absf(cap_mid - want_r), moved])


func _all(root: Node) -> Array[Node]:
	var out: Array[Node] = [root]
	for ch: Node in root.get_children():
		out.append_array(_all(ch))
	return out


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
