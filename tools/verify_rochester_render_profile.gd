extends SceneTree

const Profile := preload("res://ff27/scripts/rochester/rochester_render_profile.gd")
var _failures:=0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var viewport:=SubViewport.new()
	root.add_child(viewport)
	var env:=Environment.new()
	env.ssao_radius=2.0
	env.ssao_intensity=0.7
	var profile:=Profile.new()
	for renderer:String in ["gl_compatibility","mobile","forward_plus"]:
		_check(profile.bind(env,viewport,renderer),renderer+" binds")
		profile.apply(2)
		_check(viewport.msaa_3d==Viewport.MSAA_2X,renderer+" High antialiasing")
		_check(env.ssao_enabled==(renderer!="mobile"),renderer+" contact occlusion gate")
		_check(env.ssil_enabled==(renderer=="forward_plus"),renderer+" indirect-light gate")
		_check((env.tonemap_mode==Environment.TONE_MAPPER_AGX)==(renderer=="forward_plus"),renderer+" tonemap gate")
		_check(profile.bind(env,viewport,renderer) and viewport.msaa_3d==Viewport.MSAA_2X
			and env.ssil_enabled==(renderer=="forward_plus"),renderer+" repeated shell binding leaves live effect state unchanged")
		if renderer=="forward_plus":
			env.tonemap_mode=Environment.TONE_MAPPER_FILMIC
			profile.apply(2)
			_check(env.tonemap_mode==Environment.TONE_MAPPER_AGX and viewport.msaa_3d==Viewport.MSAA_2X
				and env.ssao_enabled and env.ssil_enabled,"same-profile shell refresh restores only its intended tonemap")
		profile.apply(1)
		_check(not env.ssao_enabled and not env.ssil_enabled and is_equal_approx(env.ssao_radius,2.0) and is_equal_approx(env.ssao_intensity,0.7),renderer+" Balanced restores prior environment")
		profile.apply(2)
		profile.restore()
		_check(viewport.msaa_3d==Viewport.MSAA_DISABLED and not env.ssao_enabled and not env.ssil_enabled,renderer+" restoration on map exit")
	var scratch:=OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if scratch.is_empty() or not OS.get_user_data_dir().begins_with(scratch+"/"):
		_check(false,"preset test requires isolated FQ_CONTRACT_USER_ROOT and XDG directories")
	else:
		var video:=root.get_node("VideoSettings")
		for tier:int in range(3):
			video.apply_preset(tier)
			_check(video.rochester_rendering()==tier,"master preset sets Rochester tier %d"%tier)
		video.cycle(&"rochester_rendering")
		_check(video.rochester_rendering()==0 and video.display_value(&"rochester_rendering")=="Performance",
			"Rochester setting wraps and provides a readable label")
	quit(1 if _failures else 0)


func _check(ok:bool,label:String)->void:
	if not ok:
		_failures+=1
	print("FQ_RENDER_PROFILE %s %s" % ["PASS" if ok else "FAIL",label])
