class_name NPCInteractable
extends Interactable

## NPC that the player can talk to. Shows cycling bark text on interaction.

@export var npc_id: String = ""
@export var npc_name: String = ""
@export var guild: ZoneData.Guild = ZoneData.Guild.SHADOW_LEGION
@export var barks: PackedStringArray = []
@export var dialogue_tree_id: String = ""  # future hook

var _bark_index: int = 0
var _bark_display_tween: Tween

@onready var bark_label: Label3D = $BarkLabel
@onready var name_label: Label3D = $NameLabel
@onready var guild_indicator: MeshInstance3D = $GuildIndicator
@onready var mesh_root: Node3D = $MeshRoot


func _ready() -> void:
	super._ready()
	add_to_group("saveable_npc")
	display_name = npc_name
	prompt_text = "[E] Talk to " + npc_name
	name_label.text = npc_name
	name_label.visible = false
	bark_label.visible = false
	_setup_guild_appearance()


func get_save_id() -> String:
	return npc_id


func _on_body_entered(body: Node3D) -> void:
	super._on_body_entered(body)
	if body is CharacterBody3D:
		name_label.visible = true


func _on_body_exited(body: Node3D) -> void:
	super._on_body_exited(body)
	if body is CharacterBody3D:
		name_label.visible = false


func _on_interact() -> void:
	super._on_interact()
	if barks.is_empty():
		return

	var bark: String = barks[_bark_index]
	_show_bark(bark)

	_bark_index = (_bark_index + 1) % barks.size()


func _show_bark(text: String) -> void:
	if _bark_display_tween and _bark_display_tween.is_running():
		_bark_display_tween.kill()

	bark_label.text = text
	bark_label.visible = true
	bark_label.modulate.a = 1.0

	_bark_display_tween = create_tween()
	_bark_display_tween.tween_interval(3.0)
	_bark_display_tween.tween_property(bark_label, "modulate:a", 0.0, 1.0)
	_bark_display_tween.tween_callback(func() -> void: bark_label.visible = false)


func _setup_guild_appearance() -> void:
	var guild_color: Color = ZoneData.GUILD_COLORS.get(guild, Color.WHITE)

	# Tint body mesh
	var body_mesh: MeshInstance3D = mesh_root.get_node_or_null("Body")
	if body_mesh:
		var toon_shader: Shader = preload("res://ff27/shaders/toon.gdshader")
		var body_color: Color = guild_color.lerp(Color(0.5, 0.5, 0.5), 0.4)
		if guild == ZoneData.Guild.SHADOW_LEGION:
			body_color = Color(0.12, 0.12, 0.12)
		var mat: ShaderMaterial = ShaderMaterial.new()
		mat.shader = toon_shader
		mat.set_shader_parameter("albedo_color", body_color)
		mat.set_shader_parameter("shadow_threshold", 0.4)
		mat.set_shader_parameter("shadow_softness", 0.02)
		mat.set_shader_parameter("shadow_color", Color(0.6, 0.5, 0.7, 1.0))
		mat.set_shader_parameter("rim_power", 3.0)
		mat.set_shader_parameter("rim_intensity", 0.3)
		mat.set_shader_parameter("rim_color", Color(1.0, 1.0, 1.0, 1.0))
		mat.set_shader_parameter("use_vertex_color", false)
		body_mesh.material_override = mat

		# Apply same material to head and arms
		for child_name: String in ["Head", "NoseIndicator", "LeftArm", "RightArm"]:
			var child: MeshInstance3D = mesh_root.get_node_or_null(child_name)
			if child:
				child.material_override = mat

	# Set emissive guild color on GuildIndicator
	if guild_indicator:
		var emissive_shader: Shader = preload("res://ff27/shaders/emissive.gdshader")
		var emat: ShaderMaterial = ShaderMaterial.new()
		emat.shader = emissive_shader
		emat.set_shader_parameter("emission_color", guild_color)
		emat.set_shader_parameter("emission_energy", 2.5)
		emat.set_shader_parameter("pulse_speed", 0.5)
		emat.set_shader_parameter("pulse_min", 0.7)
		guild_indicator.material_override = emat
