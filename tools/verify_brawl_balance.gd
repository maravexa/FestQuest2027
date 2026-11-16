extends RefCounted
## Reproducible launches use the production stage, fighter physics and blast check.
var failures := 0
var checks := 0
func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)
class Intent extends IBFighterAI:
	var di := 0.0
	func decide(_me, _foe, _stage, _enabled, _delta) -> void:
		move_x = di
		up_held = false
		down_held = false
		jump_pressed = false

func launch(host: Node, percent: float, strength: float, x: float, direction: Vector3, di := 0.0, hp := 10, scale := 1.0, counter := false) -> Dictionary:
	var stage := IBStage.new()
	host.add_child(stage)
	stage.build(IBStageLibrary.get_stage(&"ib_skybridge"))
	var card := CardDefinition.new()
	card.id = &"balance_fixture"
	card.hp = hp
	card.attack = 5
	var fighter := IBFighter.new()
	host.add_child(fighter)
	fighter.setup(card, false, null, stage)
	fighter.global_position = Vector3(x, 1.45, 0)
	fighter.input = Intent.new()
	fighter.input.di = di
	await host.get_tree().physics_frame
	fighter.damage_model.damage_percent = percent
	if counter: fighter._attack_state = IBFighter.AttackState.STARTUP
	fighter.take_hit(strength, direction, scale)
	var velocity := fighter.velocity.length()
	var peak_x := fighter.global_position.x
	for tick: int in 120:
		await host.get_tree().physics_frame
		peak_x = maxf(peak_x, fighter.global_position.x)
		if fighter._ko_pending: break
	var result := {"ko": fighter._ko_pending, "speed": velocity, "peak_x": peak_x, "damage": fighter.damage_model.damage_percent}
	fighter.queue_free(); stage.queue_free()
	await host.get_tree().process_frame
	return result

func run(host: Node) -> int:
	var model := IBDamageModel.new()
	model.configure(1)
	check(model.red_zone_threshold == 123.0, "Low card HP never creates an early red zone")
	var last := 0.0
	for percent: int in 201:
		model.damage_percent = percent
		var value := model.knockback_for(12)
		check(value >= last, "Launch growth monotonic")
		check(percent == 0 or value-last < 2.0, "Launch has no zone discontinuities")
		last = value
	check(IBDamageModel.attack_strength(999) <= 7.5, "Raw card attack bounded locally")
	var weak := IBDamageModel.attack_strength(5) * IBMoveLibrary.get_move(0).damage_mult
	var strong := IBDamageModel.attack_strength(5) * IBMoveLibrary.get_move(1).damage_mult
	var side := Vector3(1, 0.45, 0).normalized()
	var low := await launch(host, 19, strong, 0, side)
	var high := await launch(host, 123, strong, 0, side)
	var high_weak := await launch(host, 123, weak, 0, side)
	var low_edge := await launch(host, 19, strong, 8, side)
	var high_edge := await launch(host, 123, strong, 8, side)
	var di := await launch(host, 123, strong, 0, side, -1)
	var vertical := await launch(host, 123, strong, 0, Vector3.UP)
	var heavy := await launch(host, 123, strong, 0, side, 0, 20)
	# Charge/counter reads remain stronger; no percent grants unconditional survival.
	var charged := await launch(host, 19, IBDamageModel.attack_strength(10) * 4, 0, side, 0, 5, 1.0, true)
	check(not low.ko and not low_edge.ko, "19% uncharged heavy survives center and stage edge")
	check(high.ko and high_edge.ko, "123% heavy threatens both center and edge")
	check(not high_weak.ko, "123% is not an automatic KO from a weak hit")
	check(di.peak_x < high.peak_x, "Inward DI reduces outward flight")
	check(charged.speed > low.speed and charged.damage > low.damage, "Charged counter-heavy preserves its larger reward")
	check(high.speed > low.speed * 2, "123% increases launch substantially")
	check(heavy.speed < high.speed, "HP supplies modest weight")
	print("BRAWL BALANCE: low=%s high=%s weak=%s edge=%s DI=%s vertical=%s heavy=%s charged_low=%s" % [low,high,high_weak,high_edge,di,vertical,heavy,charged])
	print("BRAWL BALANCE ASSERTIONS: %d checks; %d failures" % [checks, failures])
	return failures
