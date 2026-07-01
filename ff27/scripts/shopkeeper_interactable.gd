class_name ShopkeeperInteractable
extends NPCInteractable

## A shopkeeper NPC. For now, pressing E shows barks like a normal NPC.
## Trading UI integration comes in a later pass.

@export var shop_id: String = ""

var _shop_data: Dictionary = {}
var _interact_count: int = 0


func _ready() -> void:
	super._ready()
	_shop_data = ShopData.get_shop(shop_id)
	if not _shop_data.is_empty():
		display_name = _shop_data.name
		prompt_text = "[E] Trade with " + _shop_data.name
	_add_shop_counter()


func _on_interact() -> void:
	if _interact_count == 0 and not _shop_data.get("greeting", "").is_empty():
		_show_bark(_shop_data.greeting)
	else:
		if not barks.is_empty():
			var bark: String = barks[_bark_index]
			_show_bark(bark)
			_bark_index = (_bark_index + 1) % barks.size()
	_interact_count += 1

	# Open trade after a short delay so the bark is visible first
	var tween: Tween = create_tween()
	tween.tween_interval(0.8)
	tween.tween_callback(_open_trade)


func _open_trade() -> void:
	var shop_items: Array = ShopData.get_shop_items_for_display(shop_id)
	InventoryManager.open_trade_requested.emit(shop_id, _shop_data.name, shop_items)


func _add_shop_counter() -> void:
	var counter: MeshInstance3D = MeshInstance3D.new()
	var counter_mesh: BoxMesh = BoxMesh.new()
	counter_mesh.size = Vector3(1.2, 0.8, 0.5)
	counter.mesh = counter_mesh
	counter.position = Vector3(0, 0.4, 0.8)

	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = load("res://ff27/shaders/toon.gdshader")
	mat.set_shader_parameter("albedo_color", Color(0.45, 0.35, 0.25))
	mat.set_shader_parameter("shadow_threshold", 0.4)
	mat.set_shader_parameter("shadow_softness", 0.02)
	mat.set_shader_parameter("shadow_color", Color(0.6, 0.5, 0.7, 1.0))
	mat.set_shader_parameter("rim_power", 3.0)
	mat.set_shader_parameter("rim_intensity", 0.3)
	mat.set_shader_parameter("rim_color", Color(1.0, 1.0, 1.0, 1.0))
	mat.set_shader_parameter("use_vertex_color", false)
	counter.material_override = mat

	var counter_parent: Node3D = get_node_or_null("MeshRoot")
	if counter_parent:
		counter_parent.add_child(counter)
