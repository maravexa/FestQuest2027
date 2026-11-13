## EIBuilding — a placed RTS building (command center, barracks, camp, outpost, farm, tent) in the
## 3D world.
##
## Construction is driven by UNITS, not a timer: a freshly placed building is a translucent ghost at
## 1 HP and 0 progress; every unit told to build it adds 1 progress/sec (no builder cap). As progress
## rises the model "loads up from the ground" (a wipe reveal) and its HP climbs in proportion until,
## at full progress, it solidifies at full HP. Damaged buildings darken under a black overlay. The
## command center / barracks run a production queue (villagers / fighters); farms harvest food on a
## slow 60 s cycle shown by a circular timer; outposts fire per garrisoned fighter.
class_name EIBuilding
extends Node3D

## Stable identity within the owned match; never a process instance ID.
var sim_id: int = 0

## Gap (world units) between the building's footprint and its faction-colored perimeter border. Units
## stop here (instead of clipping toward the centre) when attacking / dropping resources / building, so
## the border ring also marks where interactions land.
const PERIMETER_PADDING: float = 1.0

var def: EIBuildingDef = null
var faction: int = 0
var is_player: bool = false
var world = null  # EIWorld

## A per-match RENAME alias the player can give this building (""=use the faction-resolved name). Lives
## only on the live instance, so it resets every new skirmish — a lightweight in-match label.
var alias: String = ""
## Units that contributed labour while this building was under construction (id → EIUnit). Each earns
## construct XP when the building finishes. Cleared on completion.
var _build_contributors: Dictionary = {}
## Enemy units that have damaged this building (id → EIUnit). Each earns destroy XP when it falls.
var _damage_contributors: Dictionary = {}

## Fog of war: set true the first time this building enters the player's CURRENT vision. An enemy
## building is only revealed (and then kept as a sticky map-memory snapshot) once it has actually been
## SEEN — not merely because the ground under it was explored before the enemy built it there. See
## EIWorld._apply_fog_visibility.
var ever_seen: bool = false

var max_hp: int = 400
var current_hp: int = 400
## Accumulated unrepaired damage; current HP = (progress-scaled ceiling) − this.
var _damage: int = 0
## Fractional repair carried between frames (units repair EILibrary.REPAIR_RATE HP/sec each, applied
## as whole HP off _damage). See add_repair / needs_repair.
var _repair_accum: float = 0.0

var under_construction: bool = true
## Labour required to finish; build_progress climbs toward it at 1/sec per builder.
var build_cost: float = 20.0
var build_progress: float = 0.0

## Upgrade level (1 → civ level; barracks caps at 3). Every building can be levelled now.
var level: int = 1
## True while a timed level-up is in progress (drives the button's progress bar).
var leveling: bool = false
var level_remaining: float = 0.0
var _level_total: float = 0.0

## Production queue entries: {card: CardDefinition, time: float, pop: int}
var _queue: Array[Dictionary] = []
var _produce_remaining: float = 0.0
## Build time of the unit currently in production (for the progress ring's 0→1 fraction).
var _produce_total: float = 0.0
## The single unified in-world progress donut for this building (lazily created). One donut shows
## whichever timed task is active, colored per task (build/repair=orange, level=purple, research=blue,
## production=grey + queued count, farm harvest=green). See _refresh_world_progress.
var _world_progress = null  # EIRadialProgress
## Counts down while units are actively repairing this finished building (re-armed in add_repair), so
## the orange repair ring shows only during active repair rather than on every damaged building.
var _repair_active_t: float = 0.0

## A secondary timed task QUEUED to start once the current production finishes (one progress bar at a
## time). &"level_up" for any building, &"research" for the command center, &"" for none. Toggled from
## the building popup while it is producing units; fired by _try_start_queued_task when production ends.
var queued_task: StringName = &""
## Where freshly produced units are told to gather/stand.
var rally_point: Vector3 = Vector3.ZERO
## Dock only: the seaward water point where produced ships appear.
var water_spawn: Vector3 = Vector3.ZERO
## Triangle marker shown at a custom rally point (lazily created). Only shown while this building is
## SELECTED (its popup is open) — it pops back in on reselect, instead of staying permanently visible.
var _rally_flag = null  # EIRallyFlag

## Camp → Command Center conversion: a max-level camp can UPGRADE into a command center over
## EILibrary.CAMP_TO_CC_SECONDS (60 s). On completion the world replaces this camp with a fresh level-1
## command center (EIWorld.convert_camp_to_command_center). Blocks other timed tasks while it runs.
var converting_to_cc: bool = false
var cc_convert_remaining: float = 0.0
var _cc_convert_total: float = 0.0

## Translucent faction-colored AURA disc (a fishing-circle-style ring on the ground) for camps / command
## centers; its radius grows with the building's aura level. Lazily built; -1 = not yet sized.
var _aura_disc: MeshInstance3D = null
var _aura_level_applied: int = -1

## Units garrisoned inside (outpost = fighters, farm = villagers).
var garrisoned: Array = []
## Shared shot accumulator (outpost fire scales with garrison count) — see EIFireControl.
var _fire := EIFireControl.new()
## Farm harvest timer (0 → harvest_interval), advanced only while villagers are garrisoned.
var _food_cycle: float = 0.0

var selected: bool = false
var _model: Node3D = null
var _model_height: float = 2.0
## Authored GLB art (a holder Node3D wrapping the fitted model) that REPLACES the primitive body when
## the building has art for its faction + level; null keeps the primitive (fallback-safe).
var _skin: Node3D = null
## The level the current _skin was built for (-1 = none yet), so _process can re-skin on a level / civ
## change. The command center's art tracks the civilization level; every other building's its own level.
var _skin_level_applied: int = -1
var _body: MeshInstance3D = null
var _outline: MeshInstance3D = null
var _orig_body_mat: Material = null
var _construct_mat: ShaderMaterial = null
var _damage_overlay: MeshInstance3D = null
var _select_ring: MeshInstance3D = null
## Translucent faction-colored ring on the ground at the interaction border. Hidden by default; the
## match controller shows it on hover and shows every building's while placing (see set_perimeter_visible).
var _perimeter_ring: MeshInstance3D = null


func setup(building_def: EIBuildingDef, faction_id: int, player_owned: bool, world_ref, instant: bool = false) -> void:
	def = building_def
	faction = faction_id
	is_player = player_owned
	world = world_ref
	max_hp = building_def.hp
	build_cost = maxf(building_def.build_cost, 0.0)
	level = 1
	_damage = 0
	under_construction = not instant
	build_progress = build_cost if instant else 0.0
	rally_point = global_position
	_build_visual()
	_apply_hp()  # 1 HP at progress 0 → full HP when complete
	if under_construction:
		_begin_construction_visual()
	else:
		_apply_finished()


# ---------------------------------------------------------------------------
# Visual
# ---------------------------------------------------------------------------

func _build_visual() -> void:
	var fill: Color = EILibrary.faction_fill_color(faction)
	var edge: Color = Color(0.85, 0.85, 0.85)
	var size: float = def.footprint
	_model_height = def.model_height if def.model_height > 0.0 else size * 1.2
	_model = UnitModelFactory.build_primitive(def.model_shape, fill, edge, _model_height, size)
	add_child(_model)
	_body = _model.get_node_or_null("Body") as MeshInstance3D
	_outline = _model.get_node_or_null("Outline") as MeshInstance3D
	if _body != null:
		_orig_body_mat = _body.material_override
	_build_damage_overlay()
	_select_ring = _make_select_ring(size + 0.4)
	add_child(_select_ring)
	_select_ring.visible = false
	_apply_model_skin()


## The level used to pick this building's rarity TIER (popup border color, art tier): its own level
## normally, or — for the command center, which advances the whole CIVILIZATION rather than levelling as
## a building — the current civilization level.
func rarity_level() -> int:
	return _skin_level()


## The art tier to show: the building's own level normally, or — for the command center, which advances
## the whole CIVILIZATION rather than levelling as a building — the current civilization level.
func _skin_level() -> int:
	if def != null and def.is_command_center:
		return _civ_level()
	return level


## Dress this building with its authored GLB art for the current faction + level, replacing the
## primitive body/outline. A no-op (keeps the primitive) when the building has no art set or the model
## can't load, so a stripped empire_icon/assets still renders. Re-called from _process when the level
## (or, for the command center, the civ tier) changes, and during construction the art rises from the
## ground (its Y scale is driven by build progress in _update_construction_visual).
func _apply_model_skin() -> void:
	if def == null:
		return
	var lv: int = _skin_level()
	var path: String = EILibrary.building_model_path(def.id, faction, lv)
	if path == "":
		return
	var model: Node3D = ModelMeshBuilder.build_fitted(path, _model_height, 0.0, 1.0)
	if model == null:
		return  # keep the primitive (fallback-safe)
	if _skin != null and is_instance_valid(_skin):
		_skin.queue_free()
	_skin = Node3D.new()
	_skin.name = "Skin"
	add_child(_skin)
	_skin.add_child(model)
	# Paint the authored GLB with this faction's colors (its `Main`/`Secondary` material slots), so one
	# saved model serves every faction. A no-op for art without convention-named materials. See
	# EIFactionPainter — this is what lets per-faction building art be a single recolored asset.
	EIFactionPainter.paint(model, faction)
	_skin_level_applied = lv
	# The primitive body/outline are replaced by the art. They stay in the tree (hidden): the damage
	# overlay copies the body mesh, and construction/finish bookkeeping still toggles them harmlessly.
	if _body != null:
		_body.visible = false
	if _outline != null:
		_outline.visible = false
	# Mid-construction the art is revealed bottom-up by its Y scale; a finished building shows it full.
	_skin.scale.y = maxf(build_fraction(), 0.001) if under_construction else 1.0


func _make_select_ring(radius: float) -> MeshInstance3D:
	var torus := TorusMesh.new()
	torus.inner_radius = radius
	torus.outer_radius = radius + 0.18
	torus.rings = 16
	torus.ring_segments = 6
	var mi := MeshInstance3D.new()
	mi.mesh = torus
	mi.position = Vector3(0.0, 0.05, 0.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.2, 1.0, 0.3) if is_player else Color(1.0, 0.3, 0.2)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = mat
	return mi


## A black, slightly-inflated copy of the body that fades in as the building loses HP (max 80%).
func _build_damage_overlay() -> void:
	if _body == null or _body.mesh == null:
		return
	_damage_overlay = MeshInstance3D.new()
	_damage_overlay.mesh = _body.mesh
	_damage_overlay.position = _body.position
	_damage_overlay.scale = Vector3.ONE * 1.04
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.0, 0.0, 0.0, 0.0)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_damage_overlay.material_override = mat
	_model.add_child(_damage_overlay)
	_damage_overlay.visible = false


func set_selected(v: bool) -> void:
	selected = v
	if _select_ring != null:
		_select_ring.visible = v
	# The rally flag is only shown while the building is selected — it pops back in on reselect.
	if _rally_flag != null:
		_rally_flag.visible = has_rally() and selected


# ---------------------------------------------------------------------------
# Construction (builder-driven; the building never advances itself)
# ---------------------------------------------------------------------------

## 0 → 1 fraction of construction completed.
func build_fraction() -> float:
	return 1.0 if build_cost <= 0.0 else clampf(build_progress / build_cost, 0.0, 1.0)


## Add construction labour (called once/frame by each builder; amount = delta → 1/sec per builder).
func add_build_progress(amount: float) -> void:
	if not under_construction:
		return
	build_progress = minf(build_progress + maxf(amount, 0.0), build_cost)
	_apply_hp()
	if current_hp <= 0:
		_die()
		return
	_update_construction_visual()
	if build_progress >= build_cost:
		_finish_construction()


func _begin_construction_visual() -> void:
	if _body != null:
		_construct_mat = _make_construction_material()
		_body.material_override = _construct_mat
	if _outline != null:
		_outline.visible = false
	if _damage_overlay != null:
		_damage_overlay.visible = false
	# No % text label — the in-world progress donut (orange, _refresh_world_progress) shows build progress.
	_update_construction_visual()


func _update_construction_visual() -> void:
	var frac: float = build_fraction()
	if _construct_mat != null:
		_construct_mat.set_shader_parameter("progress", frac)
	if _skin != null:
		_skin.scale.y = maxf(frac, 0.001)  # the art rises from the ground as the building is built


func _finish_construction() -> void:
	under_construction = false
	build_progress = build_cost
	_award_build_xp()  # every unit that helped build it earns construct XP
	if _body != null:
		_body.material_override = _orig_body_mat
	if _outline != null:
		_outline.visible = true
	_construct_mat = null
	# With authored art, the primitive body/outline stay hidden (the GLB replaces them) and the art
	# snaps to full height; otherwise the primitive (just un-hidden above) is the finished look.
	if _skin != null:
		_skin.scale.y = 1.0
		if _body != null:
			_body.visible = false
		if _outline != null:
			_outline.visible = false
	_apply_hp()
	_apply_finished()


func _make_construction_material() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = _CONSTRUCT_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("fill_color", EILibrary.faction_fill_color(faction))
	mat.set_shader_parameter("progress", 0.0)
	mat.set_shader_parameter("half_height", maxf(_model_height * 0.5, 0.01))
	mat.set_shader_parameter("ghost_alpha", 0.28)
	return mat


# A ground-up "wipe" reveal: fragments below progress*height are solid; above, a faint ghost.
const _CONSTRUCT_SHADER := """shader_type spatial;
render_mode cull_back, depth_draw_opaque;

uniform vec4 fill_color : source_color = vec4(0.5, 0.5, 0.5, 1.0);
uniform float progress = 0.0;
uniform float half_height = 1.0;
uniform float ghost_alpha = 0.28;

varying float v_y;

void vertex() {
	v_y = VERTEX.y;
}

void fragment() {
	float t = clamp((v_y + half_height) / max(2.0 * half_height, 0.0001), 0.0, 1.0);
	ALBEDO = fill_color.rgb;
	ROUGHNESS = 0.9;
	ALPHA = (t <= progress) ? 1.0 : ghost_alpha;
}
"""


# ---------------------------------------------------------------------------
# HP (scales with build progress; damage tracked separately so building repairs it forward)
# ---------------------------------------------------------------------------

func _apply_hp() -> void:
	var ceiling: int = max_hp if not under_construction else maxi(1, int(round(float(max_hp) * build_fraction())))
	current_hp = ceiling - _damage
	_update_damage_overlay()


func is_alive() -> bool:
	return current_hp > 0


func take_hit(dmg: int, attacker = null) -> void:
	if dmg > 0 and world != null and world.has_method("spawn_hit_spark"):
		world.spawn_hit_spark(global_position + Vector3(0.0, _model_height * 0.5, 0.0))
	var dealt: int = clampi(maxi(dmg, 0), 0, maxi(current_hp, 0))  # damage that actually landed (no overkill)
	if world != null and world.has_method("notify_hit"): world.notify_hit(self, dealt, attacker)
	_damage += maxi(dmg, 0)
	_credit_attacker(attacker, dealt)
	_apply_hp()
	if current_hp <= 0:
		_die()


## Credit an ENEMY unit attacker with damage XP now, and remember it as a destroy contributor (it earns
## the destroy bonus when this building falls). Building attackers (an outpost) never level → skipped.
func _credit_attacker(attacker, dealt: int) -> void:
	if attacker == null or not is_instance_valid(attacker) or not (attacker is EIUnit):
		return
	if not attacker.earns_xp() or attacker.faction == faction:
		return
	if dealt > 0:
		attacker.record_damage(dealt)
	_damage_contributors[attacker.sim_id] = attacker


## Register a unit as a construction contributor (called each frame a builder adds labour while this
## building is a ghost) so it earns construct XP when the building finishes.
func register_builder(unit) -> void:
	if under_construction and unit != null and is_instance_valid(unit) and unit is EIUnit:
		_build_contributors[unit.sim_id] = unit


## Award the construct-help XP to every still-living unit that helped build this building (called once on
## completion), then clear the set.
func _award_build_xp() -> void:
	for id in _build_contributors:
		var u = _build_contributors[id]
		if u != null and is_instance_valid(u) and u.is_alive():
			u.record_build_help()
	_build_contributors.clear()


## Award the destroy-help XP to every still-living enemy unit that damaged this building (called when it
## falls), then clear the set.
func _award_destroy_xp() -> void:
	for id in _damage_contributors:
		var u = _damage_contributors[id]
		if u != null and is_instance_valid(u) and u.is_alive():
			u.record_destroy_help()
	_damage_contributors.clear()


## The building's display label: the player's per-match RENAME alias when set, else its faction-resolved
## name.
func display_name() -> String:
	return alias if alias != "" else EILibrary.display_name_for(def, faction)


## True if this finished building has taken damage a unit could repair (not while still building).
func needs_repair() -> bool:
	return not under_construction and _damage > 0


## Repair the building forward by `amount` HP (callers pass EILibrary.REPAIR_RATE * delta per builder,
## so N units repair at 3·N HP/sec). Accumulates fractional repair and applies it as whole HP off the
## tracked damage; no effect while under construction or already at full HP.
func add_repair(amount: float) -> void:
	if under_construction or _damage <= 0:
		return
	if amount > 0.0:
		_repair_active_t = 0.3  # keep the orange repair ring lit while builders are actively healing it
	_repair_accum += maxf(amount, 0.0)
	var whole: int = int(floor(_repair_accum))
	if whole <= 0:
		return
	_repair_accum -= float(whole)
	_damage = maxi(_damage - whole, 0)
	_apply_hp()


## Fade the black overlay in with damage (0 at full HP → 0.8 alpha as it nears destruction). Hidden
## during construction (the ghost/wipe visual owns the look then).
func _update_damage_overlay() -> void:
	if _damage_overlay == null:
		return
	if under_construction or max_hp <= 0:
		_damage_overlay.visible = false
		return
	var dmg_frac: float = clampf(1.0 - float(maxi(current_hp, 0)) / float(max_hp), 0.0, 1.0)
	var a: float = dmg_frac * 0.8
	var mat := _damage_overlay.material_override as StandardMaterial3D
	if mat != null:
		mat.albedo_color = Color(0.0, 0.0, 0.0, a)
	_damage_overlay.visible = a > 0.02


func _die() -> void:
	_award_destroy_xp()  # every enemy unit that damaged it earns destroy XP
	_release_garrison()
	if world != null and world.has_method("report_building_died"):
		world.report_building_died(self)
	queue_free()


func is_command_center() -> bool:
	return def != null and def.is_command_center


func is_barracks() -> bool:
	return def != null and def.is_barracks


func is_dock() -> bool:
	return def != null and def.is_dock


## True if this building produces units (command center, barracks, or dock) — it supports a rally point.
func produces_units() -> bool:
	return def != null and (def.is_command_center or def.is_barracks or def.spawns_ships)


## True if this FINISHED building is a resource drop-off for `kind` — a command center (accepts all
## four) or a camp / dock whose def lists it. Drives the carrying worker's deposit-here right-click and
## its auto-return. A ghost (under construction) accepts nothing.
func accepts_resource(kind: int) -> bool:
	if def == null or under_construction:
		return false
	return is_command_center() or kind in def.accepts_resources


func set_water_spawn(pos: Vector3) -> void:
	water_spawn = pos


## Reach (world units) a unit must be within to garrison this host — parallels a ship's radius so the
## same garrison-walk code works for buildings and ships.
func garrison_radius() -> float:
	return def.footprint if def != null else 1.0


## Distance from the building's centre at which units stop to attack it / drop resources off / build it
## — the footprint plus a small pad so they halt at the outside border instead of clipping toward the
## centre. The faction-colored perimeter ring is drawn at exactly this radius.
func interaction_radius() -> float:
	return (def.footprint if def != null else 1.0) + PERIMETER_PADDING


## Show/hide the translucent faction-colored perimeter border (built on first use). Hidden by default;
## the match controller reveals it on hover and reveals every building's while placing a new building.
func set_perimeter_visible(v: bool) -> void:
	if v and _perimeter_ring == null:
		_perimeter_ring = _make_perimeter_ring()
		add_child(_perimeter_ring)
	if _perimeter_ring != null:
		_perimeter_ring.visible = v


## A flat, translucent faction-colored ring on the ground at interaction_radius() (one low-poly torus,
## unshaded — cheap and Compatibility-renderer friendly).
func _make_perimeter_ring() -> MeshInstance3D:
	var r: float = interaction_radius()
	var torus := TorusMesh.new()
	torus.inner_radius = maxf(r - 0.14, 0.05)
	torus.outer_radius = r + 0.08
	torus.rings = 24
	torus.ring_segments = 6
	var mi := MeshInstance3D.new()
	mi.mesh = torus
	mi.position = Vector3(0.0, 0.06, 0.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var fill: Color = EILibrary.faction_fill_color(faction)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(fill.r, fill.g, fill.b, 0.45)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	return mi


# ---------------------------------------------------------------------------
# Harvest aura (camps + command centers speed nearby gathering)
# ---------------------------------------------------------------------------

## Harvest-speed bonus this building's aura grants friendly units gathering within it: camps +10%,
## command centers +20%, everything else none.
func aura_bonus() -> float:
	if def == null:
		return 0.0
	if def.is_command_center:
		return EILibrary.COMMAND_CENTER_AURA_BONUS
	if def.id == &"camp":
		return EILibrary.CAMP_AURA_BONUS
	return 0.0


## The 1–8 "aura level" sizing the field: a camp's own building level (1–4); a command center is sized as
## a level-5–8 camp, tracking the civilization level (so its aura grows with the civ). 0 = no aura.
func aura_level() -> int:
	if def == null:
		return 0
	if def.is_command_center:
		return _civ_level() + 4
	if def.id == &"camp":
		return level
	return 0


func has_aura() -> bool:
	return aura_bonus() > 0.0


## The aura field radius (world units), grown from the aura level. 0 when the building has no aura.
func aura_radius() -> float:
	return EILibrary.aura_radius_for_level(aura_level()) if has_aura() else 0.0


## Keep the translucent ground aura disc present + sized to the current aura level (rebuilt only when the
## level changes). Hidden while the building has no aura or is still under construction.
func _refresh_aura_visual() -> void:
	if not has_aura() or under_construction:
		if _aura_disc != null:
			_aura_disc.visible = false
		return
	if _aura_disc == null:
		_aura_disc = _make_aura_disc()
		add_child(_aura_disc)
	_aura_disc.visible = true
	var lv: int = aura_level()
	if lv != _aura_level_applied:
		_aura_level_applied = lv
		var r: float = aura_radius()
		_aura_disc.scale = Vector3(r, 1.0, r)  # a unit-radius disc scaled to the aura radius


## A flat, translucent faction-colored disc (radius 1, scaled to the aura radius) lying on the ground —
## the fishing-circle-style aura field. One low-poly unshaded cylinder, no shadow.
func _make_aura_disc() -> MeshInstance3D:
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.0
	cyl.bottom_radius = 1.0
	cyl.height = 0.05
	cyl.radial_segments = 16
	cyl.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = cyl
	mi.position = Vector3(0.0, 0.07, 0.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var fill: Color = EILibrary.faction_fill_color(faction)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(fill.r, fill.g, fill.b, 0.12)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	return mi


# ---------------------------------------------------------------------------
# Rally point (producer buildings: command center / barracks / dock)
# ---------------------------------------------------------------------------

## True once the player has set a rally point away from the building itself.
func has_rally() -> bool:
	return rally_point.distance_to(global_position) > 0.5


## Set the rally point freshly produced units move to, and drop a triangle marker there.
func set_rally_point(pos: Vector3) -> void:
	rally_point = pos
	_update_rally_flag()


func _update_rally_flag() -> void:
	if _rally_flag == null:
		_rally_flag = EIRallyFlag.new()
		add_child(_rally_flag)
		_rally_flag.set_color(Color(0.2, 1.0, 0.4) if is_player else Color(1.0, 0.4, 0.2))
	_rally_flag.global_position = rally_point
	# Only visible while selected (popup open) — so setting a rally point shows the flag immediately, and
	# deselecting hides it.
	_rally_flag.visible = has_rally() and selected


# ---------------------------------------------------------------------------
# Upgrade (every building levels up — capped at the civilization level, takes time)
# ---------------------------------------------------------------------------

## Highest level this building may reach right now: its own ceiling, clamped to the civ level. The
## command center isn't levelled this way (it advances the whole civilization), so it never upgrades.
func effective_max_level() -> int:
	if def == null or def.is_command_center:
		return 1
	return mini(def.max_level, _civ_level())


## The owning faction's current civilization level (1-based), used as the building-level cap.
func _civ_level() -> int:
	if world == null or not world.has_method("faction_state"):
		return 1
	var fs = world.faction_state(faction)
	if fs == null or fs.civ == null:
		return 1
	return fs.civ.civ_level()


## A building may only run ONE timed task at a time (one progress bar): it can't start a level-up
## while it is producing a unit, and can_produce() blocks production while it is levelling. (The
## command center's research-vs-spawn exclusion is enforced in EIFactionState, since research is
## civ-wide state.)
func can_upgrade() -> bool:
	return def != null and not def.is_command_center and not under_construction \
		and not leveling and not converting_to_cc and not is_producing() and level < effective_max_level()


## True if this building may START producing a unit right now: finished, and not mid level-up (so a
## level-up and a spawn never run their progress bars at the same time on one building).
func can_produce() -> bool:
	return not under_construction and not leveling


## True when this building is at its own ceiling regardless of civ level (no further upgrade ever).
func at_max_level() -> bool:
	return def != null and level >= def.max_level


func upgrade_cost() -> Dictionary:
	if def == null:
		return {}
	return EILibrary.upgrade_cost(def.id, level)


## Begin a timed level-up (the caller spends the resources first). Returns true if it started; the
## level actually rises when the timer completes (see _finish_upgrade), so the button can show a
## progress bar over EILibrary.BUILDING_LEVEL_SECONDS.
func start_upgrade() -> bool:
	if not can_upgrade():
		return false
	leveling = true
	level_remaining = EILibrary.BUILDING_LEVEL_SECONDS
	_level_total = EILibrary.BUILDING_LEVEL_SECONDS
	return true


## 0 → 1 fraction of the in-progress level-up (0 when not levelling).
func level_up_fraction() -> float:
	if not leveling or _level_total <= 0.0:
		return 0.0
	return clampf(1.0 - level_remaining / _level_total, 0.0, 1.0)


## Complete the level-up: raise the level and reinforce the structure (more HP, fully repaired). The
## barracks additionally unlocks its next gated unit (the roster reads `level`); a tent (or any
## pop-providing building) grants its pop_provided again, so each tent level adds +5 to the pop cap.
func _finish_upgrade() -> void:
	leveling = false
	level += 1
	max_hp = int(round(float(def.hp) * (1.0 + 0.25 * float(level - 1))))
	_damage = 0
	_repair_accum = 0.0
	_apply_hp()
	if def.pop_provided > 0 and world != null and world.has_method("grant_building_pop"):
		world.grant_building_pop(self)


# ---------------------------------------------------------------------------
# Camp → Command Center conversion (a max-level camp upgrades into a command center over 60 s)
# ---------------------------------------------------------------------------

## True if this is a finished, max-level camp that can begin converting into a command center. One timed
## task at a time, so not while building / levelling / producing / already converting.
func can_convert_to_cc() -> bool:
	return def != null and def.id == &"camp" and not under_construction \
		and not leveling and not converting_to_cc and not is_producing() \
		and level >= def.max_level


## Begin the timed camp → command-center conversion (the caller spends the resources first). The camp is
## replaced by a fresh command center when the timer completes (see _finish_cc_conversion).
func start_cc_conversion() -> bool:
	if not can_convert_to_cc():
		return false
	converting_to_cc = true
	cc_convert_remaining = EILibrary.CAMP_TO_CC_SECONDS
	_cc_convert_total = EILibrary.CAMP_TO_CC_SECONDS
	return true


## 0 → 1 fraction of the in-progress camp → command-center conversion (0 when not converting).
func cc_conversion_fraction() -> float:
	if not converting_to_cc or _cc_convert_total <= 0.0:
		return 0.0
	return clampf(1.0 - cc_convert_remaining / _cc_convert_total, 0.0, 1.0)


## Conversion complete: ask the world to swap this camp for a fresh level-1 command center at the same
## spot (this node is freed by the world during the swap).
func _finish_cc_conversion() -> void:
	converting_to_cc = false
	if world != null and world.has_method("convert_camp_to_command_center"):
		world.convert_camp_to_command_center(self)


# ---------------------------------------------------------------------------
# Queued secondary task (research / level-up deferred until production finishes)
# ---------------------------------------------------------------------------

## Toggle a queued secondary task on this building. A building runs ONE timed task at a time, so while
## it is producing units the popup queues a research / level-up here instead of starting it; it fires
## automatically once production ends (see _try_start_queued_task). Queuing the same task again clears
## it (toggle off); queuing a different one replaces it (one slot).
func queue_task(task: StringName) -> void:
	queued_task = &"" if queued_task == task else task


func has_queued_task() -> bool:
	return queued_task != &""


## Fire the queued secondary task now that the building is free (called from _process when production
## has ended). One-shot: the slot clears whether or not the task actually starts (e.g. now-unaffordable
## is simply dropped). Routes through the faction state so resources are spent the same as a manual click.
func _try_start_queued_task() -> void:
	if queued_task == &"" or world == null or not world.has_method("faction_state"):
		return
	var fs = world.faction_state(faction)
	var task: StringName = queued_task
	queued_task = &""
	if fs == null:
		return
	if is_command_center():
		if task == &"research":
			fs.try_research_next()
		elif task == &"level_up":
			fs.try_start_level_up()
	elif task == &"level_up":
		fs.try_upgrade_building(self)


# ---------------------------------------------------------------------------
# Garrison (outpost = fighters → projectiles; farm = villagers → food)
# ---------------------------------------------------------------------------

func garrison_kind() -> int:
	return def.garrison_kind if def != null else EIBuildingDef.Garrison.NONE


func garrison_count() -> int:
	return garrisoned.size()


func garrison_capacity() -> int:
	return def.garrison_capacity if def != null else 0


## True if `unit` may garrison here right now (kind matches, has room, finished, same faction).
func can_garrison(unit) -> bool:
	if def == null or def.garrison_kind == EIBuildingDef.Garrison.NONE:
		return false
	if under_construction or unit == null or not is_instance_valid(unit):
		return false
	if unit.faction != faction or not unit.is_alive() or unit.garrisoned:
		return false
	if garrisoned.size() >= def.garrison_capacity:
		return false
	match def.garrison_kind:
		EIBuildingDef.Garrison.FIGHTER:
			return unit.role != EIUnit.Role.VILLAGER  # fighters + heroes man an outpost
		EIBuildingDef.Garrison.VILLAGER:
			return unit.role == EIUnit.Role.VILLAGER   # only villagers work a farm
		_:
			return false


## Garrison `unit`. Returns true on success.
func garrison(unit) -> bool:
	if not can_garrison(unit):
		return false
	garrisoned.append(unit)
	unit.enter_garrison(self)
	return true


## Release ONE garrisoned unit (player ungarrison from the building popup). Returns true on success.
func release_unit(unit) -> bool:
	var idx: int = garrisoned.find(unit)
	if idx < 0:
		return false
	garrisoned.remove_at(idx)
	if unit != null and is_instance_valid(unit):
		var ang: float = world.simulation_random() * TAU
		var ring: float = def.footprint + 1.6
		unit.leave_garrison(global_position + Vector3(cos(ang) * ring, 0.0, sin(ang) * ring))
	return true


## Release every garrisoned unit around the building (called when it is destroyed).
func _release_garrison() -> void:
	var n: int = garrisoned.size()
	for i in range(n):
		var u = garrisoned[i]
		if u != null and is_instance_valid(u):
			var ang: float = TAU * float(i) / float(maxi(n, 1))
			var ring: float = def.footprint + 1.6
			var pos: Vector3 = global_position + Vector3(cos(ang) * ring, 0.0, sin(ang) * ring)
			u.leave_garrison(pos)
	garrisoned.clear()


## Prune freed garrisoned units (defensive — garrisoned units are invulnerable so this is rare).
func _prune_garrison() -> void:
	var alive: Array = []
	for u in garrisoned:
		if u != null and is_instance_valid(u) and u.is_alive():
			alive.append(u)
	if alive.size() != garrisoned.size():
		garrisoned = alive


# ---------------------------------------------------------------------------
# Production (command center → villagers, barracks → fighters)
# ---------------------------------------------------------------------------

func enqueue(card: CardDefinition, build_time: float, pop: int) -> void:
	_queue.append({"card": card, "time": build_time, "pop": pop})
	if _produce_remaining <= 0.0:
		_advance_queue()


## Queue a ship (dock production). Shares the unit production queue + progress ring/label.
func enqueue_ship(sdef: EIShipDef, build_time: float, pop: int) -> void:
	_queue.append({"ship": sdef, "time": build_time, "pop": pop})
	if _produce_remaining <= 0.0:
		_advance_queue()


func queue_size() -> int:
	return _queue.size()


## How many entries in the production queue (including the one currently producing) are for `id` — a
## card id (villager / fighter) or ship def id. Lets a summon button show how many of THAT unit are
## queued. Pass &"" to count every entry (e.g. a command center only ever produces villagers).
func queued_count(id: StringName) -> int:
	if id == &"":
		return _queue.size()
	var n: int = 0
	for entry: Dictionary in _queue:
		var c: CardDefinition = entry.get("card", null)
		var s: EIShipDef = entry.get("ship", null)
		var eid: StringName = c.id if c != null else (s.id if s != null else &"")
		if eid == id:
			n += 1
	return n


## True while a unit is being produced (drives the production progress ring + countdown).
func is_producing() -> bool:
	return not _queue.is_empty()


## 0 → 1 fraction of the unit currently in production (0 when nothing is producing).
func production_fraction() -> float:
	if _produce_total <= 0.0 or _queue.is_empty():
		return 0.0
	return clampf(1.0 - _produce_remaining / _produce_total, 0.0, 1.0)


## The id of the card / ship at the FRONT of the production queue (or &"" when idle). Lets a summon
## button show its progress bar only while the unit IT summons is the one being produced.
func producing_id() -> StringName:
	if _queue.is_empty():
		return &""
	var front: Dictionary = _queue[0]
	if front.has("card") and front["card"] != null:
		return front["card"].id
	if front.has("ship") and front["ship"] != null:
		return front["ship"].id
	return &""


func _advance_queue() -> void:
	if _queue.is_empty():
		_produce_remaining = 0.0
		_produce_total = 0.0
		return
	_produce_remaining = float(_queue[0]["time"])
	_produce_total = maxf(_produce_remaining, 0.0001)


# ---------------------------------------------------------------------------
# Tick
# ---------------------------------------------------------------------------

func simulation_tick(delta: float) -> void:
	if under_construction:
		# Builders drive add_build_progress(); nothing auto-advances here, but keep the orange
		# construction donut current as their labour raises build_fraction().
		_refresh_world_progress()
		return

	if _repair_active_t > 0.0:
		_repair_active_t = maxf(_repair_active_t - delta, 0.0)

	# Keep the authored art in sync with the art tier: a building level-up bumps `level`, and the
	# command center's tier follows the civilization level (which advances with no building-level-up of
	# its own). A cheap int compare each tick; _apply_model_skin only rebuilds on an actual change.
	if _skin != null and _skin_level_applied != _skin_level():
		_apply_model_skin()

	# Timed level-up: tick the timer; the level rises (and the structure reinforces) on completion.
	if leveling:
		level_remaining -= delta
		if level_remaining <= 0.0:
			_finish_upgrade()

	# Timed camp → command-center conversion: on completion the world swaps this camp for a command
	# center (which frees this node), so stop processing it this frame.
	if converting_to_cc:
		cc_convert_remaining -= delta
		if cc_convert_remaining <= 0.0:
			_finish_cc_conversion()
			return

	# A secondary task (research / level-up) queued while producing fires once the building is free
	# again (production finished, not mid level-up) — one progress bar at a time.
	if queued_task != &"" and not leveling and not is_producing():
		_try_start_queued_task()

	# Garrison output: outposts fire projectiles, farms harvest food on a cycle.
	if def != null and def.garrison_kind == EIBuildingDef.Garrison.FIGHTER:
		if not garrisoned.is_empty():
			_prune_garrison()
			_tick_outpost_fire(delta)
	elif def != null and def.garrison_kind == EIBuildingDef.Garrison.VILLAGER:
		_prune_garrison()
		_tick_farm_production(delta)

	# Advance unit/ship production (the visual is refreshed by the unified donut below).
	if not _queue.is_empty():
		_produce_remaining -= delta
		if _produce_remaining <= 0.0:
			var entry: Dictionary = _queue.pop_front()
			_spawn_produced(entry)
			_advance_queue()

	# Keep the harvest aura (camps / command centers) present + sized to the current aura level.
	_refresh_aura_visual()

	# One donut per building shows whichever timed task is active (build/repair/level/research/produce/harvest).
	_refresh_world_progress()


## The single unified in-world progress donut for this building (replacing the old separate production
## + farm rings). Each frame it picks the ONE active timed task — by priority — and shows the donut in
## that task's color: construction/repair = orange, level-up = purple, research = blue, production =
## grey (with the queued count in the hole), farm harvest = green. Hidden when the building is idle.
func _refresh_world_progress() -> void:
	var frac: float = -1.0
	var color: Color = EIRadialProgress.COLOR_PRODUCTION
	var center: String = ""

	if under_construction:
		frac = build_fraction()
		color = EIRadialProgress.COLOR_BUILD
	elif _is_repairing():
		frac = float(maxi(current_hp, 0)) / float(maxi(max_hp, 1))
		color = EIRadialProgress.COLOR_BUILD
	elif converting_to_cc:
		frac = cc_conversion_fraction()
		color = EIRadialProgress.COLOR_LEVEL  # purple, like a level-up — a camp upgrading into a command center
	elif _levelup_active():
		frac = _levelup_active_fraction()
		color = EIRadialProgress.COLOR_LEVEL
	elif is_command_center() and _is_default_hq() and _civ_researching():
		frac = _civ_research_fraction()
		color = EIRadialProgress.COLOR_RESEARCH
	elif is_producing():
		frac = production_fraction()
		color = EIRadialProgress.COLOR_PRODUCTION
		center = str(_queue.size())
	elif _farm_cycle_active():
		frac = clampf(_food_cycle / maxf(_effective_harvest_interval(), 0.0001), 0.0, 1.0)
		color = EIRadialProgress.COLOR_HARVEST

	if frac < 0.0:
		if _world_progress != null:
			_world_progress.set_visible_bar(false)
		return
	if _world_progress == null:
		_world_progress = EIRadialProgress.new()
		add_child(_world_progress)
		_world_progress.position = Vector3(0.0, _model_height + 1.5, 0.0)
	_world_progress.set_fill_color(color)
	_world_progress.set_progress(clampf(frac, 0.0, 1.0))
	_world_progress.set_center_text(center)
	_world_progress.set_visible_bar(true)


# --- Unified-progress helpers (which task to show, and at what fraction) ----------------------------

## The owning faction's civ progression (research / civ level-up state), or null.
func _civ():
	if world == null or not world.has_method("faction_state"):
		return null
	var fs = world.faction_state(faction)
	return fs.civ if fs != null else null


## True when this command center is its faction's DEFAULT HQ — only the default CC shows the civ-wide
## research (blue) / civilization level-up (purple) rings, so duplicate CCs don't all flash them.
func _is_default_hq() -> bool:
	if world == null or not world.has_method("faction_state"):
		return false
	var fs = world.faction_state(faction)
	return fs != null and fs.hq == self


func _civ_researching() -> bool:
	var c = _civ()
	return c != null and c.is_researching()


func _civ_research_fraction() -> float:
	var c = _civ()
	return c.research_fraction() if c != null else 0.0


## A level-up in progress: the command center's IS the civilization advance (purple over the default
## HQ); every other building levels itself.
func _levelup_active() -> bool:
	if is_command_center():
		var c = _civ()
		return _is_default_hq() and c != null and c.leveling
	return leveling


func _levelup_active_fraction() -> float:
	if is_command_center():
		var c = _civ()
		return c.level_up_fraction() if c != null else 0.0
	return level_up_fraction()


## A farm mid harvest cycle (villagers garrisoned) — drives the green harvest donut.
func _farm_cycle_active() -> bool:
	return def != null and def.garrison_kind == EIBuildingDef.Garrison.VILLAGER \
		and def.harvest_interval > 0.0 and not garrisoned.is_empty()


## True while units are actively repairing this finished, damaged building (re-armed in add_repair).
func _is_repairing() -> bool:
	return not under_construction and _damage > 0 and _repair_active_t > 0.0


## One projectile per garrisoned fighter per fire_interval seconds → DPS scales with the count. The
## bank-and-fire loop lives in the shared EIFireControl (rate = garrison size, so an empty outpost no-ops).
func _tick_outpost_fire(delta: float) -> void:
	_fire.tick(delta, float(garrisoned.size()), def.fire_interval, _fire_one_projectile)


func _fire_one_projectile() -> bool:
	if world == null or not world.has_method("acquire_enemy_unit"):
		return false
	var target = world.acquire_enemy_unit(faction, global_position, def.attack_range)
	if target == null or not is_instance_valid(target):
		return false
	if world.has_method("spawn_projectile"):
		var color: Color = EILibrary.faction_fill_color(faction)
		var muzzle: Vector3 = global_position + Vector3(0.0, _model_height, 0.0)
		world.spawn_projectile(muzzle, target, def.projectile_damage, color, self)
	return true


## Farm: fill the harvest timer (a circular bar over the farm) only while villagers are garrisoned, then
## harvest food PER garrisoned villager, scaled by the farm's LEVEL (10/unit at L1, +2/unit per level),
## plus any flat FARM_FOOD_BONUS research. The cycle length shortens with FARM_CYCLE_SPEED research. The
## ring hides when the farm is empty.
func _tick_farm_production(delta: float) -> void:
	var count: int = garrisoned.size()
	var interval: float = _effective_harvest_interval()
	if count <= 0 or interval <= 0.0:
		return  # the green harvest donut hides itself (no garrison) via _refresh_world_progress
	_food_cycle += delta
	if _food_cycle >= interval:
		_food_cycle = 0.0
		var per_unit: int = def.food_per_harvest + EILibrary.FARM_FOOD_PER_UNIT_PER_LEVEL * maxi(level - 1, 0)
		var amount: int = per_unit * count + _farm_food_research_bonus()
		if world != null and world.has_method("deposit"):
			world.deposit(faction, EILibrary.ResourceKind.FOOD, amount)
		if world != null and world.has_method("spawn_floating_text"):
			world.spawn_floating_text(global_position + Vector3(0.0, _model_height + 1.0, 0.0),
				"+%d Food" % amount, EILibrary.RESOURCE_COLORS.get(EILibrary.ResourceKind.FOOD, Color.WHITE))


## This building's owning faction state (research aggregates, economy), or null.
func _faction_state():
	if world == null or not world.has_method("faction_state"):
		return null
	return world.faction_state(faction)


## The farm's harvest-cycle length after FARM_CYCLE_SPEED research (Guild Planting shortens it ×0.8).
## Falls back to the authored interval when there is no faction state / research.
func _effective_harvest_interval() -> float:
	if def == null:
		return 0.0
	var fs = _faction_state()
	var mult: float = fs.farm_cycle_mult() if fs != null else 1.0
	return def.harvest_interval * mult


## Flat food added to each farm harvest by completed FARM_FOOD_BONUS research (0 with none).
func _farm_food_research_bonus() -> int:
	var fs = _faction_state()
	return fs.farm_food_bonus() if fs != null else 0


func _spawn_produced(entry: Dictionary) -> void:
	if world == null:
		return
	if entry.has("ship"):
		_spawn_produced_ship(entry["ship"])
		return
	if not world.has_method("spawn_unit"):
		return
	var spawn_pos: Vector3 = global_position + Vector3(def.footprint + 1.5, 0.0, 0.0)
	var unit = world.spawn_unit(entry["card"], faction, is_player, spawn_pos)
	if unit != null and has_rally():
		unit.command_move(rally_point)


## Spawn a produced ship on the dock's seaward water point and send it to the rally (snapped to water).
func _spawn_produced_ship(sdef: EIShipDef) -> void:
	if not world.has_method("spawn_ship"):
		return
	var spawn_pos: Vector3 = water_spawn if water_spawn != Vector3.ZERO else global_position
	var ship = world.spawn_ship(sdef, faction, is_player, spawn_pos)
	if ship != null and has_rally():
		var dest: Vector3 = world.nearest_water(rally_point) if world.has_method("nearest_water") else rally_point
		ship.command_move(dest)


func _apply_finished() -> void:
	if world != null and world.has_method("on_building_finished"):
		world.on_building_finished(self)


## Rebuild derived art after a checkpoint without granting population or completion XP.
func restore_presentation() -> void:
	if _skin != null and _skin_level_applied != _skin_level(): _apply_model_skin()
	if under_construction:
		_begin_construction_visual()
	else:
		_construct_mat = null
		if _body != null:
			_body.material_override = _orig_body_mat
			_body.visible = _skin == null
		if _outline != null: _outline.visible = _skin == null
		if _skin != null: _skin.scale.y = 1.0
	_update_damage_overlay()
	_refresh_aura_visual()
	_refresh_world_progress()
