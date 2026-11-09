## AttackArrowsOverlay — draws attack arrows from attacker to target.
## Sits as a full-rect overlay above the board. mouse_filter = IGNORE so clicks pass through.
## Supports two modes:
##   Flash arrows     — animate as traveling projectiles (travel → hold → fade), then expire.
##   Persistent arrows — appear during end-of-combat preview, static, stay until cleared.
##
## A tracer's LOOK is (element colour) × (damage type). The element always supplies the colour and the
## damage always supplies the thickness; the DAMAGE TYPE (Constants.AttackType, carried per arrow)
## picks the silhouette so a hit reads as melee/ranged/spell at a glance:
##   MELEE  — a solid bar (no arrow tip).
##   RANGED — a run of little ">>>>>" darts marching toward the target.
##   SPELL  — a sine wave that slithers toward the target like a snake.
## Arrows with no damage type (`attack_type = -1`: the heal/buff delivery tracers and every non-TCG
## caller) keep the classic single arrow. Explicitly authored projectile shapes (BALL/CONE/BEAM/BURST/
## NONE) still win over the damage-type style — only the line default (AUTO/BOLT) is restyled.
class_name AttackArrowsOverlay
extends Control

## Named payload for committed tracers. Runtime resources stay inside the overlay and the existing
## relay signal remains the normalized LAN/replay boundary.
class FlashRequest extends RefCounted:
	signal arrived
	var from_global: Vector2
	var to_global: Vector2
	var damage: int
	var element: Constants.ElementType
	var offset: Vector2 = Vector2.ZERO
	var duration_scale: float = 1.0
	var shape: int = ProjectileShape.Kind.BOLT
	var vfx_scale: float = 1.0
	var attack_type: int = -1
	var color_override: Color = Color.TRANSPARENT
	var tracer_particle_id: StringName = &""
	var impact_particle_id: StringName = &""
	var particle_context: StringName = &"core"
	var sound_effect_id: StringName = &""
	var tracer_options: Dictionary = {}
	var cast_sound_id: StringName = &""
	var authored_audio_at_impact := false
	var impact_color_override: Color = Color.TRANSPARENT
	## Suppressed self-tracers can place their impact immediately while retaining
	## the ordinary effect lifetime for completion and cleanup.
	var instant_impact := false
	var travel_seconds := -1.0
	var source_occlusion := Rect2()
	var _arrival_emitted := false

	func emit_arrived() -> void:
		if _arrival_emitted:
			return
		_arrival_emitted = true
		arrived.emit()

	func _init(p_from: Vector2, p_to: Vector2, p_damage: int,
			p_element: Constants.ElementType) -> void:
		from_global = p_from
		to_global = p_to
		damage = p_damage
		element = p_element

const TracerConfiguration = preload("res://shared/vfx/tracer_configuration.gd")
const BeamParameters = preload("res://shared/vfx/beam_parameters.gd")
const ParticleLibrary = preload("res://shared/util/particle_preset_library.gd")
const ParticlePathEffect = preload("res://shared/vfx/particle_path_effect_2d.gd")
const ElementDefaults = preload("res://shared/vfx/element_particle_defaults.gd")
const Quality = preload("res://shared/vfx/particle_quality.gd")

## Active arrows.
## Each entry: {
##   from_pos: Vector2,       # local space
##   to_pos: Vector2,         # local space
##   damage: int,
##   element: Constants.ElementType,
##   offset: Vector2,         # perpendicular offset for parallel arrows (local space)
##   age: float,              # seconds since creation
##   total_lifetime: float,
##   travel_time: float,      # Phase 1: head moves from source to target
##   hold_time: float,        # Phase 2: full arrow visible, damage number shown
##   is_persistent: bool,     # preview arrows — no animation, never expire
##   is_preview: bool,        # hover damage preview — static + translucent (a persistent subset)
##   attack_type: int,        # Constants.AttackType picking the silhouette; -1 = classic arrow
## }
signal flash_request_added(request: FlashRequest)
var _arrows: Array[Dictionary] = []
var _particle_effects: Array[Node2D] = []
var _particle_quality_game: StringName = &"tcg"

## Legacy notification carrying global-space endpoints, damage, element, damage type and authored
## presentation IDs. Existing shared callers retain this established arity.
signal flash_arrow_added(from_global: Vector2, to_global: Vector2, damage: int,
	element: Constants.ElementType, attack_type: int, tracer_particle_id: StringName,
	impact_particle_id: StringName, sound_effect_id: StringName)
## Offset-aware companion used by LAN/replay consumers so remote playback keeps the same tracer
## lane, impact and sound. The legacy signal above remains available to existing callers and mods.
signal flash_arrow_added_with_offset(from_global: Vector2, to_global: Vector2, damage: int,
	element: Constants.ElementType, attack_type: int, tracer_particle_id: StringName,
	impact_particle_id: StringName, sound_effect_id: StringName, offset: Vector2)
signal became_idle
signal cancelled
signal settled(generation: int, completed: bool)

const TRAVEL_TIME: float = 0.25    # arrow head travels from source to target
const HOLD_TIME: float = 1.50      # full arrow holds before fading
const FADE_TIME: float = 0.25      # tail dissolves toward head
const TOTAL_LIFETIME: float = 2.0  # TRAVEL + HOLD + FADE
const PREVIEW_OPACITY: float = 0.5 # translucency factor for hover preview arrows
const MAX_PARALLEL_TRACERS: int = 3
const PARALLEL_TRACER_SPACING: float = 26.0

## Damage-type silhouette tuning (see the class doc).
const DART_SPEED: float = 110.0    # px/s the RANGED darts march along the line
const DART_MAX: int = 36           # hard cap on darts per tracer (spacing widens past it)
const WAVE_SPEED: float = 5.5      # rad/s the SPELL wave slithers
const WAVE_LENGTH: float = 56.0    # px per sine cycle of the SPELL wave
const WAVE_SAMPLES_PER_CYCLE: float = 12.0  # below ~8 the polyline aliases into a zigzag
const WAVE_SAMPLES_MAX: int = 192  # past this the cycle stretches instead of the curve coarsening

## Wall-clock accumulator driving the marching darts / slithering wave. Advanced whenever any tracer
## is alive, so every live tracer animates in sync instead of each one carrying its own phase.
var _clock: float = 0.0
var _generation: int = 0
var _idle_notified: bool = true

## Stable lane order for repeated attacks: the original centre line, then one line on either side.
## Callers cap previews at MAX_PARALLEL_TRACERS; committed volleys may cycle these three lanes.
static func parallel_offset(from_global: Vector2, to_global: Vector2, lane: int) -> Vector2:
	var lane_index := posmod(lane, MAX_PARALLEL_TRACERS)
	if lane_index == 0 or from_global.is_equal_approx(to_global):
		return Vector2.ZERO
	var direction := (to_global - from_global).normalized()
	var perpendicular := Vector2(-direction.y, direction.x)
	return perpendicular * PARALLEL_TRACER_SPACING * (1.0 if lane_index == 1 else -1.0)

static func parallel_count(attack_count: int) -> int:
	return clampi(attack_count, 0, MAX_PARALLEL_TRACERS)

## Opt-in batching preserves dart geometry and ordering; other consumers keep their existing path.
var batch_dart_geometry := false

func _ready() -> void:
	if not MiniGameSettings.video_changed.is_connected(_on_video_changed):
		MiniGameSettings.video_changed.connect(_on_video_changed)

func set_particle_quality_game(game: StringName) -> void:
	_particle_quality_game = game
	_on_video_changed(game, &"particle_quality")

func _on_video_changed(game: StringName, key: StringName) -> void:
	if game != _particle_quality_game or key not in [&"", &"particle_quality"]:
		return
	var was_idle := is_idle()
	# Existing effects retain their authored amount, so retire them on every tier transition.
	for effect: Node2D in _particle_effects.duplicate():
		if is_instance_valid(effect):
			effect.call("cancel")
	_particle_effects.clear()
	for arrow: Dictionary in _arrows:
		arrow["custom_tracer"] = false
		arrow["custom_impact"] = false
		arrow["impact_spawned"] = true
	queue_redraw()
	_emit_idle_transition(was_idle)

func _process(delta: float) -> void:
	var was_idle := is_idle()
	_clock += delta
	var needs_redraw := false
	var to_remove: Array[int] = []

	for i in range(_arrows.size()):
		var arrow := _arrows[i]
		if not arrow.is_persistent:
			arrow.age += delta
			needs_redraw = true
			if not arrow.get("impact_spawned", true) and arrow.age >= arrow.travel_time:
				arrow["impact_spawned"] = true
				_spawn_particle_impact(arrow)
			if not arrow.get("arrival_emitted", false) and arrow.age >= arrow.travel_time:
				arrow["arrival_emitted"] = true
				var request: FlashRequest = arrow.get("request")
				if request != null:
					request.emit_arrived()
			if arrow.age >= arrow.total_lifetime:
				to_remove.append(i)
		else:
			_sync_planning_visual(arrow)
			# Persistent arrows with a live source need a redraw every frame so that
			# stance-dependent values (damage, element) are always current.
			if arrow.has("source"):
				needs_redraw = true

	# Remove expired flash arrows (reverse order to preserve indices)
	for i in range(to_remove.size() - 1, -1, -1):
		_arrows.remove_at(to_remove[i])

	if needs_redraw or not to_remove.is_empty():
		queue_redraw()

	if _arrows.is_empty():
		set_process(false)
	_emit_idle_transition(was_idle)

## Add a flash arrow — travels from source to target, holds, then fades out.
## offset is a perpendicular displacement in global space used for parallel parry arrows.
## duration_scale shortens/lengthens the whole travel→hold→fade lifetime uniformly (1.0 = the
## card-game default). IconsTD passes a fraction so its rapid tower fire reads as snappy zaps that
## don't pile up on screen, while the thickness-by-damage look is shared unchanged.
## `shape` is a ProjectileShape.Kind — the 2D translation of the unified projectile look (BOLT = the
## classic arrow and the default, so existing callers are unchanged; BALL = a traveling orb, CONE =
## a spray wedge, BEAM = an instant full-length flash, BURST = an impact flash at the target). The
## element still supplies the colour. The shape is a local cosmetic only, so the LAN relay signal does
## not carry it; viewers fall back to the default line.
## `attack_type` is a Constants.AttackType picking the damage-type silhouette (MELEE bar / RANGED
## darts / SPELL wave). -1 — the default, and what every heal, cleanse and buff tracer passes — keeps
## the classic single arrow. It IS relayed, so spectators see the same silhouette.
func add_flash_arrow(from_global: Vector2, to_global: Vector2, damage: int, element: Constants.ElementType, offset: Vector2 = Vector2.ZERO, duration_scale: float = 1.0, shape: int = ProjectileShape.Kind.BOLT, vfx_scale: float = 1.0, attack_type: int = -1, color_override: Color = Color.TRANSPARENT, tracer_particle_id: StringName = &"", impact_particle_id: StringName = &"", particle_context: StringName = &"core", sound_effect_id: StringName = &"") -> void:
	var request := FlashRequest.new(from_global, to_global, damage, element)
	request.offset = offset
	request.duration_scale = duration_scale
	request.shape = shape
	request.vfx_scale = vfx_scale
	request.attack_type = attack_type
	request.color_override = color_override
	request.tracer_particle_id = tracer_particle_id
	request.impact_particle_id = impact_particle_id
	request.particle_context = particle_context
	request.sound_effect_id = sound_effect_id
	add_flash_request(request)

## Preferred named request surface. Keep add_flash_arrow as a bounded compatibility adapter.
## Keep source-card coverage while drawing arrivals above target cards. This
## changes only visible geometry, never the request anchors or arrival deadline.
static func _source_edge(origin: Vector2, target: Vector2, rect: Rect2) -> Vector2:
	if not rect.has_area() or not rect.has_point(origin): return origin
	if rect.has_point(target): return target
	var direction := target - origin
	var fraction := 1.0
	if direction.x > 0: fraction = minf(fraction, (rect.end.x - origin.x) / direction.x)
	elif direction.x < 0: fraction = minf(fraction, (rect.position.x - origin.x) / direction.x)
	if direction.y > 0: fraction = minf(fraction, (rect.end.y - origin.y) / direction.y)
	elif direction.y < 0: fraction = minf(fraction, (rect.position.y - origin.y) / direction.y)
	return origin + direction * clampf(fraction, 0.0, 1.0)

func add_flash_request(request: FlashRequest) -> void:
	if _particle_quality_game == &"tcg" and request.particle_context == &"core":
		if request.tracer_particle_id == &"": request.tracer_particle_id = ElementDefaults.tracer_for(request.element)
		if request.impact_particle_id == &"": request.impact_particle_id = ElementDefaults.impact_for(request.element)
	if request.cast_sound_id != &"": AudioMgr.play_sfx(request.cast_sound_id,0.0,get_instance_id())
	if request.authored_audio_at_impact:
		var impact_sound := request.sound_effect_id
		var audio_owner := get_instance_id()
		var impact_element := int(request.element)
		request.arrived.connect(func(): AudioMgr.play_ability_hit(impact_sound, impact_element, 0.0, audio_owner), CONNECT_ONE_SHOT)
	_idle_notified = false
	var inv := get_global_transform().affine_inverse()
	var local_offset: Vector2 = inv.basis_xform(request.offset)
	var life_scale: float = maxf(request.duration_scale, 0.05)
	var tracer_preset: Resource = _particle_preset(request.tracer_particle_id, request.particle_context)
	var impact_preset: Resource = _particle_preset(request.impact_particle_id, request.particle_context)
	if _particle_effects.size() >= Quality.active_effect_cap(_particle_quality_game):
		tracer_preset = null
	if not Quality.enabled(_particle_quality_game):
		tracer_preset = null
		impact_preset = null
	if impact_preset == null and request.impact_particle_id not in [&"", &"__none__"] \
			and request.particle_context == &"core":
		impact_preset = _particle_preset(ElementDefaults.impact_for(int(request.element)), request.particle_context)
	if impact_preset != null and request.impact_color_override.a > 0.0:
		impact_preset = impact_preset.duplicate(true)
		impact_preset.base_color = request.impact_color_override
		impact_preset.palette_colors = PackedColorArray([
			request.impact_color_override.darkened(0.25), request.impact_color_override,
			request.impact_color_override.lightened(0.28)])
	var travel_time := 0.0 if request.instant_impact else (request.travel_seconds if request.travel_seconds >= 0.0 else TRAVEL_TIME * life_scale)
	var visible_from := _source_edge(request.from_global + request.offset, request.to_global + request.offset, request.source_occlusion) - request.offset
	_arrows.append({
		"request": request,
		"from_pos": inv * visible_from + local_offset,
		"to_pos": inv * request.to_global + local_offset,
		"damage": request.damage,
		"element": request.element,
		"offset": local_offset,
		"age": 0.0,
		"total_lifetime": TOTAL_LIFETIME * life_scale,
		"travel_time": travel_time,
		"hold_time": HOLD_TIME * life_scale,
		"is_persistent": false,
		"shape": request.shape,
		"attack_type": request.attack_type,
		"vfx_scale": maxf(request.vfx_scale, 0.05),
		"custom_tracer": tracer_preset != null,
		"path_bound_tracer": tracer_preset != null and bool(tracer_preset.path_bound_tracer),
		"suppress_tracer": request.tracer_particle_id == &"__none__",
		"custom_impact": impact_preset != null,
		"suppress_impact": request.impact_particle_id == &"__none__",
		"impact_preset": impact_preset,
		"impact_spawned": impact_preset == null,
		"arrival_emitted": false,
		# A stable per-arrow seed so the palette particle spray is deterministic frame-to-frame (it is
		# redrawn every frame during the arrow's life) instead of jittering.
		"seed": _next_fx_seed(),
	})
	# Alternate rulesets may have their own element palette without changing core enum IDs.
	if request.color_override.a > 0.0:
		_arrows.back()["color_override"] = request.color_override
	if tracer_preset != null and _particle_effects.size() < Quality.active_effect_cap(_particle_quality_game):
		var effect: Node2D = ParticlePathEffect.new()
		_track_particle_effect(effect)
		effect.configure_tracer(tracer_preset, _arrows.back().from_pos, _arrows.back().to_pos,
			_arrows.back().travel_time, _arrows.back().total_lifetime, _arrows.back().vfx_scale * BeamParameters.damage_scale(request.damage),
			_particle_quality_game, _inherited_particle_colors(tracer_preset, request.element,
				request.color_override), request.tracer_options)
	elif tracer_preset != null:
		# Budget pressure falls back to the readable classic line; never hide the action.
		_arrows.back()["custom_tracer"] = false
	set_process(true)
	queue_redraw()
	flash_request_added.emit(request)
	flash_arrow_added.emit(request.from_global, request.to_global, request.damage, request.element,
		request.attack_type, request.tracer_particle_id, request.impact_particle_id,
		request.sound_effect_id)
	flash_arrow_added_with_offset.emit(request.from_global, request.to_global, request.damage,
		request.element, request.attack_type, request.tracer_particle_id, request.impact_particle_id,
		request.sound_effect_id, request.offset)
	if request.instant_impact:
		var arrow: Dictionary = _arrows.back()
		if not arrow.get("impact_spawned", true):
			arrow["impact_spawned"] = true
			_spawn_particle_impact(arrow)
		arrow["arrival_emitted"] = true
		request.emit_arrived()

## Monotonic per-arrow seed source for the particle spray — avoids Time/random calls in _draw and
## keeps each arrow's motes stable while still differing between arrows.
var _fx_seed_counter: int = 0
func _next_fx_seed() -> int:
	_fx_seed_counter += 1
	return _fx_seed_counter * 2654435761  # Knuth multiplicative hash spread

func _particle_preset(id: StringName, context: StringName) -> Resource:
	if id == &"" or id == &"__none__":
		return null
	return ParticleLibrary.load_by_id(str(id), context) as Resource

func _track_particle_effect(effect: Node2D) -> void:
	_particle_effects.append(effect)
	add_child(effect)
	effect.tree_exited.connect(func() -> void:
		_particle_effects.erase(effect)
		_emit_idle_transition(false))

func _spawn_particle_impact(arrow: Dictionary) -> void:
	var preset: Resource = arrow.get("impact_preset")
	if preset == null or _particle_effects.size() >= Quality.active_effect_cap(_particle_quality_game):
		return
	var effect: Node2D = ParticlePathEffect.new()
	_track_particle_effect(effect)
	var request: FlashRequest = arrow.get("request")
	var element: int = int(request.element) if request != null else int(arrow.get("element", Constants.ElementType.PHYSICAL))
	var override := (request.impact_color_override if request.impact_color_override.a > 0.0 else request.color_override) if request != null else Color.TRANSPARENT
	effect.configure_impact(preset, arrow.to_pos,
		maxf(0.08, float(arrow.total_lifetime) - float(arrow.age)), float(arrow.vfx_scale),
		_particle_quality_game, _inherited_particle_colors(preset, element, override))

## Plays a target-local authored effect without manufacturing a tracer. Icons TCG uses this for
## buff/debuff feedback; the overlay retains quality caps and completion ownership in one place.
func play_particle_at(at_global: Vector2, particle_id: StringName, element: int,
		color_override: Color = Color.TRANSPARENT, vfx_scale: float = 1.0, particle_context: StringName = &"core") -> void:
	if not Quality.enabled(_particle_quality_game) \
			or _particle_effects.size() >= Quality.active_effect_cap(_particle_quality_game):
		return
	var preset: Resource = _particle_preset(particle_id, particle_context)
	if preset == null:
		return
	_idle_notified = false
	var effect: Node2D = ParticlePathEffect.new()
	_track_particle_effect(effect)
	var at_local := get_global_transform().affine_inverse() * at_global
	effect.configure_impact(preset, at_local, maxf(0.08, float(preset.lifetime)),
		maxf(0.05, vfx_scale), _particle_quality_game,
		_inherited_particle_colors(preset, element, color_override))

func _inherited_particle_colors(preset: Resource, element: int,
		color_override: Color = Color.TRANSPARENT) -> PackedColorArray:
	if preset == null or not bool(preset.inherit_element_color):
		return PackedColorArray()
	var palette := ElementPalette.for_element(element)
	var base: Color = color_override if color_override.a > 0.0 else palette.core_color()
	return PackedColorArray([
		base.darkened(0.28), base, palette.accent, base.lightened(0.3),
	])

## Set persistent arrows (for end-of-combat preview) — replaces any existing persistent arrows.
## arrow_data entries must have: from_global, to_global, damage, element.
## Optional: attack_type — a Constants.AttackType picking the damage-type silhouette (-1 = classic arrow).
## Optional: source — an object with get_effective_attack() / get_active_element() /
## get_active_attack_type() for live updates (a stance flip can change all three).
## Optional: offset — a global-space perpendicular displacement for a parallel tracer lane.
func set_persistent_arrows(arrow_data: Array[Dictionary]) -> void:
	_clear_planning_visuals(false)
	# Remove existing persistent arrows, keep flash arrows and translucent hover-preview arrows
	_arrows = _arrows.filter(func(a: Dictionary) -> bool: return not a.is_persistent or a.get("is_preview", false))

	var inv := get_global_transform().affine_inverse()
	for data: Dictionary in arrow_data:
		var local_offset: Vector2 = inv.basis_xform(data.get("offset", Vector2.ZERO))
		var entry: Dictionary = {
			"from_pos": inv * data.from_global + local_offset,
			"to_pos": inv * data.to_global + local_offset,
			"damage": data.damage,
			"element": data.element,
			"offset": local_offset,
			"age": 0.0,
			"total_lifetime": 0.0,
			"travel_time": 0.0,
			"hold_time": 0.0,
			"is_persistent": true,
			"attack_type": int(data.get("attack_type", -1)),
		}
		if data.has("source"):
			entry["source"] = data["source"]
		entry["presentation_data"] = data.duplicate()
		_arrows.append(entry)
		_sync_planning_visual(entry)

	# Ensure _process is running so persistent arrows with live sources get redrawn each frame.
	if not _arrows.is_empty():
		set_process(true)
	queue_redraw()

## Clear persistent arrows only (flash arrows animate on their own; preview arrows persist).
func clear_persistent_arrows() -> void:
	_clear_planning_visuals(false)
	_arrows = _arrows.filter(func(a: Dictionary) -> bool: return not a.is_persistent or a.get("is_preview", false))
	queue_redraw()

## Set translucent hover-preview arrows — replaces any existing preview arrows.
## Used during target selection to show the damage that WOULD be dealt (including
## splash/momentum hops) before the player commits to a target.
## arrow_data entries must have: from_global, to_global, damage, element.
## Optional: attack_type — a Constants.AttackType picking the damage-type silhouette (-1 = classic
## arrow), so a hover preview reads as the same melee bar / dart run / spell wave the hit will draw.
## Optional: offset — a global-space perpendicular displacement for parallel return tracers.
func set_preview_arrows(arrow_data: Array[Dictionary]) -> void:
	_clear_planning_visuals(true)
	# Remove existing preview arrows, keep flash and end-of-combat persistent arrows
	_arrows = _arrows.filter(func(a: Dictionary) -> bool: return not a.get("is_preview", false))

	var inv := get_global_transform().affine_inverse()
	for data: Dictionary in arrow_data:
		var local_offset: Vector2 = inv.basis_xform(data.get("offset", Vector2.ZERO))
		_arrows.append({
			"from_pos": inv * data.from_global + local_offset,
			"to_pos": inv * data.to_global + local_offset,
			"damage": data.damage,
			"element": data.element,
			"offset": local_offset,
			"age": 0.0,
			"total_lifetime": 0.0,
			"travel_time": 0.0,
			"hold_time": 0.0,
			"is_persistent": true,
			"is_preview": true,
			"presentation_data": data.duplicate(),
			"attack_type": int(data.get("attack_type", -1)),
		})

	for entry in _arrows:
		if entry.get("is_preview",false):_sync_planning_visual(entry)
	if not _arrows.is_empty():
		set_process(true)
	queue_redraw()

## Clear hover-preview arrows only (flash + persistent arrows are left untouched).
func clear_preview_arrows() -> void:
	_clear_planning_visuals(true)
	_arrows = _arrows.filter(func(a: Dictionary) -> bool: return not a.get("is_preview", false))
	queue_redraw()

## Clear everything.
func clear_all() -> void:
	AudioMgr.stop_sfx_owner(get_instance_id())
	_clear_planning_visuals(false)
	_clear_planning_visuals(true)
	var had_active := not is_idle()
	var cancelled_generation := _generation
	_generation += 1
	_arrows.clear()
	for effect: Node2D in _particle_effects.duplicate():
		if is_instance_valid(effect):
			effect.call("cancel")
	_particle_effects.clear()
	set_process(false)
	queue_redraw()
	if had_active:
		cancelled.emit()
	settled.emit(cancelled_generation, false)
	_emit_idle_transition(false)

## Preview and persistent planning arrows do not block turn/result progression.
func is_idle() -> bool:
	for arrow: Dictionary in _arrows:
		if not bool(arrow.get("is_persistent", false)):
			return false
	return _particle_effects.is_empty()

func await_idle() -> bool:
	if is_idle():
		return true
	var generation := _generation
	var result: Array = await settled
	return int(result[0]) == generation and bool(result[1])

func _emit_idle_transition(was_idle: bool) -> void:
	if not was_idle and is_idle() and not _idle_notified:
		_idle_notified = true
		settled.emit(_generation, true)
		became_idle.emit()

func _exit_tree() -> void:
	clear_all()

func _draw() -> void:
	for arrow: Dictionary in _arrows:
		_draw_arrow(arrow)

func _draw_arrow(arrow: Dictionary) -> void:
	var from: Vector2 = arrow.from_pos
	var to: Vector2 = arrow.to_pos
	# For persistent arrows with a live source, query current stance-dependent values so
	# the tracer always reflects the creature's actual attack and element at draw time.
	var damage: int
	var element: Constants.ElementType
	if arrow.is_persistent and arrow.has("source"):
		var src: Object = arrow["source"]
		damage = src.get_effective_attack()
		element = src.get_active_element()
	else:
		damage = arrow.damage
		element = arrow.element
	var age: float = arrow.age
	var is_persistent: bool = arrow.is_persistent

	var element_color: Color = arrow.get("color_override", Constants.ELEMENT_COLORS.get(element, Color("#B09980")))

	# Arrow thickness based on damage (scaled up for visibility)
	var thickness: float
	if damage <= 2:
		thickness = 6.0
	elif damage <= 4:
		thickness = 10.5
	elif damage <= 6:
		thickness = 15.0
	else:
		thickness = 19.5

	# Contrasting border color
	var brightness: float = element_color.r * 0.299 + element_color.g * 0.587 + element_color.b * 0.114
	var border_color: Color
	if brightness > 0.5:
		border_color = Color(0.1, 0.1, 0.1)
	else:
		border_color = Color(0.85, 0.85, 0.85)

	# --- Compute animation state ---
	var head_t: float = 1.0      # how far the head has traveled (0=source, 1=target)
	var tail_t: float = 0.0      # how far the tail has dissolved (0=source, 1=target)
	var opacity: float = 1.0

	if is_persistent:
		head_t = 1.0
		tail_t = 0.0
		opacity = 1.0
	else:
		var travel_time: float = arrow.travel_time
		var hold_time: float = arrow.hold_time
		var fade_start: float = travel_time + hold_time

		if age < travel_time:
			# Phase 1: TRAVEL — head moves toward target
			head_t = age / travel_time
			tail_t = 0.0
			opacity = 1.0
		elif age < fade_start:
			# Phase 2: HOLD — full arrow visible
			head_t = 1.0
			tail_t = 0.0
			opacity = 1.0
		else:
			# Phase 3: FADE — tail dissolves toward head
			head_t = 1.0
			var fade_progress: float = (age - fade_start) / (arrow.total_lifetime - fade_start)
			tail_t = fade_progress
			opacity = 1.0 - fade_progress

	# Hover-preview arrows render translucent so they read as "what would happen"
	# rather than a committed attack.
	if arrow.get("is_preview", false):
		opacity *= PREVIEW_OPACITY

	var line_color := Color(element_color.r, element_color.g, element_color.b, opacity)
	var border_draw := Color(border_color.r, border_color.g, border_color.b, opacity * 0.8)
	# Most selected presets own the complete tracer silhouette. Path-bound presets decorate the
	# classic damage silhouette; `__none__` suppresses it and an empty preset keeps the fallback.
	if (arrow.get("custom_tracer", false) and not arrow.get("path_bound_tracer", false)) \
			or arrow.get("suppress_tracer", false):
		return

	# Shape dispatch — the (element × shape) 2D look. BOLT (default) is the line silhouette that the
	# damage type then restyles; everything else is an explicitly authored shape and wins outright.
	var shape: int = int(arrow.get("shape", ProjectileShape.Kind.BOLT))
	if shape == ProjectileShape.Kind.AUTO:
		shape = ProjectileShape.Kind.BOLT

	# Damage-type silhouette (MELEE bar / RANGED darts / SPELL wave). -1 keeps the classic arrow.
	var attack_type: int = _arrow_attack_type(arrow)
	var styled: bool = attack_type >= 0 and shape == ProjectileShape.Kind.BOLT

	# Palette particles — the 2D echo of the 3D ImpactBurst/ProjectileFx3D spray. Drawn under the
	# shape silhouette for live flash tracers only (NONE and static preview/persistent arrows skip it),
	# so Icons TCG + IconsTD show each element's actual particle flavour instead of a bare line.
	if not is_persistent and shape != ProjectileShape.Kind.NONE \
			and not arrow.get("custom_tracer", false):
		var head_pos: Vector2 = from.lerp(to, head_t)
		_draw_particles(arrow, head_pos, to, element_color, element, thickness, opacity)

	match shape:
		ProjectileShape.Kind.NONE:
			return
		ProjectileShape.Kind.BURST:
			_draw_orb(to, thickness, element_color, line_color, border_draw)
			return
		ProjectileShape.Kind.BEAM:
			_draw_beam(from, to, thickness, line_color, border_draw)
			return
		ProjectileShape.Kind.CONE:
			_draw_cone(from, to, thickness, line_color, border_draw)
			return

	# Line-based shapes (BOLT, BALL) travel along the segment.
	var draw_from: Vector2 = from.lerp(to, tail_t)  # tail position
	var draw_to: Vector2 = from.lerp(to, head_t)    # head position

	if shape == ProjectileShape.Kind.BALL:
		# A traveling orb head, no shaft.
		_draw_orb(draw_to, thickness, element_color, line_color, border_draw)
		return

	# Skip if segment is too short to draw meaningfully
	if draw_from.distance_to(draw_to) < 2.0:
		return

	# Damage-type silhouettes — all three keep the element colour and the damage-scaled thickness,
	# and none of them draws the travelling head glow (it would blob the end back into an arrow tip).
	if styled:
		match attack_type:
			Constants.AttackType.RANGED:
				_draw_dart_run(draw_from, draw_to, thickness, line_color, border_draw)
			Constants.AttackType.SPELL:
				_draw_spell_wave(draw_from, draw_to, thickness, line_color, border_draw)
			_:
				_draw_melee_bar(draw_from, draw_to, thickness, line_color, border_draw)
		return

	# BOLT — the classic arrow: border line + main line + arrowhead.
	draw_line(draw_from, draw_to, border_draw, thickness + 2.5, true)

	# Main line
	draw_line(draw_from, draw_to, line_color, thickness, true)

	# Bright projectile head glow during travel phase
	if not is_persistent and age < arrow.travel_time:
		var glow_color := Color(
			minf(element_color.r + 0.3, 1.0),
			minf(element_color.g + 0.3, 1.0),
			minf(element_color.b + 0.3, 1.0),
			opacity
		)
		draw_circle(draw_to, thickness + 2.0, glow_color)

	# Arrowhead at the head position
	var direction: Vector2 = (to - from).normalized()
	var perpendicular: Vector2 = Vector2(-direction.y, direction.x)
	var head_size: float = thickness * 3.0
	var head_base: Vector2 = draw_to - direction * head_size

	var head_points := PackedVector2Array([
		draw_to,
		head_base + perpendicular * head_size * 0.5,
		head_base - perpendicular * head_size * 0.5,
	])
	draw_colored_polygon(head_points, border_draw)

	var inner_size: float = head_size * 0.7
	var inner_base: Vector2 = draw_to - direction * inner_size
	var inner_points := PackedVector2Array([
		draw_to,
		inner_base + perpendicular * inner_size * 0.5,
		inner_base - perpendicular * inner_size * 0.5,
	])
	draw_colored_polygon(inner_points, line_color)

	# NOTE: tracers no longer draw an inline damage number. Every damage/heal amount is now shown as a
	# large FloatingCombatText number on the target itself — the committed-hit floating number, the
	# hover-preview number on each affected creature, and the end-of-combat direct-attack total painted
	# on the opponent's identity square. Drawing a pill on the line too would just double up the figure.

# ---------------------------------------------------------------------------
# Damage-type silhouettes — the (element colour) × (damage type) look. MELEE = a solid bar,
# RANGED = a run of little ">>>>>" darts, SPELL = a slithering sine wave. The darts and the wave
# march using the shared _clock, so only tracers that redraw every frame (flash arrows and the
# end-of-combat arrows with a live source) animate; static hover previews hold a still frame.
# ---------------------------------------------------------------------------

## The damage type this arrow should be drawn as, or -1 for the classic arrow. Persistent arrows with
## a live source re-query it every frame so a stance flip changes the silhouette along with the
## damage and element already read that way.
func _arrow_attack_type(arrow: Dictionary) -> int:
	if arrow.is_persistent and arrow.has("source"):
		var src: Object = arrow["source"]
		if src != null and src.has_method("get_active_attack_type"):
			return int(src.get_active_attack_type())
	return int(arrow.get("attack_type", -1))

## MELEE — a solid bar of damage: the classic tracer with its arrowhead removed. Flat caps (draw_line
## adds none) keep it reading as a bar rather than a dart.
func _draw_melee_bar(from: Vector2, to: Vector2, thickness: float, line_color: Color, border_draw: Color) -> void:
	draw_line(from, to, border_draw, thickness + 2.5, true)
	draw_line(from, to, line_color, thickness, true)

## RANGED — a dotted line whose "dots" are little arrows (">>>>>"), marching toward the target. Each
## dart is the same bordered-triangle pair the classic arrowhead uses, so the vocabulary matches.
func _draw_dart_run(from: Vector2, to: Vector2, thickness: float, line_color: Color, border_draw: Color) -> void:
	var seg: Vector2 = to - from
	var length: float = seg.length()
	if length < 6.0:
		return
	var dir: Vector2 = seg / length
	var perp: Vector2 = Vector2(-dir.y, dir.x)
	var wing: float = maxf(thickness * 0.75, 5.0)   # half-height of one dart
	var depth: float = maxf(thickness * 1.35, 7.0)  # how far the wings trail behind the tip
	var step: float = depth * 1.35                  # tip-to-tip spacing — tight, so it reads ">>>>>"
	# Keep the draw cost bounded on long tracers rather than scaling with the board.
	if length / step > float(DART_MAX):
		step = length / float(DART_MAX)
	# The border dart is the same triangle grown around its own centre, so the outline is even
	# instead of pinching to nothing at the tip (which is what the single arrowhead gets away with).
	var edge: float = maxf(thickness * 0.16, 1.5)
	var d: float = fposmod(_clock * DART_SPEED, step) + depth
	var vertices := PackedVector2Array()
	var colors := PackedColorArray()
	while d <= length:
		var tip: Vector2 = from + dir * d
		var back: Vector2 = tip - dir * depth
		var border_points := PackedVector2Array([
			tip + dir * edge, back + perp * (wing + edge) - dir * edge, back - perp * (wing + edge) - dir * edge])
		var fill_points := PackedVector2Array([tip, back + perp * wing, back - perp * wing])
		if batch_dart_geometry:
			vertices.append_array(border_points)
			vertices.append_array(fill_points)
			colors.append_array(PackedColorArray([border_draw, border_draw, border_draw, line_color, line_color, line_color]))
		else:
			draw_colored_polygon(border_points, border_draw)
			draw_colored_polygon(fill_points, line_color)
		d += step
	if batch_dart_geometry and not vertices.is_empty():
		# Each six vertices retain the border/fill draw order of one dart.
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(),
			PackedInt32Array(range(vertices.size())), vertices, colors)

## SPELL — a sine wave slithering toward the target like a snake. The wavelength is fixed in pixels
## (so a long tracer gets more crests, not stretched ones) and the phase runs with the clock, which
## makes the crests travel source→target. The amplitude is tapered to zero at both ends so the snake
## still starts on the caster and lands on the target.
func _draw_spell_wave(from: Vector2, to: Vector2, thickness: float, line_color: Color, border_draw: Color) -> void:
	var seg: Vector2 = to - from
	var length: float = seg.length()
	if length < WAVE_LENGTH:
		# Too short to fit a cycle — draw the plain bar rather than a bent stub.
		_draw_melee_bar(from, to, thickness, line_color, border_draw)
		return
	var dir: Vector2 = seg / length
	var perp: Vector2 = Vector2(-dir.y, dir.x)
	# Mostly flat in the damage, so a 1-damage spell still visibly slithers; capped on short tracers
	# so a two-square hop doesn't whip.
	var amp: float = minf(maxf(thickness * 0.45 + 5.0, 7.0), length * 0.12)
	# Sampling follows the CYCLE COUNT, not the pixel length — sampling by length alone aliases a
	# long tracer's many cycles into a zigzag. Past the sample budget the wavelength stretches rather
	# than the curve coarsening, so an unusually long tracer gets a lazier snake, never a sawtooth.
	var wavelength: float = WAVE_LENGTH
	var samples: int = int(length / wavelength * WAVE_SAMPLES_PER_CYCLE)
	if samples > WAVE_SAMPLES_MAX:
		samples = WAVE_SAMPLES_MAX
		wavelength = length / (float(WAVE_SAMPLES_MAX) / WAVE_SAMPLES_PER_CYCLE)
	samples = maxi(samples, 16)
	var phase: float = _clock * WAVE_SPEED
	var points := PackedVector2Array()
	points.resize(samples + 1)
	for i in range(samples + 1):
		var t: float = float(i) / float(samples)
		var d: float = t * length
		var taper: float = smoothstep(0.0, 0.16, t) * smoothstep(0.0, 0.16, 1.0 - t)
		var wobble: float = sin(d / wavelength * TAU - phase) * amp * taper
		points[i] = from + dir * d + perp * wobble
	draw_polyline(points, border_draw, thickness + 2.5, true)
	draw_polyline(points, line_color, thickness, true)

# ---------------------------------------------------------------------------
# Shape draw helpers (the 2D translation of ProjectileShape) — BALL / BURST orb, BEAM, CONE.
# BOLT is drawn inline in _draw_arrow above (the classic arrow).
# ---------------------------------------------------------------------------

## A glowing filled orb — the head of a BALL projectile and the impact flash of a BURST.
func _draw_orb(pos: Vector2, thickness: float, element_color: Color, line_color: Color, border_draw: Color) -> void:
	var r: float = thickness + 2.0
	draw_circle(pos, r + 2.5, border_draw)
	draw_circle(pos, r, line_color)
	var glow := Color(
		minf(element_color.r + 0.3, 1.0),
		minf(element_color.g + 0.3, 1.0),
		minf(element_color.b + 0.3, 1.0),
		line_color.a * 0.7
	)
	draw_circle(pos, r * 0.55, glow)

## A thin instant full-length streak (hitscan look) — no arrowhead, no travel.
func _draw_beam(from: Vector2, to: Vector2, thickness: float, line_color: Color, border_draw: Color) -> void:
	if from.distance_to(to) < 2.0:
		return
	var t: float = maxf(thickness * 0.5, 3.0)
	draw_line(from, to, border_draw, t + 2.0, true)
	draw_line(from, to, line_color, t, true)

## A translucent wedge widening from the caster toward the target (flames / breath AoE).
func _draw_cone(from: Vector2, to: Vector2, thickness: float, line_color: Color, border_draw: Color) -> void:
	var dir: Vector2 = to - from
	var length: float = dir.length()
	if length < 2.0:
		return
	dir /= length
	var perp: Vector2 = Vector2(-dir.y, dir.x)
	var half: float = thickness * 2.5  # spread at the far (target) end
	var fill := Color(line_color.r, line_color.g, line_color.b, line_color.a * 0.5)
	var poly := PackedVector2Array([
		from,
		to + perp * half,
		to - perp * half,
	])
	draw_colored_polygon(poly, fill)
	draw_polyline(PackedVector2Array([from, to + perp * half, to - perp * half, from]), border_draw, 2.0, true)

# ---------------------------------------------------------------------------
# Palette particles — the 2D translation of the shared ElementPalette spray. A short comet trail
# behind the travelling head, then an outward impact burst at the target. Deterministic per arrow
# (seeded at add time) and cheap (a handful of draw_circle calls), keeping the integrated-GPU budget.
# ---------------------------------------------------------------------------

## Draws this arrow's element particles for the current frame. `head` is the live projectile head
## (trail source), `target` the impact point, `element_color` the tint, `thickness`/`opacity` the
## damage-scaled size and current fade. Motion/accent/count come from the shared ElementPalette so the
## look matches the 3D layers.
func _draw_particles(arrow: Dictionary, head: Vector2, target: Vector2, element_color: Color, element: Constants.ElementType, thickness: float, opacity: float) -> void:
	if opacity <= 0.01 or not Quality.enabled(_particle_quality_game):
		return
	var palette := ElementPalette.for_element(element)
	var vfx_scale: float = float(arrow.get("vfx_scale", 1.0))
	var age: float = arrow.age
	var travel_time: float = arrow.travel_time
	var total: float = arrow.total_lifetime
	var rng := RandomNumberGenerator.new()
	rng.seed = int(arrow.get("seed", 0))

	var accent: Color = palette.accent
	var mote_r: float = maxf(thickness * 0.32, 2.0) * vfx_scale
	# Keep the count modest for the Compatibility renderer (a few live arrows may overlap).
	var count: int = Quality.scaled_amount(clampi(int(round(float(palette.amount) * 0.5 * vfx_scale)), 4, 16), _particle_quality_game)
	var move_dir: Vector2 = _motion_bias(palette.motion)

	# --- Impact burst: motes fan outward from the target once the head has arrived. ---
	if age >= travel_time:
		if arrow.get("custom_impact", false) or arrow.get("suppress_impact", false):
			return
		var burst_span: float = maxf(total - travel_time, 0.001)
		var burst_t: float = clampf((age - travel_time) / burst_span, 0.0, 1.0)
		var spread_rad: float = deg_to_rad(palette.spread)
		var reach: float = (thickness * 3.0 + 14.0) * vfx_scale
		for _i in range(count):
			var ang: float = rng.randf_range(-spread_rad, spread_rad)
			var dir: Vector2 = move_dir.rotated(ang) if move_dir != Vector2.ZERO else Vector2.RIGHT.rotated(rng.randf_range(0.0, TAU))
			var speed: float = rng.randf_range(0.4, 1.0)
			var eased: float = 1.0 - pow(1.0 - burst_t, 2.0)  # fast out, settle
			var pos: Vector2 = target + dir * reach * speed * eased
			var a: float = (1.0 - burst_t) * opacity
			if a <= 0.01:
				continue
			var r: float = mote_r * (1.0 - 0.45 * burst_t)
			draw_circle(pos, r + 1.0, Color(accent.r, accent.g, accent.b, a * 0.5))
			draw_circle(pos, r, Color(element_color.r, element_color.g, element_color.b, a))
	# --- Travel trail: a few motes streaming behind the moving head. ---
	else:
		var back: Vector2 = (head - target).normalized()  # points back up the flight path
		for i in range(mini(count, 6)):
			var t: float = float(i) / 6.0
			var jitter: Vector2 = Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)) * mote_r
			var pos: Vector2 = head + back * (t * mote_r * 4.0) + jitter
			var a: float = (1.0 - t) * opacity * 0.8
			draw_circle(pos, mote_r * (1.0 - 0.4 * t), Color(accent.r, accent.g, accent.b, a))

## Maps an ElementPalette.Motion to a 2D base spray direction (screen space: -y is up). RISE/GLOW/SMOKE
## drift up, DRIFT falls, everything else radiates outward (returned as ZERO → random full circle).
func _motion_bias(motion: int) -> Vector2:
	match motion:
		ElementPalette.Motion.RISE, ElementPalette.Motion.GLOW, ElementPalette.Motion.SMOKE:
			return Vector2(0.0, -1.0)
		ElementPalette.Motion.DRIFT:
			return Vector2(0.0, 1.0)
		_:  # FLICKER / SWIRL / MIST / DUST / SPARK — outward
			return Vector2.ZERO

func _clear_planning_visuals(preview: bool) -> void:
	for arrow in _arrows:
		if not arrow.is_persistent or bool(arrow.get("is_preview",false))!=preview:continue
		var visual: Node=arrow.get("planning_visual")
		if is_instance_valid(visual):visual.queue_free()
		arrow.erase("planning_visual");arrow.erase("planning_key")

func _sync_planning_visual(arrow: Dictionary) -> void:
	if _particle_quality_game!=&"tcg":return
	var data: Dictionary=arrow.get("presentation_data",{})
	var source: Object=data.get("source",arrow.get("source"))
	var element: int=int(arrow.element)
	var damage: int=int(arrow.damage)
	if is_instance_valid(source) and not bool(arrow.get("is_preview",false)):
		if source.has_method("get_active_element"):element=source.get_active_element()
		if source.has_method("get_effective_attack"):damage=source.get_effective_attack()
	var config:=TracerConfiguration.resolve(TracerConfiguration.ability_for(source),element)
	for key in ["shape","vfx_scale","tracer_particle_id","impact_particle_id","tracer_options"]:
		if data.has(key):config[key]=data[key]
	var fingerprint := hash([config,element,damage,arrow.from_pos,arrow.to_pos,Quality.tier(_particle_quality_game)])
	if arrow.get("planning_key")==fingerprint:return
	var old: Node=arrow.get("planning_visual")
	if is_instance_valid(old):old.queue_free()
	arrow.erase("planning_visual");arrow["planning_key"]=fingerprint
	arrow["shape"]=config.shape;arrow["vfx_scale"]=config.vfx_scale
	arrow["custom_tracer"]=false;arrow["suppress_tracer"]=config.tracer_particle_id==&"__none__"
	var preset: Resource=_particle_preset(config.tracer_particle_id,&"core") if Quality.enabled(_particle_quality_game) else null
	if preset==null:return
	var planning_count:=0
	for entry in _arrows:
		if is_instance_valid(entry.get("planning_visual")):planning_count+=1
	if planning_count>=Quality.active_effect_cap(_particle_quality_game):return
	var effect := ParticlePathEffect.new();add_child(effect)
	effect.configure_tracer(preset,arrow.from_pos,arrow.to_pos,0.01,3600.0,config.vfx_scale*BeamParameters.damage_scale(damage),_particle_quality_game,_inherited_particle_colors(preset,element,Color.TRANSPARENT),config.tracer_options)
	effect.make_persistent()
	effect.modulate.a=PREVIEW_OPACITY if bool(arrow.get("is_preview",false)) else 1.0
	arrow["planning_visual"]=effect;arrow["custom_tracer"]=true
	arrow["path_bound_tracer"]=bool(preset.path_bound_tracer)
