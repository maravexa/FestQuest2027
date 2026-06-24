## IBShieldRing — the blue bubble shield drawn around an Icon Brawl fighter.
##
## A hula-hoop torus stood UP on its side (rotated 90° about X) so the fixed side camera (looking down
## -Z at the XY plane) sees it as a circular OUTLINE encircling the whole fighter — a bubble that frames
## them from above the head to below the feet. It is shown ONLY while the fighter actively raises it
## (the shield button held): set_raised(true) brings the bubble up, set_raised(false) drops it. While
## raised it soaks hits — its size encodes the CURRENT shield (card.defense base), shrinking as it
## absorbs and regenerating back toward full between hits. The fighter decides WHEN it may soak (only
## while raised and out of a committed hook); this node just owns the mesh + the shield pool.
##
## Owned by the fighter as a child Node3D — a sibling of the model, so it never inherits the model's
## left/right facing flip and the bubble always faces the camera. Cheap: one low-poly torus, rebuilt
## only when the radius bucket actually changes.
class_name IBShieldRing
extends Node3D

## Largest ring radius (at full shield) — sized to frame the ~1.8 m fighter head-to-feet. Scales down
## to MIN_RADIUS as the shield drains (a weaker shield reads as a smaller bubble).
const MAX_RADIUS: float = 1.25
const MIN_RADIUS: float = 0.85
## Torus tube thickness — thin, so the ring reads as a bubble OUTLINE rather than a fat donut. Thins
## further as the shield drops.
const MAX_THICKNESS: float = 0.07
const MIN_THICKNESS: float = 0.035
## Height (Y) the bubble is centred at, so a ~1.2 radius spans from below the feet to above the head.
const BUBBLE_CENTER_Y: float = 0.95
## Shield regenerated per second while NOT taking damage (slow — a hit should matter for a while).
const REGEN_PER_SEC: float = 6.0
## Seconds after a hit before regeneration resumes (so a combo keeps the shield suppressed).
const REGEN_DELAY: float = 1.2
## Blue shield colour (translucent, unshaded — like the EI select ring but blue).
const SHIELD_COLOR: Color = Color(0.35, 0.65, 1.0, 0.55)

## Base (full) shield from card.defense. Set in configure(); the regen target.
var max_shield: float = 1.0
## Current shield value (0 .. max_shield). Drains on hits, regenerates while idle.
var current_shield: float = 1.0
## Countdown after a hit before regen resumes.
var _regen_cd: float = 0.0
## True while the fighter is actively raising the bubble (shield button held). The mesh shows only then.
var _raised: bool = false

var _mesh: MeshInstance3D = null
var _material: StandardMaterial3D = null
## Last radius the torus mesh was rebuilt for, so we only regenerate geometry on a visible change.
var _built_radius: float = -1.0


## Configure the shield from the fighter's base defense (shield_base). A defense of 0 still gives a tiny
## shield so the ring has something to show; the fighter can always be hit once shield drains.
func configure(shield_base: int) -> void:
	max_shield = float(maxi(shield_base, 1))
	current_shield = max_shield
	_ensure_mesh()
	_rebuild_for_shield()


func _ensure_mesh() -> void:
	if _mesh != null:
		return
	_mesh = MeshInstance3D.new()
	_mesh.position = Vector3(0.0, BUBBLE_CENTER_Y, 0.0)  # centred to frame the fighter head-to-feet
	# Stand the hoop up (90° about X) so the side camera sees a vertical circular outline — a bubble
	# around the fighter — instead of a flat halo viewed edge-on.
	_mesh.rotation.x = PI * 0.5
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh.visible = false  # down until the fighter raises it
	_material = StandardMaterial3D.new()
	_material.albedo_color = SHIELD_COLOR
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mesh.material_override = _material
	add_child(_mesh)


## Raise (button held) or drop the bubble. Only a raised bubble is visible, and only a raised bubble
## soaks hits (the fighter checks the raised/active state before routing a hit through absorb()).
func set_raised(on: bool) -> void:
	if on == _raised:
		return
	_raised = on
	_rebuild_for_shield()


## True while the bubble is up (the shield button is held).
func is_raised() -> bool:
	return _raised


## Show the mesh only while raised AND there is still shield left to show.
func _apply_visibility() -> void:
	if _mesh != null:
		_mesh.visible = _raised and current_shield > 0.01


## Absorb `amount` of incoming damage into the shield, returning the OVERFLOW that the shield could not
## soak (which the fighter then routes to its damage-percent accumulator). Each absorb suppresses regen
## for REGEN_DELAY so a sustained beating keeps the shield down.
func absorb(amount: float) -> float:
	if amount <= 0.0:
		return 0.0
	_regen_cd = REGEN_DELAY
	var soaked: float = minf(amount, current_shield)
	current_shield -= soaked
	_rebuild_for_shield()
	return amount - soaked


## True while the shield still has charge (the ring is showing / soaking hits).
func has_shield() -> bool:
	return current_shield > 0.01


## Advance regeneration: after the post-hit delay elapses, the shield refills toward max at REGEN_PER_SEC.
func tick(delta: float) -> void:
	if _regen_cd > 0.0:
		_regen_cd -= delta
		return
	if current_shield < max_shield:
		current_shield = minf(max_shield, current_shield + REGEN_PER_SEC * delta)
		_rebuild_for_shield()


## Resize / show-hide the ring for the current shield fraction. Rebuilds the torus only when the radius
## bucket actually changes (so per-frame regen doesn't churn meshes).
func _rebuild_for_shield() -> void:
	_ensure_mesh()
	var frac: float = clampf(current_shield / maxf(max_shield, 0.001), 0.0, 1.0)
	# Hidden unless the fighter is raising the bubble (and there is shield left to show).
	_apply_visibility()
	if not _mesh.visible:
		return
	var radius: float = lerpf(MIN_RADIUS, MAX_RADIUS, frac)
	# Only rebuild the mesh on a meaningful radius change (~2% of the range).
	if absf(radius - _built_radius) < 0.012:
		return
	_built_radius = radius
	var thickness: float = lerpf(MIN_THICKNESS, MAX_THICKNESS, frac)
	var torus := TorusMesh.new()
	torus.inner_radius = maxf(radius - thickness, 0.02)
	torus.outer_radius = radius + thickness
	# Smooth main circle (the visible bubble outline), minimal tube cross-section. Low-poly per budget.
	torus.rings = 28
	torus.ring_segments = 6
	_mesh.mesh = torus
	# Fade the ring out a touch as it weakens so a near-broken shield reads as faint.
	if _material != null:
		_material.albedo_color = Color(SHIELD_COLOR.r, SHIELD_COLOR.g, SHIELD_COLOR.b, 0.20 + 0.45 * frac)
