## Optional 3D presentation adapter. Does not modify tactical fog knowledge.
class_name MiniGameRendererSettings
extends Node

var _world: Node
var _viewport: Viewport
var _game: StringName


static func attach(world: Node, viewport: Viewport, game: StringName) -> Node:
	var adapter := MiniGameRendererSettings.new()
	adapter._world = world
	adapter._viewport = viewport
	adapter._game = game
	world.add_child(adapter)
	adapter.apply()
	return adapter

func _ready() -> void:
	MiniGameSettings.video_changed.connect(_changed)
	get_tree().node_added.connect(_node_added)

func _changed(game: StringName, _key: StringName) -> void:
	if game == _game: apply()

func apply() -> void:
	var aa: int = MiniGameSettings.video_index(_game, &"antialiasing")
	_viewport.msaa_3d = Viewport.MSAA_2X if aa == 2 else (Viewport.MSAA_4X if aa == 3 else Viewport.MSAA_DISABLED)
	# Compatibility has no FXAA support; MSAA 2x is its functional fallback.
	if aa == 1 and RenderingServer.get_current_rendering_method() == "gl_compatibility":
		_viewport.msaa_3d = Viewport.MSAA_2X
		_viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	else:
		_viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if aa == 1 else Viewport.SCREEN_SPACE_AA_DISABLED
	_apply_nodes(_world)

func _apply_nodes(node: Node) -> void:
	var quality: int = MiniGameSettings.video_index(_game, &"shadow_quality")
	if node is Light3D:
		node.shadow_enabled = quality > 0
		if node is DirectionalLight3D:
			node.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL if quality == 1 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	if node is GeometryInstance3D:
		if not node.has_meta(&"renderer_default_shadow"): node.set_meta(&"renderer_default_shadow", node.cast_shadow)
		node.cast_shadow = node.get_meta(&"renderer_default_shadow") if MiniGameSettings.video_enabled(_game, &"object_shadows") else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if node is WorldEnvironment and node.environment != null:
		node.environment.fog_enabled = MiniGameSettings.video_enabled(_game, &"fog")
		node.environment.glow_enabled = RenderingServer.get_current_rendering_method() != "gl_compatibility" and MiniGameSettings.video_enabled(_game, &"glow")
	for child: Node in node.get_children():
		if child != self: _apply_nodes(child)


func _node_added(node: Node) -> void:
	if node != self and is_instance_valid(_world) and _world.is_ancestor_of(node):
		_apply_nodes(node)
