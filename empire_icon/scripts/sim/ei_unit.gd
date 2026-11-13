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

## Stable identity within the owned match; never a process instance ID.
var sim_id: int = 0

enum Role { VILLAGER, FIGHTER, HERO, SHIP }
enum State { IDLE, MOVE, GATHER, RETURN, ATTACK, DEAD, GARRISON, BUILD, FISH }

## Ships float this far below the waterline so the hull reads as half-submerged.
const SHIP_DRAFT: float = 0.3

const SELECT_RING_RADIUS: float = 0.7
const AGGRO_RADIUS: float = 9.0
const ARRIVE_EPS: float = 0.35
const ATTACK_BASE_COOLDOWN: float = 1.2
const DEATH_LINGER: float = 1.6           # seconds a humanoid unit lingers to play its death clip
## After finishing a build, a unit looks this far for another friendly construction site to continue
## on (so builders chain through nearby sites in sight instead of going idle).
const BUILD_CONTINUE_RADIUS: float = 18.0
## Unit-vs-unit separation (units have no physics bodies — they are steered Node3Ds): neighbours closer
## than SEPARATION_RADIUS push each other apart at up to SEPARATION_SPEED units/sec, so units respect
## each other's space and a crowd settles into a RING around a shared resource / building instead of
## stacking on one point. Tuned gentle so workers spread without violent jitter.
const SEPARATION_RADIUS: float = 1.1
const SEPARATION_SPEED: float = 2.4
## Distance past which a primitive unit sheds its inverted-hull outline (the body stays). The outline
## is a second MeshInstance3D that doubles a primitive unit's draw calls; dropping it far from the
## camera roughly halves the cost of a distant crowd, and an edge border fading at this range is
## imperceptible — unlike body pop-in, which is why the body itself is left visible at all distances
## (EI has no depth fog to hide a hard cut, the reason scenery culling was also disabled).
const OUTLINE_CULL_DISTANCE: float = 45.0

# --- identity / stats ---
var definition: CardDefinition = null
var faction: int = 0
var is_player: bool = false
var role: int = Role.FIGHTER
var max_hp: int = 10
var current_hp: int = 10
var attack_damage: int = 1
var attack_range: float = EILibrary.RANGE_MELEE
## True for RANGED/SPELL attackers: they lob an EIProjectile instead of dealing instant melee damage,
## so the player can see them actually shooting (and the damage lands when the bolt arrives).
var is_ranged_attacker: bool = false
var move_speed: float = EILibrary.MOVE_SPEED_BASE
var pop_cost: int = 1
## Attack type (Constants.AttackType), kept so research buffs can target melee / ranged / spell damage.
var attack_type: int = Constants.AttackType.MELEE

# --- research buffs (EIResearchEffect) ---------------------------------------
# Per-unit stats research can scale. They default to the library baselines; apply_research_buffs()
# recomputes each effective value from its captured _base_* below, so re-applying is idempotent.
var armor: int = 0
var carry_capacity: int = EILibrary.CARRY_CAPACITY
var gather_rate: float = EILibrary.GATHER_RATE
var build_rate: float = 1.0
## Extra garrison slots granted by GARRISON_CAPACITY research (ships only) — added on top of the ship
## def's base capacity in garrison_capacity() (Storage Deck).
var garrison_capacity_bonus: int = 0
## Combat keywords granted by research (stored for inspection; combat consumption is a follow-up).
var granted_keywords: Array[StringName] = []
# Base stats captured after setup, before any research buff is applied.
var _base_attack: int = 1
var _base_max_hp: int = 10
var _base_move_speed: float = EILibrary.MOVE_SPEED_BASE
var _base_attack_range: float = EILibrary.RANGE_MELEE
var _base_armor: int = 0
var _base_carry_capacity: int = EILibrary.CARRY_CAPACITY
var _base_gather_rate: float = EILibrary.GATHER_RATE
var _base_build_rate: float = 1.0
## Fishing rate baseline (ships only; 0 for land units). The GATHER_RATE research buff scales this too,
## so "gather rate +X / ×N" speeds up fishing boats — the EI-specific units players asked to be buffable.
var _base_fish_rate: float = 0.0
## Fishing-hold baseline (ships only; 0 for land units). FISH_CAPACITY research (Cargo Nets / Storage
## Deck) raises the effective fish_capacity from this base.
var _base_fish_capacity: int = 0
## The active research effects last applied to this unit (cached so a level-up can recompute stats from
## base × research × level without the faction state re-supplying them).
var _active_effects: Array = []

# --- per-unit progression (level / XP) + contribution counters --------------------------------------
# Every unit levels 1→4 by EARNING XP doing tasks (never by paying a resource cost). The level maps onto
# the rarity tiers (Common→Exotic) and grants a modest per-level HP/attack bonus (EILibrary.UNIT_LEVEL_
# STAT_BONUS), folded into apply_research_buffs so it stacks with research. Kills + resources harvested
# are surfaced in the unit popup so the player can see how each unit is contributing.
var level: int = 1
## XP accumulated toward the NEXT level (resets, carrying the remainder, on each level-up).
var xp: int = 0
var kills: int = 0
var resources_harvested: int = 0
var structures_built: int = 0
## Fractional XP carried between awards so small/continuous payouts (per-frame harvest, sub-10 damage)
## accumulate into whole XP instead of being lost to int truncation.
var _xp_frac: float = 0.0
## Fractional harvested-resource carry, banked exactly like _xp_frac. Harvest lands in tiny per-frame
## slivers (gather_rate ~1/sec → ~0.017 per 60 fps frame), so adding int(round(sliver)) each frame
## truncated to 0 every time and resources_harvested stayed frozen at zero — bank the fraction and add
## whole resources only as they accrue.
var _harvest_frac: float = 0.0
## A per-match RENAME alias the player can give this unit (""=use the default name). Lives only on the
## live unit instance, so it naturally resets every new skirmish — a lightweight in-match label.
var alias: String = ""

# --- runtime ---
var world = null  # EIWorld (untyped to avoid a cyclic class_name dependency)
var state: int = State.IDLE
var move_target: Vector3 = Vector3.ZERO
var gather_node = null      # EIResourceNode
## The resource KIND this unit was told to gather. It keeps harvesting this kind — moving on to the
## nearest matching node when one runs out — until a fresh command reassigns it (cleared in
## _clear_tasks). -1 = not assigned to gather.
var gather_res_kind: int = -1
## Resources currently being hauled, keyed by EILibrary.ResourceKind int → amount (float so per-frame
## fractional harvest accumulates). A worker MIXES kinds in one load up to CARRY_CAPACITY TOTAL (e.g.
## 5 Stone + 1 Wood), and each kind's amount is preserved when it switches what it harvests — the old
## single carry_res/carry_amount pair silently relabelled the whole stack (5 Stone became 6 Wood).
## Ships (fishing) use a single FOOD entry.
var carried: Dictionary = {}
## An explicit drop-off the unit was right-clicked onto while carrying (deposit-here command). null =
## auto: RETURN picks the nearest accepting camp / command center. Cleared in _clear_tasks.
var deposit_target = null  # EIBuilding
var combat_target = null    # EIUnit or EIBuilding
## Friendly building this unit is walking into to garrison (only garrisons once it's inside).
var garrison_target = null  # EIBuilding
## Friendly under-construction building this unit is helping build.
var build_target = null     # EIBuilding
var _attack_cd: float = 0.0
## Cooldown gating idle auto-aggro target acquisition to ~5 Hz (instead of a full enemy scan every
## physics frame); seeded with a per-unit jitter so a freshly-spawned army doesn't all scan in lockstep.
var _aggro_cd: float = 0.0
var selected: bool = false
## True while garrisoned inside an outpost/farm/ship: hidden, frozen, and invulnerable until released.
var garrisoned: bool = false
var garrison_building = null  # EIBuilding/ship currently garrisoning this unit

# --- ship (Role.SHIP) ---
## True for water units summoned at a dock (light boat / transport / war ship).
var is_ship: bool = false
var ship_def: EIShipDef = null
## Units garrisoned INSIDE this ship (it is the host). Drives the bonus fire rate.
var hosted: Array = []
## Shared shot accumulator (ship fire = 1 base + 1 per hosted unit per fire_window) — see EIFireControl.
var _fire := EIFireControl.new()
## Reach within which a unit may board this ship.
var ship_radius: float = 1.4
var _ship_height: float = 0.7
## Fishing (light boat): the water point being fished, and the food capacity/rate.
var fish_point: Vector3 = Vector3.ZERO
var fish_capacity: int = 0
var fish_rate: float = 0.0
## Radius of the faction-colored "fishing bubble" shown while this boat fishes. Two boats can't fish
## with overlapping bubbles, so this also sets the minimum spacing between fishing spots. Doubled from
## 6.0 → the boat claims a wider patch of sea, spacing fishing boats out twice as far.
const FISH_BUBBLE_RADIUS: float = 12.0
## Translucent faction-colored disc shown FILLED around the boat while it is actively fishing (lazy).
var _fish_bubble: MeshInstance3D = null
## Thin faction-colored outline ring at the same radius, shown while the boat is SELECTED but not yet
## fishing — a preview of the fishing patch (and its spacing). The filled disc replaces it once fishing.
var _fish_ring: MeshInstance3D = null
## GREEN fishing-fill progress donut over the boat — the same unified circle the farm harvest uses,
## filling as the boat's catch grows toward fish_capacity. Lazily created; shown only while fishing.
var _fish_progress = null  # EIRadialProgress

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

	# Shared card→stats kernel (same base + attack-ability formula IconsTD's tower uses). EI units
	# have no stance toggle, so they read the ATTACK-stance profile; range/move_speed stay EI tables.
	attack_damage = CardStatProfile.attack_for_stance(card, Constants.Stance.ATTACK)
	var atk_type: int = CardStatProfile.attack_type(card)
	attack_type = atk_type
	attack_range = EILibrary.range_for_attack_type(atk_type)
	is_ranged_attacker = atk_type != Constants.AttackType.MELEE

	var spd: int = card.speed if card != null else 1
	move_speed = EILibrary.MOVE_SPEED_BASE + float(maxi(spd, 1)) * EILibrary.MOVE_SPEED_PER_SPEED

	_capture_base_stats()
	_build_visual()


func _build_visual() -> void:
	var shape: int = UnitModelFactory.Shape.CYLINDER
	match role:
		Role.FIGHTER:
			shape = UnitModelFactory.Shape.BOX
		Role.HERO:
			shape = UnitModelFactory.Shape.CAPSULE
	_model = UnitModelFactory.build(definition, shape)
	# Authored humanoid models face +Z (the shared character art's front), but _move_toward() steers
	# with look_at() whose forward is -Z, so a raw model walks BACKWARD (the moon-walk). Spin the model
	# 180° about Y so its front leads the direction of travel — the same fix the dock ships use in
	# _build_ship_visual(). Harmless for the symmetric primitives (their 180° flip is invisible).
	_model.rotation.y += PI
	add_child(_model)
	# Cull just the inverted-hull outline of distant primitive units (halves their draw calls far from
	# the camera); the body stays. No-op for humanoid GLB units, which carry no "Outline".
	var outline := _model.get_node_or_null("Outline") as GeometryInstance3D
	if outline != null:
		outline.visibility_range_end = OUTLINE_CULL_DISTANCE
		outline.visibility_range_end_margin = 6.0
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
# Ship construction (water units summoned at a dock)
# ---------------------------------------------------------------------------

## Configure this unit as a SHIP from an EIShipDef (instead of a card). Ships move on the water,
## garrison other units, auto-fire (1 base shot + 1 per garrisoned unit per fire_window), and — for
## the light boat — fish.
func setup_ship(sdef: EIShipDef, faction_id: int, player_owned: bool, world_ref) -> void:
	is_ship = true
	ship_def = sdef
	definition = null
	faction = faction_id
	is_player = player_owned
	world = world_ref
	role = Role.SHIP
	pop_cost = maxi(sdef.pop_cost, 0)
	max_hp = maxi(sdef.hp, 1)
	current_hp = max_hp
	attack_damage = maxi(sdef.projectile_damage, 0)
	attack_type = Constants.AttackType.RANGED
	attack_range = sdef.attack_range
	move_speed = sdef.move_speed
	fish_capacity = sdef.fish_capacity
	fish_rate = sdef.fish_rate
	_ship_height = sdef.model_height
	ship_radius = sdef.model_radius + 0.8
	_capture_base_stats()
	_build_ship_visual()


func _build_ship_visual() -> void:
	var fill: Color = EILibrary.faction_fill_color(faction)
	var edge := Color(0.85, 0.88, 0.92)
	# Prefer the authored GLB hull, fitted so its longest dimension matches the primitive hull's length
	# (radius·2·length_scale). The GLB is already boat-shaped, so it takes no length stretch. Falls back
	# to the stretched primitive when the model can't load (empire_icon/assets stripped).
	var model_path: String = EILibrary.ship_model_path(ship_def.id)
	var target_length: float = ship_def.model_radius * 2.0 * ship_def.length_scale
	var hull: Node3D = ModelMeshBuilder.build_fitted(model_path, 0.0, target_length, 1.0) if model_path != "" else null
	if hull != null:
		_model = hull
	else:
		_model = UnitModelFactory.build_primitive(ship_def.model_shape, fill, edge, ship_def.model_height, ship_def.model_radius)
		# Stretch the hull lengthwise so the primitive reads as a boat rather than a cube.
		_model.scale = Vector3(1.0, 1.0, ship_def.length_scale)
	# The authored hulls are modelled facing the opposite way to Godot's look_at() forward (-Z), so all
	# three ships sailed stern-first. Spin the hull 180° about Y so the bow leads when the ship moves.
	_model.rotation.y += PI
	add_child(_model)
	_select_ring = _make_select_ring()
	add_child(_select_ring)
	_select_ring.visible = false


## Refresh the fishing indicators for a light boat: the FILLED disc shows while actively fishing; the
## thin outline RING shows while the boat is selected but not fishing (a preview of where it would
## fish). A no-op for non-fishing ships. Both are built on first use.
func _update_fish_indicator() -> void:
	if not is_ship or ship_def == null or not ship_def.can_fish:
		return
	var fishing: bool = is_fishing()
	if fishing and _fish_bubble == null:
		_fish_bubble = _make_fish_bubble()
		add_child(_fish_bubble)
	if _fish_bubble != null:
		_fish_bubble.visible = fishing
	var show_ring: bool = selected and not fishing
	if show_ring and _fish_ring == null:
		_fish_ring = _make_fish_ring()
		add_child(_fish_ring)
	if _fish_ring != null:
		_fish_ring.visible = show_ring
	# Green fishing-fill donut over the boat (unified with the farm's harvest circle): fills toward the
	# catch capacity while fishing, hidden otherwise.
	if fishing and _fish_progress == null:
		_fish_progress = EIRadialProgress.new()
		_fish_progress.set_fill_color(EIRadialProgress.COLOR_HARVEST)
		_fish_progress.position = Vector3(0.0, 1.4, 0.0)
		add_child(_fish_progress)
	if _fish_progress != null:
		_fish_progress.set_visible_bar(fishing)
		if fishing:
			_fish_progress.set_progress(clampf(carried_amount(EILibrary.ResourceKind.FOOD) / float(maxi(fish_capacity, 1)), 0.0, 1.0))


## A flat translucent disc (faction-tinted) sitting on the water around the boat — the FILLED "fishing
## bubble" shown while actively fishing. Cheap: one low-segment cylinder, unshaded. Kept circular (not
## stretched by the hull's length_scale) since it's a child of the unit, not the hull model.
func _make_fish_bubble() -> MeshInstance3D:
	var cyl := CylinderMesh.new()
	cyl.top_radius = FISH_BUBBLE_RADIUS
	cyl.bottom_radius = FISH_BUBBLE_RADIUS
	cyl.height = 0.08
	cyl.radial_segments = 10
	cyl.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = cyl
	mi.position = Vector3(0.0, SHIP_DRAFT + 0.08, 0.0)  # rest on the water surface around the hull
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var fill: Color = EILibrary.faction_fill_color(faction)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(fill.r, fill.g, fill.b, 0.18)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	return mi


## A thin translucent faction-colored OUTLINE ring at the fishing radius — shown while the boat is
## selected and not yet fishing, so the player can see the patch (and the spacing it needs) before
## committing. One low-poly torus lying flat on the water; unshaded.
func _make_fish_ring() -> MeshInstance3D:
	var torus := TorusMesh.new()
	torus.inner_radius = FISH_BUBBLE_RADIUS - 0.2
	torus.outer_radius = FISH_BUBBLE_RADIUS + 0.1
	torus.rings = 28
	torus.ring_segments = 6
	var mi := MeshInstance3D.new()
	mi.mesh = torus
	mi.position = Vector3(0.0, SHIP_DRAFT + 0.08, 0.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var fill: Color = EILibrary.faction_fill_color(faction)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(fill.r, fill.g, fill.b, 0.4)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	return mi


# ---------------------------------------------------------------------------
# Commands (issued by the player / AI)
# ---------------------------------------------------------------------------

func command_move(pos: Vector3) -> void:
	_clear_tasks()
	move_target = pos
	# Land units can't enter the sea — snap a move ordered onto water to the nearest shore so the unit
	# walks there and stops cleanly (ships keep their water destination).
	if not is_ship and world != null and world.has_method("is_land_at") and not world.is_land_at(pos.x, pos.z):
		if world.has_method("nearest_land_point"):
			move_target = world.nearest_land_point(pos)
	state = State.MOVE


func command_gather(node) -> void:
	# Any unit can harvest now (villagers, fighters, and heroes) — not just villagers.
	if node == null:
		return
	_clear_tasks()
	gather_node = node
	# Remember the kind so the unit keeps working this resource (hopping to the nearest matching node
	# when one runs dry) until the player/AI reassigns it.
	gather_res_kind = node.resource_type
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


## Walk to a friendly building and work on it (any role): add construction labour while it's a ghost,
## or repair it (EILibrary.REPAIR_RATE HP/sec) once it's finished but damaged. The BUILD state covers
## both — see _tick_build.
func command_build(building) -> void:
	if building == null or not is_instance_valid(building):
		return
	_clear_tasks()
	build_target = building
	state = State.BUILD


## Carry-and-deposit: walk to a specific friendly drop-off (camp / command center) and drop the hauled
## load on arrival (at the building's border), then go idle. A no-op when the unit isn't carrying
## anything the building accepts — the caller checks can_deposit_at first, but guard anyway.
func command_return(building) -> void:
	if not can_deposit_at(building):
		return
	_clear_tasks()
	deposit_target = building
	state = State.RETURN


## Light boat: enter fishing mode — fill with food at the current sea spot, then auto-deposit at a
## dock. Refuses if another fishing boat's bubble overlaps this spot (move to open sea first).
func command_fish() -> void:
	if not is_ship or ship_def == null or not ship_def.can_fish:
		return
	if world != null and world.has_method("fishing_spot_clear") \
			and not world.fishing_spot_clear(self, global_position, FISH_BUBBLE_RADIUS):
		if world.has_method("spawn_floating_text"):
			world.spawn_floating_text(global_position + Vector3(0.0, _ship_height + 1.0, 0.0),
				"Too close to another fishing boat", Color(1.0, 0.6, 0.4))
		return
	_clear_tasks()
	fish_point = global_position
	state = State.FISH
	_update_fish_indicator()


func stop_fishing() -> void:
	if state == State.FISH or state == State.RETURN:
		state = State.IDLE
		_update_fish_indicator()


func is_fishing() -> bool:
	return is_ship and (state == State.FISH \
		or (state == State.RETURN and carried_amount(EILibrary.ResourceKind.FOOD) > 0.0))


## Drop every pending task target (called when a fresh command is issued). Clearing gather_res_kind
## is what finally pulls a worker off a resource — until then it keeps seeking the same kind.
func _clear_tasks() -> void:
	combat_target = null
	gather_node = null
	gather_res_kind = -1
	garrison_target = null
	build_target = null
	deposit_target = null


# ---------------------------------------------------------------------------
# Carried resources (a mix-and-match load, capped at CARRY_CAPACITY total)
# ---------------------------------------------------------------------------

## Total units across every resource kind currently carried.
func carried_total() -> float:
	var t: float = 0.0
	for k in carried:
		t += float(carried[k])
	return t


## True while hauling any resource (drives the carry-walk animation + deposit eligibility).
func has_carry() -> bool:
	return carried_total() > 0.0


## Amount of a specific resource kind currently carried (0.0 when none).
func carried_amount(kind: int) -> float:
	return float(carried.get(kind, 0.0))


## Resource kinds (ints) with a positive carried amount.
func carried_kinds() -> Array:
	var out: Array = []
	for k in carried:
		if float(carried[k]) > 0.0:
			out.append(int(k))
	return out


## Add `amt` of resource `kind` to the load (ignored when amt <= 0).
func _add_carried(kind: int, amt: float) -> void:
	if amt <= 0.0:
		return
	carried[kind] = float(carried.get(kind, 0.0)) + amt


func _clear_carried() -> void:
	carried.clear()


## True if this unit is carrying a resource that `building` would accept (a camp / command-center
## drop-off) — so a right-click on it can deposit the load.
func can_deposit_at(building) -> bool:
	if building == null or not is_instance_valid(building) or not has_carry():
		return false
	if not building.has_method("accepts_resource"):
		return false
	for k in carried_kinds():
		if building.accepts_resource(k):
			return true
	return false


func set_selected(v: bool) -> void:
	selected = v
	if _select_ring != null:
		_select_ring.visible = v and not garrisoned
	# A selected light boat previews its fishing patch with the outline ring (hidden again when deselected).
	_update_fish_indicator()


func is_alive() -> bool:
	return state != State.DEAD and current_hp > 0


## Can this unit be targeted by attacks / commands? (Garrisoned units are safe inside a building.)
func is_targetable() -> bool:
	return is_alive() and not garrisoned


## Can the player click/box-select this unit? (Hidden + garrisoned units are not selectable.)
func is_selectable() -> bool:
	return is_alive() and not garrisoned and visible


func take_hit(dmg: int, attacker = null) -> void:
	if not is_alive() or garrisoned:
		return
	# DEFENSE research subtracts armor (never below 1 so armor can't make a unit invincible).
	var net: int = dmg
	if dmg > 0 and armor > 0:
		net = maxi(dmg - armor, 1)
	if net > 0 and world != null and world.has_method("spawn_hit_spark"):
		world.spawn_hit_spark(global_position + Vector3(0.0, 0.7, 0.0))
	var dealt: int = clampi(net, 0, maxi(current_hp, 0))  # credit damage actually inflicted (no overkill)
	if world != null and world.has_method("notify_hit"): world.notify_hit(self, dealt, attacker)
	current_hp -= maxi(net, 0)
	_credit_combat_xp(attacker, dealt, current_hp <= 0)
	if current_hp <= 0:
		_die()


## Award damage XP (and, on the killing blow, kill XP) to an ENEMY unit attacker. Building attackers
## (an outpost / the source on a building-fired projectile) never level, so they are skipped; friendly
## fire grants nothing.
func _credit_combat_xp(attacker, dealt: int, killed: bool) -> void:
	if attacker == null or not is_instance_valid(attacker) or not (attacker is EIUnit):
		return
	if not attacker.earns_xp() or attacker.faction == faction:
		return
	if dealt > 0:
		attacker.record_damage(dealt)
	if killed:
		attacker.record_kill()


# ---------------------------------------------------------------------------
# Research buffs (EIResearchEffect) — applied by the faction state on spawn and when a research item
# completes. Effective stats are recomputed from the captured _base_* each call, so re-applying the
# full active-effect list is idempotent (no drift from repeated applications).
# ---------------------------------------------------------------------------

## Snapshot the post-setup stats as the un-buffed baseline. Called at the end of setup / setup_ship.
func _capture_base_stats() -> void:
	_base_attack = attack_damage
	_base_max_hp = max_hp
	_base_move_speed = move_speed
	_base_attack_range = attack_range
	_base_armor = armor
	_base_carry_capacity = carry_capacity
	_base_gather_rate = gather_rate
	_base_build_rate = build_rate
	_base_fish_rate = fish_rate
	_base_fish_capacity = fish_capacity


## Recompute effective stats from the base values plus the supplied research effects (those whose scope
## matches this unit). ADD effects sum, MULTIPLY effects multiply, per affected stat channel. The unit's
## LEVEL bonus is then multiplied in on top (so research + leveling stack); the effect list is cached so a
## later level-up can recompute without the faction state re-supplying it.
func apply_research_buffs(effects: Array) -> void:
	_active_effects = effects
	var add: Dictionary = {}  # channel(StringName) -> float
	var mul: Dictionary = {}  # channel(StringName) -> float
	granted_keywords = []
	for e in effects:
		if e == null or not _research_effect_targets_me(e):
			continue
		var chan: StringName = _research_channel(e)
		if chan == &"keyword":
			if e.keyword != &"" and e.keyword not in granted_keywords:
				granted_keywords.append(e.keyword)
			continue
		if chan == &"":
			continue  # element-resist / vision / attack-speed / pop-cap: no per-unit stat (yet)
		if e.operation == EIResearchEffect.Operation.MULTIPLY:
			mul[chan] = float(mul.get(chan, 1.0)) * e.magnitude
		else:
			add[chan] = float(add.get(chan, 0.0)) + e.magnitude
	# Per-level stat bonus (HP + attack), multiplied in so it stacks cleanly with research and the HP-buff
	# helper preserves the unit's current HP fraction across the recompute.
	var lvl_mult: float = level_stat_mult()
	mul[&"hp"] = float(mul.get(&"hp", 1.0)) * lvl_mult
	mul[&"attack"] = float(mul.get(&"attack", 1.0)) * lvl_mult
	attack_damage = _buffed_int(_base_attack, add, mul, &"attack", 0)
	move_speed = _buffed_float(_base_move_speed, add, mul, &"move", 0.0)
	attack_range = _buffed_float(_base_attack_range, add, mul, &"range", 0.0)
	armor = _buffed_int(_base_armor, add, mul, &"armor", 0)
	carry_capacity = _buffed_int(_base_carry_capacity, add, mul, &"carry", 1)
	gather_rate = _buffed_float(_base_gather_rate, add, mul, &"gather", 0.0)
	# Fishing reuses the GATHER channel, so a "gather rate" buff also speeds a fishing boat's catch
	# (no-op for land units, whose base fish rate is 0).
	fish_rate = _buffed_float(_base_fish_rate, add, mul, &"gather", 0.0)
	build_rate = _buffed_float(_base_build_rate, add, mul, &"build", 0.0)
	# Dock ship research: fishing-hold size (Cargo Nets / Storage Deck) and extra garrison slots (Storage
	# Deck). Both are scoped to the ships, so land units (base fish cap 0, no garrison channel) are unaffected.
	fish_capacity = _buffed_int(_base_fish_capacity, add, mul, &"fish_cap", 0)
	garrison_capacity_bonus = maxi(int(round(add.get(&"garrison", 0.0))), 0)
	_apply_hp_buff(add, mul)


func _buffed_int(base: int, add: Dictionary, mul: Dictionary, chan: StringName, lo: int) -> int:
	var v: float = (float(base) + float(add.get(chan, 0.0))) * float(mul.get(chan, 1.0))
	return maxi(int(round(v)), lo)


func _buffed_float(base: float, add: Dictionary, mul: Dictionary, chan: StringName, lo: float) -> float:
	var v: float = (base + float(add.get(chan, 0.0))) * float(mul.get(chan, 1.0))
	return maxf(v, lo)


## Max-HP buffs preserve the current HP fraction (a freshly-buffed full-HP unit stays full).
func _apply_hp_buff(add: Dictionary, mul: Dictionary) -> void:
	var new_max: int = maxi(int(round((float(_base_max_hp) + float(add.get(&"hp", 0.0))) * float(mul.get(&"hp", 1.0)))), 1)
	if new_max == max_hp:
		return
	var ratio: float = float(current_hp) / float(maxi(max_hp, 1))
	max_hp = new_max
	current_hp = clampi(int(round(float(new_max) * ratio)), 1, new_max)


## The stat channel a research effect drives for THIS unit (&"" = no per-unit effect; &"keyword" = grant).
func _research_channel(e) -> StringName:
	match e.effect_type:
		EIResearchEffect.EffectType.ATTACK_DAMAGE:
			return &"attack"
		EIResearchEffect.EffectType.MELEE_DAMAGE:
			return &"attack" if attack_type == Constants.AttackType.MELEE else &""
		EIResearchEffect.EffectType.RANGED_DAMAGE:
			return &"attack" if attack_type == Constants.AttackType.RANGED else &""
		EIResearchEffect.EffectType.SPELL_DAMAGE:
			return &"attack" if attack_type == Constants.AttackType.SPELL else &""
		EIResearchEffect.EffectType.ELEMENT_DAMAGE:
			return &"attack" if _attack_element() == e.element else &""
		EIResearchEffect.EffectType.MAX_HP:
			return &"hp"
		EIResearchEffect.EffectType.DEFENSE:
			return &"armor"
		EIResearchEffect.EffectType.MOVE_SPEED:
			return &"move"
		EIResearchEffect.EffectType.ATTACK_RANGE:
			return &"range"
		EIResearchEffect.EffectType.CARRY_CAPACITY:
			return &"carry"
		EIResearchEffect.EffectType.GATHER_RATE:
			return &"gather"
		EIResearchEffect.EffectType.BUILD_SPEED:
			return &"build"
		EIResearchEffect.EffectType.FISH_CAPACITY:
			return &"fish_cap"
		EIResearchEffect.EffectType.GARRISON_CAPACITY:
			return &"garrison"
		EIResearchEffect.EffectType.GRANT_KEYWORD:
			return &"keyword"
		_:
			return &""


func _attack_element() -> int:
	return definition.get_attack_element() if definition != null else Constants.ElementType.PHYSICAL


## Whether a (non-faction-wide) research effect's target scope includes this unit. Ships have no card
## definition, so they answer SPECIFIC_UNITS by their ship id (the EI-specific units the picker lists
## alongside the imported card units); they have no villager/fighter/hero rarity tier, so BY_RARITY
## never matches them. ALL_UNITS includes everything, ships included.
func _research_effect_targets_me(e) -> bool:
	if EIResearchEffect.type_is_faction_wide(e.effect_type):
		return false
	match e.target_scope:
		EIResearchEffect.TargetScope.SPECIFIC_UNITS:
			if is_ship:
				return ship_def != null and ship_def.id in e.target_card_ids
			return definition != null and definition.id in e.target_card_ids
		EIResearchEffect.TargetScope.BY_RARITY:
			return not is_ship and definition != null and definition.rarity == e.target_rarity
		_:
			return true


# ---------------------------------------------------------------------------
# Per-unit level / XP (earned by doing tasks; never bought)
# ---------------------------------------------------------------------------

## The rarity tier this unit's current level maps to (Common→Exotic), for the popup border + tier label.
func level_rarity() -> int:
	return EILibrary.level_rarity(level)


## XP still needed to reach the next level (0 once at the cap).
func xp_to_next() -> int:
	return EILibrary.unit_xp_to_next(level)


func is_max_level() -> bool:
	return level >= EILibrary.UNIT_MAX_LEVEL


## The HP/attack multiplier from this unit's level (1.0 at level 1, +UNIT_LEVEL_STAT_BONUS per level).
func level_stat_mult() -> float:
	return 1.0 + EILibrary.UNIT_LEVEL_STAT_BONUS * float(level - 1)


## Award whole XP and advance the level while the threshold is met (carrying the remainder). On a level-up
## the unit recomputes its stats (base × research × new level) and floats a "Level Up!" note. Ignored at
## the cap. Returns the number of levels gained.
func gain_xp(amount: int) -> int:
	if amount <= 0 or is_max_level():
		return 0
	xp += amount
	var gained: int = 0
	while not is_max_level() and xp >= xp_to_next():
		xp -= xp_to_next()
		level += 1
		gained += 1
	if gained > 0:
		_on_level_up()
	return gained


## Award fractional XP (per-frame harvest, sub-10 damage), banking it until a whole XP accrues.
func _gain_xp_frac(amount: float) -> void:
	if amount <= 0.0 or is_max_level():
		return
	_xp_frac += amount
	if _xp_frac >= 1.0:
		var whole: int = int(floor(_xp_frac))
		_xp_frac -= float(whole)
		gain_xp(whole)


func _on_level_up() -> void:
	# Recompute effective stats from base × research × the new level (HP fraction preserved by the buff
	# helper), then refill HP a touch so a fresh level reads as a reward.
	apply_research_buffs(_active_effects)
	current_hp = mini(max_hp, current_hp + int(round(float(max_hp) * 0.25)))
	if world != null and world.has_method("spawn_floating_text"):
		world.spawn_floating_text(global_position + Vector3(0.0, 1.8, 0.0),
			"Level %d!" % level, EILibrary.level_rarity_color(level))


# --- XP payout hooks (called from the task sites) ---------------------------------------------------

## Resources harvested (gathering OR fishing): tally the counter + award 1 XP per 5 resources. The amount
## arrives as a tiny per-frame sliver, so the counter banks fractions and adds whole resources as they
## accrue (rounding each sliver kept it pinned at 0 — the bug this fixes).
func record_harvest(amount: float) -> void:
	if amount <= 0.0:
		return
	_harvest_frac += amount
	if _harvest_frac >= 1.0:
		var whole: int = int(floor(_harvest_frac))
		_harvest_frac -= float(whole)
		resources_harvested += whole
	_gain_xp_frac(amount * EILibrary.XP_PER_RESOURCE_HARVESTED)


## Damage actually inflicted on an enemy (any source): 1 XP per 10 damage.
func record_damage(amount: int) -> void:
	if amount <= 0:
		return
	_gain_xp_frac(float(amount) * EILibrary.XP_PER_DAMAGE_DEALT)


## Scored an enemy unit kill: tally + 10 XP.
func record_kill() -> void:
	kills += 1
	gain_xp(EILibrary.XP_PER_UNIT_KILL)


## Helped a friendly building finish construction: tally + 5 XP.
func record_build_help() -> void:
	structures_built += 1
	gain_xp(EILibrary.XP_HELP_BUILD)


## Helped destroy an enemy building: 10 XP.
func record_destroy_help() -> void:
	gain_xp(EILibrary.XP_HELP_DESTROY)


## True if this unit accrues XP / kills (every real unit does; kept as a seam in case a future unit type
## opts out). Used by the damage/kill attribution so a building attacker (which never levels) is skipped.
func earns_xp() -> bool:
	return true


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


## Leave a garrison (the host was destroyed / released): reappear at pos and idle.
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
# Ship as a garrison HOST (mirrors EIBuilding's garrison API so the same garrison-walk code works)
# ---------------------------------------------------------------------------

func can_garrison(unit) -> bool:
	if not is_ship or ship_def == null:
		return false
	if unit == null or not is_instance_valid(unit) or unit == self:
		return false
	if unit.is_ship:
		return false  # ships don't board ships
	if unit.faction != faction or not unit.is_alive() or unit.garrisoned:
		return false
	return hosted.size() < garrison_capacity()


func garrison(unit) -> bool:
	if not can_garrison(unit):
		return false
	hosted.append(unit)
	unit.enter_garrison(self)
	return true


func garrison_radius() -> float:
	return ship_radius


func garrison_count() -> int:
	return hosted.size()


func garrison_capacity() -> int:
	return (ship_def.garrison_capacity + garrison_capacity_bonus) if ship_def != null else 0


## Release ONE boarded unit (player ungarrison from the ship popup). Returns true on success.
func release_unit(unit) -> bool:
	var idx: int = hosted.find(unit)
	if idx < 0:
		return false
	hosted.remove_at(idx)
	if unit != null and is_instance_valid(unit):
		var ang: float = world.simulation_random() * TAU
		var ring: float = ship_radius + 1.2
		unit.leave_garrison(global_position + Vector3(cos(ang) * ring, 0.0, sin(ang) * ring))
	return true


## Spill every boarded unit into the water around the ship (called when it sinks).
func _release_hosted() -> void:
	var n: int = hosted.size()
	for i in range(n):
		var u = hosted[i]
		if u != null and is_instance_valid(u):
			var ang: float = TAU * float(i) / float(maxi(n, 1))
			var ring: float = ship_radius + 1.2
			u.leave_garrison(global_position + Vector3(cos(ang) * ring, 0.0, sin(ang) * ring))
	hosted.clear()


func _prune_hosted() -> void:
	var alive: Array = []
	for u in hosted:
		if u != null and is_instance_valid(u) and u.is_alive():
			alive.append(u)
	if alive.size() != hosted.size():
		hosted = alive


# ---------------------------------------------------------------------------
# Hover-panel info
# ---------------------------------------------------------------------------

## Short name shown in the hover panel + popup: the player's per-match RENAME alias when set, else the
## default name for the role/card.
func display_name() -> String:
	return alias if alias != "" else base_name()


## The default (un-aliased) name (villagers read "Villager"; fighters/heroes show their card).
func base_name() -> String:
	match role:
		Role.VILLAGER:
			return "Villager"
		Role.SHIP:
			return ship_def.display_name if ship_def != null else "Ship"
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
			if build_target != null and is_instance_valid(build_target) and not build_target.under_construction:
				return "Repairing"
			return "Building"
		State.FISH:
			return "Fishing"
		_:
			return "Idle"


## "Carrying 5 Stone, 1 Wood" while hauling a (possibly mixed) load, else "".
func carry_text() -> String:
	var parts: PackedStringArray = PackedStringArray()
	for k in carried_kinds():
		parts.append("%d %s" % [int(round(carried_amount(k))), EILibrary.RESOURCE_NAMES.get(k, "")])
	if parts.is_empty():
		return ""
	return "Carrying %s" % ", ".join(parts)


func _gather_res_name() -> String:
	if gather_node != null and is_instance_valid(gather_node):
		return String(EILibrary.RESOURCE_NAMES.get(gather_node.resource_type, "resources"))
	var kinds: Array = carried_kinds()
	if not kinds.is_empty():
		return String(EILibrary.RESOURCE_NAMES.get(kinds[0], "resources"))
	return "resources"


func _die() -> void:
	state = State.DEAD
	if is_ship:
		_release_hosted()  # boarded units spill into the water as the ship sinks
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

func simulation_tick(delta: float) -> void:
	if state == State.DEAD or garrisoned:
		return
	if is_ship:
		_tick_ship(delta)
		return
	if _attack_cd > 0.0:
		_attack_cd -= delta
	if _aggro_cd > 0.0:
		_aggro_cd -= delta

	# Sustained "work" animation (harvest / build) the active state wants THIS frame; &"" means none,
	# so the animator falls back to idle/locomotion. GATHER/BUILD return it only while actually working
	# (not while walking to the target), so the worker walks over, then chops/kneels in place.
	var work_action: StringName = &""
	match state:
		State.IDLE:
			_tick_idle()
		State.MOVE:
			if _move_toward(move_target, delta):
				state = State.IDLE
		State.GATHER:
			work_action = _tick_gather(delta)
		State.RETURN:
			_tick_return(delta)
		State.ATTACK:
			_tick_attack(delta)
		State.GARRISON:
			_tick_garrison_move(delta)
		State.BUILD:
			work_action = _tick_build(delta)

	# Push off any overlapping neighbours so units respect each other's space and a crowd spreads AROUND
	# a shared resource / building rather than stacking on one point. Runs in every state; re-grounded next.
	_apply_separation(delta)

	_stick_to_ground()

	# Drive the humanoid animator (when this unit uses a real model). Speed is derived from actual
	# displacement so idle/walk/run pick themselves; clamped so a placement teleport can't blur the
	# run cycle. The work loop (chop/kneel) replaces idle while the unit stands and works, and a carried
	# load swaps walk → carry-walk. No-op for primitive units (null animator).
	if _animator != null:
		_animator.set_carrying(has_carry())
		if work_action != &"":
			_animator.set_loop_action(work_action)
		else:
			_animator.clear_loop_action()
		var flat := Vector2(global_position.x - _anim_prev_pos.x, global_position.z - _anim_prev_pos.z)
		var planar: float = minf(flat.length() / maxf(delta, 0.0001), move_speed * 1.5)
		_animator.tick(planar, true, 0.0, delta)
	_anim_prev_pos = global_position


## Push this unit off any neighbours it overlaps (boids-style separation) so units don't clip through
## each other and a crowd of workers spreads around its target instead of converging on one point. A
## gentle positional nudge each frame (no physics bodies — units are steered Node3Ds); rejected if it
## would shove the unit onto water / out of bounds. Cheap: one local neighbour query per unit.
func _apply_separation(delta: float) -> void:
	if world == null or not world.has_method("units_near"):
		return
	var neighbors: Array = world.units_near(global_position, SEPARATION_RADIUS, self)
	if neighbors.is_empty():
		return
	var push := Vector3.ZERO
	for other in neighbors:
		if other == null or not is_instance_valid(other):
			continue
		var ox: float = global_position.x - other.global_position.x
		var oz: float = global_position.z - other.global_position.z
		var d: float = sqrt(ox * ox + oz * oz)
		if d > 0.001:
			# Stronger the closer they are (linear falloff to 0 at SEPARATION_RADIUS).
			push += Vector3(ox / d, 0.0, oz / d) * ((SEPARATION_RADIUS - d) / SEPARATION_RADIUS)
		else:
			# Exactly coincident: pick a stable direction from the match entity ID so the pair splits apart.
			var a: float = deg_to_rad(float(sim_id % 360))
			push += Vector3(cos(a), 0.0, sin(a))
	if push.length_squared() < 0.000001:
		return
	var move: Vector3 = push.limit_length(1.0) * SEPARATION_SPEED * delta
	var nx: float = global_position.x + move.x
	var nz: float = global_position.z + move.z
	# Don't get shoved into the sea or off the map.
	if world.has_method("is_land_at") and not world.is_land_at(nx, nz):
		return
	if world.has_method("in_bounds") and not world.in_bounds(Vector3(nx, 0.0, nz)):
		return
	global_position.x = nx
	global_position.z = nz


func _tick_idle() -> void:
	# Fighters / heroes auto-acquire a nearby enemy. Throttled to ~5 Hz (a found target flips us out of
	# IDLE immediately, so the only thing the rate limits is the "nothing nearby" scan).
	if role == Role.VILLAGER:
		return
	if _aggro_cd > 0.0:
		return
	_aggro_cd = 0.2 + world.simulation_random() * 0.05  # ~5 Hz, jittered so units don't scan in lockstep
	if world != null and world.has_method("acquire_target"):
		var t = world.acquire_target(self, AGGRO_RADIUS)
		if t != null:
			combat_target = t
			state = State.ATTACK


## Returns the work-animation state to drive THIS frame (CHOP for wood/stone/metal, GATHER for food)
## while actually harvesting, or &"" while walking to the node / when there's nothing to harvest.
func _tick_gather(delta: float) -> StringName:
	if gather_node == null or not is_instance_valid(gather_node) or not gather_node.has_amount():
		# The node ran out — move on to the nearest node of the SAME resource and keep working. Only a
		# fresh command (which clears gather_res_kind) actually stops this worker.
		if not _seek_next_gather_node():
			gather_node = null
			state = State.IDLE
		return &""
	var node_pos: Vector3 = gather_node.global_position
	if global_position.distance_to(node_pos) > 1.4:
		_move_toward(node_pos, delta)
		return &""
	# Harvest into the per-kind load (mixing kinds up to CARRY_CAPACITY TOTAL). Only take as much as
	# there is room for, so the node isn't depleted past what the worker can actually carry off.
	var eff_cap: float = float(carry_capacity) * _aura_carry_mult()  # Carts DOUBLES the cap inside a camp aura
	var room: float = eff_cap - carried_total()
	if room <= 0.0:
		state = State.RETURN
		return &""
	var kind: int = gather_node.resource_type
	# A friendly camp / command-center AURA covering this spot speeds harvesting (camp +10%, command
	# center +20%); auras don't stack — the world returns the single strongest covering the worker.
	var aura_mult: float = world.harvest_multiplier_at(faction, global_position) if world != null and world.has_method("harvest_multiplier_at") else 1.0
	var got: float = gather_node.harvest(minf(gather_rate * aura_mult * delta, room))
	_add_carried(kind, got)
	record_harvest(got)  # XP + harvest counter for resources gathered
	if carried_total() >= eff_cap:
		state = State.RETURN
	return _work_action_for_kind(kind)


## The harvest animation for a resource kind: chopping/mining the hard resources (wood/stone/metal),
## a kneeling forage for food from bushes.
func _work_action_for_kind(kind: int) -> StringName:
	if kind == EILibrary.ResourceKind.FOOD:
		return HumanoidClipMap.GATHER
	return HumanoidClipMap.CHOP


func _tick_return(delta: float) -> void:
	# An explicit right-clicked drop-off (deposit-here order) takes precedence while it still accepts the
	# load; otherwise auto-pick the nearest camp / command center that accepts something we're carrying.
	var manual: bool = can_deposit_at(deposit_target)
	var camp = deposit_target if manual else _find_dropoff()
	if camp == null or not is_instance_valid(camp):
		# Nowhere to drop off — resume gathering if assigned, else idle (drop the dead deposit target).
		deposit_target = null
		state = State.GATHER if gather_res_kind >= 0 else State.IDLE
		return
	var camp_pos: Vector3 = camp.global_position
	# Stop at the camp's outer border so the worker drops off at the edge instead of walking into it.
	if global_position.distance_to(camp_pos) > camp.interaction_radius():
		_move_toward(camp_pos, delta)
		return
	# Deposit every carried kind the drop-off accepts (a camp / command center takes all four).
	_deposit_load(camp)
	# A drop-off that didn't accept everything (a dock takes only food) leaves a remainder — keep
	# returning to deposit it at the next accepting camp, so no carried resource is ever stranded.
	if has_carry() and _find_dropoff() != null:
		deposit_target = null
		return
	deposit_target = null
	# A manual deposit-here order ends idle; an auto-return resumes gathering.
	if manual:
		state = State.IDLE
		return
	# Resume gathering: the same node if it still has resources, else the nearest node of the same
	# kind. Only when none of that resource is left anywhere does the worker go idle.
	if gather_node != null and is_instance_valid(gather_node) and gather_node.has_amount():
		state = State.GATHER
	elif _seek_next_gather_node():
		state = State.GATHER
	else:
		gather_node = null
		state = State.IDLE


## Nearest finished friendly camp / command center that accepts at least one resource we're carrying.
func _find_dropoff():
	if world == null or not world.has_method("find_nearest_dropoff"):
		return null
	return world.find_nearest_dropoff(faction, carried_kinds(), global_position)


## Deposit every carried kind the drop-off building accepts into the faction economy, clearing each
## from the load. A camp / command center accepts all four, so a mixed load empties in one drop.
func _deposit_load(building) -> void:
	if building == null or not is_instance_valid(building) or world == null:
		return
	for k in carried_kinds():
		if not building.accepts_resource(k):
			continue
		var amt: int = int(round(carried_amount(k)))
		if amt > 0 and world.has_method("deposit"):
			world.deposit(faction, k, amt)
		carried.erase(k)


## Point gather_node at the nearest still-stocked node of the kind this unit is assigned to. Returns
## true if one was found (the unit keeps gathering), false when that resource is exhausted map-wide.
func _seek_next_gather_node() -> bool:
	if world == null or gather_res_kind < 0 or not world.has_method("nearest_resource_node"):
		return false
	var node = world.nearest_resource_node(global_position, gather_res_kind)
	if node == null or not is_instance_valid(node):
		return false
	gather_node = node
	return true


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
	# Against a building, stop at its outer border (so melee units don't clip toward the centre); a
	# ranged unit already standing beyond that border keeps its full range.
	var stop_dist: float = attack_range
	if combat_target is EIBuilding:
		stop_dist = maxf(attack_range, combat_target.interaction_radius())
	if dist > stop_dist:
		_move_toward(tpos, delta)
		return
	# In range — face and fire on cooldown.
	if _attack_cd <= 0.0:
		if _animator != null:
			_animator.request_action(HumanoidClipMap.THROW)
		_deal_attack(combat_target)
		_attack_cd = ATTACK_BASE_COOLDOWN


## Apply an attack to `target`: a ranged/spell unit lobs a homing EIProjectile (visible shot; damage
## lands on arrival), while a melee unit deals its damage instantly. Either way the target's take_hit
## flashes a red hit spark so the player can see combat connecting.
func _deal_attack(target) -> void:
	if target == null or not is_instance_valid(target):
		return
	if is_ranged_attacker and world != null and world.has_method("spawn_projectile"):
		var color: Color = _projectile_color()
		var muzzle: Vector3 = global_position + Vector3(0.0, 1.0, 0.0)
		world.spawn_projectile(muzzle, target, attack_damage, color, self)
	else:
		target.take_hit(attack_damage, self)


## The bolt colour for this unit's ranged shot: the on-hit element's palette core colour for a real
## elemental attack, else the faction fill colour so ordinary physical shots still read as "ours vs
## theirs". Cosmetic only — the shot's damage is unchanged.
func _projectile_color() -> Color:
	var el: int = CardStatProfile.element(definition)
	if el != Constants.ElementType.PHYSICAL:
		return ElementPalette.for_element(el).core_color()
	return EILibrary.faction_fill_color(faction)


## Walk to the target garrison building; only enter once actually INSIDE its footprint.
func _tick_garrison_move(delta: float) -> void:
	var b = garrison_target
	if b == null or not is_instance_valid(b) or not b.can_garrison(self):
		garrison_target = null
		state = State.IDLE
		return
	var bpos: Vector3 = b.global_position
	var dist: float = Vector3(bpos.x - global_position.x, 0.0, bpos.z - global_position.z).length()
	if dist > b.garrison_radius() + 0.3:
		_move_toward(bpos, delta)
		return
	# Inside the host → garrison (enter_garrison hides + freezes the unit).
	garrison_target = null
	if not b.garrison(self):
		state = State.IDLE


## Walk to the build target and work on it: add 1 construction progress/sec while it's a ghost, or
## repair it (REPAIR_RATE HP/sec) once finished-but-damaged. When there's nothing left to do here,
## chain to the nearest friendly construction site in sight (so builders keep building), else idle.
## Returns HumanoidClipMap.BUILD while actually building/repairing this frame (so the unit kneels to
## work), or &"" while walking to the site / when there's nothing left to do here.
func _tick_build(delta: float) -> StringName:
	var b = build_target
	if b == null or not is_instance_valid(b) or _build_target_done(b):
		_finish_build_step()
		return &""
	var bpos: Vector3 = b.global_position
	var dist: float = Vector3(bpos.x - global_position.x, 0.0, bpos.z - global_position.z).length()
	# Work from the outer border (interaction_radius == footprint + pad) rather than clipping inside.
	if dist > b.interaction_radius():
		_move_toward(bpos, delta)
		return &""
	if b.under_construction:
		b.register_builder(self)  # so this unit earns construct XP when the building finishes
		b.add_build_progress(delta * build_rate)
	else:
		b.add_repair(EILibrary.REPAIR_RATE * delta * build_rate)
	if not is_instance_valid(b) or _build_target_done(b):
		_finish_build_step()
	return HumanoidClipMap.BUILD


## A build target needs no more work once it's neither under construction nor damaged.
func _build_target_done(b) -> bool:
	return not b.under_construction and not b.needs_repair()


## Finished with the current build/repair: continue to a nearby construction site (within sight) so a
## builder doesn't down tools next to more unbuilt structures; go idle only when none is in range.
func _finish_build_step() -> void:
	if _seek_nearby_construction():
		return
	build_target = null
	state = State.IDLE


## Point build_target at the nearest friendly building still under construction within sight (only
## construction, not repair). Returns true (and stays in BUILD) if one was found.
func _seek_nearby_construction() -> bool:
	if world == null or not world.has_method("nearest_construction"):
		return false
	var next = world.nearest_construction(faction, global_position, BUILD_CONTINUE_RADIUS, build_target)
	if next == null or not is_instance_valid(next):
		return false
	build_target = next
	state = State.BUILD
	return true


# ---------------------------------------------------------------------------
# Ship tick (water unit: auto-fire scaling with garrison, fishing, water-locked movement)
# ---------------------------------------------------------------------------

func _tick_ship(delta: float) -> void:
	_prune_hosted()
	_tick_ship_fire(delta)
	match state:
		State.MOVE:
			if _move_toward(move_target, delta):
				state = State.IDLE
		State.FISH:
			_tick_fish(delta)
		State.RETURN:
			_tick_ship_return(delta)
		_:
			pass
	_stick_to_water()
	# Keep the fishing disc/ring in sync with the live state + selection (e.g. a move order ends fishing).
	_update_fish_indicator()


## One base shot per fire_window plus one extra per garrisoned unit → (1 + hosted) shots/fire_window.
## The bank-and-fire loop lives in the shared EIFireControl (the window guard is handled there).
func _tick_ship_fire(delta: float) -> void:
	if ship_def == null:
		return
	_fire.tick(delta, float(1 + hosted.size()), ship_def.fire_window, _fire_ship_projectile)


func _fire_ship_projectile() -> bool:
	if world == null or not world.has_method("acquire_enemy_unit"):
		return false
	var target = world.acquire_enemy_unit(faction, global_position, attack_range)
	if target == null or not is_instance_valid(target):
		return false
	if world.has_method("spawn_projectile"):
		var color: Color = _projectile_color()
		var muzzle: Vector3 = global_position + Vector3(0.0, _ship_height + 0.4, 0.0)
		world.spawn_projectile(muzzle, target, attack_damage, color, self)
	return true


## Fishing: hold position at the fishing spot and fill with food up to capacity, then go deposit.
func _tick_fish(delta: float) -> void:
	if ship_def == null or not ship_def.can_fish:
		state = State.IDLE
		_update_fish_indicator()
		return
	var to_spot := Vector3(fish_point.x - global_position.x, 0.0, fish_point.z - global_position.z)
	if to_spot.length() > 1.2:
		_move_toward(fish_point, delta)
		return
	var before: float = carried_amount(EILibrary.ResourceKind.FOOD)
	var caught: float = minf(before + fish_rate * delta, float(fish_capacity))
	carried[EILibrary.ResourceKind.FOOD] = caught
	record_harvest(caught - before)  # XP + harvest counter for fish caught
	if caught >= float(fish_capacity):
		state = State.RETURN


## Carry a full hold of fish back to the nearest dock, deposit it, then resume fishing.
func _tick_ship_return(delta: float) -> void:
	var dock = null
	if world != null and world.has_method("find_nearest_dock"):
		dock = world.find_nearest_dock(faction, global_position)
	if dock == null or not is_instance_valid(dock):
		state = State.FISH  # nowhere to deposit — keep the catch and resume
		return
	var dpos: Vector3 = dock.global_position
	if Vector3(dpos.x - global_position.x, 0.0, dpos.z - global_position.z).length() > dock.garrison_radius() + 1.5:
		_move_toward(dpos, delta)
		return
	var amount: int = int(round(carried_amount(EILibrary.ResourceKind.FOOD)))
	if world.has_method("deposit"):
		world.deposit(faction, EILibrary.ResourceKind.FOOD, amount)
	if world.has_method("spawn_floating_text"):
		world.spawn_floating_text(global_position + Vector3(0.0, _ship_height + 1.0, 0.0),
			"+%d Food" % amount, EILibrary.RESOURCE_COLORS.get(EILibrary.ResourceKind.FOOD, Color.WHITE))
	_clear_carried()
	state = State.FISH  # FISH paths back to fish_point


## Ships float at the waterline regardless of the seabed below them.
func _stick_to_water() -> void:
	global_position.y = EITerrain.WATER_LEVEL - SHIP_DRAFT


# ---------------------------------------------------------------------------
# Movement helpers
# ---------------------------------------------------------------------------

## Move-speed multiplier from a friendly camp/CC aura covering this unit's position (Dirt/Cobblestone
## Roads). 1.0 for ships (sea units never stand in a land camp aura) and when no aura-move research exists.
func _aura_move_mult() -> float:
	if is_ship or world == null or not world.has_method("aura_move_multiplier_at"):
		return 1.0
	return world.aura_move_multiplier_at(faction, global_position)


## Carry-capacity multiplier from a friendly camp/CC aura covering this unit (Carts). 1.0 when none.
func _aura_carry_mult() -> float:
	if world == null or not world.has_method("aura_carry_multiplier_at"):
		return 1.0
	return world.aura_carry_multiplier_at(faction, global_position)


## Steer toward target on the XZ plane. Returns true once arrived.
func _move_toward(target: Vector3, delta: float) -> bool:
	var to := Vector3(target.x - global_position.x, 0.0, target.z - global_position.z)
	var d: float = to.length()
	if d <= ARRIVE_EPS:
		return true
	var step: float = move_speed * _aura_move_mult() * delta
	var dir := to / d
	var move: Vector3 = dir * minf(step, d)
	var next: Vector3 = global_position + move
	# Land units never travel on water (only dock ships sail). If the next step would enter the sea,
	# slide along the coast instead; if even that is water, the worker is blocked at the shoreline —
	# treat that as "arrived" so a MOVE order resolves rather than spinning at the water's edge.
	if not is_ship and world != null and world.has_method("is_land_at") and not world.is_land_at(next.x, next.z):
		next = _coast_slide(move)
		if next.is_equal_approx(global_position):
			return true
	global_position = next
	# Face direction of travel.
	if dir.length() > 0.01:
		look_at(global_position + dir, Vector3.UP)
	return d - step <= ARRIVE_EPS


## A blocked-by-water step for a land unit: keep whichever single axis of the move stays on land so
## the unit can follow a coastline. Returns the current position unchanged when both axes are water.
func _coast_slide(move: Vector3) -> Vector3:
	var x_only := Vector3(global_position.x + move.x, global_position.y, global_position.z)
	if world.is_land_at(x_only.x, x_only.z):
		return x_only
	var z_only := Vector3(global_position.x, global_position.y, global_position.z + move.z)
	if world.is_land_at(z_only.x, z_only.z):
		return z_only
	return global_position


func _stick_to_ground() -> void:
	if world != null and world.has_method("get_height_at"):
		global_position.y = world.get_height_at(global_position.x, global_position.z)
