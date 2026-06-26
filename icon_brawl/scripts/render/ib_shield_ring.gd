## IBShieldRing — the blue bubble shield drawn around an Icon Brawl fighter, rendered as a stack of
## countable "tick" rings so the player can read how much shield is left at a glance.
##
## A hula-hoop of concentric torus lines stood UP on their side (rotated 90° about X) so the fixed side
## camera (looking down -Z at the XY plane) sees them as circular OUTLINES encircling the whole fighter —
## a layered bubble framing them from above the head to below the feet. One thin ring line is drawn per
## remaining shield POINT (so 3 shield = 3 nested rings, 1 shield = a single ring): as the shield drains a
## ring drops away, and as it regenerates a ring returns, so the count is always legible. Each line is 33%
## as thick as the old single fat bubble, with a gap of half a line's thickness between adjacent lines.
##
## It is shown ONLY while the fighter actively raises it (the shield button held): set_raised(true) brings
## the rings up, set_raised(false) drops them. While raised it soaks hits — the fighter decides WHEN it may
## soak (only while raised and out of a committed hook); this node owns the mesh stack + the shield pool.
##
## Owned by the fighter as a child Node3D — a sibling of the model, so it never inherits the model's
## left/right facing flip and the bubble always faces the camera. Cheap: a handful of low-poly torus lines,
## rebuilt only when the integer ring count (or the raised state) actually changes.
class_name IBShieldRing
extends Node3D

## Radius of the innermost ring line (at 1 shield point) — sized to frame the ~1.8 m fighter head-to-feet.
## Each additional shield point adds another ring just outside the last, so a stronger shield reads bigger.
const BASE_RADIUS: float = 0.9
## Full radial width of ONE tick line = 33% of the old single bubble's band (its inner→outer span was
## 2 × 0.07 = 0.14, so a line is ~0.046). A thin line so the rings read as outlines, not fat donuts.
const LINE_THICKNESS: float = 0.046
## Gap between adjacent ring lines: half a line's thickness, so the lines stay visually distinct ticks.
const LINE_PADDING: float = LINE_THICKNESS * 0.5
## Centre-to-centre spacing between successive rings (one line + one padding gap).
const RING_SPACING: float = LINE_THICKNESS + LINE_PADDING
## Torus tube radius (half the line's full width).
const TUBE_RADIUS: float = LINE_THICKNESS * 0.5
## Height (Y) the bubble is centred at, so the rings span from below the feet to above the head.
const BUBBLE_CENTER_Y: float = 0.95
## Safety cap on how many ring lines we ever build (a defense stat far above this is clamped visually).
const MAX_RINGS: int = 12
## Shield regenerated per second while NOT taking damage (slow — a hit should matter for a while).
const REGEN_PER_SEC: float = 6.0
## Seconds after a hit before regeneration resumes (so a combo keeps the shield suppressed).
const REGEN_DELAY: float = 1.2
## Shield damage from a blocked strike: a flat base cost + a small scale with the hit's strength, so a
## heavy drains more shield than a jab (and breaks a low shield). Tuned so a full shield blocks a few hits.
const SHIELD_HIT_BASE: float = 1.0
const SHIELD_HIT_SCALE: float = 0.15
## Blue shield colour (translucent, unshaded — like the EI select ring but blue).
const SHIELD_COLOR: Color = Color(0.35, 0.65, 1.0, 0.6)

## Base (full) shield from card.defense. Set in configure(); the regen target.
var max_shield: float = 1.0
## Current shield value (0 .. max_shield). Drains on hits, regenerates while idle.
var current_shield: float = 1.0
## Countdown after a hit before regen resumes.
var _regen_cd: float = 0.0
## True while the fighter is actively raising the bubble (shield button held). The rings show only then.
var _raised: bool = false

## Holder (rotated 90° about X) that every ring line is parented to, so the whole stack stands up to face
## the side camera. Ring meshes are rebuilt under it when the visible ring count changes.
var _holder: Node3D = null
var _material: StandardMaterial3D = null
## Last ring count the mesh stack was built for, so we only regenerate geometry on a visible change.
var _built_rings: int = -1


## Configure the shield from the fighter's base defense (shield_base). A defense of 0 still gives a tiny
## shield so the ring has something to show; the fighter can always be hit once shield drains.
func configure(shield_base: int) -> void:
	max_shield = float(maxi(shield_base, 1))
	current_shield = max_shield
	_regen_cd = 0.0
	_ensure_holder()
	_rebuild_rings()


func _ensure_holder() -> void:
	if _holder != null:
		return
	_holder = Node3D.new()
	_holder.position = Vector3(0.0, BUBBLE_CENTER_Y, 0.0)  # centred to frame the fighter head-to-feet
	# Stand the hoops up (90° about X) so the side camera sees vertical circular outlines — a layered
	# bubble around the fighter — instead of flat halos viewed edge-on.
	_holder.rotation.x = PI * 0.5
	add_child(_holder)
	_material = StandardMaterial3D.new()
	_material.albedo_color = SHIELD_COLOR
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED


## Raise (button held) or drop the bubble. Only a raised bubble is visible, and only a raised bubble
## soaks hits (the fighter checks the raised/active state before draining it via block_cost / drain).
func set_raised(on: bool) -> void:
	if on == _raised:
		return
	_raised = on
	_rebuild_rings()


## True while the bubble is up (the shield button is held).
func is_raised() -> bool:
	return _raised


## The shield points a strike of `strength` removes when blocked: a flat base plus a small scale with the
## hit's strength, so a heavy chips more than a jab. The fighter compares this to current_shield to decide
## block (drain + shieldstun) vs break (the cost meets/exceeds what's left).
func block_cost(strength: float) -> float:
	return SHIELD_HIT_BASE + maxf(strength, 0.0) * SHIELD_HIT_SCALE


## Drain `amount` shield points (clamped at 0) and suppress regen for REGEN_DELAY so sustained pressure
## keeps the shield down. The fighter calls this on a blocked hit (and to empty it on a break).
func drain(amount: float) -> void:
	if amount <= 0.0:
		return
	_regen_cd = REGEN_DELAY
	current_shield = maxf(current_shield - amount, 0.0)
	_rebuild_rings()


## True while the shield still has charge (at least one tick left to soak hits).
func has_shield() -> bool:
	return current_shield > 0.01


## Whole shield points remaining (the number of tick rings / HUD squares lit). A partial point still
## counts as a tick until it is fully spent.
func points_remaining() -> int:
	return clampi(int(ceil(current_shield - 0.001)), 0, MAX_RINGS)


## Advance regeneration: after the post-hit delay elapses, the shield refills toward max at REGEN_PER_SEC.
func tick(delta: float) -> void:
	if _regen_cd > 0.0:
		_regen_cd -= delta
		return
	if current_shield < max_shield:
		current_shield = minf(max_shield, current_shield + REGEN_PER_SEC * delta)
		_rebuild_rings()


## Rebuild the stack of tick rings for the current shield. One ring line per remaining shield point (none
## while the bubble is lowered). Rebuilds the meshes only when the integer ring count actually changes, so
## per-frame regen / drain doesn't churn geometry every frame.
func _rebuild_rings() -> void:
	_ensure_holder()
	var want: int = points_remaining() if _raised else 0
	if want == _built_rings:
		return
	_built_rings = want

	# Remove the old ring meshes immediately (remove_child, not just queue_free) so the holder's child
	# list reflects the new count this frame — no one-frame overlap of the old and new ring stacks.
	for child: Node in _holder.get_children():
		_holder.remove_child(child)
		child.queue_free()
	if want <= 0:
		return

	# Fade the bubble out a touch as it weakens so a near-broken shield reads as faint.
	var frac: float = clampf(current_shield / maxf(max_shield, 0.001), 0.0, 1.0)
	if _material != null:
		_material.albedo_color = Color(SHIELD_COLOR.r, SHIELD_COLOR.g, SHIELD_COLOR.b, 0.25 + 0.45 * frac)

	for i: int in want:
		_holder.add_child(_build_ring(BASE_RADIUS + float(i) * RING_SPACING))


## One thin torus line at `radius`, sharing the bubble material. Low-poly per the scene budget.
func _build_ring(radius: float) -> MeshInstance3D:
	var torus := TorusMesh.new()
	torus.inner_radius = maxf(radius - TUBE_RADIUS, 0.02)
	torus.outer_radius = radius + TUBE_RADIUS
	torus.rings = 20
	torus.ring_segments = 6
	var mi := MeshInstance3D.new()
	mi.mesh = torus
	mi.material_override = _material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi
