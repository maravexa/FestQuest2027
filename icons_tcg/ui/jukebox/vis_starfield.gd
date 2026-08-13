## VisStarfield — flying through a star tunnel at a speed the bass sets.
##
## Each star is a point drifting outward from the centre; the further out it is, the faster it moves
## and the brighter it gets, which is what sells the perspective. Bass energy scales the whole
## field's speed and an onset punches it forward, so the tunnel lurches on the beat rather than
## twinkling on it.
##
## Each star is drawn twice: a STREAK back to where it was last frame, and a disc at its head. The
## streak is a free motion blur — one line per star, and it makes the speed legible in a still frame
## — but a 1.6 px line carries almost no colour, so on its own the field reads as white-ish specks
## whatever the palette says. The head is where the palette actually shows.
##
## The streaks are one `draw_multiline_colors` call for the whole field rather than one call each.
extends JukeboxVisualizer

const STAR_COUNT: int = 240

## Speed in half-heights per second at rest, and the extra the bass adds on top.
const BASE_SPEED: float = 0.16
const BASS_SPEED: float = 1.25

## Extra speed multiplier applied on an onset, decaying back to 1.0 at KICK_DECAY per second.
const KICK: float = 1.9
const KICK_DECAY: float = 3.2

## The share of the spectrum treated as "bass" for the speed term.
const BASS_SPAN: float = 0.16

## Stars respawn inside this radius and die past this one, both in half-heights. Respawning at a
## non-zero radius avoids a permanent dense knot at the exact centre.
const SPAWN_RADIUS: float = 0.03
const KILL_RADIUS: float = 1.5

const STREAK_WIDTH: float = 2.0

## Radius of a star's head in pixels, at the centre of the tunnel and at the rim. A near star being
## bigger is the other half of the perspective the speed ramp sets up.
const HEAD_MIN: float = 1.5
const HEAD_MAX: float = 5.5

## Polar state: angle is fixed for a star's whole life (it travels straight out), distance moves.
var _angle: PackedFloat32Array = PackedFloat32Array()
var _distance: PackedFloat32Array = PackedFloat32Array()
## Per-star speed multiplier — the depth cue that stops the field moving as one sheet.
var _rate: PackedFloat32Array = PackedFloat32Array()
## Last frame's distance, so the streak has a tail to draw back to.
var _previous: PackedFloat32Array = PackedFloat32Array()

var _kick: float = 1.0


func _init() -> void:
	super._init()
	_angle.resize(STAR_COUNT)
	_distance.resize(STAR_COUNT)
	_rate.resize(STAR_COUNT)
	_previous.resize(STAR_COUNT)
	for i: int in STAR_COUNT:
		_respawn(i)
		# Spread the initial field across the whole tunnel instead of starting with every star in
		# the middle, which would open on one bright flash.
		_distance[i] = randf() * KILL_RADIUS
		_previous[i] = _distance[i]


func push_analysis(new_bands: PackedFloat32Array, new_samples: PackedFloat32Array, new_peak: float) -> void:
	# super() first here, unlike the other visualisers: the motion below reads the spectrum through
	# band_energy(), which works off the stored `bands`. queue_redraw only marks the control dirty,
	# so state advanced after it still lands in this frame's draw.
	super.push_analysis(new_bands, new_samples, new_peak)
	var delta: float = get_process_delta_time()
	if beat:
		_kick = KICK
	_kick = maxf(1.0, _kick - KICK_DECAY * delta)

	var speed: float = (BASE_SPEED + BASS_SPEED * band_energy(0.0, BASS_SPAN)) * _kick
	for i: int in STAR_COUNT:
		_previous[i] = _distance[i]
		# Speed grows with distance: that is the perspective — a star near the camera sweeps past
		# far faster than one in the distance, and a constant rate reads as a flat expanding disc.
		_distance[i] += speed * _rate[i] * (0.25 + _distance[i]) * delta
		if _distance[i] > KILL_RADIUS:
			_respawn(i)
			_previous[i] = _distance[i]


func _respawn(index: int) -> void:
	_angle[index] = randf() * TAU
	_distance[index] = randf() * SPAWN_RADIUS
	_rate[index] = randf_range(0.55, 1.45)


func _draw() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var centre: Vector2 = size * 0.5
	# The long edge, so the field fills a wide stage instead of leaving black bars either side.
	var reach: float = maxf(size.x, size.y) * 0.62

	var points := PackedVector2Array()
	var colours := PackedColorArray()
	var heads := PackedVector2Array()
	points.resize(STAR_COUNT * 2)
	colours.resize(STAR_COUNT)
	heads.resize(STAR_COUNT)
	for i: int in STAR_COUNT:
		var unit: Vector2 = Vector2(cos(_angle[i]), sin(_angle[i]))
		var head: Vector2 = centre + unit * (_distance[i] * reach)
		points[i * 2] = centre + unit * (_previous[i] * reach)
		points[i * 2 + 1] = head
		heads[i] = head
		var depth: float = clampf(_distance[i] / KILL_RADIUS, 0.0, 1.0)
		# Depth maps onto the TOP of the palette ramp only. Using the whole ramp leaves every star
		# in the near half of the tunnel drawn in the dim colour, and a starfield of dim streaks on
		# a dark stage is a black rectangle.
		var colour: Color = palette_at(0.3 + 0.7 * depth)
		# Fade in from the centre and out at the rim, so stars neither pop into nor off the screen.
		colour.a *= clampf(depth * 4.0, 0.0, 1.0) * clampf((1.0 - depth) * 3.0, 0.0, 1.0)
		colours[i] = colour
	draw_multiline_colors(points, colours, STREAK_WIDTH)

	# Heads last, so a near star's disc sits over the streaks of the ones behind it.
	for i: int in STAR_COUNT:
		var depth: float = clampf(_distance[i] / KILL_RADIUS, 0.0, 1.0)
		var radius: float = lerpf(HEAD_MIN, HEAD_MAX, depth)
		if colours[i].a <= 0.02:
			continue
		draw_circle(heads[i], radius, colours[i])
