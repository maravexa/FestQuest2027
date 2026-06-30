class_name WorldDroppedItem
extends Interactable

## A weapon the player has dropped into the world (the drop action). Holds the item's INVENTORY id — for a
## ranged weapon that is its per-INSTANCE id, so the loaded ammo (held in RangedStateStore, keyed by that id
## and left untouched on drop) survives the drop→pickup round-trip AND across save/load (FF27SaveManager
## saves + respawns these). Press E to pick it back up.
##
## Spawned entirely in code (not from a .tscn), so it constructs the Interactable base's expected
## InteractionArea + PromptLabel children itself (mirrors nut_pickup.tscn: body collision off, the area
## masks the player on layer 1).

const PICKUP_RADIUS: float = 1.6

var item_id: String = ""


func _init() -> void:
	collision_layer = 0
	collision_mask = 0
	var area: Area3D = Area3D.new()
	area.name = "InteractionArea"
	area.collision_layer = 0
	area.collision_mask = 1   # detect the player body (layer 1), like nut_pickup.tscn
	var ashape: CollisionShape3D = CollisionShape3D.new()
	var sph: SphereShape3D = SphereShape3D.new()
	sph.radius = PICKUP_RADIUS
	ashape.shape = sph
	area.add_child(ashape)
	add_child(area)
	var label: Label3D = Label3D.new()
	label.name = "PromptLabel"
	label.position = Vector3(0.0, 0.9, 0.0)
	label.font_size = 24
	label.modulate = Color(1.0, 0.85, 0.3)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(label)


## Sets which inventory item this drop grants on pickup. Call right after instancing (before add_child).
func setup(p_item_id: String) -> void:
	item_id = p_item_id


func _ready() -> void:
	super._ready()
	add_to_group("saveable_dropped_item")
	prompt_text = "[E] Pick up %s" % _item_name()
	_build_visual()


func _on_interact() -> void:
	# Re-add the item; for a ranged instance this restores it with its RangedStateStore load intact (the
	# side-table entry, keyed by the instance id, was never touched on drop).
	InventoryManager.add_item(item_id, 1)
	interaction_started.emit(self)
	_complete_interaction()
	queue_free()


## Save hook (FF27SaveManager): the data needed to respawn this dropped item after load.
func get_drop_data() -> Dictionary:
	return {"item_id": item_id, "pos": [global_position.x, global_position.y, global_position.z]}


func _item_name() -> String:
	var item: Dictionary = ItemDatabase.get_item(item_id)
	return str(item.get("name", item_id))


## A small placeholder crate marks the drop (real dropped-weapon art is out of scope, §10).
func _build_visual() -> void:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3(0.4, 0.25, 0.4)
	mi.mesh = box
	mi.position = Vector3(0.0, 0.12, 0.0)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(0.45, 0.32, 0.2)
	mat.roughness = 1.0
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
