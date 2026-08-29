## OceanState (autoload) — owns the global wave CLOCK and the rogue-wave SCHEDULER for the active map's
## water, and holds the one ACTIVE WaterConfig. It is the runtime hub the three water consumers read:
##   • WaterSurface.level_at()  — adds OceanState.surface_offset_at() so the swim/boat surface bobs,
##   • OceanRenderer            — pushes time + the live rogue swell into the shader each frame,
##   • the buoyancy queries      — sample the same surface_offset_at() the renderer draws.
##
## A map installs its config with set_active() (and clear()s it on exit). With no active OCEAN config the
## clock is frozen and every query returns flat water, so non-ocean maps pay nothing. Rogue swells are
## scheduled here (not in the shader) so the CPU buoyancy and the GPU surface share the exact same swell.
extends Node

## How often (seconds) a rogue swell is rolled for, and the carrier the WaterConfig chance is tested at.
const ROGUE_TICK: float = 4.0
## How far ahead of the player (along their heading) a rogue is centred, so it rolls toward/over them.
const ROGUE_LEAD: float = 90.0

## The advancing wave clock (seconds). Only ticks while an OCEAN config is active.
var time: float = 0.0
## The active map's water description, or null (flat water everywhere — the default).
var active_config: WaterConfig = null

## The live rogue swell, or {} when none. {center: Vector2, amp: float, radius: float} for the consumers,
## plus _start/_peak/_life bookkeeping for the envelope.
var _rogue: Dictionary = {}
var _tick_accum: float = 0.0

## Lazily-loaded MapContext script, resolved on the first rogue-swell roll rather than named
## statically (see _map_context).
static var _map_context_script: GDScript = null


## The live MapContext, or null when no overworld map is loaded.
##
## MapContext is reached through a runtime load() instead of by name ON PURPOSE. OceanState is an
## AUTOLOAD, so naming MapContext here — as a type annotation OR as a `MapContext.instance` member
## access — makes GDScript resolve that class while compiling this autoload at boot. MapContext in
## turn annotates WorldBuilder, whose 16 file-level preload() calls pull the whole overworld prop /
## NPC / terminal scene set, two shaders and three materials. That chain was executing at boot of
## the standalone Icons TCG — a card game with no overworld, no water and no terrain — where this
## autoload never does any work at all (active_config stays null, so _process returns immediately).
##
## Deferring the lookup to first use keeps the overworld behaviour identical and costs the card game
## nothing, because the card game never reaches this line.
func _map_context() -> Object:
	# A disable_3d build can never parse this script — it names Node3D-derived classes — so the load
	# is guaranteed to fail. Failing is already handled (null below), but Godot logs the whole parse
	# failure to the console on the way, which on the web build meant 25 red errors in every player's
	# devtools. Ask only when the answer can be yes. See BuildProfile.has_3d().
	if not BuildProfile.has_3d():
		return null
	if _map_context_script == null:
		_map_context_script = load("res://ff27/scripts/map_context.gd") as GDScript
	if _map_context_script == null:
		return null
	return _map_context_script.instance


## Installs `config` as the active water body (called by a map on enter). Resets the clock + any rogue.
func set_active(config: WaterConfig) -> void:
	active_config = config
	time = 0.0
	_rogue = {}
	_tick_accum = 0.0


## Drops the active water body back to still water (called by a map on exit).
func clear() -> void:
	active_config = null
	_rogue = {}


## True when the active body rolls waves (OCEAN mode).
func is_ocean() -> bool:
	return active_config != null and active_config.is_ocean()


## The vertical surface offset at (x, z) for the active config + clock, given the local column `depth`.
## 0 for a lake / no active ocean. This is the single function the drawn surface and the buoyant surface
## both resolve through (the renderer via the mirrored shader, gameplay via this call).
func surface_offset_at(x: float, z: float, depth: float) -> float:
	if active_config == null:
		return 0.0
	return WaterWaves.surface_offset(active_config, x, z, time, depth, _rogue)


## The live rogue swell for the renderer's uniforms ({} when none): {center, amp, radius}.
func current_rogue() -> Dictionary:
	return _rogue


func _process(delta: float) -> void:
	if not is_ocean():
		return
	time += delta
	_update_rogue()
	_schedule_rogue(delta)


## Eases the active rogue's amplitude up to its peak and back down over its lifetime (a half-sine
## envelope), clearing it when spent. Keeps {center, amp, radius} live for both consumers.
func _update_rogue() -> void:
	if _rogue.is_empty():
		return
	var age: float = time - float(_rogue["_start"])
	var life: float = float(_rogue["_life"])
	if age >= life or life <= 0.0:
		_rogue = {}
		return
	_rogue["amp"] = float(_rogue["_peak"]) * sin(PI * clampf(age / life, 0.0, 1.0))


## Once per ROGUE_TICK, rolls the config's rogue_chance and — on a hit, with the player out in deep
## enough water — spawns a rogue swell centred ahead of the player so it rolls toward them.
func _schedule_rogue(delta: float) -> void:
	if not _rogue.is_empty():
		return
	_tick_accum += delta
	if _tick_accum < ROGUE_TICK:
		return
	_tick_accum = 0.0
	if randf() >= active_config.rogue_chance:
		return
	var ctx: Object = _map_context()
	if ctx == null:
		return
	# Both untyped on purpose. TerrainGenerator would re-introduce the boot-time class resolution
	# _map_context() exists to avoid, and CharacterBody3D is not free either: OceanState is an
	# autoload, so it is parsed at boot even in the Icons TCG standalone, whose engine template is
	# built with disable_3d=yes and has no such class (see BuildProfile.has_3d). global_position and
	# get_height_at are both duck-typed.
	var player: Object = ctx.player
	var terrain: Object = ctx.terrain
	if player == null or terrain == null:
		return
	var px: float = player.global_position.x
	var pz: float = player.global_position.z
	if active_config.sea_level - terrain.get_height_at(px, pz) < active_config.rogue_min_depth:
		return
	# Centre the swell a little ahead of the player's heading (or a default offset when near-still), only
	# if that spot is also deep — so the rogue is born in open water, not breaking on a shoal.
	var heading: Vector2 = Vector2(player.velocity.x, player.velocity.z)
	if heading.length_squared() < 0.01:
		heading = Vector2(1.0, 0.0)
	heading = heading.normalized()
	var cx: float = px + heading.x * ROGUE_LEAD
	var cz: float = pz + heading.y * ROGUE_LEAD
	if active_config.sea_level - terrain.get_height_at(cx, cz) < active_config.rogue_min_depth:
		return
	_rogue = {
		"center": Vector2(cx, cz),
		"amp": 0.0,
		"radius": active_config.rogue_radius,
		"_start": time,
		"_life": active_config.rogue_lifetime,
		"_peak": active_config.rogue_amplitude,
	}
