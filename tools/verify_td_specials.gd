## Every S25 Special commits a useful TD effect; target/cost/timing boundaries are independent checks.
extends Node
const EngineScript = preload("res://icons_td/scripts/sim/td_engine.gd")
const Catalog = preload("res://icons_td/scripts/sim/td_special_catalog.gd")
var failures: int = 0
const DAMAGE: Dictionary = {
	&"il_special_arrow_volley": 3, &"il_special_bombard": 8, &"il_special_fire_bomb": 3,
	&"il_special_siege_volley": 6, &"bc_special_fire_dance": 3, &"bc_special_pyrotechnics": 5,
	&"bc_special_ring_toss": 3, &"gg_special_kitchen_fire": 2, &"gg_special_spice_bomb": 5,
	&"mg_special_ball_lightning": 5, &"mg_special_blizzard": 2, &"mg_special_firestorm": 2,
	&"mg_special_thunderstorm": 2, &"sl_special_assassinate": 7,
	&"tf_special_forest_stampede": 3, &"tf_special_rusted_chains": 1,
}
const CONTROL: Dictionary = {&"bc_special_lullaby": 3.0, &"bc_special_tangled_silks": 2.0, &"bc_special_showstopper": 1.0, &"gg_special_food_coma": 2.0}
const BUFFS: Dictionary = {
	&"bc_special_encore": [0, 1], &"bc_special_war_drums": [1, 0],
	&"il_special_rally_the_banner": [2, 0], &"mg_special_magic_surge": [2, 0],
	&"sl_special_eclipse": [2, 0], &"tf_special_feral_rage": [0, 2],
	&"tf_special_horn_of_fury": [0, 1], &"tf_special_overgrowth": [0, 1],
}
const DEFENSE: Dictionary = {
	&"il_special_fortify": "resist", &"il_special_shield_wall": "shield",
	&"mg_special_arcane_barrier": "resist", &"gg_special_liquid_courage": "resist",
	&"sl_special_fog_of_war": "dodge", &"gg_special_iron_chef": "overheal",
}

func check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1

func _ready() -> void:
	await get_tree().process_frame
	_all_cards()
	_targeting_and_cooldowns()
	_bands_and_types()
	_time_and_economy()
	_utilities_and_metrics()
	_base_buffers_and_notifications()
	_preview_recipients()
	print("TD SPECIALS: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)

func icon_fixture() -> CardDefinition:
	var card := CardDefinition.new()
	card.id = &"special_fixture_icon"
	card.card_class = Constants.CardClass.ICON
	card.faction = Constants.GuildFaction.SHADOW_LEGION
	card.hp = 4
	card.attack = 8
	card.defense = 0
	card.speed = 1
	card.attack_ability = CardAbility.new()
	card.attack_ability.attack_type = Constants.AttackType.SPELL
	card.attack_ability.element = Constants.ElementType.FIRE
	return card

func fixture(ids: Array[StringName]) -> TDEngine:
	var map := TDMapDef.new()
	map.cols = 12
	map.rows = 8
	map.start_essence = 5000
	map.base_hp = 20
	for x: int in range(12): map.path.append(Vector2i(x, 3))
	map.waves = [{"count": 1, "interval": 1000.0, "reward": 4}, {"count": 1, "interval": 1000.0, "reward": 4}]
	var icon := icon_fixture()
	var cards: Array[CardDefinition] = [icon]
	for id: StringName in ids: cards.append(CardDatabase.get_card(id))
	var engine := EngineScript.new()
	engine.setup(map, cards, 123456)
	engine.set_layout(Vector2(1200, 800))
	engine.try_place_tower(Vector2i(10, 2), icon)
	engine.towers[0].cooldown_remaining = 999.0
	for card: CardDefinition in cards:
		if card.card_class == Constants.CardClass.SPECIAL: engine.try_unlock_special(card)
	engine.start_next_wave()
	engine._wave_director._spawn_index = engine._wave_director._spawn_queue.size()
	engine.base_hp = 10
	add_enemy(engine)
	return engine

func center(engine: TDEngine) -> Vector2:
	return engine.cell_to_world(Vector2i(10, 3))

func add_enemy(engine: TDEngine, offset: Vector2 = Vector2.ZERO, living_type: int = Constants.LivingType.LIVING) -> TDEnemy:
	var card := icon_fixture()
	card.id = &"special_fixture_creep"
	card.card_class = Constants.CardClass.MINION
	card.rarity = Constants.Rarity.COMMON
	card.living_type = living_type
	card.hp = 1000
	var enemy := TDEnemy.new(card, engine.get_path_points(), 0.0, 1.0, engine.match_rng)
	enemy.world_pos = center(engine) + offset * engine.cell_size
	engine.enemies.append(enemy)
	return enemy

func add_corpse(engine: TDEngine, boss: bool = false) -> Dictionary:
	var definition := icon_fixture()
	definition.card_class = Constants.CardClass.MINION
	definition.rarity = Constants.Rarity.COMMON
	var corpse: Dictionary = {"definition": definition, "center": (center(engine) - engine.origin) / engine.cell_size, "consumed": false, "age": 0.0, "boss": boss}
	engine.corpses.append(corpse)
	return corpse

func _all_cards() -> void:
	var count: int = 0
	for card: CardDefinition in CardDatabase.query([Constants.Season.S25], [], &""):
		if card.card_class != Constants.CardClass.SPECIAL: continue
		count += 1
		var engine := fixture([card.id])
		var enemy: TDEnemy = engine.enemies[0]
		var tower: TDTower = engine.towers[0]
		var aim: Vector2 = center(engine)
		var aux: Dictionary = {}
		var presentation_hits: Array[Dictionary] = []
		var presentation_casts: Array[Dictionary] = []
		var presentation_ability: CardAbility = card.get_special_ability()
		var old_presentation: Array[StringName] = []
		if card.id == &"il_special_bombard":
			old_presentation = [presentation_ability.tracer_particle_id, presentation_ability.impact_particle_id, presentation_ability.sound_effect_id]
			presentation_ability.tracer_particle_id = &"td_special_fixture_tracer"
			presentation_ability.impact_particle_id = &"td_special_fixture_impact"
			presentation_ability.sound_effect_id = &"td_special_fixture_sound"
			engine.hit_landed.connect(func(hit: Dictionary) -> void: presentation_hits.append(hit))
			engine.special_cast.connect(func(info: Dictionary) -> void: presentation_casts.append(info))
		if card.id == &"sl_special_grave_robbing" or card.id == &"sl_special_necromancy": add_corpse(engine)
		if card.id == &"mg_special_mass_dispel": enemy.add_positive_effect(3, 2, 10.0)
		if card.id == &"tf_special_regrowth":
			engine.towers.erase(tower)
			engine.sacrificed_towers.append(tower)
		if card.id == &"sl_special_blood_ritual": aim = tower.world_pos
		if card.id == &"mg_special_recall":
			aux.source_cell = tower.cell
			aim = engine.cell_to_world(Vector2i(9, 2))
		check("supported authored Special " + str(card.id), Catalog.supports(card))
		var cooldown: float = 30.0 if card.rarity == Constants.Rarity.EXOTIC else (25.0 if card.rarity == Constants.Rarity.RARE else 20.0)
		check("rarity cooldown and unlocked cast cost " + str(card.id), engine.get_special_info(card).cooldown_seconds == cooldown and engine.get_special_info(card).cost == 0)
		check("commits authored Special " + str(card.id), engine.try_cast_special(card, aim, aux))
		if card.id == &"il_special_bombard":
			check("authored Special IDs reach TD hit and cast presentation payloads",
				presentation_hits.size() == 1 and presentation_casts.size() == 1
				and presentation_hits[0].tracer_particle_id == &"td_special_fixture_tracer"
				and presentation_hits[0].impact_particle_id == &"td_special_fixture_impact"
				and presentation_hits[0].sound_effect_id == &"td_special_fixture_sound"
				and presentation_casts[0].impact_particle_id == &"td_special_fixture_impact")
			presentation_ability.tracer_particle_id = old_presentation[0]
			presentation_ability.impact_particle_id = old_presentation[1]
			presentation_ability.sound_effect_id = old_presentation[2]
		var effect_ok: bool = false
		if DAMAGE.has(card.id): effect_ok = enemy.inst.current_hp == 1000 - int(DAMAGE[card.id])
		elif CONTROL.has(card.id): effect_ok = is_equal_approx(enemy.stun_remaining, float(CONTROL[card.id]))
		elif BUFFS.has(card.id): effect_ok = tower.get_damage() == 8 + int(BUFFS[card.id][0]) and tower.get_effective_speed() == 1 + int(BUFFS[card.id][1])
		elif DEFENSE.has(card.id): effect_ok = float(engine.get_base_status()[DEFENSE[card.id]]) > 0.0
		else:
			match card.id:
				&"sl_special_blight_spores": effect_ok = enemy.inst.current_hp == 1000 and int(enemy.inst.element_stacks.get(Constants.ElementType.POISON, 0)) == 1 and enemy.bounty_bonus_remaining == 5.0
				&"il_special_conscription": effect_ok = engine.get_base_status().collection_multiplier == 1.25
				&"sl_special_blood_ritual": effect_ok = engine.towers.is_empty() and engine.sacrificed_towers == [tower] and engine.get_base_status().collection_multiplier == 2.0
				&"tf_special_natures_mending": effect_ok = engine.base_hp == 11 and engine.get_base_status().overheal == 1
				&"gg_special_royal_feast": effect_ok = engine.base_hp == 20
				&"gg_special_soothing_broth", &"gg_special_feast_of_champions": effect_ok = engine.base_hp == 13
				&"tf_special_noxmist": effect_ok = enemy.inst.current_hp == 999 and engine.get_base_status().dodge == 0.3
				&"mg_special_recall": effect_ok = tower.cell == Vector2i(9, 2)
				&"tf_special_regrowth": effect_ok = engine.towers == [tower] and engine.sacrificed_towers.is_empty()
				&"mg_special_mass_dispel": effect_ok = enemy.positive_effects.is_empty() and enemy.inst.current_shield == 0
				&"sl_special_grave_robbing": effect_ok = engine.corpses[0].consumed
				&"sl_special_steal": effect_ok = enemy.stun_remaining == 1.0
				&"sl_special_necromancy": effect_ok = engine.support_count() == 1 and engine.corpses[0].consumed
		check("independent payload " + str(card.id), effect_ok)
		check("successful cast starts cooldown and records ID " + str(card.id), engine.get_special_info(card).cooldown_remaining > 0.0 and engine.get_run_summary().distinct_specials_cast == [card.id])
	check("complete S25 inventory contains exactly 48 Specials", count == 48 and Catalog.KINDS.size() == 56)

func _targeting_and_cooldowns() -> void:
	var id: StringName = &"il_special_bombard"
	var card: CardDefinition = CardDatabase.get_card(id)
	var engine := fixture([id])
	var enemy: TDEnemy = engine.enemies[0]
	var before: int = engine.essence
	var state: int = engine.match_rng.state
	var preview: Dictionary = engine.preview_special(card, center(engine))
	check("preview is pure and uses a small circle", preview.valid and preview.radius_cells == 0.6 and engine.match_rng.state == state and engine.essence == before and enemy.inst.current_hp == 1000 and engine.get_special_info(card).ready)
	check("outside map rejected without spending", not engine.try_cast_special(card, Vector2(-1, -1)) and engine.essence == before and engine.get_special_info(card).ready)
	check("empty local target rejected without spending", not engine.try_cast_special(card, engine.cell_to_world(Vector2i(0, 0))) and engine.essence == before)
	var near := add_enemy(engine, Vector2(0.9, 0))
	var outside := add_enemy(engine, Vector2(0.93, 0))
	check("small circle preview includes overlapping creep bodies", engine.preview_special(card, center(engine)).enemies.has(near) and not engine.preview_special(card, center(engine)).enemies.has(outside))
	engine.try_cast_special(card, center(engine))
	check("all small circle hits agree with the preview", enemy.inst.current_hp == 992 and near.inst.current_hp == 992 and outside.inst.current_hp == 1000 and engine.essence == before)
	check("second cast during the same wave is rejected", not engine.try_cast_special(card, center(engine)))
	engine.start_next_wave()
	check("early wave dispatch cannot refresh cooldown", engine.get_special_info(card).cooldown_remaining > 0.0)
	engine._check_wave_completion()
	check("cooldown survives wave changes", engine.get_special_info(card).cooldown_remaining > 0.0)
	var remaining: float = engine.get_special_info(card).cooldown_remaining
	engine.update(0.0)
	check("paused update leaves cooldown frozen", engine.get_special_info(card).cooldown_remaining == remaining)
	for step: int in 1800: engine.update(1.0 / 60.0)
	check("Special recharges by simulation time without another purchase", engine.get_special_info(card).ready and engine.try_cast_special(card, center(engine)))
	engine.forfeit()
	check("terminal spell request cannot mutate", not engine.try_cast_special(card, center(engine)) and engine.get_special_info(card).cooldown_remaining > 0.0)
	var locked: CardDefinition = CardDatabase.get_card(&"mg_special_firestorm")
	var another := fixture([id])
	check("unregistered Special rejected", not another.try_cast_special(locked, center(another)))

func _bands_and_types() -> void:
	for id: StringName in [&"il_special_siege_volley", &"gg_special_spice_bomb", &"mg_special_ball_lightning", &"bc_special_pyrotechnics"]:
		var engine := fixture([id])
		var core: TDEnemy = engine.enemies[0]
		var middle := add_enemy(engine, Vector2(0.75, 0))
		var outer := add_enemy(engine, Vector2(1.25, 0))
		var far := add_enemy(engine, Vector2(1.83, 0))
		engine.try_cast_special(CardDatabase.get_card(id), center(engine))
		var expected: Array = [6, 4, 2] if id == &"il_special_siege_volley" else ([5, 5, 2] if id == &"bc_special_pyrotechnics" else [5, 3, 1])
		check("independent radial damage bands " + str(id), core.inst.current_hp == 1000 - expected[0] and middle.inst.current_hp == 1000 - expected[1] and outer.inst.current_hp == 1000 - expected[2] and far.inst.current_hp == 1000)
	var assassination := fixture([&"sl_special_assassinate"])
	assassination.enemies[0].inst.current_shield = 100
	assassination.try_cast_special(CardDatabase.get_card(&"sl_special_assassinate"), center(assassination))
	check("Assassinate bypasses shield", assassination.enemies[0].inst.current_hp == 993 and assassination.enemies[0].inst.current_shield == 100)
	var feast := fixture([&"gg_special_feast_of_champions"])
	var undead := add_enemy(feast, Vector2(0.2, 0), Constants.LivingType.UNDEAD)
	var mech := add_enemy(feast, Vector2(-0.2, 0), Constants.LivingType.MECH)
	feast.enemies[0].inst.current_hp = 990
	undead.inst.current_shield = 100
	feast.try_cast_special(CardDatabase.get_card(&"gg_special_feast_of_champions"), center(feast))
	check("Feast respects Living, Undead and Mech healing, including Undead true damage", feast.enemies[0].inst.current_hp == 993 and undead.inst.current_hp == 995 and undead.inst.current_shield == 100 and mech.inst.current_hp == 1000 and mech.stun_remaining == 0.0)
	for step: int in 120: feast.update(1.0 / 60.0)
	check("Feast delivers exactly 3 healing pulses", feast.base_hp == 19 and feast.enemies[0].inst.current_hp == 999 and undead.inst.current_hp == 985 and feast.special_state.zones.is_empty())
	var shield := fixture([&"il_special_shield_wall"])
	var balance: int = shield.essence
	check("base defense casts must enclose the base", not shield.try_cast_special(CardDatabase.get_card(&"il_special_shield_wall"), Vector2(100, 100)) and shield.essence == balance)
	shield.try_cast_special(CardDatabase.get_card(&"il_special_shield_wall"), center(shield))
	shield._leak(shield.enemies[0])
	check("Shield Wall absorbs an actual leak", shield.base_hp == 10 and shield.get_base_status().shield == 1)

func _time_and_economy() -> void:
	var engine := fixture([&"il_special_conscription", &"bc_special_encore"])
	engine.try_cast_special(CardDatabase.get_card(&"il_special_conscription"), engine.base_position())
	var earned: int = 0
	for count: int in 4: earned += engine.special_state.earned_amount(1)
	check("fractional Essence carry gives 5 Essence from 4 kills", earned == 5)
	var before: int = engine.essence
	engine.sell_tower(Vector2i(10, 2))
	check("collection bonus excludes the 50% sale refund", engine.essence == before + 50)
	var buff := fixture([&"bc_special_encore"])
	var tower: TDTower = buff.towers[0]
	buff.try_cast_special(CardDatabase.get_card(&"bc_special_encore"), center(buff))
	for step: int in 299: buff.update(1.0 / 60.0)
	check("one-turn buff remains active before 5 seconds", tower.get_effective_speed() == 2)
	buff.update(1.0 / 60.0)
	check("buff expires at 5 seconds", tower.get_effective_speed() == 1)
	var stun := fixture([&"bc_special_lullaby"])
	stun.try_cast_special(CardDatabase.get_card(&"bc_special_lullaby"), center(stun))
	for step: int in 120: stun.update(1.0 / 60.0)
	check("timed stun survives the clearing of elemental status flags", stun.enemies[0].is_halted())
	for step: int in 60: stun.update(1.0 / 60.0)
	check("3-second stun expires at its boundary", not stun.enemies[0].is_halted())

func _utilities_and_metrics() -> void:
	var recall := fixture([&"mg_special_recall"])
	var tower: TDTower = recall.towers[0]
	tower.level = 3
	tower.xp = 77
	var spell: CardDefinition = CardDatabase.get_card(&"mg_special_recall")
	var selection: Dictionary = recall.preview_special(spell, tower.world_pos)
	var balance: int = recall.essence
	check("selecting a Recall source spends no Essence or cooldown", selection.valid and selection.needs_destination and not recall.try_cast_special(spell, tower.world_pos) and recall.essence == balance)
	check("Recall rejects its own origin as a destination", not recall.try_cast_special(spell, tower.world_pos, {"source_cell": tower.cell}))
	recall.try_cast_special(spell, recall.cell_to_world(Vector2i(9, 2)), {"source_cell": tower.cell})
	check("Recall retains identity, XP and price without a refund", recall.towers[0] == tower and tower.level == 3 and tower.xp == 77 and tower.paid_cost == 100 and recall.essence == balance)
	var ritual := fixture([&"sl_special_blood_ritual", &"tf_special_regrowth"])
	var sacrificed: TDTower = ritual.towers[0]
	sacrificed.xp = 45
	ritual.try_cast_special(CardDatabase.get_card(&"sl_special_blood_ritual"), sacrificed.world_pos)
	check("Ritual blocks normal redeployment during the same wave", not ritual.try_place_tower(Vector2i(9, 2), sacrificed.definition))
	ritual.try_cast_special(CardDatabase.get_card(&"tf_special_regrowth"), sacrificed.world_pos)
	check("Regrowth restores the tower and its retained XP", ritual.towers == [sacrificed] and sacrificed.xp == 45)
	var necro := fixture([&"sl_special_necromancy", &"sl_special_grave_robbing"])
	for i: int in 5: add_corpse(necro)
	necro.try_cast_special(CardDatabase.get_card(&"sl_special_necromancy"), center(necro))
	check("Necromancy is capped at 3 support towers, separate from Icons", necro.support_count() == 3 and necro.icon_count() == 1)
	check("support reports Undead type without mutating the shared card", necro.towers[1].get_living_type() == Constants.LivingType.UNDEAD and necro.towers[1].definition.living_type == Constants.LivingType.LIVING)
	necro.try_cast_special(CardDatabase.get_card(&"sl_special_grave_robbing"), center(necro))
	check("Grave Robbing consumes only remaining corpses", necro.corpses.all(func(c: Dictionary) -> bool: return c.consumed))
	for step: int in 900: necro.update(1.0 / 60.0)
	check("Undead support expires at 15 seconds", necro.support_count() == 0 and necro.icon_count() == 1)
	var dispel := fixture([&"mg_special_mass_dispel"])
	var creep: TDEnemy = dispel.enemies[0]
	creep.inst.current_shield = 7
	creep._max_shield = 7
	creep.add_positive_effect(3, 2, 10.0)
	dispel.try_cast_special(CardDatabase.get_card(&"mg_special_mass_dispel"), center(dispel))
	check("Mass Dispel preserves innate shield", creep.inst.current_shield == 7 and creep.effective_leak_damage() == 1 and creep.positive_effects.is_empty())
	var kill := fixture([&"bc_special_fire_dance"])
	kill.enemies[0].inst.current_hp = 4
	var extra := add_enemy(kill, Vector2(0.2, 0))
	extra.inst.current_hp = 4
	extra.is_boss = true
	kill.try_cast_special(CardDatabase.get_card(&"bc_special_fire_dance"), center(kill))
	for step: int in 60: kill.update(1.0 / 60.0)
	check("delayed burn kills are attributed to the cast once", kill.kills == 2 and kill.get_run_summary().boss_kills == 1 and kill.get_run_summary().max_special_kills == 2)
	kill._on_enemy_killed(extra, 1)
	check("the same death cannot receive credit twice", kill.kills == 2 and kill.get_run_summary().max_special_kills == 2)


func _base_buffers_and_notifications() -> void:
	var immune := fixture([&"bc_special_lullaby"])
	immune.enemies.clear()
	add_enemy(immune, Vector2.ZERO, Constants.LivingType.MECH)
	var initial: int = immune.essence
	var lullaby: CardDefinition = CardDatabase.get_card(&"bc_special_lullaby")
	check("immune-only control cannot start cooldown or spend Essence", not immune.preview_special(lullaby, center(immune)).valid and not immune.try_cast_special(lullaby, center(immune)) and immune.essence == initial and immune.get_special_info(lullaby).ready)
	var engine := fixture([&"tf_special_natures_mending", &"gg_special_royal_feast", &"il_special_shield_wall", &"il_special_conscription"])
	engine.base_hp = 19
	engine.try_cast_special(CardDatabase.get_card(&"tf_special_natures_mending"), center(engine))
	check("overheal buffer does not replace underlying missing HP", engine.base_hp == 20 and engine.get_base_status().overheal == 1 and engine.preview_special(CardDatabase.get_card(&"gg_special_royal_feast"), center(engine)).valid)
	engine.try_cast_special(CardDatabase.get_card(&"gg_special_royal_feast"), center(engine))
	check("ordinary full healing preserves the buffer above base maximum HP", engine.base_hp == 21 and engine.get_base_status().overheal == 1)
	engine._leak(engine.enemies[0])
	check("a leak consumes the buffer before underlying HP", engine.base_hp == 20 and engine.get_base_status().overheal == 0)
	engine.special_state.heal_base(engine, 99)
	check("healing does not restore a spent buffer", engine.base_hp == 20 and engine.get_base_status().overheal == 0)
	engine.try_cast_special(CardDatabase.get_card(&"il_special_conscription"), engine.base_position())
	var notifications: Array[bool] = []
	engine.specials_changed.connect(func() -> void: notifications.append(true))
	for frame: int in 900: engine.update(1.0 / 60.0)
	check("collection bonus expiry notifies the HUD without a reward event", engine.get_base_status().collection_multiplier == 1.0 and not notifications.is_empty())
	var resist := fixture([&"il_special_fortify"])
	resist.try_cast_special(CardDatabase.get_card(&"il_special_fortify"), center(resist))
	var first: TDEnemy = resist.enemies[0]
	var second := add_enemy(resist)
	resist._leak(first)
	resist._leak(second)
	check("fractional 50% resistance halves two 1-HP leaks", resist.base_hp == 9)
	var temporary := fixture([&"gg_special_iron_chef"])
	temporary.try_cast_special(CardDatabase.get_card(&"gg_special_iron_chef"), center(temporary))
	for index: int in 3: temporary._leak(add_enemy(temporary))
	check("temporary shield and HP absorb damage before underlying HP", temporary.base_hp == 10)
	for frame: int in 900: temporary.update(1.0 / 60.0)
	check("expiry of consumed temporary HP cannot damage the base again", temporary.base_hp == 10 and temporary.get_base_status().overheal == 0 and not temporary.game_over)
	var levelled := fixture([&"bc_special_encore"])
	var tower: TDTower = levelled.towers[0]
	tower.xp = 95
	levelled._level_tower(tower, tower.add_kill_xp())
	levelled.sell_tower(tower.cell)
	check("maximum earned tower level survives a sale", levelled.get_run_summary().max_tower_level == 2)


func _preview_recipients() -> void:
	var engine := fixture([&"il_special_shield_wall", &"bc_special_encore", &"mg_special_firestorm", &"mg_special_blizzard"])
	var shield: Dictionary = engine.preview_special(CardDatabase.get_card(&"il_special_shield_wall"), center(engine))
	check("Shield Wall preview highlights only the enclosed base", shield.valid and shield.base and shield.enemies.is_empty() and shield.towers.is_empty())
	var encore: Dictionary = engine.preview_special(CardDatabase.get_card(&"bc_special_encore"), center(engine))
	check("Encore preview highlights only affected towers", encore.valid and not encore.base and encore.enemies.is_empty() and encore.towers == engine.towers)
	var fire: Dictionary = engine.preview_special(CardDatabase.get_card(&"mg_special_firestorm"), center(engine))
	var frost: Dictionary = engine.preview_special(CardDatabase.get_card(&"mg_special_blizzard"), center(engine))
	check("elemental surge preview filters tower element and excludes the base", fire.towers == engine.towers and frost.towers.is_empty() and not fire.base and not frost.base and fire.enemies == engine.enemies)
	engine.enemies.clear()
	check("elemental surge can validly buff matching towers without enemies", engine.try_cast_special(CardDatabase.get_card(&"mg_special_firestorm"), center(engine)) and engine.towers[0].get_damage() == 9)
