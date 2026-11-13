## Production TD combat, loadout, timing, resize and terminal-state contracts.
extends Node
const EngineScript = preload("res://icons_td/scripts/sim/td_engine.gd")
const Beam = preload("res://shared/vfx/beam_parameters.gd")
var failures: int = 0

func check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1

func _ready() -> void:
	await get_tree().process_frame
	_resistance()
	_healing()
	_proc()
	_spell_splash_and_wave_curve()
	_resize_and_progress()
	_timing()
	_loadout_and_terminal()
	print("TD COMBAT: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)

func definition(id: StringName = &"combat_fixture", attack_type: int = Constants.AttackType.MELEE) -> CardDefinition:
	var card := CardDefinition.new()
	card.id = id
	card.card_class = Constants.CardClass.ICON
	card.hp = 1000
	card.attack = 8
	card.defense = 0
	card.speed = 1
	card.attack_ability = CardAbility.new()
	card.attack_ability.attack_type = attack_type
	return card

func engine_fixture(cards: Array[CardDefinition] = []) -> TDEngine:
	var map := TDMapDef.new()
	map.cols = 12
	map.rows = 8
	map.start_essence = 5000
	map.base_hp = 20
	for x: int in range(12): map.path.append(Vector2i(x, 3))
	var engine := EngineScript.new()
	engine.setup(map, cards, 1729)
	engine.set_layout(Vector2(1200, 800))
	return engine

func enemy_fixture(engine: TDEngine, card: CardDefinition = null, cell: Vector2 = Vector2(3.5, 3.5)) -> TDEnemy:
	var enemy := TDEnemy.new(card if card != null else definition(&"enemy"), engine.get_path_points(), 1.0, 1.0, engine.match_rng)
	enemy.world_pos = engine.origin + cell * engine.cell_size
	enemy.inst.current_hp = 1000
	enemy.inst.max_hp = 1000
	enemy.inst.current_shield = 0
	engine.enemies.append(enemy)
	return enemy

func _resistance() -> void:
	for item: Array in [[&"il_huntress", Constants.AttackType.RANGED], [&"mg_arch_mage_mara", Constants.AttackType.SPELL]]:
		var shooter := definition(&"typed_tower", item[1])
		shooter.attack_ability.tracer_particle_id = &"td_fixture_tracer"
		shooter.attack_ability.impact_particle_id = &"td_fixture_impact"
		shooter.attack_ability.sound_effect_id = &"td_fixture_sound"
		shooter.attack_ability.cast_sound_id = &"td_fixture_cast"
		var beam := {"beam_flow": 2, "beam_flow_velocity": 123.0, "beam_core_visible": false, "beam_orbit_pattern": 1, "beam_density": 2.5}
		Beam.apply(shooter.attack_ability, beam)
		shooter.splash_radius = 1
		var engine := engine_fixture([shooter])
		check("typed fixture placement", engine.try_place_tower(Vector2i(3, 2), shooter))
		var primary := enemy_fixture(engine, CardDatabase.get_card(item[0]))
		var splash := enemy_fixture(engine, CardDatabase.get_card(item[0]), Vector2(3.8, 3.5))
		var tower: TDTower = engine.towers[0]
		# SPELL has no crit; seed chosen so the RANGED fixture's first shot is not a crit.
		var hits: Array[Dictionary] = []
		engine.hit_landed.connect(func(hit: Dictionary) -> void: hits.append(hit))
		engine._fire(tower, primary)
		var raw: int = 12 if bool(hits[0].crit) else 8
		check("typed resistance primary %s" % item[0], primary.inst.current_hp == 1000 - raw / 2)
		check("typed resistance splash %s" % item[0], splash.inst.current_hp == 1000 - int(round(raw * 0.5)) / 2)
		check("damage result/audio payload agrees with resistance", int(hits[0].resisted) == raw / 2 and int(hits[0].hp_lost) == raw / 2)
		var authored_presentation_ok: bool = hits.size() == 2
		for hit: Dictionary in hits:
			authored_presentation_ok = authored_presentation_ok \
				and hit.tracer_particle_id == &"td_fixture_tracer" \
				and hit.impact_particle_id == &"td_fixture_impact" \
				and hit.sound_effect_id == &"td_fixture_sound" \
				and hit.tracer_options == beam
		check("authored tower presentation reaches primary and splash outcomes", authored_presentation_ok)
		check("tower cast belongs only to primary delivery", hits[0].cast_sound_id == &"td_fixture_cast" and hits[1].cast_sound_id == &"")

func _healing() -> void:
	var chef: CardDefinition = CardDatabase.get_card(&"gg_chef_liz").duplicate(true)
	var engine := engine_fixture([chef])
	check("place healer beside base", engine.try_place_tower(Vector2i(11, 2), chef))
	var tower: TDTower = engine.towers[0]
	tower.stance = Constants.Stance.DEFENSE
	var healing_ability := tower._firing_ability_for_stance(tower.stance)
	healing_ability.cast_sound_id = &"td_fixture_healing_cast"
	healing_ability.beam_flow_velocity = 147.0
	engine.base_hp = 15
	var hits: Array[Dictionary] = []
	engine.hit_landed.connect(func(hit: Dictionary) -> void: hits.append(hit))
	engine._update_towers(0.01)
	check("HEAL tower heals base using doubled authored healing", engine.base_hp == 19 and hits.size() == 1 and hits[0].heal == 4 and hits[0].damage == 0 and not hits[0].immune)
	check("base healing retains one cast cue and shared beam configuration", hits[0].cast_sound_id == &"td_fixture_healing_cast" and hits[0].tracer_options == Beam.read(healing_ability))
	engine.base_hp = 20
	var living := enemy_fixture(engine, null, Vector2(11.5, 3.5))
	var mech_def := definition(&"mech")
	mech_def.living_type = Constants.LivingType.MECH
	var mech := enemy_fixture(engine, mech_def, Vector2(11.5, 3.5))
	check("healer acquisition excludes Living and Mech", engine._acquire_target(tower) == null)
	var undead_def := definition(&"undead")
	undead_def.living_type = Constants.LivingType.UNDEAD
	var undead := enemy_fixture(engine, undead_def, Vector2(11.5, 3.5))
	check("healer can acquire Undead", engine._acquire_target(tower) == undead)
	engine._fire(tower, undead)
	check("healing attack deals 150% damage to Undead without harming adjacent Living or Mech", undead.inst.current_hp == 994 and living.inst.current_hp == 1000 and mech.inst.current_hp == 1000)
	var living_heal: Dictionary = living.apply_hit(2, Constants.ElementType.HEAL, false, 0, 0, 0.0)
	check("HEAL never damages a Living creep even at low-level hit boundary", living_heal.hp_lost == 0)
	var mech_heal: Dictionary = mech.apply_hit(2, Constants.ElementType.HEAL, false, 0, 0, 0.0)
	check("HEAL does nothing to Mech at hit boundary", mech_heal.immune and mech_heal.hp_lost == 0)
	var resistant := definition(&"undead_spell_resist")
	resistant.living_type = Constants.LivingType.UNDEAD
	resistant.defense_ability = CardAbility.new()
	resistant.defense_ability.keyword = &"RESIST_SPELL"
	resistant.defense_ability.keyword_value = 50
	var typed := enemy_fixture(engine, resistant)
	var typed_hit: Dictionary = typed.apply_hit(4, Constants.ElementType.HEAL, false, 0, 0, 0.0, Constants.AttackType.SPELL)
	check("Undead HEAL damage retains the actual attack type for resistance", typed.inst.current_hp == 997)
	check("Undead HEAL reports resisted damage in the hit payload", typed_hit.damage == 3 and typed_hit.hp_lost == 3 and typed_hit.resisted == 3)


func _proc() -> void:
	var count: int = 0
	for card: CardDefinition in CardDatabase.query([Constants.Season.S25], [], &""):
		if card.card_class != Constants.CardClass.ICON: continue
		var tower := TDTower.new(card)
		for stance: Constants.Stance in [Constants.Stance.ATTACK, Constants.Stance.DEFENSE]:
			var ability: CardAbility = tower._firing_ability_for_stance(stance)
			check("canonical proc for %s in stance %d" % [card.id, stance], tower.proc_chance_for_stance(stance) == card.proc_chance_for(ability))
		count += 1
	check("proc sweep exercised authored S25 Icons", count > 30)
	var mara: CardDefinition = CardDatabase.get_card(&"mg_arch_mage_mara")
	var engine := engine_fixture([mara])
	engine.try_place_tower(Vector2i(3, 2), mara)
	var enemy := enemy_fixture(engine)
	for i: int in 20: engine._fire(engine.towers[0], enemy)
	var stacks: int = int(enemy.inst.element_stacks.get(Constants.ElementType.STORM, 0))
	check("150% proc guarantees one stack and rolls additional stacks", stacks > 20 and stacks <= 40)

func _spell_splash_and_wave_curve() -> void:
	var shooter := definition(&"spell_spacing", Constants.AttackType.SPELL)
	var engine := engine_fixture([shooter])
	engine.try_place_tower(Vector2i(3, 2), shooter)
	var tower: TDTower = engine.towers[0]
	var primary := enemy_fixture(engine)
	# Initial minions move 1.7 cells/s and spawn 1.1s apart: centres are 1.87 cells apart.
	var adjacent := enemy_fixture(engine, CardDatabase.get_card(&"mg_arch_mage_mara"), Vector2(5.37, 3.5))
	var touching := enemy_fixture(engine, null, Vector2(3.5, 5.82))
	var outside := enemy_fixture(engine, null, Vector2(3.5, 5.83))
	engine._fire(tower, primary)
	check("Spell splash reaches initial adjacent minions and preserves spell resistance", adjacent.inst.current_hp == 998)
	check("Splash circle includes a touching creep body and excludes one beyond it", touching.inst.current_hp == 996 and outside.inst.current_hp == 1000)
	check("Spell base cooldown is 2.015 seconds at speed one", is_equal_approx(tower.get_cooldown(), 2.015))
	check("Melee and ranged base cadence are unchanged", is_equal_approx(TDTower.new(definition(&"melee_cadence")).get_cooldown(), 1.04) and is_equal_approx(TDTower.new(definition(&"ranged_cadence", Constants.AttackType.RANGED)).get_cooldown(), 1.3))
	shooter.splash_radius = 1
	check("Spell minimum expands smaller authored splash", tower.get_splash_radius_cells() == 2)
	shooter.splash_radius = 3
	check("Larger authored splash remains larger", tower.get_splash_radius_cells() == 3)
	var opening := TDEngine.new()
	var opening_card := definition(&"opening_spell", Constants.AttackType.SPELL)
	opening.setup(TDLevelLibrary.get_levels()[0], [opening_card], 1729)
	opening.set_layout(Vector2(1400, 900))
	opening.start_next_wave()
	opening.update(1.2)
	check("Real wave-one scheduler produces two adjacent creeps", opening.enemies.size() == 2)
	if opening.enemies.size() == 2:
		var spacing: float = opening.enemies[0].world_pos.distance_to(opening.enemies[1].world_pos) / opening.cell_size
		check("Real opening creep spacing is approximately 1.87 cells", absf(spacing - 1.87) < 0.04)
		opening.try_place_tower(Vector2i(1, 0), opening_card)
		var impacts: Array[Vector2] = []
		opening.hit_landed.connect(func(hit: Dictionary) -> void: impacts.append(hit.to))
		opening._fire(opening.towers[0], opening.enemies[0])
		check("A spell shot hits the actual next wave-one creep", impacts.has(opening.enemies[1].world_pos))
	var waves: Array[Dictionary] = TDLevelLibrary._standard_waves()
	check("First five waves retain authored durability", waves.slice(0, 5).all(func(w: Dictionary) -> bool: return is_equal_approx(float(w.hp_mult), 1.0)))
	check("Waves 30, 31, 33 and 40 use a smooth durability curve", is_equal_approx(waves[29].hp_mult, 4.75) and is_equal_approx(waves[30].hp_mult, 4.9) and is_equal_approx(waves[32].hp_mult, 5.2) and is_equal_approx(waves[39].hp_mult, 6.25))
	var largest_increase: float = 0.0
	for i: int in range(1, waves.size()): largest_increase = maxf(largest_increase, float(waves[i].hp_mult) - float(waves[i - 1].hp_mult))
	check("No durability step exceeds 0.15 of authored HP and shield", largest_increase <= 0.150001)
	check("Final pressure retains 40 waves, 40 minions and four Icon creeps", waves.size() == 40 and waves[39].groups[0].count == 40 and waves[39].groups[1].count == 4)

func _resize_and_progress() -> void:
	var engine := engine_fixture()
	var enemy := enemy_fixture(engine)
	enemy._target_index = 4
	enemy.world_pos = engine.cell_to_world(Vector2i(3, 3)).lerp(engine.cell_to_world(Vector2i(4, 3)), 0.25)
	var before: float = enemy.get_path_progress()
	enemy.apply_timed_stun(2.0)
	engine.set_layout(Vector2(600, 400))
	check("resize preserves a halted creep segment and its fractional progress", is_equal_approx(before, enemy.get_path_progress()) and enemy.world_pos.is_equal_approx(Vector2(187.5, 175.0)) and enemy.is_halted())
	var tower_def := definition()
	var ordered := engine_fixture([tower_def])
	ordered.try_place_tower(Vector2i(3, 2), tower_def)
	var behind := enemy_fixture(ordered)
	var ahead := enemy_fixture(ordered)
	behind._target_index = 4
	ahead._target_index = 4
	behind.world_pos = Vector2(375, 350)
	ahead.world_pos = Vector2(425, 350)
	check("first targeting distinguishes same-segment fractional progress", ordered._acquire_target(ordered.towers[0]) == ahead)

func _timing() -> void:
	var snapshots: Array[Dictionary] = []
	for fps: int in [30, 60, 144]:
		var shooter := definition(&"timing", Constants.AttackType.SPELL)
		var engine := engine_fixture([shooter])
		engine.try_place_tower(Vector2i(3, 2), shooter)
		var enemy := enemy_fixture(engine)
		enemy.world_pos = engine.get_path_points()[0]
		enemy.inst.apply_element_stack(Constants.ElementType.FIRE, 4)
		for frame: int in fps * 3: engine.update(1.0 / float(fps))
		snapshots.append({"hp": enemy.inst.current_hp, "progress": snappedf(enemy.get_path_progress(), 0.000001), "cooldown": snappedf(engine.towers[0].cooldown_remaining, 0.000001), "fire": enemy.inst.element_stacks.get(Constants.ElementType.FIRE, 0)})
	check("equivalent elapsed time at 30, 60 and 144 FPS", snapshots[0] == snapshots[1] and snapshots[1] == snapshots[2])
	var slow := engine_fixture()
	var fast := engine_fixture()
	var a := enemy_fixture(slow)
	var b := enemy_fixture(fast)
	a.world_pos = slow.get_path_points()[0]
	b.world_pos = fast.get_path_points()[0]
	for frame: int in 180: slow.update(1.0 / 60.0)
	for frame: int in 60: fast.update(3.0 / 60.0)
	check("3x speed uses same simulation time", a.world_pos.is_equal_approx(b.world_pos))
	var caught := engine_fixture()
	var c := enemy_fixture(caught)
	c.world_pos = caught.get_path_points()[0]
	caught.update(5.0)
	check("large delta work is bounded and residual time retained", caught._time_carry > 0.99 and caught._time_carry < 1.01)
	caught.update(1.0 / 60.0)
	check("next update drains retained time", caught._time_carry < 0.00001 and c.get_path_progress() > 5.0)

func _loadout_and_terminal() -> void:
	var card := definition()
	var other := definition(&"not_registered")
	var special: CardDefinition = CardDatabase.get_card(&"il_special_bombard")
	var engine := engine_fixture([card, special])
	check("unregistered Icon rejected", not engine.try_place_tower(Vector2i(1, 2), other))
	check("registered Special cannot become tower", not engine.try_place_tower(Vector2i(1, 2), special))
	check("registered Icon accepted", engine.try_place_tower(Vector2i(1, 2), card))
	check("duplicate Icon rejected", not engine.try_place_tower(Vector2i(2, 2), card))
	var sixth: Array[CardDefinition] = []
	for i: int in 5: sixth.append(definition(StringName("icon%d" % i)))
	var empty := engine_fixture()
	check("a five-Icon roster is rejected atomically", not empty.set_loadout(sixth) and empty.loadout.is_empty())
	engine.base_hp = 1
	var leaked := enemy_fixture(engine)
	leaked._target_index = engine.get_path_points().size() - 1
	leaked.world_pos = engine.get_path_points()[-1] - Vector2(0.01, 0)
	var victim := enemy_fixture(engine, null, Vector2(1.5, 3.5))
	victim.inst.current_hp = 1
	var ended: Array[int] = []
	engine.level_lost.connect(func() -> void: ended.append(engine.kills), CONNECT_ONE_SHOT)
	engine.update(1.0 / 60.0)
	var balance: int = engine.essence
	check("lethal leak stops same-step tower fire", engine.game_over and not engine.won and victim.inst.current_hp == 1 and engine.kills == 0 and ended == [0])
	engine.update(2.0)
	engine.forfeit()
	check("terminal repeat is inert", ended == [0] and engine.essence == balance and not engine.sell_tower(Vector2i(1, 2)) and not engine.toggle_tower_stance(Vector2i(1, 2)))
