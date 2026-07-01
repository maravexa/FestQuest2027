class_name PlayerMagicKit
extends RefCounted

## Self-contained overworld utility-magic subsystem extracted from PlayerController. Owns the three
## non-combat spell effects cast from the equipped hand spells (see SpellData): the floating amber
## Magelight orb, the Heal-over-time (+ pulsing green body glow), and the Quickstride move-speed buff.
## The orb is parented to the player node passed into `start()` (which never rotates) so it follows the
## player around the dungeons; the Heal glow is laid over the player_model's meshes passed into
## `start_heal()`.
##
## Seam with PlayerController (behaviour-preserving): the kit NEVER reaches into unrelated player
## internals. `tick(delta)` advances all three effects and RETURNS the whole HP to restore this frame —
## the controller applies it via PlayerVitals.heal(). The active move-speed multiplier is read back
## through `speed_mult()` (the controller folds it into the motor exactly where the old member was).
##
## Behaviour is identical to the former inline PlayerController implementation: same orb mesh/light,
## same colour/duration/bob/height, same heal accrual + green additive glow pulse, same speed buff.

const _EMISSIVE_SHADER: Shader = preload("res://ff27/shaders/emissive.gdshader")
const MAGELIGHT_HEIGHT: float = 2.2     # how high above the body centre the Magelight orb floats
const MAGELIGHT_RANGE: float = 12.0     # the orb's OmniLight3D range — modest for the iGPU / Compatibility budget
const MAGELIGHT_ENERGY: float = 2.0     # the orb's OmniLight3D energy

var _orb: Node3D = null                 # the floating amber light, null when Magelight is inactive
var _timer: float = 0.0                 # seconds of Magelight remaining
var _bob: float = 0.0                   # phase accumulator for the orb's gentle hover

# --- Heal-over-time (+ pulsing green body glow) ---
var _heal_body: Node3D = null                      # the player_model whose meshes wear the glow (set on cast)
var _heal_timer: float = 0.0                        # seconds of Heal-over-time remaining
var _heal_per_sec: float = 0.0                      # HP/sec the active Heal restores
var _heal_accum: float = 0.0                        # fractional-HP carry so per-frame healing isn't truncated
var _heal_pulse: float = 0.0                        # phase accumulator for the green highlight pulse
var _heal_overlay_mat: StandardMaterial3D = null    # additive green glow laid over the body meshes
var _heal_highlight: Array[MeshInstance3D] = []     # body meshes currently wearing the glow (to clear on expiry)

# --- Quickstride move-speed buff ---
var _speed_buff_timer: float = 0.0                  # seconds of Quickstride remaining
var _speed_buff_mult: float = 1.0                   # active move-speed multiplier (1.0 = none)


## Magelight: conjures (or refreshes the timer on) the floating amber orb above the player. The orb is
## parented to `owner` (the body, which never rotates) so it follows the player around the dungeons.
func start(owner: Node3D, duration: float, color: Color) -> void:
	_timer = duration
	if _orb != null and is_instance_valid(_orb):
		return  # already lit — the refreshed timer just extends it
	_orb = _build_orb(color)
	owner.add_child(_orb)
	_orb.position = Vector3(0.0, MAGELIGHT_HEIGHT, 0.0)


## Snuffs out the Magelight orb.
func stop() -> void:
	_timer = 0.0
	if _orb != null and is_instance_valid(_orb):
		_orb.queue_free()
	_orb = null


## True while the Magelight orb is lit (timer running).
func is_active() -> bool:
	return _timer > 0.0


## Heal: starts (or refreshes) the heal-over-time and the green body glow over `body`'s meshes.
func start_heal(body: Node3D, duration: float, per_sec: float) -> void:
	_heal_body = body
	_heal_timer = duration
	_heal_per_sec = per_sec
	_apply_heal_highlight()


## Quickstride: starts (or refreshes) the timed movement-speed multiplier.
func start_quickstride(duration: float, mult: float) -> void:
	_speed_buff_timer = duration
	_speed_buff_mult = mult


## The active move-speed multiplier (1.0 while no Quickstride is running). The controller folds this
## into the motor each frame — the kit never touches the motor itself.
func speed_mult() -> float:
	return _speed_buff_mult


## Advances all overworld spell effects each frame — floats + expires the Magelight orb, ticks the
## Heal-over-time (fractional-accumulated so 10 HP/sec lands cleanly) and pulses its green body glow,
## and counts the Quickstride buff down. Independent timers — casting again refreshes that one effect.
## RETURNS the whole HP to restore this frame; the controller applies it (PlayerVitals.heal) so the kit
## stays clear of unrelated player internals.
func tick(delta: float) -> int:
	# Magelight — the floating amber lantern follows the player (it is parented to the body).
	if _timer > 0.0:
		_timer -= delta
		if _timer <= 0.0:
			stop()
		elif _orb != null and is_instance_valid(_orb):
			_bob += delta
			_orb.position.y = MAGELIGHT_HEIGHT + sin(_bob * 2.0) * 0.12

	# Heal — accrue HP/sec for the duration, pulsing the additive green body glow. The whole-HP for this
	# frame is returned to the caller (it truncates the same way the old inline path did).
	var heal_hp: int = 0
	if _heal_timer > 0.0:
		_heal_timer -= delta
		_heal_accum += _heal_per_sec * delta
		var whole: int = int(_heal_accum)
		if whole > 0:
			_heal_accum -= float(whole)
			heal_hp = whole
		if _heal_overlay_mat != null:
			_heal_pulse += delta
			_heal_overlay_mat.albedo_color.a = 0.3 + 0.45 * (sin(_heal_pulse * 6.0) * 0.5 + 0.5)
		if _heal_timer <= 0.0:
			_end_heal()

	# Quickstride — expire the move-speed buff (read back via speed_mult()).
	if _speed_buff_timer > 0.0:
		_speed_buff_timer -= delta
		if _speed_buff_timer <= 0.0:
			_speed_buff_timer = 0.0
			_speed_buff_mult = 1.0

	return heal_hp


## Lays a pulsing additive-green glow over every body mesh via material_overlay, so the character still
## shows through (the overlay is an extra additive pass, not a material replacement). The pulse alpha is
## animated in tick(); the glow is cleared on expiry.
func _apply_heal_highlight() -> void:
	if _heal_overlay_mat == null:
		_heal_overlay_mat = StandardMaterial3D.new()
		_heal_overlay_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_heal_overlay_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_heal_overlay_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_heal_overlay_mat.albedo_color = Color(0.1, 1.0, 0.35, 0.5)
	_clear_heal_highlight()
	if _heal_body == null:
		return
	for node: Node in _heal_body.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi != null:
			mi.material_overlay = _heal_overlay_mat
			_heal_highlight.append(mi)


## Removes the green glow from every body mesh it was applied to.
func _clear_heal_highlight() -> void:
	for mi: MeshInstance3D in _heal_highlight:
		if is_instance_valid(mi):
			mi.material_overlay = null
	_heal_highlight.clear()


## Ends the Heal effect: stops the heal-over-time and clears the green glow.
func _end_heal() -> void:
	_heal_timer = 0.0
	_heal_accum = 0.0
	_clear_heal_highlight()


## Builds the Magelight orb: a small glowing sphere plus an OmniLight3D (shadows off for the iGPU budget).
func _build_orb(color: Color) -> Node3D:
	var root := Node3D.new()
	root.name = "MagelightOrb"
	var orb := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.12
	mesh.height = 0.24
	mesh.radial_segments = 8
	mesh.rings = 4
	orb.mesh = mesh
	var mat := ShaderMaterial.new()
	mat.shader = _EMISSIVE_SHADER
	mat.set_shader_parameter("emission_color", color)
	mat.set_shader_parameter("emission_energy", 2.5)
	mat.set_shader_parameter("pulse_speed", 1.5)
	mat.set_shader_parameter("pulse_min", 0.6)
	orb.material_override = mat
	root.add_child(orb)
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = MAGELIGHT_ENERGY
	light.omni_range = MAGELIGHT_RANGE
	light.shadow_enabled = false
	light.add_to_group(ProfilerGroups.LIGHTS)
	root.add_child(light)
	return root
