extends VBoxContainer
## Page whole action rows, preserving callbacks, focusable controls and cost/queue state.
var body: VBoxContainer
var footer: HBoxContainer
var _previous: Button
var _next: Button
var _caption: Label
var _pages: Array = []
var _page := 0

func configure(content: VBoxContainer) -> void:
	body = content
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(body)
	footer = HBoxContainer.new()
	footer.add_theme_constant_override("separation", 8)
	add_child(footer)
	_previous = EIWidgets.make_button("‹")
	_previous.custom_minimum_size = Vector2(56, 48)
	footer.add_child(_previous)
	_caption = EIWidgets.make_label("")
	_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	footer.add_child(_caption)
	_next = EIWidgets.make_button("›")
	_next.custom_minimum_size = Vector2(56, 48)
	footer.add_child(_next)
	_previous.pressed.connect(func(): _page = maxi(0, _page - 1); _apply())
	_next.pressed.connect(func(): _page = mini(_pages.size() - 1, _page + 1); _apply())

func fit(height: float) -> void:
	var candidates: Array = []
	var total := 0.0
	var gap := body.get_theme_constant("separation")
	for node: Control in body.get_children():
		if node.visible or node.get_meta("action_page_hidden", false):
			candidates.append(node)
			total += node.get_combined_minimum_size().y + gap
	var budget := maxf(64, height - (56 if total > height else 0))
	var pages: Array = []
	var page: Array = []
	var used := 0.0
	for node: Control in candidates:
		var extent := node.get_combined_minimum_size().y + gap
		if used + extent > budget and not page.is_empty():
			pages.append(page)
			page = []
			used = 0
		page.append(node)
		used += extent
	if not page.is_empty():
		pages.append(page)
	_pages = pages
	_page = clampi(_page, 0, maxi(0, _pages.size() - 1))
	_apply()

func _apply() -> void:
	for index in _pages.size():
		for node: Control in _pages[index]:
			node.set_meta("action_page_hidden", index != _page)
			node.visible = index == _page
	footer.visible = _pages.size() > 1
	_caption.text = "%d / %d" % [_page + 1, _pages.size()]
	_previous.disabled = _page == 0
	_next.disabled = _page >= _pages.size() - 1
