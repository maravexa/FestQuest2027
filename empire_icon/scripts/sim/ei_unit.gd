## EIUnit — a single RTS unit (villager / fighter / hero) in the 3D world.
##
## Derives all of its combat profile from the card's CardDefinition / CardAbility (exactly like
## IconsTD's tower translation): HP, attack, attack range (from attack_type), and move speed (from
## card.speed). Its visual is a UnitModelFactory primitive painted with the faction fill + rarity
## edge. Drives a small steering-based state machine in _physics_process; pathfinding is simple
## direct steering (no baked NavMesh — the editor isn't available to bake one).
##
## The unit talks to its match through a `world` reference (the EIWorld node), which provides
## height sampling, camp lookup, target acquisition, and the economy. EIUnit never reaches into
## core autoloads directly.
class_name EIUnit
extends Node3D

enum Role { VILLAGER, FIGHTER, HERO }
enum State { IDLE, MOVE, GATHER, RETURN, ATTACK, DEAD, GARRISON, BUILD }

const SELECT_RING_RADIUS: float = 0.7
const AGGRO_RADIUS: float = 9.0
const ARRIVE_EPS: float = 0.35
const ATTACK_BASE_COOLDOWN: float = 1.2
const DEATH_LINGER: float = 1.6           # seconds a humanoid unit lingers to play its death clip

# --- identity / stats ---
var definition: CardDefinition = null
var faction: int = 0
var is_player: bool = false
var role: int = Role.FIGHTER
var max_hp: int = 10
var current_hp: int = 10
var attack_damage: int = 1
var attack_range: float = EILibrary.RANGE_MELEE
var move_speed: float = EILibrary.MOVE_SPEED_BASE
var pop_cost: int = 1

# --- runtime ---
var world = null  # EIWorld (untyped to avoid a cyclic class_name dependency)
var state: int = State.IDLE
var move_target: Vector3 = Vector3.ZERO
var gather_node = null      # EIResourceNode
var carry_res: int = -1
var carry_amount: float = 0.0
var combat_target = null    # EIUnit or EIBuilding
## Friendly building this unit is walking into to garrison (only garrisons once it's inside).
var garrison_target = null  # EIBuilding
## Friendly under-construction building this unit is helping build.
var build_target = null     # EIBuilding
var _attack_cd: float = 0.0
var selected: bool = false
## True while garrisoned inside an outpost/farm: hidden, frozen, and invulnerable until released.
var garrisoned: bool = false
var garrison_building = null  # EIBuilding currently garrisoning this unit

var _model: Node3D = null
var _animator: HumanoidAnimator = null      # non-null only when _model is a humanoid rig with clips
var _anim_prev_pos: Vector3 = Vector3.ZERO  # last position, to derive locomotion speed for the animator
var _select_ring: MeshInstance3D = null


# ---------------------------------------------------------------------------
# Construction
# ---------------------------------------------------------------------------

## Configure from a card. role_override picks villager/fighter/hero visuals + behavior.
func setup(card: CardDefinition, faction_id: int, player_owned: bool, world_ref) -> void:
	definition = card
	faction = faction_id
	is_player = player_owned
	world = world_ref
	role = _role_for_rarity(card.rarity if card != null else Constants.Rarity.ODD)
	pop_cost = EILibrary.pop_cost_for(card.rarity if card != null else Constants.Rarity.ODD)

	max_hp = maxi(card.hp, 1) if card != null else 10
	# Heroes/fighters scale HP up so an RTS engagement isn't over in one hit.
	max_hp = int(round(max_hp * (3.0 if role == Role.HERO else 2.0)))
	current_hp = max_hp

	var atk_dmg: int = card.attack if card != null else 1
	var atk_type: int = Constants.AttackType.MELEE
	if card != null and card.attack_ability != null:
		atk_dmg += card.attack_ability.damage_modifier
		atk_type = card.attack_ability.attack_type
	attack_damage = maxi(atk_dmg, 1)
	attack_range = EILibrary.range_for_attack_type(atk_type)

	var spd: int = card.speed if card != null else 1
	move_speed = EILibrary.MOVE_SPEED_BASE + float(maxi(spd, 1)) * EILibrary.MOVE_SPEED_PER_SPEED

	_build_visual()


func _build_visual() -> void:
	var shape: int = UnitModelFactory.Shape.CYLINDER
	match role:
		Role.FIGHTER:
			shape = UnitModelFactory.Shape.BOX
		Role.HERO:
			shape = UnitModelFactory.Shape.CAPSULE
	_model = UnitModelFactory.build(definition, shape)
	add_child(_model)
	# If the card supplies a real humanoid model (CardDefinition.model_scene), drive its baked clips
	# with the shared HumanoidAnimator. Primitive models have no AnimationPlayer, so attach() returns
	# null and every animator hook below is skipped — the current primitive units are unaffected.
	_animator = HumanoidAnimator.attach(_model)
	_anim_prev_pos = global_position
	_select_ring = _make_select_ring()
	add_child(_select_ring)
	_select_ring.visible = false


func _make_select_ring() -> MeshInstance3D:
	var torus := TorusMesh.new()
	torus.inner_radius = SELECT_RING_RADIUS
	torus.outer_radius = SELECT_RING_RADIUS + 0.12
	torus.rings = 12
	torus.ring_segments = 6
	var mi := MeshInstance3D.new()
	mi.mesh = torus
	mi.position = Vector3(0.0, 0.05, 0.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.2, 1.0, 0.3) if is_player else Color(1.0, 0.3, 0.2)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = mat
	return mi


func _role_for_rarity(rarity: int) -> int:
	match rarity:
		Constants.Rarity.COMMON:
			return Role.VILLAGER
		Constants.Rarity.ODD:
			return Role.FIGHTER
		_:
			return Role.HERO


# ---------------------------------------------------------------------------
# Commands (issued by the player / AI)
# ---------------------------------------------------------------------------

func command_move(pos: Vector3) -> void:
	_clear_tasks()
	move_target = pos
	state = State.MOVE


func command_gather(node) -> void:
	if role != Role.VILLAGER or node == null:
		command_move(node.global_position if node != null else global_position)
		return
	_clear_tasks()
	gather_node = node
	state = State.GATHER


func command_attack(target) -> void:
	_clear_tasks()
	combat_target = target
	state = State.ATTACK


## Walk to a friendly garrison building and enter it once INSIDE (no teleporting from afar).
func command_garrison(building) -> void:
	if building == null or not is_instance_valid(building):
		return
	_clear_tasks()
	garrison_target = building
	state = State.GARRISON


## Walk to a friendly under-construction building and help build it (any role can build).
func command_build(building) -> void:
	if building == null or not is_instance_valid(building):
		return
	_clear_tasks()
	build_target = building
	state = State.BUILD


## Drop every pending task target (called when a fresh command is issued).
func _clear_tasks() -> void:
	combat_target = null
	gather_node = null
	garrison_target = null
	build_target = null


func set_selected(v: bool) -> void:
	selected = v
	if _select_ring != null:
		_select_ring.visible = v and not garrisoned


func is_alive() -> bool:
	return state != State.DEAD and current_hp > 0


## Can this unit be targeted by attacks / commands? (Garrisoned units are safe inside a building.)
func is_targetable() -> bool:
	return is_alive() and not garrisoned


## Can the player click/box-select this unit? (Hidden + garrisoned units are not selectable.)
func is_selectable() -> bool:
	return is_alive() and not garrisoned and visible


func take_hit(dmg: int, _attacker = null) -> void:
	if not is_alive() or garrisoned:
		return
	current_hp -= maxi(dmg, 0)
	if current_hp <= 0:
		_die()


# ---------------------------------------------------------------------------
# Garrison (outposts garrison fighters, farms garrison villagers)
# ---------------------------------------------------------------------------

## Enter a building's garrison: hide, freeze, and become invulnerable until released.
func enter_garrison(building) -> void:
	garrisoned = true
	garrison_building = building
	combat_target = null
	gather_node = null
	state = State.IDLE
	set_selected(false)
	visible = false


## Leave a garrison (the building was destroyed): reappear at pos and idle.
func leave_garrison(pos: Vector3) -> void:
	garrisoned = false
	garrison_building = null
	visible = true
	if world != null and world.has_method("get_height_at"):
		global_position = Vector3(pos.x, world.get_height_at(pos.x, pos.z), pos.z)
	else:
		global_position = pos
	state = State.IDLE


# ---------------------------------------------------------------------------
# Hover-panel info
# ---------------------------------------------------------------------------

## Short name shown in the hover panel (villagers read "Villager"; fighters/heroes show their card).
func display_name() -> String:
	match role:
		Role.VILLAGER:
			return "Villager"
		Role.FIGHTER:
			return definition.card_name if definition != null else "Fighter"
		_:
			return definition.card_name if definition != null else "Hero"


## What the unit is currently doing, e.g. "Harvesting Wood" / "Idle" / "Attacking" / "Garrisoned".
func activity_text() -> String:
	if garrisoned:
		return "Garrisoned"
	match state:
		State.MOVE:
			return "Moving"
		State.GATHER:
			return "Harvesting %s" % _gather_res_name()
		State.RETURN:
			return "Returning %s" % _gather_res_name()
		State.ATTACK:
			return "Attacking"
		State.GARRISON:
			return "Garrisoning"
		State.BUILD:
			return "Building"
		_:
			return "Idle"


## "Carrying 10 Wood" while a villager is hauling resources, else "".
func carry_text() -> String:
	if carry_res >= 0 and carry_amount > 0.0:
		return "Carrying %d %s" % [int(round(carry_amount)), EILibrary.RESOURCE_NAMES.get(carry_res, "")]
	return ""


func _gather_res_name() -> String:
	if gather_node != null and is_instance_valid(gather_node):
		return String(EILibrary.RESOURCE_NAMES.get(gather_node.resource_type, "resources"))
	if carry_res >= 0:
		return String(EILibrary.RESOURCE_NAMES.get(carry_res, "resources"))
	return "resources"


func _die() -> void:
	state = State.DEAD
	if world != null and world.has_method("report_unit_died"):
		world.report_unit_died(self)
	# A humanoid unit plays its death clip and lingers briefly before removal; primitives (or rigs
	# without a death clip) are removed at once as before. is_alive() already returns false here, so
	# nothing targets the lingering body.
	if _animator != null and _animator.has_state(HumanoidClipMap.DEATH):
		_animator.set_dead(true)
		var timer: SceneTreeTimer = get_tree().create_timer(DEATH_LINGER)
		timer.timeout.connect(queue_free)
	else:
		queue_free()


# ---------------------------------------------------------------------------
# Tick
# ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if state == State.DEAD or garrisoned:
		return
	if _attack_cd > 0.0:
		_attack_cd -= delta

	match state:
		State.IDLE:
			_tick_idle()
		State.MOVE:
			if _move_toward(move_target, delta):
				state = State.IDLE
		State.GATHER:
			_tick_gather(delta)
		State.RETURN:
			_tick_return(delta)
		State.ATTACK:
			_tick_attack(delta)
		State.GARRISON:
			_tick_garrison_move(delta)
		State.BUILD:
			_tick_build(delta)

	_stick_to_ground()

	# Drive the humanoid animator (when this unit uses a real model). Speed is derived from actual
	# displacement so idle/walk/run pick themselves; clamped so a placement teleport can't blur the
	# run cycle. No-op for primitive units (null animator).
	if _animator != null:
		var flat := Vector2(global_position.x - _anim_prev_pos.x, global_position.z - _anim_prev_pos.z)
		var planar: float = minf(flat.length() / maxf(delta, 0.0001), move_speed * 1.5)
		_animator.tick(planar, true, 0.0, delta)
	_anim_prev_pos = global_position


func _tick_idle() -> void:
	# Fighters / heroes auto-acquire a nearby enemy.
	if role == Role.VILLAGER:
		return
	if world != null and world.has_method("acquire_target"):
		var t = world.acquire_target(self, AGGRO_RADIUS)
		if t != null:
			combat_target = t
			state = State.ATTACK


func _tick_gather(delta: float) -> void:
	if gather_node == null or not is_instance_valid(gather_node) or not gather_node.has_amount():
		gather_node = null
		state = State.IDLE
		return
	var node_pos: Vector3 = gather_node.global_position
	if global_position.distance_to(node_pos) > 1.4:
		_move_toward(node_pos, delta)
		return
	# Harvest.
	carry_res = gather_node.resource_type
	carry_amount += gather_node.harvest(EILibrary.GATHER_RATE * delta)
	if carry_amount >= float(EILibrary.CARRY_CAPACITY):
		carry_amount = float(EILibrary.CARRY_CAPACITY)
		state = State.RETURN


func _tick_return(delta: float) -> void:
	var camp = world.find_nearest_camp(faction, carry_res, global_position) if world != null else null
	if camp == null or not is_instance_valid(camp):
		# Nowhere to drop off — wait at the node.
		state = State.GATHER
		return
	var camp_pos: Vector3 = camp.global_position
	if global_position.distance_to(camp_pos) > 1.6:
		_move_toward(camp_pos, delta)
		return
	# Deposit.
	if world.has_method("deposit"):
		world.deposit(faction, carry_res, int(round(carry_amount)))
	carry_amount = 0.0
	# Resume gathering if the node still has resources, else idle.
	if gather_node != null and is_instance_valid(gather_node) and gather_node.has_amount():
		state = State.GATHER
	else:
		gather_node = null
		state = State.IDLE


func _tick_attack(delta: float) -> void:
	if combat_target == null or not is_instance_valid(combat_target) or not combat_target.is_alive():
		combat_target = null
		state = State.IDLE
		return
	# A unit that garrisoned mid-fight is now untouchable — drop it and stand down.
	if combat_target is EIUnit and not combat_target.is_targetable():
		combat_target = null
		state = State.IDLE
		return
	var tpos: Vector3 = combat_target.global_position
	var dist: float = global_position.distance_to(tpos)
	if dist > attack_range:
		_move_toward(tpos, delta)
		return
	# In range — face and fire on cooldown.
	if _attack_cd <= 0.0:
		if _animator != null:
			_animator.request_action(HumanoidClipMap.ATTACK)
		combat_target.take_hit(attack_damage, self)
		_attack_cd = ATTACK_BASE_COOLDOWN


## Walk to the target garrison building; only enter once actually INSIDE its footprint.
func _tick_garrison_move(delta: float) -> void:
	var b = garrison_target
	if b == null or not is_instance_valid(b) or not b.can_garrison(self):
		garrison_target = null
		state = State.IDLE
		return
	var bpos: Vector3 = b.global_position
	var dist: float = Vector3(bpos.x - global_position.x, 0.0, bpos.z - global_position.z).length()
	if dist > b.def.footprint + 0.3:
		_move_toward(bpos, delta)
		return
	# Inside the building → garrison (enter_garrison hides + freezes the unit).
	garrison_target = null
	if not b.garrison(self):
		state = State.IDLE


## Walk to an under-construction building and add 1 progress/sec while standing at the site.
func _tick_build(delta: float) -> void:
	var b = build_target
	if b == null or not is_instance_valid(b) or not b.under_construction:
		build_target = null
		state = State.IDLE
		return
	var bpos: Vector3 = b.global_position
	var dist: float = Vector3(bpos.x - global_position.x, 0.0, bpos.z - global_position.z).length()
	if dist > b.def.footprint + 1.0:
		_move_toward(bpos, delta)
		return
	b.add_build_progress(delta)
	if not is_instance_valid(b) or not b.under_construction:
		build_target = null
		state = State.IDLE


# ---------------------------------------------------------------------------
# Movement helpers
# ---------------------------------------------------------------------------

## Steer toward target on the XZ plane. Returns true once arrived.
func _move_toward(target: Vector3, delta: float) -> bool:
	var to := Vector3(target.x - global_position.x, 0.0, target.z - global_position.z)
	var d: float = to.length()
	if d <= ARRIVE_EPS:
		return true
	var step: float = move_speed * delta
	var dir := to / d
	var move: Vector3 = dir * minf(step, d)
	global_position += move
	# Face direction of travel.
	if dir.length() > 0.01:
		look_at(global_position + dir, Vector3.UP)
	return d - step <= ARRIVE_EPS


func _stick_to_ground() -> void:
	if world != null and world.has_method("get_height_at"):
		global_position.y = world.get_height_at(global_position.x, global_position.z)
