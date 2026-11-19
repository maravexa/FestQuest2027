extends RefCounted
## Adapter from Brawl's one-card roster entries to the existing shared picker.
const Picker = preload("res://icons_tcg/ui/saved_deck_picker_popup.gd")


static func open(owner: Node, trigger: Button, entries: Array, selected: String, choose: Callable, dismiss: Callable) -> Control:
	# The shared modal records the focused control when it opens.
	trigger.grab_focus()
	var popup := Picker.new()
	popup.current_key = selected
	popup.preserve_entry_order = true
	popup.catalog_label = "FIGHTER"
	popup.heading_text = "CHOOSE FIGHTER"
	popup.search_hint = "Search fighters…"
	popup.entries_provider = func() -> Array: return entries
	popup.entry_picked.connect(choose)
	popup.dismissed.connect(dismiss)
	owner.add_child(popup)
	popup.configure_catalog("FIGHTER", false, false)
	popup.set_search_context_menu_enabled(false)
	return popup
