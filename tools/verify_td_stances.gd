## TD stance behavior over every shipped eligible Icon, with controlled outcome comparisons.
extends Node

var failures := 0
var roster_rows: Array[Dictionary] = []

func check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1

func _ready() -> void:
	await get_tree().process_frame
	_roster()
	_damage_and_focus()
	_interruption()
	_execution()
	_switching()
	_relocation_and_elements()
	_determinism()
	var destination := OS.get_environment("TD_STANCE_ROSTER_PATH")
	if not destination.is_empty():
		var file := FileAccess.open(destination, FileAccess.WRITE)
		check("roster evidence writable", file != null)
		if file != null: file.store_string(JSON.stringify(roster_rows, "\t"))
	print("TD STANCES: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)

func card(kind: int = Constants.AttackType.MELEE) -> CardDefinition:
	var value := CardDefinition.new()
	value.id = &"td_stance_fixture"
	value.card_class = Constants.CardClass.ICON
	value.hp = 10000
	value.attack = 4
	value.defense = 0
	value.attack_ability = CardAbility.new()
	value.attack_ability.attack_type = kind
	return value

func engine_for(definition: CardDefinition, cell := Vector2i(6, 2)) -> TDEngine:
	var map := TDMapDef.new()
	map.cols = 12
	map.rows = 8
	map.start_essence = 1000
	map.base_hp = 20
	for x: int in 12: map.path.append(Vector2i(x, 3))
	var engine := TDEngine.new()
	engine.setup(map, [definition], 1729)
	engine.set_layout(Vector2(1200, 800))
	engine.try_place_tower(cell, definition)
	return engine

func enemy_for(engine: TDEngine, living: int = Constants.LivingType.LIVING) -> TDEnemy:
	var definition := card()
	definition.living_type = living
	var enemy := TDEnemy.new(definition, engine.get_path_points(), 1.0, 1.0, engine.match_rng)
	enemy.world_pos = engine.towers[0].world_pos + Vector2(0, engine.cell_size)
	engine.enemies.append(enemy)
	return enemy

func _roster() -> void:
	var counts := [0, 0, 0]
	for definition: CardDefinition in CardDatabase.query([Constants.Season.S25, Constants.Season.S26], [], &""):
		if definition.card_class != Constants.CardClass.ICON or not TDRosterPolicy.supports(definition): continue
		var tower := TDTower.new(definition)
		counts[tower.get_attack_type()] += 1
		var rows: Array[Dictionary] = []
		for level: int in range(1, 5):
			tower.level = level
			for stance: Constants.Stance in [Constants.Stance.ATTACK, Constants.Stance.DEFENSE]:
				var profile := tower.profile_for_stance(stance)
				profile["level"] = level
				profile["stance"] = stance
				rows.append(profile)
				check("valid profile %s L%d stance%d" % [definition.id, level, stance], profile.damage >= 1 and profile.cooldown > 0.0 and profile.range > 0.0 and (not profile.healing or (profile.stun == 0.0 and profile.crit == 0.0 and not profile.execution)))
		# A controlled, real acquisition/shot comparison on the outer coverage annulus.
		var outer := engine_for(definition)
		var t := outer.towers[0]
		var living := Constants.LivingType.UNDEAD if t.get_element() == Constants.ElementType.HEAL else Constants.LivingType.LIVING
		var target := enemy_for(outer, living)
		target.world_pos = t.world_pos + Vector2((t.range_cells_for_stance(Constants.Stance.ATTACK) + t.range_cells_for_stance(Constants.Stance.DEFENSE)) * 0.5 + TDEnemy.BODY_RADIUS_CELLS, 0) * outer.cell_size
		var hits: Array[Dictionary] = []
		outer.hit_landed.connect(func(hit: Dictionary) -> void: hits.append(hit))
		outer._update_towers(0.0)
		var attack_hits := hits.size()
		t.stance = Constants.Stance.DEFENSE
		t.cooldown_remaining = 0.0
		outer._update_towers(0.0)
		check("ATTACK coverage outcome " + str(definition.id), attack_hits > 0 and hits.size() == attack_hits)
		var results: Array[float] = []
		var defense_heals := tower.element_for_stance(Constants.Stance.DEFENSE) == Constants.ElementType.HEAL
		var attack_heals := tower.element_for_stance(Constants.Stance.ATTACK) == Constants.ElementType.HEAL
		for stance: Constants.Stance in [Constants.Stance.ATTACK, Constants.Stance.DEFENSE]:
			var engine := engine_for(definition, Vector2i(11, 2) if defense_heals else Vector2i(6, 2))
			var shooter := engine.towers[0]
			shooter.stance = stance
			var creep := enemy_for(engine)
			if defense_heals:
				engine.base_hp = 1
				engine._update_towers(0.0)
				results.append(float(engine.base_hp - 1))
			elif attack_heals:
				engine._update_towers(0.0)
				results.append(float(creep.inst.max_hp - creep.inst.current_hp))
			elif shooter.is_melee():
				var halted := 0.0
				for tick: int in 600:
					creep.tick_elements(1.0 / 60.0)
					engine._update_towers(1.0 / 60.0)
					if creep.triangle_stun_remaining > 0.000001: halted += 1.0 / 60.0
				results.append(halted)
			else:
				var damage := 0.0
				for shot: int in 128:
					creep.inst.current_hp = 3500
					engine._fire(shooter, creep)
					damage += 3500 - creep.inst.current_hp
				results.append(damage)
		check("DEFENSE local outcome " + str(definition.id), results[1] > results[0] * 1.1)
		roster_rows.append({"id": definition.id, "profiles": rows, "local_attack": results[0], "local_defense": results[1], "metric": "effective_base_heal" if defense_heals else "interruption_seconds" if tower.is_melee() and not attack_heals else "damage"})
	check("all 77 shipped Icons covered (47 melee, 6 ranged, 24 spell)", counts == [47, 6, 24])

func _damage_and_focus() -> void:
	var mik := CardDatabase.get_card(&"mg_fire_mage_mik")
	var engine := engine_for(mik)
	var tower := engine.towers[0]
	var primary := enemy_for(engine)
	var secondary := enemy_for(engine)
	secondary.world_pos += Vector2(engine.cell_size, 0)
	engine._fire(tower, primary)
	check("Mik attack deals 6 primary and 3 secondary", primary.inst.current_hp == 9994 and secondary.inst.current_hp == 9997)
	tower.stance = Constants.Stance.DEFENSE
	primary.inst.current_hp = 10000
	secondary.inst.current_hp = 10000
	engine._fire(tower, primary)
	check("Mik defense deals 8 to one target", primary.inst.current_hp == 9992 and secondary.inst.current_hp == 10000)
	var def := card(Constants.AttackType.SPELL)
	def.attack_ability.damage_modifier = 4
	def.attack_ability.element = Constants.ElementType.FIRE
	def.defense_ability = CardAbility.new()
	def.defense_ability.element = Constants.ElementType.FROST
	var buffed := TDTower.new(def)
	buffed.level = 4
	buffed.add_timed_buff({"attack": 7, "element": Constants.ElementType.FIRE}, 5.0)
	check("attack element buff cannot leak through defense conversion", buffed.damage_for_stance(Constants.Stance.DEFENSE) == 15)
	buffed.add_timed_buff({"attack": 2, "element": Constants.ElementType.FROST}, 1.0)
	check("matching buff and level applied once", buffed.damage_for_stance(Constants.Stance.DEFENSE) == 17)
	buffed.tick_effects(1.0)
	check("buff expiry recalculates defense", buffed.damage_for_stance(Constants.Stance.DEFENSE) == 15)
	for id: StringName in [&"tf_earth_witch_kat", &"tf_oak_witch_hannah"]:
		var witch := TDTower.new(CardDatabase.get_card(id))
		check("one-point focus rounding " + str(id), witch.damage_for_stance(Constants.Stance.DEFENSE) == 2)
	var misha := TDTower.new(CardDatabase.get_card(&"mg_heal_mage_misha"))
	check("healer offense reference stays modest", misha.damage_for_stance(Constants.Stance.DEFENSE) == 3)

func _interruption() -> void:
	for phase: float in [0.0, 0.4, 0.99]:
		var engine := engine_for(card())
		var creep := enemy_for(engine)
		creep._tick_accum = phase
		check("timed stun connects", creep._roll_stun(1.0, 0.6))
		check("other tower cannot extend stun", not creep._roll_stun(1.0, 0.6))
		creep.tick_elements(0.59)
		check("stun crosses element ticks", creep.is_halted())
		creep.tick_elements(0.01)
		check("stun expires into recovery", not creep.is_halted() and not creep._roll_stun(1.0, 0.6))
		creep.tick_elements(0.39)
		check("recovery boundary rejects early stun", not creep._roll_stun(1.0, 0.6))
		creep.tick_elements(0.01)
		check("recovery boundary admits stun", creep._roll_stun(1.0, 0.6))
		creep.tick_elements(1.1)
		check("large tick consumes stun and recovery overshoot", creep.triangle_stun_remaining == 0.0 and creep.triangle_recovery_remaining == 0.0)
		creep.apply_timed_stun(3.0)
		creep.tick_elements(1.0)
		check("Special stun remains independently active", creep.is_halted())
	var engine := engine_for(card())
	var mech := enemy_for(engine, Constants.LivingType.MECH)
	check("Mech immune to melee and Special interruption", not mech._roll_stun(1.0, 0.6) and not mech.apply_timed_stun(3.0))
	var creep := enemy_for(engine)
	var moving := 0
	for tick: int in 600:
		for source: int in 4: creep._roll_stun(1.0, 0.6)
		creep.tick_elements(1.0 / 60.0)
		if not creep.is_halted(): moving += 1
	check("four continuous sources leave at least 35 percent movement time", moving >= 210)

func _execution() -> void:
	var engine := engine_for(CardDatabase.get_card(&"il_imperial_trebuchet"))
	var tower := engine.towers[0]
	tower.stance = Constants.Stance.DEFENSE
	var creep := enemy_for(engine)
	creep.inst.current_hp = 3501
	check("above execution threshold", not tower.execution_applies(creep))
	creep.inst.current_hp = 3500
	check("exact execution threshold", tower.execution_applies(creep))
	creep.inst.current_shield = 1
	check("shield blocks execution", not tower.execution_applies(creep))
	creep.inst.current_shield = 0
	creep.inst.overshield = 1
	check("overshield blocks execution", not tower.execution_applies(creep))
	creep.inst.overshield = 0
	var hits: Array[Dictionary] = []
	engine.hit_landed.connect(func(hit: Dictionary) -> void: hits.append(hit))
	engine._fire(tower, creep)
	check("execution primary applies before critical rounding", hits.size() == 1 and hits[0].execution and hits[0].damage == (18 if hits[0].crit else 12))
	var def := card(Constants.AttackType.RANGED)
	def.splash_radius = 2
	var area := engine_for(def)
	area.towers[0].stance = Constants.Stance.DEFENSE
	var first := enemy_for(area)
	first.inst.current_hp = 3500
	var other := enemy_for(area)
	var area_hits: Array[Dictionary] = []
	area.hit_landed.connect(func(hit: Dictionary) -> void: area_hits.append(hit))
	area._fire(area.towers[0], first)
	check("secondary excludes execution bonus", other.inst.current_hp == 10000 - (3 if area_hits[0].crit else 2))
	var immune := CardAbility.new()
	immune.keyword = &"DODGE"
	immune.keyword_value = 100
	var dodger := card()
	dodger.defense_ability = immune
	var avoided := TDEnemy.new(dodger, engine.get_path_points(), 1.0, 1.0, engine.match_rng)
	avoided.inst.current_hp = 1000
	engine._fire(tower, avoided)
	check("execution respects dodge", avoided.inst.current_hp == 1000)
	immune.keyword = &"RESIST_RANGED"
	immune.keyword_value = 50
	var resisted := TDEnemy.new(dodger, engine.get_path_points(), 1.0, 1.0, engine.match_rng)
	resisted.inst.current_hp = 3500
	engine._fire(tower, resisted)
	check("execution respects typed resistance", 3500 - resisted.inst.current_hp in [6, 9])

func _switching() -> void:
	var engine := engine_for(CardDatabase.get_card(&"tf_beast_herder_arty"))
	var tower := engine.towers[0]
	tower.cooldown_remaining = tower.get_cooldown() * 0.5
	var state := engine.match_rng.state
	check("first switch accepted", engine.toggle_tower_stance(tower.cell))
	check("switch preserves half recharge and fast melee cadence", is_equal_approx(tower.cooldown_remaining, tower.get_cooldown() * 0.5) and is_equal_approx(tower.get_cooldown(), 1.3 * 0.8 / 3.0 * 1.25))
	check("immediate repeat rejected without RNG use", not engine.toggle_tower_stance(tower.cell) and engine.match_rng.state == state)
	engine.update(0.0)
	check("paused time does not expire switch lock", tower.stance_switch_remaining == 2.0)
	tower.tick_effects(1.99)
	check("early switch rejected", not engine.toggle_tower_stance(tower.cell))
	tower.tick_effects(0.01)
	tower.cooldown_remaining = 0.0
	check("ready shot stays ready at exact switch boundary", engine.toggle_tower_stance(tower.cell) and tower.can_fire())
	tower.is_support = true
	tower.remaining_lifetime = 10.0
	tower.tick_effects(2.0)
	check("support obeys switching and lifetime", tower.toggle_stance() and tower.remaining_lifetime == 8.0)
	engine.game_over = true
	check("terminal switch inert", not engine.toggle_tower_stance(tower.cell))

func _determinism() -> void:
	var states: Array = []
	for fps: int in [30, 60, 144]:
		var engine := engine_for(CardDatabase.get_card(&"il_blademaster_rio"))
		var creep := enemy_for(engine)
		creep.world_pos = engine.get_path_points()[0]
		for frame: int in fps * 12:
			if frame in [fps * 2, fps * 6]: engine.toggle_tower_stance(engine.towers[0].cell)
			engine.update(1.0 / float(fps))
		states.append([creep.inst.current_hp, creep.world_pos, creep.triangle_stun_remaining, creep.triangle_recovery_remaining, engine.towers[0].cooldown_remaining, engine.match_rng.state])
	check("switch schedules deterministic across frame cadences", states[0] == states[1] and states[1] == states[2])

func _relocation_and_elements() -> void:
	var icon := CardDatabase.get_card(&"il_blademaster_rio")
	var recall := CardDatabase.get_card(&"mg_special_recall")
	var ritual := CardDatabase.get_card(&"sl_special_blood_ritual")
	var regrowth := CardDatabase.get_card(&"tf_special_regrowth")
	var engine := engine_for(icon)
	var map := engine.map_def
	map.waves = [{"count": 1, "interval": 1000.0, "reward": 4}]
	engine.setup(map, [icon, recall, ritual, regrowth], 1729)
	engine.set_layout(Vector2(1200, 800))
	check("utility fixture places its approved Icon", engine.try_place_tower(Vector2i(6, 2), icon))
	for special: CardDefinition in [recall, ritual, regrowth]:
		check("utility unlocked before sacrifice " + str(special.id), engine.try_unlock_special(special))
	check("utility fixture starts active wave", engine.start_next_wave())
	var tower := engine.towers[0]
	engine.toggle_tower_stance(tower.cell)
	tower.cooldown_remaining = 0.3
	tower.xp = 42
	var destination := Vector2i(8, 2)
	check("Recall moves defended tower", engine.try_cast_special(recall, engine.cell_to_world(destination), {"source_cell": tower.cell}))
	check("Recall preserves stance, recharge, lock and progression", engine.towers[0] == tower and tower.cell == destination and tower.stance == Constants.Stance.DEFENSE and tower.cooldown_remaining == 0.3 and tower.stance_switch_remaining == 2.0 and tower.xp == 42)
	check("ritual sacrifices defended tower", engine.try_cast_special(ritual, tower.world_pos) and engine.towers.is_empty())
	check("Regrowth restores original runtime tower", engine.try_cast_special(regrowth, tower.world_pos) and engine.towers[0] == tower)
	check("restoration cannot bypass stance lock or recharge", tower.stance_switch_remaining == 2.0 and tower.cooldown_remaining == 0.3 and not engine.toggle_tower_stance(tower.cell))
	var creep := enemy_for(engine)
	creep.inst.apply_element_stack(Constants.ElementType.FROST, 2)
	creep._roll_stun(1.0, 0.6)
	creep.tick_elements(1.0)
	check("Frost can outlast triangle recovery independently", creep.inst.is_frozen and creep.is_halted() and creep.triangle_stun_remaining == 0.0 and creep.triangle_recovery_remaining <= 0.000001)
	var ranged := TDTower.new(CardDatabase.get_card(&"il_royal_captain_tony"))
	ranged.stance = Constants.Stance.DEFENSE
	creep.inst.max_hp = 20
	creep.inst.current_hp = 20
	creep.inst.apply_element_stack(Constants.ElementType.SANGUINE, 14)
	check("Sanguine HP clamp opens execution threshold", ranged.execution_applies(creep))
	creep.add_positive_effect(1, 0, 5.0)
	check("restored temporary shield closes execution threshold", not ranged.execution_applies(creep))
