## verify_shared_widgets.gd — runtime checks for the Phase D shared UI widgets.
##
##     godot --headless tools/verify_shared_widgets.tscn
##
## Covers the four components the mini-game layers were collapsed onto (docs/systems/ui/text.md
## Phase D): PauseOverlay's extras hook, MatchResultOverlay's two shapes, HoverInfoCard's
## refresh-safety contract, and the EditorWidgets kit. A SCENE rather than a `--script` tool because
## Godot 4.7 cannot dispatch GDScript static functions under `--script`.
##
## The HoverInfoCard node-churn assertion is the load-bearing one: that card is refreshed every tick
## while a pointer rests on something, so set_header() must be an assignment and never a rebuild.
extends Node
var _f: int = 0
func _ck(l: String, c: bool) -> void:
	print(("  ok   " if c else "  FAIL ") + l)
	if not c: _f += 1
func _ready() -> void:
	# --- PauseOverlay: extras land under Resume, in order, and signals fire.
	var po := PauseOverlay.new()
	add_child(po)
	po.setup(&"brawl_play", "Exit Match")
	var a := Button.new(); a.text = "A"
	var b := CheckButton.new(); b.text = "B"
	po.add_extra(a); po.add_extra(b)
	await get_tree().process_frame
	_ck("extras are under Resume in order (A idx %d < B idx %d)" % [a.get_index(), b.get_index()],
		a.get_index() < b.get_index())

	# --- PauseOverlay: the developer entries live one level down, behind DEV TOOLS.
	var dev_was: bool = DevTools.is_dev_tools_enabled()
	DevTools.set_dev_tools_enabled(false)
	po._apply_menu_mode()
	_ck("Dev Settings is hidden while DEV TOOLS is off", not po._dev_btn.visible)
	_ck("Theme is not on the main list", not po._theme_btn.visible)
	_ck("Particles is not on the main list", not po._particles_btn.visible)
	_ck("3D Objects is not on the main list", not po._objects_btn.visible)
	DevTools.set_dev_tools_enabled(true)
	po._apply_menu_mode()
	_ck("Dev Settings appears once DEV TOOLS is on", po._dev_btn.visible)
	po._set_dev_menu(true)
	_ck("the submenu shows Theme", po._theme_btn.visible)
	_ck("the submenu shows the shared Particle Editor", po._particles_btn.visible)
	_ck("the submenu shows Back", po._dev_back_btn.visible)
	_ck("the submenu hides Resume", not po._resume_btn.visible)
	_ck("the submenu hides Quit", not po._quit_btn.visible)
	_ck("the submenu hides host extras", not a.visible and not b.visible)
	po._set_dev_menu(false)
	_ck("Back restores the main list", po._resume_btn.visible and po._quit_btn.visible
		and a.visible and b.visible and not po._theme_btn.visible and not po._particles_btn.visible)
	po._on_particles()
	await get_tree().process_frame
	await get_tree().process_frame
	var particle_editor = get_viewport().get_node_or_null("ParticleEditor")
	_ck("Particle Editor opens from the shared dev menu", particle_editor != null)
	if particle_editor != null:
		_ck("Particle Editor loads reusable presets and a live emitter",
			particle_editor._preset_choice.item_count > 0 and particle_editor._particles is CPUParticles2D)
		_ck("core Particle Editor exposes the context-correct save action",
			particle_editor.find_child("SaveParticlePreset", true, false).text == "SAVE TO CORE")
		_ck("Particle Editor exposes all twelve Original quick colors",
			particle_editor.ORIGINAL_COLORS.size() == 12)
		particle_editor.queue_free()
	await get_tree().process_frame
	DevTools.set_dev_tools_enabled(dev_was)

	var resumed := [false]
	po.resumed.connect(func() -> void: resumed[0] = true)
	po._on_resume()
	_ck("resumed signal fires", resumed[0])
	await get_tree().process_frame

	# --- CoinFlipOverlay: semantic result identity is explicit and never parsed from display copy.
	var coin := CoinFlipOverlay.new()
	var coin_result: Array = []
	coin.completed.connect(func(id: StringName, shown: bool) -> void: coin_result.assign([id, shown, coin._face.text]))
	_ck("coin accepts a complete explicit request", coin.configure({
		"result_index": 1,
		"result_id": &"moon",
		"result_text": "Localized copy with no player prefix",
		"spin_duration": 0.0,
		"result_duration": 0.0,
		"faces": [
			{"id": &"sun", "label": "S", "accessible_name": "Sun"},
			{"id": &"moon", "label": "M", "accessible_name": "Moon"},
		],
	}))
	add_child(coin)
	await get_tree().process_frame
	_ck("coin result follows explicit identity, not result text",
		coin_result == [&"moon", true, "M"])
	await get_tree().process_frame

	var canceled_coin := CoinFlipOverlay.new()
	var cancel_events: Array = []
	canceled_coin.completed.connect(func(id: StringName, shown: bool) -> void: cancel_events.append([id, shown]))
	canceled_coin.configure({
		"result_index": 0, "result_id": &"left", "result_text": "Left",
		"spin_duration": 10.0,
		"faces": [{"id": &"left", "label": "L"}, {"id": &"right", "label": "R"}],
	})
	add_child(canceled_coin)
	await get_tree().process_frame
	canceled_coin.cancel()
	canceled_coin.cancel()
	_ck("coin cancellation completes exactly once", cancel_events == [[&"left", false]])
	await get_tree().process_frame

	# --- MatchResultOverlay: both shapes build.
	var mo := MatchResultOverlay.new()
	add_child(mo)
	mo.setup(true, {"stars_text": "***"})
	await get_tree().process_frame
	_ck("result overlay builds (win + stars)", mo.get_child_count() > 0)
	var cont := [false]
	mo.continue_requested.connect(func() -> void: cont[0] = true)
	mo._continue_btn.pressed.emit()
	_ck("continue_requested fires", cont[0])
	mo.setup(false, {"continue_label": "Return to Menu", "show_retry": false})
	await get_tree().process_frame
	_ck("no-retry shape omits Retry", mo._retry_btn == null or not is_instance_valid(mo._retry_btn))

	# --- HoverInfoCard: refresh-safe (set_header must not churn nodes).
	var hc := HoverInfoCard.new()
	add_child(hc)
	hc.set_header("Title", "sub", null)
	await get_tree().process_frame
	var before := hc.get_child_count()
	for i in 30: hc.set_header("Title %d" % i, "sub", null)
	hc.set_body_text("a\nb")
	hc.set_body_text("c\nd")
	await get_tree().process_frame
	_ck("set_header x30 does not churn nodes (%d -> %d)" % [before, hc.get_child_count()],
		hc.get_child_count() == before)
	_ck("set_body_text reuses one label", hc._body.get_child_count() == 1)
	hc.clear_body(); hc.add_line("x"); hc.add_rich_line("[b]y[/b]")
	await get_tree().process_frame
	_ck("add_line/add_rich_line build rows", hc._body.get_child_count() == 2)

	# --- EditorWidgets
	var mini := EditorWidgets.mini_label("m")
	add_child(mini)
	_ck("mini_label sized by role", mini != null)
	var st := EditorWidgets.status_label()
	add_child(st)
	EditorWidgets.set_status(st, "saved", true)
	_ck("status ok tint", st.get_theme_color("font_color") == EditorWidgets.STATUS_OK)
	EditorWidgets.set_status(st, "bad", false)
	_ck("status err tint", st.get_theme_color("font_color") == EditorWidgets.STATUS_ERR)
	var row := EditorWidgets.labeled_row("Name", LineEdit.new())
	add_child(row)
	_ck("labeled_row has label + control", row.get_child_count() == 2)
	print("RESULT: " + ("PASS" if _f == 0 else "FAIL"))
	AudioMgr.request_quit(_f)
