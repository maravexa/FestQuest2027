## IAPickup — a floating Icon Arena pickup orb: a dropped ability weapon or an ammo cache.
##
## When an operative dies it drops its abilities as orbs a survivor walks over to grab (Quake-style
## weapon drops):
##   • ATTACK  → an elemental orb carrying the dead operative's attack-slot ability weapon.
##   • DEFENSE → an elemental orb carrying its defense-slot ability weapon.
##   • AMMO    → a neutral orb refilling one ammo type; it floats the matching Icons-TCG badge glyph
##               (melee swords / ranged bow / spell pentagram) so the ammo type reads at a glance.
##
## The orb is an Area3D that grants its payload to the first live IAPawn that overlaps it, then frees
## itself. Ungrabbed orbs despawn after LIFETIME (30 s). The visual bobs + spins for legibility; because
## it lives under the (pausable) world it freezes with the match.
class_name IAPickup
extends Area3D

## Emitted when a pawn collects this orb (the world can log / refresh HUD off it).
signal picked_up(pickup: IAPickup, pawn: IAPawn)

enum Kind { ATTACK, DEFENSE, AMMO }

## Seconds an ungrabbed orb lingers before despawning.
const LIFETIME: float = 30.0

## Height the orb floats at (its collision sphere + visual centre) above the drop point.
const FLOAT_HEIGHT: float = 0.65
const ORB_RADIUS: float = 0.15
const SPIN_SPEED: float = 0.35
const PICKUP_RADIUS: float = 0.7

var kind: Kind = Kind.AMMO
## Ability payload (ATTACK / DEFENSE orbs). Null for ammo orbs.
var weapon: IAWeapon = null
## Ammo payload (AMMO orbs): which type + how much.
var ammo_type: int = Constants.AttackType.MELEE
var ammo_amount: int = 0
var element: int = Constants.ElementType.PHYSICAL

const BADGE_SHADER = preload("res://icon_arena/scripts/render/ia_pickup_badge.gdshader")

var _collected := false
var _remaining := LIFETIME

var _bob: Node3D = null      # the spinning/bobbing visual holder
var _spin: float = 0.0


# ---------------------------------------------------------------------------
# Builders
# ---------------------------------------------------------------------------

## Build an ability orb (ATTACK or DEFENSE) carrying `w`.
static func make_ability(orb_kind: Kind, w: IAWeapon) -> IAPickup:
	var p := IAPickup.new()
	p.kind = orb_kind
	p.weapon = w
	return p


## Build an ammo orb granting `amount` rounds of `atype`.
static func make_ammo(atype: int, amount: int, source_element: int = Constants.ElementType.PHYSICAL) -> IAPickup:
	var p := IAPickup.new()
	p.kind = Kind.AMMO
	p.ammo_type = atype
	p.ammo_amount = amount
	p.element = source_element
	return p


# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------

func _ready() -> void:
	# Detect pawn bodies (physics layer 1); never be detected/shot itself.
	collision_layer = 0
	collision_mask = 1
	monitoring = true
	monitorable = false

	var col := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = PICKUP_RADIUS
	col.shape = shape
	col.position = Vector3(0.0, FLOAT_HEIGHT, 0.0)
	add_child(col)

	_build_visual()
	body_entered.connect(_on_body_entered)



func _build_visual() -> void:
	_bob = Node3D.new()
	_bob.position = Vector3(0.0, FLOAT_HEIGHT, 0.0)
	add_child(_bob)

	# The translucent orb shell.
	var mesh := SphereMesh.new()
	mesh.radius = ORB_RADIUS
	mesh.height = ORB_RADIUS * 2.0
	mesh.radial_segments = 10
	mesh.rings = 6
	var shell := MeshInstance3D.new()
	shell.mesh = mesh
	shell.material_override = _shell_material(_tint())
	shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bob.add_child(shell)
	var halo := preload("res://icon_arena/scripts/render/ia_weapon_visual.gd").glow_visual(weapon.element if weapon != null else element, ORB_RADIUS * 3.0)
	_bob.add_child(halo)

	if kind == Kind.AMMO:
		_build_badge()
	else:
		_build_core()


## A small solid inner core tinted by the ability's element (ability orbs).
func _build_core() -> void:
	var element: int = weapon.element if weapon != null else Constants.ElementType.PHYSICAL
	var core := ProjectileFx3D.build_core_mesh(element, ProjectileShape.Kind.BALL, ORB_RADIUS * 1.4)
	_bob.add_child(core)
	if weapon != null:
		var silhouette := preload("res://icon_arena/scripts/render/ia_weapon_visual.gd").new()
		silhouette.setup(weapon)
		silhouette.scale = Vector3.ONE * 0.165
		_bob.add_child(silhouette)


## A billboarded Icons-TCG badge glyph for the ammo type (so the player can read what ammo it is).
func _build_badge() -> void:
	var tex: Texture2D = Constants.get_attack_type_icon(ammo_type)
	if tex == null:
		return
	# These shared glyphs contain black RGB ink. Sample only their alpha and supply the
	# element colour explicitly so the badge never multiplies black source RGB into its tint.
	var badge := MeshInstance3D.new()
	badge.name = "AmmoType"
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * ORB_RADIUS * 1.5
	badge.mesh = quad
	var material := ShaderMaterial.new()
	material.shader = BADGE_SHADER
	material.set_shader_parameter(&"glyph", tex)
	material.set_shader_parameter(&"tint", _tint())
	badge.material_override = material
	badge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	badge.position.y = ORB_RADIUS * 1.8
	_bob.add_child(badge)


## Translucent, unshaded shell material in `color` (reads as a soft glowing bubble).
func _shell_material(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(color.r, color.g, color.b, 0.28)
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = 1.5
	return m


func _tint() -> Color:
	return ElementPalette.for_element(weapon.element if weapon != null else element).core_color()


func _process(delta: float) -> void:
	_remaining -= delta
	if _remaining <= 0:
		queue_free()
		return
	if _bob == null:
		return
	_spin += delta
	_bob.rotation.y = _spin * SPIN_SPEED
	_bob.position.y = FLOAT_HEIGHT + sin(_spin * 1.2) * 0.06


# ---------------------------------------------------------------------------
# Collect
# ---------------------------------------------------------------------------

func _on_body_entered(body: Node3D) -> void:
	if _collected or not (body is IAPawn):
		return
	var pawn := body as IAPawn
	if not pawn.is_alive():
		return
	_collected = true
	match kind:
		Kind.ATTACK:
			if weapon != null:
				pawn.equip_attack_weapon(weapon)
		Kind.DEFENSE:
			if weapon != null:
				pawn.equip_defense_weapon(weapon)
		Kind.AMMO:
			pawn.add_ammo(ammo_type, ammo_amount)
	picked_up.emit(self, pawn)
	queue_free()
