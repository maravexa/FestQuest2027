extends Node

const Descriptor = preload("res://plugin_api/mini_game_ui_descriptor.gd")

var failures := 0


class FixturePlugin extends IMiniGame:
	func get_game_id() -> StringName:
		return &"descriptor_fixture"

	func get_ui_descriptor() -> Dictionary:
		return {
			"display_name": "Descriptor Fixture",
			"icon_hint": "FX",
			"dimension_tag": "2D",
			"sort_order": 999,
			"pause_context_ids": [&"fixture_play"],
		}


func _ready() -> void:
	var descriptors: Array[Dictionary] = PluginLoader.get_ui_descriptors()
	_check(not descriptors.is_empty(), "registered games publish launcher descriptors")
	var prior_sort := -2147483648
	var ids: Dictionary = {}
	for descriptor: Dictionary in descriptors:
		var errors := Descriptor.validate(descriptor.game_id, descriptor)
		_check(errors.is_empty(), "%s descriptor validates: %s" % [descriptor.game_id, errors])
		_check(not ids.has(descriptor.game_id), "%s appears once" % descriptor.game_id)
		ids[descriptor.game_id] = true
		_check(int(descriptor.sort_order) >= prior_sort, "%s follows stable sort order" % descriptor.game_id)
		prior_sort = int(descriptor.sort_order)
		_check(not str(descriptor.display_name).is_empty(), "%s has a display name" % descriptor.game_id)
		_check(not str(descriptor.icon_hint).is_empty(), "%s has an icon hint" % descriptor.game_id)

	var tcg := PluginLoader.get_ui_descriptor(&"icons_and_minions")
	_check(tcg.achievement_game_id == &"icons_tcg", "TCG descriptor bridges achievement identity")
	_check(tcg.settings_game_id == &"tcg", "TCG descriptor bridges settings identity")
	_check(PluginLoader.get_ui_descriptor_for_context(&"tcg_play").game_id == &"icons_and_minions",
		"pause context resolves to its trusted plugin")
	_check(ResourceLoader.exists(str(tcg.help_scene_path)), "declared help capability exists")

	var events := {"registered": false, "removed": false}
	var on_registered := func(id: StringName) -> void:
		if id == &"descriptor_fixture": events.registered = true
	var on_removed := func(id: StringName) -> void:
		if id == &"descriptor_fixture": events.removed = true
	PluginLoader.plugin_registered.connect(on_registered)
	PluginLoader.plugin_unregistered.connect(on_removed)
	var fixture := FixturePlugin.new()
	PluginLoader.add_child(fixture)
	PluginLoader.register(fixture)
	_check(events.registered, "hot registration emits")
	_check(PluginLoader.get_ui_descriptor(&"descriptor_fixture").display_name == "Descriptor Fixture",
		"hot plugin metadata is immediately discoverable")
	_check(PluginLoader.get_ui_descriptor_for_context(&"fixture_play").game_id == &"descriptor_fixture",
		"hot plugin pause capability is discoverable")
	PluginLoader.unregister(&"descriptor_fixture")
	_check(events.removed and PluginLoader.get_plugin(&"descriptor_fixture") == null, "hot removal emits and disappears")
	fixture.queue_free()

	print("MINI GAME UI DESCRIPTORS: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)


func _check(ok: bool, label: String) -> void:
	if ok:
		print("  PASS: ", label)
	else:
		failures += 1
		push_error("  FAIL: " + label)
