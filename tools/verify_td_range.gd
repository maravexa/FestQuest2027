## Range acquisition uses the same body radius as the rendered creep portrait.
extends Node

var failures: int = 0

func check(label: String, condition: bool) -> void:
	print(("PASS " if condition else "FAIL ") + label)
	if not condition:
		failures += 1

func _ready() -> void:
	await get_tree().process_frame
	_boundaries()
	_moving_adjacent_lane()
	print("TD RANGE: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)

func card(attack_type: Constants.AttackType = Constants.AttackType.MELEE) -> CardDefinition:
	var definition := CardDefinition.new()
	definition.id = &"td_range_fixture"
	definition.card_class = Constants.CardClass.ICON
	definition.hp = 500
	definition.defense = 0
	definition.attack = 10
	definition.speed = 1
	definition.attack_ability = CardAbility.new()
	definition.attack_ability.attack_type = attack_type
	return definition

func fixture() -> TDEngine:
	var map := TDMapDef.new()
	map.cols = 6
	map.rows = 8
	map.start_essence = 1000
	for y: int in range(8):
		map.path.append(Vector2i(2, y))
	var engine := TDEngine.new()
	engine.setup(map)
	engine.set_layout(Vector2(600, 800))
	return engine

func creep(engine: TDEngine) -> TDEnemy:
	var definition := card()
	definition.card_class = Constants.CardClass.MINION
	var enemy := TDEnemy.new(definition, engine.get_path_points(), 1.7, 1.0)
	engine.enemies.append(enemy)
	return enemy

func _boundaries() -> void:
	var types := [Constants.AttackType.MELEE, Constants.AttackType.RANGED, Constants.AttackType.SPELL]
	var ranges := [2.1, 3.675, 5.25]
	for index: int in types.size():
		var definition := card(types[index])
		check("5%% range adjustment for attack type %d" % types[index],
			is_equal_approx(TDTower.range_cells_for(definition), ranges[index]))
		for size: float in [24.0, 100.0]:
			var engine := fixture()
			engine.set_layout(Vector2(6, 8) * size)
			engine.set_loadout([definition])
			check("place range fixture", engine.try_place_tower(Vector2i(1, 3), definition))
			var tower: TDTower = engine.towers[0]
			var enemy := creep(engine)
			for stance: Constants.Stance in [Constants.Stance.ATTACK, Constants.Stance.DEFENSE]:
				tower.stance = stance
				var radius: float = tower.get_range_px(size)
				var body: float = TDEnemy.body_radius_px(size)
				var label: String = "type=%d stance=%d cell=%.0f" % [types[index], stance, size]
				enemy.world_pos = tower.world_pos + Vector2(radius + body * 0.5, 0)
				check(label + " overlapping body acquired with centre outside range", engine._acquire_target(tower) == enemy)
				enemy.world_pos = tower.world_pos + Vector2(radius + body - 0.01, 0)
				check(label + " just inside body boundary acquired", engine._acquire_target(tower) == enemy)
				enemy.world_pos = tower.world_pos + Vector2(radius + body + 0.01, 0)
				check(label + " beyond body boundary rejected", engine._acquire_target(tower) == null)
				enemy.world_pos = tower.world_pos
				enemy.inst.current_hp = 0
				check(label + " dead enemy rejected", engine._acquire_target(tower) == null)
				enemy.inst.current_hp = 500
				enemy._reached_end = true
				check(label + " leaked enemy rejected", engine._acquire_target(tower) == null)
				enemy._reached_end = false

func _moving_adjacent_lane() -> void:
	for fps: int in [30, 60, 144]:
		var engine := fixture()
		var definition := card()
		engine.set_loadout([definition])
		check("place adjacent-lane melee tower", engine.try_place_tower(Vector2i(1, 3), definition))
		var tower: TDTower = engine.towers[0]
		tower.stance = Constants.Stance.DEFENSE
		var enemy := creep(engine)
		var hits: Array[Dictionary] = []
		engine.hit_landed.connect(func(info: Dictionary) -> void: hits.append(info))
		# Exercise production movement, element ticks, cooldown and damage at several cadences.
		for tick: int in range(fps * 5):
			engine.update(1.0 / float(fps))
		check("adjacent moving creep receives melee fire at %d FPS" % fps,
			not hits.is_empty() and enemy.inst.current_hp < enemy.inst.max_hp)
