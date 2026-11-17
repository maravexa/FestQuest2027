extends Node
var failures := 0
func _ready() -> void:
	for path: String in ["res://icons_tcg/ui/card_browser.tscn", "res://icons_tcg/ui/hand_card.tscn", "res://icons_tcg/ui/element_pip.tscn"]:
		var scene: PackedScene = load(path)
		var state := scene.get_state()
		var instance: Node = scene.instantiate()
		var script: Script = instance.get_script()
		var view: Node = script.call("create_view")
		check(state.get_node_count() == 1 and view.get_script() == instance.get_script() and view.name == instance.name, "leaf root type/script/name parity: " + path)
		for index in state.get_node_property_count(0):
			var key := state.get_node_property_name(0, index)
			check(view.get(key) == instance.get(key), "authored default parity: " + path + ":" + str(key))
		instance.free()
		view.free()
	print("LEAF VIEWS: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1
