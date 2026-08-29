## SideFilterLayout — installs the side-by-side filter layout used by the sandbox/conjure
## card browser popup menus.
## Lays a card-browser popup out as a left filter column (20%) + the card grid (80%),
## mirroring the deck builder's side-filter layout: the wide top filter bar wasted vertical space,
## so it is lifted into a narrow, scrollable left column as a vertical stack while the card grid
## fills the rest. Inserts a content HBox just above `trailing` in `root`, then reparents the
## browser's own filter bar into the left column. `browser` must already be seeded (set_card_source)
## — adding it to the tree here triggers its _ready, which builds the filter bar this lifts out.
class_name SideFilterLayout
extends RefCounted


static func install(root: VBoxContainer, browser: CardBrowserController, trailing: Control) -> void:
	var content := HBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 10)
	root.add_child(content)
	root.move_child(content, trailing.get_index())  # slot the content row in just above `trailing`

	# Left 20% filter column — a scroll so the vertical filter stack never overflows the popup.
	var filter_scroll := ScrollContainer.new()
	filter_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	filter_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	filter_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	filter_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	filter_scroll.size_flags_stretch_ratio = 0.2
	content.add_child(filter_scroll)

	# The browser (card grid) fills the remaining 80%. Adding it to the tree builds its filter bar.
	browser.size_flags_stretch_ratio = 0.8
	content.add_child(browser)

	# Lift the browser's own filter bar into the left column, switched to a vertical stack.
	browser.set_filter_bar_vertical(true)
	var bar: Control = browser.get_filter_bar_container()
	if bar != null:
		var bar_parent: Node = bar.get_parent()
		if bar_parent != null:
			bar_parent.remove_child(bar)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		filter_scroll.add_child(bar)

	# The filter column folds to a slim slice (see CollapsiblePanel); filter state lives on the
	# browser, so the fold changes nothing but width.
	CollapsiblePanel.wrap(filter_scroll, true)
