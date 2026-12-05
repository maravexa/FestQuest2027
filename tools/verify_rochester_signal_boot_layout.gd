## Compares legacy live signal paint/phase plans with the worker-ready inputs.
extends Node

const BootData := preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Network := preload("res://ff27/scripts/roads/rochester_signal_network.gd")
const Map := preload("res://ff27/scripts/rochester/rochester_map.gd")

func _ready() -> void:
	var root:=OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root+"/"):
		get_tree().quit(2)
		return
	var data:=BootData.new()
	data.prepare(true,null,VideoSettings.terrain_density(),Map.LANDMARKS)
	if not data.error.is_empty():
		get_tree().quit(1)
		return
	var live_sections:=func(row:Array,cut:Dictionary)->Array: return data._sample_sections(row,cut,true)
	var legacy:=Network.new()
	add_child(legacy)
	await legacy.configure(data.junctions,data._deck_height,live_sections,Callable(),{}, {},data.bicycle)
	var packed:=Network.new()
	add_child(packed)
	await packed.configure(data.junctions,data._deck_height,live_sections,Callable(),{}, {},data.bicycle,data.signal_layouts)
	var bad_source:=Network.prepare_layouts(data.junctions,live_sections,"invalid")
	var exact:bool=var_to_bytes(_snapshot(legacy))==var_to_bytes(_snapshot(packed))
	print("FQ_SIGNALS_BOOT parity=",exact," active_sites=",packed.sites.size()," bad source rejected=",bad_source.is_empty())
	get_tree().quit(0 if exact and packed.sites.size()>=25 and bad_source.is_empty() else 1)

func _snapshot(net:Node) -> Dictionary:
	var clean:Dictionary={}
	for key:String in net.sites:
		var site:Dictionary=net.sites[key].duplicate()
		site.erase("deck_at")
		site.approaches=net._routing_controls[key].control.approaches
		clean[key]=site
	return clean
