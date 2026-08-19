## CompassBar — Skyrim-style horizontal compass strip at top-center of screen.
## Shows cardinal directions and POI markers for guild HQs.
## Visibility driven by MapManager.hud_mode_changed signal.
extends CanvasLayer

const STRIP_WIDTH: float = 400.0
const COMPASS_RANGE_DEG: float = 180.0  # degrees visible at once

const CARDINALS: Array[Dictionary] = [
	{"label": "N", "angle": 0.0, "major": true},
	{"label": "NE", "angle": 45.0, "major": false},
	{"label": "E", "angle": 90.0, "major": true},
	{"label": "SE", "angle": 135.0, "major": false},
	{"label": "S", "angle": 180.0, "major": true},
	{"label": "SW", "angle": 225.0, "major": false},
	{"label": "W", "angle": 270.0, "major": true},
	{"label": "NW", "angle": 315.0, "major": false},
]

var _cardinal_labels: Array[Label] = []
var _poi_labels: Array[Label] = []
var _poi_data: Array[Dictionary] = []  # {label, world_pos, color}


func _ready() -> void:
	visible = false
	_create_cardinals()
	_create_pois()

	var mm_nodes: Array[Node] = get_tree().get_nodes_in_group("map_manager")
	if mm_nodes.size() > 0:
		mm_nodes[0].hud_mode_changed.connect(_on_hud_mode_changed)

	# POI markers are per-map (guild HQs differ by map); rebuild them when the map swaps.
	if MapContext.instance:
		MapContext.instance.map_changed.connect(_on_map_changed)


## A map swap replaced the layout — rebuild the guild-HQ POI markers for the new map.
func _on_map_changed() -> void:
	for label: Label in _poi_labels:
		label.queue_free()
	_poi_labels.clear()
	_poi_data.clear()
	_create_pois()


func _create_cardinals() -> void:
	var container: Control = $CompassContainer/CardinalContainer
	for data: Dictionary in CARDINALS:
		var label: Label = Label.new()
		label.text = data.label
		# Minor cardinals were Color(0, 0.5, 0.5) — under the floor on the translucent strip.
		var col: Color = Color(0, 0.9, 0.9) if data.major else Color(0, 0.62, 0.62)
		UITextStandard.attach(label, UITextStandard.Role.HEADER, {"color": col, "outlined": true})
		container.add_child(label)
		_cardinal_labels.append(label)


func _create_pois() -> void:
	var container: Control = $CompassContainer/POIContainer
	for cell_id: int in ZoneData.cells():
		var cell: Dictionary = ZoneData.cells()[cell_id]
		if cell.guild_hq != null:
			var guild_name: String = ZoneData.GUILD_NAMES[cell.guild_hq]
			var guild_color: Color = ZoneData.GUILD_COLORS[cell.guild_hq]
			var center: Vector3 = ZoneData.get_cell_center(cell_id)
			_poi_data.append({
				"label": guild_name.substr(0, 3).to_upper(),
				"world_pos": center,
				"color": guild_color
			})
			var label: Label = Label.new()
			label.text = guild_name.substr(0, 3).to_upper()
			# Guild colours come from ZoneData content, so they are floor-lifted rather than trusted.
			UITextStandard.attach(label, UITextStandard.Role.HEADER, {"color": guild_color, "outlined": true})
			container.add_child(label)
			_poi_labels.append(label)


func _process(_delta: float) -> void:
	if not visible:
		return

	var player_nodes: Array[Node] = get_tree().get_nodes_in_group("player")
	if player_nodes.is_empty():
		return
	var player: Node3D = player_nodes[0] as Node3D
	var gimbal: Node3D = player.get_node_or_null("CameraGimbal") as Node3D
	if gimbal == null:
		return

	# Camera yaw to compass degrees (0 = north)
	var camera_yaw_deg: float = fmod(rad_to_deg(-gimbal.rotation.y) + 360.0, 360.0)
	var player_pos: Vector3 = player.global_position

	# Update cardinal positions
	for i: int in range(_cardinal_labels.size()):
		var label: Label = _cardinal_labels[i]
		var angle: float = CARDINALS[i].angle
		var rel: float = _angle_diff(angle, camera_yaw_deg)
		var half_range: float = COMPASS_RANGE_DEG / 2.0

		if absf(rel) > half_range:
			label.visible = false
		else:
			label.visible = true
			var x: float = (rel / half_range) * (STRIP_WIDTH / 2.0) + (STRIP_WIDTH / 2.0)
			label.position.x = x - label.size.x / 2.0
			label.position.y = 10

	# Update POI positions
	for i: int in range(_poi_labels.size()):
		var label: Label = _poi_labels[i]
		var poi: Dictionary = _poi_data[i]
		var to_poi: Vector3 = poi.world_pos - player_pos
		var poi_angle: float = fmod(rad_to_deg(atan2(to_poi.x, -to_poi.z)) + 360.0, 360.0)
		var rel: float = _angle_diff(poi_angle, camera_yaw_deg)
		var half_range: float = COMPASS_RANGE_DEG / 2.0

		if absf(rel) > half_range:
			label.visible = false
		else:
			label.visible = true
			var x: float = (rel / half_range) * (STRIP_WIDTH / 2.0) + (STRIP_WIDTH / 2.0)
			label.position.x = x - label.size.x / 2.0
			label.position.y = 22


func _angle_diff(a: float, b: float) -> float:
	return fmod(a - b + 540.0, 360.0) - 180.0


func _on_hud_mode_changed(mode: int) -> void:
	visible = mode >= 1  # visible in COMPASS_ONLY and COMPASS_AND_MINIMAP
