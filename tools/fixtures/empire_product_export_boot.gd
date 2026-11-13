extends Node
## Diagnostic export only. Keep the probe alive while real launcher routes replace current_scene.
const Probe = preload("res://tools/fixtures/empire_product_export_probe.gd")

func _ready() -> void:
	var probe := Probe.new()
	probe.name = "EmpireProductExportProbe"
	get_tree().root.add_child.call_deferred(probe)
