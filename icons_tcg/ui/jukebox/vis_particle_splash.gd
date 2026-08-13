## VisParticleSplash — fireworks: onsets set off shells at random points across the stage.
##
## Every beat picks a fresh launch site rather than bursting from the centre, which is the whole
## difference between "a splash" and "a night sky". Sites are kept away from the very edges so a
## shell is never half off-stage, and away from each other's most recent spot so two consecutive
## beats do not stack on top of one another.
##
## The particles are a plain parallel array integrated by hand rather than a GPUParticles2D node,
## for three reasons: the count that reads well here is a few hundred (nothing a CPU notices), the
## emission has to be driven by the beat flag on the exact frame it fires (a node would need a burst
## call anyway), and every particle has to be tinted from the live palette, which is a per-frame
## colour ramp a particle material would have to be rebuilt to follow.
##
## The array is a FIXED-SIZE pool. A splash never allocates: the oldest live particle is overwritten
## when the pool is full, so a dense passage degrades into "fewer, shorter-lived sparks" instead of
## into an ever-growing array.
extends JukeboxVisualizer

## Pool size. Measured at ~1 ms/frame for the whole panel on the integrated-GPU target — see
## tools/shot_jukebox.gd, and re-measure if this grows.
const POOL: int = 560

## Particles thrown per shell, scaled by how hard the onset was.
const BURST_MIN: int = 40
const BURST_MAX: int = 110

## Launch speed as a fraction of the half-height per second. A shell's sparks share a base speed and
## scatter around it, so the burst reads as one expanding shell rather than as a random cloud.
const SPEED_MIN: float = 0.35
const SPEED_MAX: float = 0.85
const SPEED_SCATTER: float = 0.35

## Downward pull and per-second velocity retention. Drag is what turns a firework into a fountain.
const GRAVITY: float = 0.85
const DRAG: float = 0.35

## Seconds a spark lives, and its radius in pixels at birth.
const LIFE_MIN: float = 0.9
const LIFE_MAX: float = 1.8
const SPARK_RADIUS: float = 3.2

## Launch sites stay inside this box, as a fraction of the stage (0.5 = the centre).
const SITE_MARGIN: float = 0.18

## A new site must be at least this far (in half-heights) from the last one, or it is re-rolled.
## Re-rolled a bounded number of times — on a small stage there may be nowhere far enough to go.
const SITE_SPACING: float = 0.55
const SITE_TRIES: int = 6

## Seconds without an onset before a shell is launched anyway, as long as something is playing. Not
## every track is percussive, and a "fireworks" display that sits black through a string passage
## reads as broken rather than as quiet.
const IDLE_LAUNCH: float = 1.4
const IDLE_PEAK: float = 0.08

## Positions and velocities are stored in HALF-HEIGHT UNITS (centre = origin, 1.0 = the short edge),
## not pixels, so a resize does not teleport a live shell across the stage.
var _position: PackedVector2Array = PackedVector2Array()
var _velocity: PackedVector2Array = PackedVector2Array()
var _age: PackedFloat32Array = PackedFloat32Array()
var _life: PackedFloat32Array = PackedFloat32Array()
## Per-particle position on the palette ramp, so the sparks of one shell share a colour and
## different shells do not.
var _tint: PackedFloat32Array = PackedFloat32Array()
## Next slot to claim, wrapping — the "oldest first" overwrite order.
var _cursor: int = 0

## Where the last shell went off, and how long since anything did.
var _last_site: Vector2 = Vector2.ZERO
var _since_launch: float = 0.0


func _init() -> void:
	super._init()
	_position.resize(POOL)
	_velocity.resize(POOL)
	_age.resize(POOL)
	_life.resize(POOL)
	_tint.resize(POOL)
	# Zero life means dead, which is what an untouched pool should be.
	_life.fill(0.0)


func push_analysis(new_bands: PackedFloat32Array, new_samples: PackedFloat32Array, new_peak: float) -> void:
	var delta: float = get_process_delta_time()
	for i: int in POOL:
		if _age[i] >= _life[i]:
			continue
		_age[i] += delta
		var velocity: Vector2 = _velocity[i]
		velocity.y += GRAVITY * delta
		# Exponential drag, framed as "retain this fraction per second" so it is frame-rate
		# independent — a per-frame multiplier would make the spray shorter at higher frame rates.
		velocity *= pow(DRAG, delta)
		_velocity[i] = velocity
		_position[i] = _position[i] + velocity * delta

	_since_launch += delta
	if beat or (_since_launch >= IDLE_LAUNCH and new_peak > IDLE_PEAK):
		_since_launch = 0.0
		_launch(int(lerpf(float(BURST_MIN), float(BURST_MAX), clampf(flux, 0.0, 1.0))))
	super.push_analysis(new_bands, new_samples, new_peak)


## Sets off one shell: picks a site, then claims `amount` pool slots around it.
func _launch(amount: int) -> void:
	var site: Vector2 = _pick_site()
	_last_site = site
	# One ramp position for the whole shell, so its sparks read as belonging together.
	var tint: float = randf_range(0.35, 1.0)
	var base_speed: float = randf_range(SPEED_MIN, SPEED_MAX)
	for _i: int in amount:
		var angle: float = randf() * TAU
		var speed: float = base_speed * randf_range(1.0 - SPEED_SCATTER, 1.0 + SPEED_SCATTER)
		_position[_cursor] = site
		_velocity[_cursor] = Vector2(cos(angle), sin(angle)) * speed
		_age[_cursor] = 0.0
		_life[_cursor] = randf_range(LIFE_MIN, LIFE_MAX)
		_tint[_cursor] = tint
		_cursor = (_cursor + 1) % POOL


## A launch site in half-height units, inside the margin and away from the last one. The retry is
## bounded because on a narrow stage there may be no point far enough from the previous shell, and
## an unbounded loop looking for one would hang the frame.
func _pick_site() -> Vector2:
	var extent: Vector2 = Vector2(size.x, size.y) / maxf(minf(size.x, size.y), 1.0)
	var span: Vector2 = extent * (0.5 - SITE_MARGIN) * 2.0
	var site: Vector2 = Vector2.ZERO
	for _try: int in SITE_TRIES:
		site = Vector2(randf() - 0.5, randf() - 0.5) * span
		if site.distance_to(_last_site) >= SITE_SPACING:
			return site
	return site


func _draw() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var centre: Vector2 = size * 0.5
	var half: float = minf(size.x, size.y) * 0.5

	for i: int in POOL:
		if _age[i] >= _life[i]:
			continue
		var t: float = _age[i] / _life[i]
		var point: Vector2 = centre + _position[i] * half
		# The shell's own ramp position, cooling towards the dim end as the spark dies — the same
		# thing a real firework does, and it keeps two shells in flight distinguishable.
		var colour: Color = palette_at(_tint[i] * (1.0 - t * 0.55))
		colour.a *= 1.0 - t * t
		draw_circle(point, SPARK_RADIUS * (1.0 - t * 0.35), colour)
