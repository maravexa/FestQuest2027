## Boat — a rideable water-borne mount, the seafaring counterpart of Horse. Its hull is one of the
## three Empire Icon ship GLBs (Light Boat / Transport Ship / War Ship), fitted by ModelMeshBuilder
## and floating at the water line. Walk up from a dock (or swim up) and press the interact key (E) to
## board: the PlayerController takes over in a water-constrained "boat mode" — camera-relative sailing
## across the water surface — and carries the hull under the rider each physics frame. Press E again
## to disembark back into the water, where the swim system takes over.
##
## Unlike the Horse it does not wander: a boat stays where it was moored / last left, floating in
## place. set_ridden_transform locks the hull to the LIVE water surface so it always sits at the
## waterline as it sails (the island sea is flat, but this keeps it correct over any water).
class_name Boat
extends Node3D

## Defaults (a light boat) used when configure() isn't called before the node enters the tree.
const DEFAULT_MODEL: String = "res://empire_icon/assets/Light Boat.glb"
const DEFAULT_LENGTH: float = 6.0

## Human-readable name, shown on the board prompt.
var display_name: String = "Boat"
## Rider's feet height above the water line while aboard (where they sit on the deck). The
## PlayerController seats the rider's body at water + deck_height + its foot offset.
var deck_height: float = 0.8
## How far the hull sits below the water line, so it reads as floating in the water, not on it.
var draft: float = 0.3

var _model_path: String = DEFAULT_MODEL
var _length: float = DEFAULT_LENGTH
## When set, the hull is built from a procedural ShipBlueprint (hull GLB + rigging) via ShipAssembler
## instead of the single-GLB path — set by configure_blueprint().
var _blueprint_id: StringName = &""
var _ridden: bool = false
var _player: Node3D = null
var _prompt: Label3D = null
var _bob_t: float = 0.0
## Walkable deck collision (the player stands on it as a passenger). On the terrain layer when moored
## or boarded-as-passenger; switched OFF while STEERING so the driver (whose body is force-seated at
## the helm) doesn't fight its own deck. Built in _ready.
var _deck_body: StaticBody3D = null

## How far forward (as a fraction of the hull length) the hull is shifted under the driver, so the
## driver's body ends up aft — standing behind the ship's wheel — rather than at the hull centre.
const HELM_FRACTION: float = 0.15


## Picks which ship this boat is. MUST be called before the node enters the tree (its _ready builds
## the configured hull). Safe to skip — the defaults build a light boat.
func configure(model_path: String, length: float, deck_h: float, draft_depth: float, boat_name: String) -> void:
	_model_path = model_path
	_length = length
	deck_height = deck_h
	draft = draft_depth
	display_name = boat_name


## Picks a procedurally-built ship from a ShipBlueprint (hull archetype + rigging). Reads the hull
## archetype's length / deck / draft (multiplied by `scale_mult` for the 5× island ships) so the boat
## floats and seats the rider correctly, and flags _setup_model to assemble the rigged hull. MUST be
## called before the node enters the tree, like configure(). Falls back to a light boat when the
## blueprint / hull can't resolve.
func configure_blueprint(blueprint_id: StringName, scale_mult: float = 1.0) -> void:
	var bp: ShipBlueprint = ShipRegistry.get_blueprint(blueprint_id)
	if bp == null:
		return
	var hull: ShipHull = ShipRegistry.get_hull(bp.hull_id)
	if hull == null:
		return
	_blueprint_id = blueprint_id
	_model_path = hull.model_path
	_length = hull.hull_length * scale_mult
	deck_height = hull.deck_height * scale_mult
	draft = hull.draft * scale_mult
	display_name = bp.display_name if bp.display_name != "" else hull.display_name


func _ready() -> void:
	add_to_group(ProfilerGroups.NPCS)
	add_to_group("boat")
	# Desync the idle bob between moored boats so they don't all rock in lockstep.
	_bob_t = float(get_instance_id() % 1000) * 0.01
	_setup_model()
	_build_deck_collision()
	_build_prompt()
	_build_interaction_area()


## A gentle idle bob/sway while moored so a parked boat reads as floating rather than frozen. While
## ridden the PlayerController drives the transform, so the bob is suppressed.
func _process(delta: float) -> void:
	if _ridden:
		return
	_bob_t += delta
	rotation.x = sin(_bob_t * 1.1) * 0.025
	rotation.z = sin(_bob_t * 0.7 + 1.0) * 0.025


# ── Construction ───────────────────────────────────────────────────────────────────

func _setup_model() -> void:
	# Procedural ship (hull archetype + rigging) when a blueprint was configured; else the single GLB.
	if _blueprint_id != &"":
		var bp: ShipBlueprint = ShipRegistry.get_blueprint(_blueprint_id)
		if bp != null:
			var ship: Node3D = ShipAssembler.assemble(bp, _length)
			if ship != null:
				ship.name = "Hull"
				add_child(ship)
				return
	var hull: Node3D = ModelMeshBuilder.build_fitted(_model_path, 0.0, _length, 1.0)
	if hull == null:
		_build_fallback()
		return
	hull.name = "Hull"
	# The boat node yaws to the sail heading and seats the hull under the rider, so the hull's
	# modelled bow (+Z) already leads that heading with no extra spin. An earlier 180° flip here
	# pointed the bow BACKWARDS while sailing forward, so it has been removed.
	add_child(hull)


## A low-poly fallback hull when the GLB can't load (empire_icon/assets stripped) — a tapered box so
## the boat is still rideable.
func _build_fallback() -> void:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(0.45, 0.32, 0.2)
	mat.roughness = 1.0
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	var hull: MeshInstance3D = MeshInstance3D.new()
	hull.name = "Hull"
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = Vector3(_length * 0.4, _length * 0.18, _length)
	hull.mesh = mesh
	hull.material_override = mat
	hull.position.y = _length * 0.09
	add_child(hull)


func _build_prompt() -> void:
	_prompt = Label3D.new()
	_prompt.name = "PromptLabel"
	_prompt.text = "[E] Board %s" % display_name
	_prompt.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_prompt.font_size = 20
	_prompt.outline_size = 8
	_prompt.modulate = Color(0.6, 0.9, 1.0)
	_prompt.position = Vector3(0.0, deck_height + 1.8, 0.0)
	_prompt.visible = false
	add_child(_prompt)


func _build_interaction_area() -> void:
	var area: Area3D = Area3D.new()
	area.name = "InteractionArea"
	area.collision_layer = 0
	area.collision_mask = 1   # detect the player (CharacterBody3D on layer 1)
	var shape: CollisionShape3D = CollisionShape3D.new()
	var sphere: SphereShape3D = SphereShape3D.new()
	# Generous, so the player can board from the adjacent dock as well as from the water. Scaled with
	# the hull so the 5× ships are still boardable from the (also 5×) pier without overlapping their
	# neighbours' triggers. Centred near the deck so it reaches both the raised pier and the water.
	sphere.radius = maxf(5.0, _length * 0.45)
	shape.shape = sphere
	shape.position = Vector3(0.0, deck_height, 0.0)
	area.add_child(shape)
	add_child(area)
	area.body_entered.connect(_on_body_entered)
	area.body_exited.connect(_on_body_exited)


## A solid, walkable deck box on the terrain collision layer, so the player can stand on the ship as a
## passenger (and board it by stepping on from the dock). It fills the hull's above-water volume — the
## player walks on its TOP, at the deck line. Switched intangible while steering (see _set_deck_solid).
func _build_deck_collision() -> void:
	var body := StaticBody3D.new()
	body.name = "DeckBody"
	body.collision_layer = 1   # terrain layer — the player's body (collision_mask 1) walks on it
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	var deck_top: float = draft + deck_height   # boat-local height of the deck (feet) above the keel origin
	box.size = Vector3(maxf(_length * 0.30, 1.0), maxf(deck_top, 0.6), maxf(_length * 0.85, 1.0))
	shape.shape = box
	shape.position = Vector3(0.0, deck_top * 0.5, 0.0)
	body.add_child(shape)
	add_child(body)
	_deck_body = body


## Solid (player can stand on the deck) when moored or riding as a passenger; intangible while the
## driver steers, since the driver's body is force-seated at the helm and must not collide with it.
func _set_deck_solid(on: bool) -> void:
	if _deck_body != null:
		_deck_body.collision_layer = 1 if on else 0


# ── Proximity / board handshake ──────────────────────────────────────────────────────
#
# Like the Horse, the PlayerController owns the actual board/disembark on the interact key (so one key
# press can't both board and disembark). The boat just registers as the player's nearby mount and
# manages its own prompt.

func _on_body_entered(body: Node3D) -> void:
	if not body.is_in_group("player"):
		return
	_player = body
	if body.has_method("set_nearby_boat"):
		body.set_nearby_boat(self, true)
	if not _ridden:
		_prompt.visible = true


func _on_body_exited(body: Node3D) -> void:
	if not body.is_in_group("player"):
		return
	if body.has_method("set_nearby_boat"):
		body.set_nearby_boat(self, false)
	if body == _player:
		_player = null
	_prompt.visible = false


## Called by the PlayerController when the player boards.
func on_mounted(rider: Node3D) -> void:
	_ridden = true
	_player = rider
	_prompt.visible = false
	# Level the bob so the deck is flat while sailing.
	rotation.x = 0.0
	rotation.z = 0.0
	# The driver's body is force-seated at the helm each frame, so the deck must not collide with it.
	_set_deck_solid(false)


## Called by the PlayerController when the rider disembarks. Re-solidifies the deck so the player, left
## standing at the helm, stands on it as a passenger (the ship floats in place until re-boarded).
func on_dismounted() -> void:
	_ridden = false
	_set_deck_solid(true)
	if _player != null and is_instance_valid(_player):
		_prompt.visible = true


## Seats the hull at the rider's position, locked to the LIVE water surface (so it floats at the
## waterline as it sails), facing the rider's heading. The hull is shifted FORWARD by HELM_FRACTION of
## its length so the rider's body ends up aft — standing behind the wheel. Called each frame while ridden.
func set_ridden_transform(pos: Vector3, yaw: float) -> void:
	var surf: float = WaterSurface.level_at(pos.x, pos.z)
	var y: float = (surf - draft) if WaterSurface.has_water(surf) else pos.y
	var forward: Vector3 = Vector3(sin(yaw), 0.0, cos(yaw))   # the hull's modelled bow (+Z) under this yaw
	global_position = Vector3(pos.x, y, pos.z) + forward * (_length * HELM_FRACTION)
	rotation.y = yaw
