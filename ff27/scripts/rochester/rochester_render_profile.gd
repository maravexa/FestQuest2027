## Runtime post/AA choices for Rochester only. Terrain and water keep their
## own existing video knobs. Never changes renderer, real-light budget,
## graphics backend or global project settings.
extends RefCounted

const ENV_FIELDS: Array[StringName] = [
	&"tonemap_mode",&"ssao_enabled",&"ssao_radius",&"ssao_intensity",
	&"ssil_enabled",&"ssil_radius",&"ssil_intensity",
]
var _env: Environment
var _viewport: Viewport
var _original := {}
var _original_msaa: Viewport.MSAA = Viewport.MSAA_DISABLED
var _renderer := ""
var _applied := -1


func bind(env: Environment, viewport: Viewport, renderer: String = "") -> bool:
	var effective:=renderer if not renderer.is_empty() else RenderingServer.get_current_rendering_method()
	# Map-ready and the shell clock can report the same active environment.
	# Do not reset its AA/lighting and retrigger renderer pipeline state.
	if env!=null and is_instance_valid(viewport) and env==_env and viewport==_viewport and effective==_renderer:
		return true
	restore()
	if env == null or not is_instance_valid(viewport):
		return false
	_env=env
	_viewport=viewport
	_renderer=effective
	for key:StringName in ENV_FIELDS:
		_original[key]=env.get(key)
	_original_msaa=viewport.msaa_3d
	return true


func apply(tier: int) -> void:
	var level:=clampi(tier,0,2)
	if _env==null or not is_instance_valid(_viewport):
		return
	if _applied==level:
		# The clock initializes a shared environment with its filmic default
		# on map-changed. Restore only Rochester’s tonemap, not viewport AA or
		# normal-buffer effects already active before loading the meshes.
		if level==2 and _renderer=="forward_plus" and _env.tonemap_mode!=Environment.TONE_MAPPER_AGX:
			_env.tonemap_mode=Environment.TONE_MAPPER_AGX
		return
	_reset_values()
	_applied=level
	if level<2:
		return
	# MSAA preserves crisp road paint and thin bridge geometry without temporal
	# smearing. AA remains scoped to this map’s window.
	_viewport.msaa_3d=Viewport.MSAA_2X if _original_msaa==Viewport.MSAA_DISABLED else _original_msaa
	# 4.7 Compatibility and Forward+ both have contact occlusion. Mobile
	# currently lacks it, but still gets the AA path.
	if _renderer in ["gl_compatibility","forward_plus"]:
		_env.ssao_enabled=true
		_env.ssao_radius=1.35
		_env.ssao_intensity=1.25
	if _renderer=="forward_plus":
		_env.tonemap_mode=Environment.TONE_MAPPER_AGX
		_env.ssil_enabled=true
		_env.ssil_radius=2.0
		_env.ssil_intensity=0.65
	# Never add viewport-wide SDFGI to the streaming prototype, nor SSR to
	# simulate the dedicated water reflection/shore material.


func _reset_values() -> void:
	if _env!=null:
		for key:StringName in _original:
			_env.set(key,_original[key])
	if is_instance_valid(_viewport):
		_viewport.msaa_3d=_original_msaa


func restore() -> void:
	_reset_values()
	_original.clear()
	_env=null
	_viewport=null
	_applied=-1
