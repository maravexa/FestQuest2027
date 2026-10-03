## Reproducible tactical probe, not a universal win guarantee. Uses real start resources,
## authored starter rosters and production actions; no stat, XP, HP or Essence injections.
## Optional user args: --maps=1,2 --seeds=1729,2027 --cohorts=mages_guild,mixed_rare
extends Node

const Opponents = preload("res://icons_td/scripts/data/td_opponent_catalog.gd")

const STARTERS: Array[String] = ["imperial_legion", "mages_guild", "bards_college", "gourmet_guild", "shadow_legion", "trashfighters"]
var run_count: int = 0
var wins: int = 0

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
	print("BALANCE CONFIG ", JSON.stringify({"seeds": seeds, "maps": map_numbers, "opponents": opponents, "spell_cadence": Constants.TD_COOLDOWN_MULT[Constants.AttackType.SPELL], "spell_splash": Constants.TD_SPELL_INHERENT_SPLASH_CELLS, "waves": TDLevelLibrary._standard_waves().map(func(w: Dictionary) -> float: return float(w.hp_mult))}))
	var maps: Array[TDMapDef] = TDLevelLibrary.get_levels()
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
			for opponent: String in opponents:
				var map: TDMapDef = maps[number - 1] if opponent.is_empty() else Opponents.apply_to_map(maps[number - 1], StringName(opponent))
				for seed_value: int in seeds:
					run_case(id, map, cards, icons, specials, seed_value)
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

func run_case(id: String, map: TDMapDef, loadout: Array[CardDefinition], icons: Array[CardDefinition], specials: Array[CardDefinition], seed_value: int) -> void:
	var engine := TDEngine.new()
	engine.setup(map, loadout, seed_value)
	engine.set_layout(Vector2(1400, 900))
	var placements: Array = []
	var checkpoints: Array = []
	var ticks: int = 0
	var prior_wave: int = -1
	while not engine.game_over and ticks < 108000:
		var count: int = engine.icon_count()
		if count < icons.size() and engine.essence >= engine.next_tower_cost():
			var cell: Vector2i = choose_cell(engine, icons[count])
			if engine.try_place_tower(cell, icons[count]): placements.append([str(icons[count].id), str(cell), engine.wave_index + 1])
		if engine.can_start_wave() and not engine.is_wave_active(): engine.start_next_wave()
		if engine.wave_index != prior_wave:
			prior_wave = engine.wave_index
			if prior_wave + 1 in [10, 20, 30, 31, 33, 36, 40, 50, 60, 80, 100]: checkpoints.append({"wave": prior_wave + 1, "hp": engine.base_hp, "kills": engine.kills, "essence": engine.essence, "levels": engine.towers.map(func(t: TDTower) -> int: return t.level)})
		if ticks % 15 == 0 and (count == icons.size() or engine.base_hp <= 10):
			cast_available(engine, specials)
		engine.update(1.0 / 30.0)
		ticks += 1
	if not engine.game_over: push_error("Balance probe exceeded the simulated-time limit")
	run_count += 1
	if engine.won: wins += 1
	print("BALANCE RUN ", JSON.stringify({"cohort": id, "map": str(map.id), "opponent": str(map.opponent_id), "seed": seed_value, "won": engine.won, "terminal": engine.game_over, "wave": engine.wave_index + 1, "seconds": ticks / 30.0, "base_hp": engine.base_hp, "stars": engine.compute_stars(), "kills": engine.kills, "essence": engine.essence, "placements": placements, "checkpoints": checkpoints, "summary": engine.get_run_summary()}))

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
