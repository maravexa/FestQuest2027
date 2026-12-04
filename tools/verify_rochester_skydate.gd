extends "res://tools/verify_festquest_rochester.gd"

func _exercise() -> void:
	var tree := get_tree()
	var boot := Time.get_ticks_msec()
	tree.current_scene=null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var router := tree.current_scene.get_node("MapRouter") as MapRouter
	while router.current_map_id!=&"fq_rochester" or router._transitioning:
		if Time.get_ticks_msec()-boot>70_000:
			_check("real entry reaches the dated Rochester map",false)
			tree.quit(1)
			return
		await tree.process_frame
	var clock := tree.current_scene.get_node("DayNightCycle") as DayNightCycle
	var map: Node3D = MapContext.instance.active_map
	var player: CharacterBody3D = MapContext.instance.player
	clock.set_time_paused(true)
	var initial := clock.rochester_local_datetime()
	_check("the game starts on Aug 1 2027 in Rochester daylight",not initial.is_empty() and
		initial.year==2027 and initial.month==8 and initial.day==1 and initial.hour==12 and initial.zone=="EDT")
	if initial.is_empty():
		tree.quit(1)
		return
	var stamp := "/skydate 2027-08-17T23:30"
	var reported := _exec("skydate",player)
	_check("skydate reads the actual in-game clock without changing it",reported.level=="ok" and reported.text.contains("2027-08-01"))
	var refused := _exec(stamp,player)
	_check("ordinary play cannot modify the dev clock",refused.level=="error" and clock.rochester_local_datetime()==initial)
	await _key(KEY_B)
	_check("real B enables the Rochester scene’s dev authority",map.can_dev_fast_travel())
	var moved := _exec(stamp,player)
	var state := clock.day_night_save_state()
	var utc := Time.get_unix_time_from_datetime_string("2027-08-18T03:30:00")
	_check("developer console sets exact Rochester civil time and persists its UTC equivalent",
		moved.level=="ok" and moved.text.contains("2027-08-17 23:30 EDT") and state.get("rochester_utc",-1)==utc)
	for invalid in ["2028-02-30T12:00","2028-03-12T02:30","2027-11-07T01:30","2041-05-01T00:00Z"]:
		var result := _exec("skydate "+invalid,player)
		_check(invalid+" rejected without altering the dated state",result.level=="error" and clock.day_night_save_state()==state)
	var reset := _exec("skydate 2027-08-01T16:00Z",player)
	_check("a copied UTC timestamp returns to August 1 noon EDT",
		reset.level=="ok" and reset.text.contains("2027-08-01 12:00 EDT"))
	tree.quit(int(_fail>0))

func _exec(command: String, player: Node) -> Dictionary:
	return OverworldCheats.run(command,player)[0]
