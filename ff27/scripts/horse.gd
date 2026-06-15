## Horse — a simple rideable mount. The body is a horizontal capsule on four cylinder legs (a
## deliberately primitive first pass), built in code like the player's humanoid mesh.
##
## Riderless, it wanders nearby flat ground via a WanderMover (same as NPCs). Walk up and press the
## interact key (E) to mount: the PlayerController takes over, riding on the horse's back at 2× the
## player's normal move speed (3× while sprinting). The horse follows the rider each physics frame;
## pressing E again dismounts.
##
## Mounting reparents the horse out of its streaming chunk onto the persistent shell, so riding it
## out of the chunk it spawned in doesn't free it mid-gallop. Tagged with the NPCs profiler group so
## the Performance panel attributes its cost; distance-culled + object-shadowed by its spawner.
class_name Horse
extends Node3D

## Where the rider sits, in local units (top of the back). The PlayerController lifts its model to
## roughly this height while mounted.
const BACK_HEIGHT: float = 1.45

## Gait speeds (world units/sec) the shared HumanoidAnimator is tuned to: a riderless stroll
## (move_speed 2.0) reads as Walk, a ridden canter/gallop (≈2–3× the player's 5.0) reads as Gallop.
const WALK_NOMINAL: float = 2.5
const GALLOP_NOMINAL: float = 12.0

var _mounted: bool = false
var _player: Node3D = null              # the player while in range / riding
var _wander: WanderMover = null
var _prompt: Label3D = null
## Animator driving the GLB rig's Idle / Walk / Gallop (null when the primitive fallback is used —
## it has no baked clips). Fed the horse's measured planar speed each physics frame.
var _animator: HumanoidAnimator = null
var _last_pos: Vector3 = Vector3.ZERO
var _has_last: bool = false


func _ready() -> void:
	add_to_group(ProfilerGroups.NPCS)
	add_to_group("horse")
	_setup_model()
	_build_prompt()
	_build_interaction_area()
	# Riderless wandering — a touch faster and roaming a bit wider than a strolling villager.
	_wander = WanderMover.new()
	_wander.move_speed = 2.0
	_wander.home_radius = 26.0
	_wander.step_max = 14.0
	add_child(_wander)


## Drives the GLB rig from the horse's ACTUAL planar speed (its world-position delta), so it walks
## while wandering and gallops while being ridden at speed, regardless of which system moves it.
## No-op on the primitive fallback (no animator).
func _physics_process(delta: float) -> void:
	if _animator == null or delta <= 0.0:
		return
	var p: Vector3 = global_position
	var speed: float = 0.0
	if _has_last:
		speed = Vector2(p.x - _last_pos.x, p.z - _last_pos.z).length() / delta
	_last_pos = p
	_has_last = true
	_animator.tick(speed, true, 0.0, delta)


# ── Construction ───────────────────────────────────────────────────────────────

## Resolves the horse's visual: the GLB "Model" dressed on by ModelMeshBuilder (HorseWhite or
## HorseBrown, chosen by the spawner / dev-menu entry), animated via the shared quadruped gait. Falls
## back to the primitive capsule body when no GLB was dressed, which has no AnimationPlayer and so
## stays unanimated — the same GLB-or-placeholder philosophy as the player avatar and props.
func _setup_model() -> void:
	var model: Node3D = get_node_or_null("Model") as Node3D
	if model == null:
		_build_model()
		return
	_animator = Creature.attach_gait(model, WALK_NOMINAL, GALLOP_NOMINAL)


func _build_model() -> void:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(0.45, 0.30, 0.20)
	mat.roughness = 1.0
	var mane_mat: StandardMaterial3D = StandardMaterial3D.new()
	mane_mat.albedo_color = Color(0.22, 0.15, 0.10)
	mane_mat.roughness = 1.0

	# Body — a capsule lying along Z (rotated 90° about X from its default Y axis).
	var body: MeshInstance3D = MeshInstance3D.new()
	body.name = "Body"
	var body_mesh: CapsuleMesh = CapsuleMesh.new()
	body_mesh.radius = 0.5
	body_mesh.height = 2.2
	body_mesh.radial_segments = 10
	body_mesh.rings = 4
	body.mesh = body_mesh
	body.material_override = mat
	body.rotation.x = deg_to_rad(90.0)
	body.position = Vector3(0.0, 1.0, 0.0)
	add_child(body)

	# Head + neck — a smaller capsule angled up at the front (front = -Z).
	var head: MeshInstance3D = MeshInstance3D.new()
	head.name = "Head"
	var head_mesh: CapsuleMesh = CapsuleMesh.new()
	head_mesh.radius = 0.22
	head_mesh.height = 1.0
	head_mesh.radial_segments = 8
	head_mesh.rings = 4
	head.mesh = head_mesh
	head.material_override = mat
	head.rotation.x = deg_to_rad(35.0)
	head.position = Vector3(0.0, 1.5, -1.15)
	add_child(head)

	# Four legs — cylinders at the body corners.
	var leg_mesh: CylinderMesh = CylinderMesh.new()
	leg_mesh.top_radius = 0.11
	leg_mesh.bottom_radius = 0.11
	leg_mesh.height = 1.0
	leg_mesh.radial_segments = 8
	var leg_offsets: Array[Vector3] = [
		Vector3(0.3, 0.5, -0.8), Vector3(-0.3, 0.5, -0.8),
		Vector3(0.3, 0.5, 0.8), Vector3(-0.3, 0.5, 0.8),
	]
	for i in range(leg_offsets.size()):
		var leg: MeshInstance3D = MeshInstance3D.new()
		leg.name = "Leg%d" % i
		leg.mesh = leg_mesh
		leg.material_override = mat
		leg.position = leg_offsets[i]
		add_child(leg)

	# Tail stub at the back (back = +Z).
	var tail: MeshInstance3D = MeshInstance3D.new()
	tail.name = "Tail"
	var tail_mesh: CapsuleMesh = CapsuleMesh.new()
	tail_mesh.radius = 0.08
	tail_mesh.height = 0.7
	tail_mesh.radial_segments = 6
	tail_mesh.rings = 3
	tail.mesh = tail_mesh
	tail.material_override = mane_mat
	tail.rotation.x = deg_to_rad(40.0)
	tail.position = Vector3(0.0, 1.0, 1.15)
	add_child(tail)


func _build_prompt() -> void:
	_prompt = Label3D.new()
	_prompt.name = "PromptLabel"
	_prompt.text = "[E] Mount"
	_prompt.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_prompt.font_size = 20
	_prompt.outline_size = 8
	_prompt.modulate = Color(1.0, 0.9, 0.4)
	_prompt.position = Vector3(0.0, 2.2, 0.0)
	_prompt.visible = false
	add_child(_prompt)


func _build_interaction_area() -> void:
	var area: Area3D = Area3D.new()
	area.name = "InteractionArea"
	area.collision_layer = 0
	area.collision_mask = 1   # detect the player (CharacterBody3D on layer 1)
	var shape: CollisionShape3D = CollisionShape3D.new()
	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = 2.8
	shape.shape = sphere
	shape.position = Vector3(0.0, 1.0, 0.0)
	area.add_child(shape)
	add_child(area)
	area.body_entered.connect(_on_body_entered)
	area.body_exited.connect(_on_body_exited)


# ── Proximity / mount handshake ──────────────────────────────────────────────────
#
# The PlayerController owns the actual mount/dismount on the interact key (so a single key press
# can't both mount and dismount). The horse just registers itself as the player's nearby mount and
# manages its own prompt.

func _on_body_entered(body: Node3D) -> void:
	if not body.is_in_group("player"):
		return
	_player = body
	if body.has_method("set_nearby_horse"):
		body.set_nearby_horse(self, true)
	if not _mounted:
		_prompt.visible = true


func _on_body_exited(body: Node3D) -> void:
	if not body.is_in_group("player"):
		return
	if body.has_method("set_nearby_horse"):
		body.set_nearby_horse(self, false)
	if body == _player:
		_player = null
	_prompt.visible = false


## Called by the PlayerController when the player mounts this horse: stops wandering, hides the
## prompt, and reparents onto the persistent shell so streaming-chunk unloads can't free it while
## it's being ridden away.
func on_mounted(rider: Node3D) -> void:
	_mounted = true
	_player = rider
	_prompt.visible = false
	if _wander != null:
		_wander.set_active(false)
	_reparent_to(rider.get_parent())


## Called by the PlayerController when the rider dismounts: resumes wandering from the new spot, and
## re-shows the prompt if the player is still standing next to it.
func on_dismounted() -> void:
	_mounted = false
	if _wander != null:
		_wander.set_active(true)
	if _player != null and is_instance_valid(_player):
		_prompt.visible = true


## Seats the (ridden) horse on the ground under the rider, facing the rider's heading. Called each
## physics frame by the PlayerController while mounted.
##
## The GLB rig is dressed with a 180° model_yaw (see SceneAssetRegistry) so its head leads the node's
## +Z — the direction WanderMover steers it while riderless. That same +Z lead means a ridden horse
## faces the rider's heading directly (no extra half-turn), which is the SAME world orientation the
## old primitive (head toward -Z, turned 180°) produced — so riding is unchanged. NOTE: this pairs
## with model_yaw=180; if the animal rig turns out to face +Z in-editor, flip BOTH (model_yaw→0 here
## restore `+ PI`).
func set_ridden_transform(ground_pos: Vector3, yaw: float) -> void:
	global_position = ground_pos
	rotation.y = yaw


## Reparents to `new_parent`, preserving the world transform. No-op when already there or invalid.
func _reparent_to(new_parent: Node) -> void:
	if new_parent == null or not is_instance_valid(new_parent) or get_parent() == new_parent:
		return
	var gt: Transform3D = global_transform
	get_parent().remove_child(self)
	new_parent.add_child(self)
	global_transform = gt
