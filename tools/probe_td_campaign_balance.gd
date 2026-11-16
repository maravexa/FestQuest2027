## Reproducible tactical probe, not a universal win guarantee. Uses real start resources,
## authored starter rosters and production actions; no stat, XP, HP or Essence injections.
## Optional user args: --maps=1,2 --seeds=1729,2027 --cohorts=mages_guild,mixed_rare
extends Node

const Opponents = preload("res://icons_td/scripts/data/td_opponent_catalog.gd")

const STARTERS: Array[String] = ["imperial_legion", "mages_guild", "bards_college", "gourmet_guild", "shadow_legion", "trashfighters"]
var run_count: int = 0
var wins: int = 0
var policies: PackedStringArray = ["attack"]
var seasons: PackedStringArray = ["25"]
var early_dispatch := false

func _ready() -> void:
	await get_tree().process_frame
	var seeds: Array[int] = [1729, 2027, 3301]
	var map_numbers: Array[int] = [1, 2, 3, 4, 5]
	var requested: PackedStringArray = []
	var opponents: PackedStringArray = [""]
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--seeds="):
			seeds.clear()
			for value: String in arg.trim_prefix("--seeds=").split(","): seeds.append(value.to_int())
		if arg.begins_with("--maps="):
			map_numbers.clear()
			for value: String in arg.trim_prefix("--maps=").split(","): map_numbers.append(value.to_int())
		if arg.begins_with("--cohorts="): requested = arg.trim_prefix("--cohorts=").split(",")
		if arg.begins_with("--opponents="): opponents = arg.trim_prefix("--opponents=").split(",", false)
		if arg.begins_with("--policies="): policies = arg.trim_prefix("--policies=").split(",", false)
		if arg.begins_with("--seasons="): seasons = arg.trim_prefix("--seasons=").split(",", false)
		if arg == "--early-dispatch": early_dispatch = true
	for policy: String in policies:
		if policy not in ["attack", "defense", "wave", "tactical"]:
			push_error("Unknown stance policy: " + policy)
			get_tree().quit(1)
			return
	for season: String in seasons:
		if season not in ["25", "26"]:
			push_error("Unknown season: " + season)
			get_tree().quit(1)
			return
	for opponent: String in opponents:
		if not opponent.is_empty() and Opponents.describe(StringName(opponent)).is_empty():
			push_error("Unknown opponent: " + opponent)
			get_tree().quit(1)
			return
	var cohorts: Dictionary = {}
	for id: String in STARTERS:
		var deck: DeckDefinition = load("res://shared/data/decks/s25_starter_decks/%s.tres" % id)
		var cards: Array[CardDefinition] = []
		var seen: Dictionary = {}
		var special_count: int = 0
		for card_id: StringName in deck.card_ids:
			var card: CardDefinition = CardDatabase.get_card(card_id)
			if seen.has(card_id): continue
			if card.card_class == Constants.CardClass.ICON:
				cards.append(card)
			elif card.card_class == Constants.CardClass.SPECIAL and special_count < 4:
				cards.append(card)
				special_count += 1
			seen[card_id] = true
		cohorts[id] = cards
	cohorts["mixed_rare"] = cards_for([&"il_royal_captain_tony", &"mg_fire_mage_mik", &"bc_flowdancer_alexis", &"tf_ranger_matt", &"il_special_arrow_volley", &"mg_special_blizzard", &"tf_special_overgrowth", &"gg_special_soothing_broth"])
	cohorts["prior_optimal"] = cards_for([&"il_fairy_princess_crissi", &"mg_luna_starpaw", &"bc_dj_ghot", &"mg_stormy_darkcloud", &"gg_special_royal_feast", &"il_special_conscription", &"mg_special_blizzard", &"mg_special_thunderstorm"])
	if requested.has("redfang"):
		cohorts["redfang"] = cards_for([&"s26_ra_blacksmith_rio", &"s26_ra_blood_capt_cam", &"s26_ra_blood_capt_jen", &"s26_ra_gemini_fang", &"s26_ra_special_blood_empress_reserve", &"s26_ra_special_broadside_barrage", &"s26_ra_special_crimson_tithe", &"s26_ra_special_feeding_frenzy"])
	if requested.has("roster"):
		var all_icons: Array[CardDefinition] = []
		for candidate: CardDefinition in CardDatabase.get_all_cards():
			if candidate.card_class == Constants.CardClass.ICON and TDRosterPolicy.supports(candidate): all_icons.append(candidate)
		all_icons.sort_custom(func(a: CardDefinition, b: CardDefinition) -> bool: return str(a.id) < str(b.id))
		for first: int in range(0, all_icons.size(), 4):
			var roster_id := "roster_%02d" % (first / 4)
			var roster: Array[CardDefinition] = []
			roster.assign(all_icons.slice(first, first + 4))
			roster.append_array(cards_for([&"gg_special_royal_feast", &"mg_special_blizzard", &"il_special_arrow_volley", &"tf_special_overgrowth"]))
			cohorts[roster_id] = roster
			requested.append(roster_id)
	print("BALANCE CONFIG ", JSON.stringify({"seeds": seeds, "maps": map_numbers, "policies": policies, "seasons": seasons, "early_dispatch": early_dispatch, "opponents": opponents, "spell_cadence": Constants.TD_COOLDOWN_MULT[Constants.AttackType.SPELL], "spell_splash": Constants.TD_SPELL_INHERENT_SPLASH_CELLS, "waves": TDLevelLibrary._standard_waves().map(func(w: Dictionary) -> float: return float(w.hp_mult))}))
	for id: String in cohorts:
		if not requested.is_empty() and not requested.has(id): continue
		var cards: Array[CardDefinition] = cohorts[id]
		var icons: Array[CardDefinition] = []
		var specials: Array[CardDefinition] = []
		for card: CardDefinition in cards:
			if card.card_class == Constants.CardClass.ICON: icons.append(card)
			else: specials.append(card)
		# Strongest available opener, without replacing the starter's cards.
		icons.sort_custom(func(a: CardDefinition, b: CardDefinition) -> bool: return offensive_score(a) > offensive_score(b))
		for number: int in map_numbers:
			if number < 1 or number > 5:
				push_error("Built-in map number must be between 1 and 5")
				continue
			for season: String in seasons:
				var season_id: int = Constants.Season.S25 if season == "25" else Constants.Season.S26
				var original := TDLevelLibrary.get_level(TDCampaignCatalog.ids(season_id)[number - 1])
				if original == null: continue
				for opponent: String in opponents:
					if not opponent.is_empty() and CardDatabase.get_card(StringName(opponent)).season != season_id: continue
					var map: TDMapDef = original if opponent.is_empty() else Opponents.apply_to_map(original, StringName(opponent))
					for seed_value: int in seeds:
						for policy: String in policies: run_case(id, map, cards, icons, specials, seed_value, policy)
	if run_count == 0: push_error("Balance probe selected no runs")
	print("TD BALANCE PROBE COMPLETE ", JSON.stringify({"runs": run_count, "wins": wins}))
	get_tree().quit()

func cards_for(ids: Array[StringName]) -> Array[CardDefinition]:
	var cards: Array[CardDefinition] = []
	for id: StringName in ids: cards.append(CardDatabase.get_card(id))
	return cards

func offensive_score(card: CardDefinition) -> float:
	var tower := TDTower.new(card)
	if tower.get_element() == Constants.ElementType.HEAL: return 0.0
	return float(tower.get_damage()) / tower.get_cooldown() * tower.get_range_cells() * (2.0 if tower.has_splash() else 1.0)

func run_case(id: String, map: TDMapDef, loadout: Array[CardDefinition], icons: Array[CardDefinition], specials: Array[CardDefinition], seed_value: int, policy: String) -> void:
	var engine := TDEngine.new()
	engine.setup(map, loadout, seed_value)
	engine.set_layout(Vector2(1400, 900))
	var placements: Array = []
	var checkpoints: Array = []
	var ticks: int = 0
	var prior_wave: int = -1
	var switches := 0
	var midwave_switches := 0
	var max_midwave_switches := 0
	var base_hp_gained := [0]
	var previous_hp := [engine.base_hp]
	engine.base_hp_changed.connect(func(hp: int) -> void:
		base_hp_gained[0] += maxi(0, hp - previous_hp[0])
		previous_hp[0] = hp)
	var stance_seconds := {}
	var triangle_seconds := 0.0
	var damage := [0]
	engine.hit_landed.connect(func(hit: Dictionary) -> void: damage[0] += int(hit.get("hp_lost", 0)) + int(hit.get("shield_absorbed", 0)))
	while not engine.game_over and ticks < 108000:
		var count: int = engine.icon_count()
		if count < icons.size() and engine.essence >= engine.next_tower_cost():
			var cell: Vector2i = choose_cell(engine, icons[count])
			if engine.try_place_tower(cell, icons[count]): placements.append([str(icons[count].id), str(cell), engine.wave_index + 1])
		if engine.can_start_wave() and (early_dispatch or not engine.is_wave_active()): engine.start_next_wave()
		if engine.wave_index != prior_wave:
			prior_wave = engine.wave_index
			midwave_switches = 0
			if prior_wave + 1 in [10, 20, 30, 31, 33, 36, 40, 50, 60, 80, 100]: checkpoints.append({"wave": prior_wave + 1, "hp": engine.base_hp, "kills": engine.kills, "essence": engine.essence, "levels": engine.towers.map(func(t: TDTower) -> int: return t.level)})
		if ticks % 15 == 0:
			for tower: TDTower in engine.towers:
				var desired: Constants.Stance = Constants.Stance.ATTACK
				if policy == "defense": desired = Constants.Stance.DEFENSE
				elif policy == "wave":
					if tower.element_for_stance(Constants.Stance.DEFENSE) == Constants.ElementType.HEAL:
						if engine.special_state.base_missing_hp(engine) > 0: desired = Constants.Stance.DEFENSE
					elif (engine.wave_index + 1) % 10 == 0 and tower.get_attack_type() != Constants.AttackType.SPELL: desired = Constants.Stance.DEFENSE
				elif policy == "tactical": desired = choose_stance(engine, tower)
				var at_boundary := engine.enemies.is_empty()
				if policy == "wave" and not at_boundary and tower.get_meta("policy_wave", -2) == engine.wave_index: continue
				if tower.stance != desired and (policy != "tactical" or at_boundary or midwave_switches < 4):
					if engine.toggle_tower_stance(tower.cell):
						switches += 1
						if not at_boundary:
							midwave_switches += 1
							max_midwave_switches = maxi(max_midwave_switches, midwave_switches)
				tower.set_meta("policy_wave", engine.wave_index)
		for tower: TDTower in engine.towers:
			var key := "%s:%s" % [tower.definition.id, "attack" if tower.is_attacking() else "defense"]
			stance_seconds[key] = float(stance_seconds.get(key, 0.0)) + 1.0 / 30.0
		for enemy: TDEnemy in engine.enemies:
			if enemy.triangle_stun_remaining > 0.0: triangle_seconds += 1.0 / 30.0
		if ticks % 15 == 0 and (count == icons.size() or engine.base_hp <= 10):
			cast_available(engine, specials)
		engine.update(1.0 / 30.0)
		ticks += 1
	if not engine.game_over: push_error("Balance probe exceeded the simulated-time limit")
	run_count += 1
	if engine.won: wins += 1
	print("BALANCE RUN ", JSON.stringify({"policy": policy, "switches": switches, "stance_seconds": stance_seconds, "triangle_seconds": triangle_seconds, "resolved_hit_damage": damage[0], "base_hp_gained": base_hp_gained[0], "max_midwave_switches": max_midwave_switches, "tower_progress": engine.towers.map(func(t: TDTower) -> Dictionary: return {"id": t.definition.id, "level": t.level, "xp": t.xp, "kills": t.kills}), "cohort": id, "map": str(map.id), "opponent": str(map.opponent_id), "seed": seed_value, "won": engine.won, "terminal": engine.game_over, "wave": engine.wave_index + 1, "seconds": ticks / 30.0, "base_hp": engine.base_hp, "stars": engine.compute_stars(), "kills": engine.kills, "essence": engine.essence, "placements": placements, "checkpoints": checkpoints, "summary": engine.get_run_summary()}))

func choose_cell(engine: TDEngine, card: CardDefinition) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_score: float = -INF
	var radius: float = TDTower.range_cells_for(card) + TDEnemy.BODY_RADIUS_CELLS
	var healer: bool = TDTower.new(card).get_element() == Constants.ElementType.HEAL
	for y: int in engine.map_def.rows:
		for x: int in engine.map_def.cols:
			var cell := Vector2i(x, y)
			if not engine.is_buildable(cell): continue
			var value: float = 0.0
			for lane: Vector2i in engine.map_def.path:
				if Vector2(cell).distance_to(Vector2(lane)) <= radius: value += 1.0
			for tower: TDTower in engine.towers: value -= maxf(0.0, 4.0 - Vector2(cell).distance_to(Vector2(tower.cell)))
			if healer:
				value = -engine.cell_to_world(cell).distance_to(engine.base_position()) / engine.cell_size
			if value > best_score:
				best_score = value
				best = cell
	return best

func cast_available(engine: TDEngine, specials: Array[CardDefinition]) -> void:
	for card: CardDefinition in specials:
		var info: Dictionary = engine.get_special_info(card)
		if not info.unlocked:
			if engine.essence < int(info.cost) or not engine.try_unlock_special(card): continue
			info = engine.get_special_info(card)
		if not info.ready: continue
		var kind: String = String(info.kind)
		if kind == "heal":
			if engine.base_hp <= engine.map_def.base_hp - 3: engine.try_cast_special(card, engine.base_position())
			continue
		if kind == "economy":
			if engine.enemies.size() >= 6: engine.try_cast_special(card, engine.base_position())
			continue
		if kind == "defense":
			for enemy: TDEnemy in engine.enemies:
				if enemy.get_path_progress() > float(engine.map_def.path.size() - 8):
					engine.try_cast_special(card, engine.base_position())
					break
			continue
		var best_position := Vector2.ZERO
		var best_score: float = -1.0
		var candidates: Array[Vector2] = []
		if kind == "buff":
			for tower: TDTower in engine.towers: candidates.append(tower.world_pos)
			if engine.enemies.size() < 6: continue
		else:
			for enemy: TDEnemy in engine.enemies: candidates.append(enemy.world_pos)
		for candidate: Vector2 in candidates:
			var preview: Dictionary = engine.preview_special(card, candidate)
			if not preview.valid: continue
			var value: float = float(preview.enemies.size()) + float(preview.towers.size())
			if value > best_score:
				best_score = value
				best_position = candidate
		if best_score >= (1.0 if kind == "buff" else 4.0): engine.try_cast_special(card, best_position)

## Reads only public combat state; at most four mid-wave changes across the entire board.
func choose_stance(engine: TDEngine, tower: TDTower) -> Constants.Stance:
	var attack := tower.profile_for_stance(Constants.Stance.ATTACK)
	var defense := tower.profile_for_stance(Constants.Stance.DEFENSE)
	var missing := engine.special_state.base_missing_hp(engine)
	var body := TDEnemy.body_radius_px(engine.cell_size)
	if defense.healing:
		return Constants.Stance.DEFENSE if missing > 0 and tower.world_pos.distance_to(engine.base_position()) <= float(defense.range) * engine.cell_size + body else Constants.Stance.ATTACK
	if attack.healing:
		if missing > 0 and tower.world_pos.distance_to(engine.base_position()) <= float(attack.range) * engine.cell_size + body: return Constants.Stance.ATTACK
		for creep: TDEnemy in engine.enemies:
			if creep.is_alive() and creep.inst.is_undead() and creep.overlaps_circle(tower.world_pos, float(attack.range) * engine.cell_size, engine.cell_size): return Constants.Stance.ATTACK
		return Constants.Stance.DEFENSE
	var lead: TDEnemy = null
	for creep: TDEnemy in engine.enemies:
		if not creep.is_alive() or creep.reached_end() or not creep.overlaps_circle(tower.world_pos, float(attack.range) * engine.cell_size, engine.cell_size): continue
		if lead == null or creep.get_path_progress() > lead.get_path_progress(): lead = creep
	if lead == null or not lead.overlaps_circle(tower.world_pos, float(defense.range) * engine.cell_size, engine.cell_size): return Constants.Stance.ATTACK
	var attack_value := expected_hit(attack, lead, tower.get_attack_type())
	if int(attack.splash) > 0:
		var secondary_profile := attack.duplicate()
		secondary_profile.damage = maxi(1, roundi(float(attack.damage) * Constants.TD_SPLASH_FRACTION))
		for creep: TDEnemy in engine.enemies:
			if creep != lead and creep.is_alive() and not creep.reached_end() and creep.overlaps_circle(lead.world_pos, float(attack.splash) * engine.cell_size, engine.cell_size): attack_value += expected_hit(secondary_profile, creep, tower.get_attack_type())
	attack_value /= float(attack.cooldown)
	var defense_value := expected_hit(defense, lead, tower.get_attack_type()) / float(defense.cooldown)
	if int(defense.element) != int(attack.element) and defense_value > attack_value * 1.15: return Constants.Stance.DEFENSE
	if tower.is_melee():
		if lead.inst.get_effective_living_type() == Constants.LivingType.MECH or lead.is_halted(): return Constants.Stance.ATTACK
		if missing > 0 and tower.lifesteal_for_stance(Constants.Stance.ATTACK) > tower.lifesteal_for_stance(Constants.Stance.DEFENSE): return Constants.Stance.ATTACK
		if lead.inst.current_hp + lead.inst.current_shield <= int(attack.damage) * 2: return Constants.Stance.ATTACK
		for ally: TDTower in engine.towers:
			if ally != tower and lead.overlaps_circle(ally.world_pos, ally.get_range_px(engine.cell_size), engine.cell_size): return Constants.Stance.DEFENSE
		return Constants.Stance.ATTACK
	if tower.get_attack_type() == Constants.AttackType.RANGED:
		return Constants.Stance.DEFENSE if lead.inst.current_shield <= 0 and lead.inst.overshield <= 0 and lead.hp_fraction() <= Constants.TD_EXECUTION_HP_FRACTION else Constants.Stance.ATTACK
	return Constants.Stance.DEFENSE if defense_value > attack_value * 1.15 else Constants.Stance.ATTACK

## Deterministic direct-damage estimate; deliberately excludes future DoT, dodge and team control.
func expected_hit(profile: Dictionary, enemy: TDEnemy, kind: int) -> float:
	var damage := int(profile.damage)
	if bool(profile.execution) and enemy.inst.current_shield <= 0 and enemy.inst.overshield <= 0 and enemy.hp_fraction() <= Constants.TD_EXECUTION_HP_FRACTION:
		damage = roundi(damage * Constants.TD_EXECUTION_DAMAGE_MULT)
	var normal := float(enemy.inst.resolve_incoming_damage(profile.element, damage, kind == Constants.AttackType.MELEE, kind).damage)
	var critical := float(enemy.inst.resolve_incoming_damage(profile.element, roundi(damage * Constants.TD_CRIT_DAMAGE_MULT), kind == Constants.AttackType.MELEE, kind).damage)
	return normal * (1.0 - float(profile.crit)) + critical * float(profile.crit)
