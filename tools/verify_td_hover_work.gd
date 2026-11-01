extends Node

class CountedPreview extends TDPreviewController:
	var hit_tests := 0
	func entity_at(engine: TDEngine, pos: Vector2) -> Object:
		hit_tests += 1
		return super.entity_at(engine, pos)

var failures := 0
func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		failures += 1

func _ready() -> void:
	var engine := TDEngine.new()
	var path: Array[Vector2] = [Vector2.ZERO, Vector2(1000, 0)]
	for index: int in 400:
		var enemy := TDEnemy.new(CardDatabase.get_card(&"il_legion_recruit"), path, 1.0, 1.0)
		enemy.world_pos = Vector2(100 + index, 100)
		engine.enemies.append(enemy)
	var host := Control.new()
	host.position = Vector2(-50000, -50000)
	host.size = Vector2(100000, 100000)
	add_child(host)
	var preview := CountedPreview.new()
	preview.attach(host)
	preview.pin(engine.enemies[0])
	preview.refresh(host, engine, false)
	preview.hit_tests = 0
	var started := Time.get_ticks_usec()
	for index: int in 500:
		preview.refresh(host, engine, false)
	print("TD HOVER WORK: pinned_refresh_500_us=%d hit_tests=%d enemies=%d" % [
		Time.get_ticks_usec() - started, preview.hit_tests, engine.enemies.size()])
	check(preview.hit_tests == 0, "valid pin skips all redundant dense-board hit scans")
	check(preview._popup.shown_ref == engine.enemies[0], "pin retains displayed creep")
	var original_hp := preview._popup._hp_value.text
	engine.enemies[0].inst.current_hp -= 1
	preview.refresh(host, engine, false)
	check(preview._popup._hp_value.text != original_hp, "pinned live HP refresh is preserved")
	host.size = Vector2(400,220)
	preview.refresh(host,engine,false)
	check(preview._popup.scale == Vector2.ONE,"short inspector preserves readable text scale")
	check(preview._popup.size.y <= host.size.y-16,"pinned inspector bounds its scroll viewport")
	check(preview._popup._content_scroll.mouse_filter == Control.MOUSE_FILTER_STOP,"pinned details accept scrolling")
	host.size = Vector2(100000,100000)
	preview.pin(null)
	preview.hit_tests = 0
	preview.refresh(host, engine, false)
	check(preview.hit_tests == 1, "unpin resumes live hover hit testing immediately")
	var first := engine.enemies[0]
	var last := engine.enemies[1]
	first.world_pos = Vector2(10, 10)
	last.world_pos = first.world_pos
	check(preview.entity_at(engine, first.world_pos) == last, "equal-distance hit retains last-in-order tie break")
	preview.pin(first)
	preview.refresh(host, engine, false)
	engine.enemies.erase(first)
	preview.refresh(host, engine, false)
	check(preview._pinned_target == null, "removed creep invalidates pin")
	engine.game_over = true
	preview.refresh(host, engine, false)
	check(not preview._popup.visible, "terminal match hides preview")
	host.queue_free()
	await get_tree().process_frame
	print("TD HOVER WORK: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)
