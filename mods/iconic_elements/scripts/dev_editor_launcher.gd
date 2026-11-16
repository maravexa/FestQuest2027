extends RefCounted
## Top-level launch adapters for the shared developer screen. Iconic Elements owns these callbacks
## because its card renderers, catalogue and faction data must not become shared compile dependencies.

const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
const FactionEditor = preload("res://mods/iconic_elements/scripts/faction_settings_editor.gd")
const HandTile = preload("res://mods/iconic_elements/scripts/hand_card.gd")
const FieldTile = preload("res://mods/iconic_elements/scripts/card_view.gd")
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")


static func open_faction_editor(host: Node, profile_bar: Node) -> void:
	var editor: Control = FactionEditor.new()
	editor.z_index = 1100
	editor.closed.connect(func() -> void: editor.queue_free())
	editor.card_editor_requested.connect(func() -> void:
		editor.queue_free()
		profile_bar.call_deferred("open_editor", EditorNavBar.View.CARD_EDITOR))
	editor.particle_editor_requested.connect(func() -> void:
		editor.queue_free()
		open_particle_editor.call_deferred(host))
	host.get_viewport().add_child(editor)
	preload("res://shared/ui/overlay_host.gd").own(editor, true, host)


static func open_particle_editor(host: Node) -> void:
	var catalog: RefCounted = TCGModContext.elements_catalog()
	if catalog == null or not catalog.error.is_empty():
		return
	var service: RefCounted = Collection.new()
	service.configure(catalog)
	if not service.error.is_empty():
		return
	var definitions: Array = []
	for id: String in catalog.cards:
		definitions.append(service.card_definition(id))
	var editor := load("res://shared/ui/particle_editor/particle_editor.gd") as GDScript
	if editor != null:
		editor.open_for(host, &"iconic_elements", definitions,
			func() -> Control: return HandTile.new(), Callable(),
			func(definition: CardDefinition) -> Control:
				var tile: Control = FieldTile.new()
				tile.configure(definition.get_meta("iconic_elements", {}))
				return tile,
			func(element: int) -> Texture2D: return Adapter.element_icon(element))
