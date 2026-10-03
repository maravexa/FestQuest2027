## Battle-only test tools. Validate first, then mark assistance before any simulation mutation.
extends RefCounted
const Opponents = preload("res://icons_td/scripts/data/td_opponent_catalog.gd")
const Specials = preload("res://icons_td/scripts/sim/td_special_catalog.gd")
const HELP: Array[String] = [
	"  /tdstatus                  inspect run, resources, towers and indexed creeps",
	"  /tdessence amount          add 0..1000000 match Essence",
	"  /tdhp amount               set base HP (0 tests defeat)",
	"  /tdgod on|off              prevent leak damage; leaks still count",
	"  /tdwave number             jump to a wave, replacing current creeps",
	"  /tdopponent icon_id        switch future spawns to a named TD deck",
	"  /tdspawn card_id [count]   spawn exact TD creeps (1..200)",
	"  /tdclear                   kill current creeps and finish spawning",
	"  /tdleak                    send current creeps into the base",
	"  /tdcreep index hp shield   edit a creep's live HP/shield",
	"  /tdpips index element n    apply elemental stacks using immunity rules",
	"  /tdcorpse card_id x y      create a corpse for grave/Necromancy tests",
	"  /tdtower icon_id x y       place an Icon (free if Essence is insufficient)",
	"  /tdxp x y amount           grant tower XP through normal level-up rules",
	"  /tdstance x y attack|defense  change tower stance",
	"  /tdsell x y                test normal tower sale/refund",
	"  /tdbuff tower x y damage speed seconds  timed tower buff",
	"  /tdbuff creep index damage shield seconds  dispellable creep buff",
	"  /tdspecial slot card_id    equip/unlock a Special in slot 1..4",
	"  /tdready                   unlock/recharge equipped Specials",
	"  /tdspeed 0..10             set simulation speed (0 pauses)",
	"  /tdstep seconds            advance 0..60 simulation seconds, even paused",
	"  /tdwin [stars] | /tdlose   show terminal results (assisted, no progress)",
]

static func run(raw: String, battle: TDBattleController) -> Array:
	if not DevTools.is_button_visible(): return _out("Enable Dev Tools first.", false)
	var tokens: PackedStringArray = raw.trim_prefix("/").strip_edges().split(" ", false)
	if tokens.is_empty(): return _out("Type /help for TD tools.", false)
	var cmd: String = tokens[0].to_lower()
	var args: PackedStringArray = tokens.slice(1)
	var engine: TDEngine = battle._engine
	if engine == null: return _out("Start a TD battle first.", false)
	if cmd == "tdstatus":
		var run: Dictionary = battle._run_session.get_provenance() if battle._run_session != null else {}
		var lines: Array = _out("%s | HP %d | Essence %d | opponent %s | %s" % [engine.wave_label(), engine.base_hp, engine.essence, engine.map_def.opponent_id, JSON.stringify(run)])
		for index: int in engine.enemies.size():
			var enemy: TDEnemy = engine.enemies[index]
			lines.append({"text": "Creep %d: %s HP %d shield %d" % [index, enemy.inst.definition.id, enemy.inst.current_hp, enemy.inst.current_shield], "level": "info"})
		for tower: TDTower in engine.towers: lines.append({"text": "Tower %s at %s: level %d XP %d" % [tower.definition.id, tower.cell, tower.level, tower.xp], "level": "info"})
		return lines
	if engine.game_over: return _out("This attempt has ended; Retry before using battle cheats.", false)
	match cmd:
		"tdessence", "tdhp", "tdwave":
			if not _ints(args, 1, 0, 1000000): return _usage(cmd)
			var value: int = int(args[0])
			if cmd == "tdwave" and (value < 1 or value > (10000 if engine.map_def.endless else engine.total_waves())): return _out("Wave is outside this map's range.", false)
			if cmd == "tdhp" and value > 100000: return _out("HP maximum is 100000.", false)
			_assist(battle)
			if cmd == "tdessence": engine._add_essence(value)
			elif cmd == "tdhp":
				engine.base_hp = value
				engine.base_hp_changed.emit(value)
				if value == 0: engine._lose()
			else:
				engine.enemies.clear()
				engine.corpses.clear()
				engine._wave_director.setup(engine.map_def.waves, engine.map_def.endless)
				engine._wave_director.wave_index = value - 2
				engine.start_next_wave()
		"tdgod":
			if args.size() != 1 or args[0] not in ["on", "off"]: return _usage(cmd)
			_assist(battle)
			engine.debug_base_invulnerable = args[0] == "on"
		"tdopponent":
			if args.size() != 1 or Opponents.describe(StringName(args[0])).is_empty(): return _out("Use /tdopponents to find a valid TD commander.", false)
			_assist(battle)
			engine.map_def = Opponents.apply_to_map(engine.map_def, StringName(args[0]))
			battle._def = engine.map_def
			engine._enemy_pool.build(engine.map_def.creep_faction, engine.map_def.opponent_id)
		"tdspawn", "tdcorpse", "tdtower":
			var expected: int = 3 if cmd != "tdspawn" else args.size()
			if args.is_empty() or args.size() != expected or (cmd == "tdspawn" and args.size() not in [1, 2]): return _usage(cmd)
			var card: CardDefinition = CardDatabase.get_card(StringName(args[0]))
			if card == null or not (card.season == Constants.Season.S25 or (card.season == Constants.Season.S26 and card.faction == Constants.GuildFaction.REDFANG_ARMADA)) or card.card_class not in [Constants.CardClass.ICON, Constants.CardClass.MINION]: return _out("Choose an authored TD creature.", false)
			var count: int = 1
			var replacement: int = -1
			var cell := Vector2i.ZERO
			if cmd == "tdspawn" and args.size() == 2:
				if not _ints(args.slice(1), 1, 1, 200): return _usage(cmd)
				count = int(args[1])
			elif cmd != "tdspawn":
				if not _ints(args.slice(1), 2, 0, 40): return _usage(cmd)
				cell = Vector2i(int(args[1]), int(args[2]))
				if not engine.in_bounds(cell): return _out("Cell is outside the map.", false)
			if cmd == "tdtower":
				if card.card_class != Constants.CardClass.ICON or not engine.is_buildable(cell) or engine.has_tower_with_card(card) or engine.icon_count() >= 4: return _out("Choose an unused Icon and a free build cell (four permanent towers maximum).", false)
				for sacrificed: TDTower in engine.sacrificed_towers:
					if sacrificed.definition.id == card.id and int(sacrificed.get_meta("sacrificed_wave", -1)) == engine.wave_index:
						return _out("Use Regrowth to restore this sacrificed Icon, or advance the wave.", false)
				var registered_icons: int = engine.loadout.filter(func(c: CardDefinition) -> bool: return c.card_class == Constants.CardClass.ICON).size()
				if not engine.has_loadout_card(card) and registered_icons >= 4:
					for index: int in engine.loadout.size():
						var candidate: CardDefinition = engine.loadout[index]
						if candidate.card_class == Constants.CardClass.ICON and not engine.has_tower_with_card(candidate):
							replacement = index
							break
					if replacement < 0: return _out("Sell a tower to make room for a different Icon.", false)
			_assist(battle)
			if cmd == "tdspawn":
				if engine.wave_index < 0: engine.start_next_wave()
				for _n: int in count:
					var enemy := TDEnemy.new(card, engine.get_path_points(), 1.0 if card.card_class == Constants.CardClass.ICON else 1.7, 1.0, engine.match_rng)
					enemy.is_boss = card.card_class == Constants.CardClass.ICON
					enemy.leak_damage = 3 if enemy.is_boss else 1
					enemy.set_meta("spawn_wave", engine.wave_index)
					engine.enemies.append(enemy)
			elif cmd == "tdcorpse":
				engine.corpses.append({"definition": card, "center": Vector2(cell) + Vector2.ONE * 0.5, "consumed": false, "age": 0.0, "boss": card.card_class == Constants.CardClass.ICON})
				if engine.corpses.size() > 128: engine.corpses.pop_front()
			else:
				if replacement >= 0: engine.loadout[replacement] = card
				elif not engine.has_loadout_card(card): engine.loadout.append(card)
				battle._deck = engine.loadout.duplicate()
				battle._field.set_selected_card(null)
				battle._palette.setup(battle._deck)
				engine._add_essence(maxi(0, engine.next_tower_cost() - engine.essence))
				if not engine.try_place_tower(cell, card): return _out("Tower placement was rejected.", false)
		"tdclear", "tdleak":
			if not args.is_empty(): return _usage(cmd)
			_assist(battle)
			if cmd == "tdclear": engine._wave_director._spawn_index = engine._wave_director._spawn_queue.size()
			for enemy: TDEnemy in engine.enemies.duplicate():
				if engine.game_over: break
				if not enemy.is_alive(): continue
				if cmd == "tdclear":
					enemy.inst.current_hp = 0
					engine._on_enemy_killed(enemy)
				else:
					engine._leak(enemy)
					engine.enemies.erase(enemy)
			engine._cleanup_enemies()
			engine._check_wave_completion()
		"tdcreep", "tdpips":
			if args.size() != 3 or not _ints(args.slice(0, 1), 1, 0, engine.enemies.size() - 1): return _usage(cmd)
			var enemy: TDEnemy = engine.enemies[int(args[0])]
			if cmd == "tdcreep":
				if not _ints(args.slice(1), 2, 0, 100000): return _usage(cmd)
				_assist(battle)
				enemy.inst.current_hp = int(args[1])
				enemy.inst.current_shield = int(args[2])
				if not enemy.is_alive(): engine._on_enemy_killed(enemy)
			else:
				var element: String = args[1].to_upper()
				if not Constants.ElementType.has(element) or not _ints(args.slice(2), 1, 1, 20): return _out("Choose an element name and 1..20 stacks.", false)
				_assist(battle)
				enemy.inst.apply_element_stack(Constants.ElementType[element], int(args[2]))
		"tdxp", "tdstance", "tdsell":
			if args.size() != (2 if cmd == "tdsell" else 3) or not _ints(args.slice(0, 2), 2, 0, 40): return _usage(cmd)
			var tower: TDTower = engine.get_tower_at(Vector2i(int(args[0]), int(args[1])))
			if tower == null or tower.is_support: return _out("Choose a permanent tower's cell.", false)
			if cmd == "tdxp" and not _ints(args.slice(2), 1, 0, 100000): return _usage(cmd)
			if cmd == "tdstance" and args[2] not in ["attack", "defense"]: return _usage(cmd)
			_assist(battle)
			if cmd == "tdxp": engine._level_tower(tower, tower._gain_xp(int(args[2])))
			elif cmd == "tdsell": engine.sell_tower(tower.cell)
			else:
				tower.stance = Constants.Stance.ATTACK if args[2] == "attack" else Constants.Stance.DEFENSE
				engine.towers_changed.emit()
		"tdbuff":
			if args.is_empty() or args[0] not in ["tower", "creep"] or not _ints(args.slice(1), 5 if args[0] == "tower" else 4, 0, 1000): return _usage(cmd)
			if args[0] == "tower":
				var tower: TDTower = engine.get_tower_at(Vector2i(int(args[1]), int(args[2])))
				if tower == null: return _out("No tower at that cell.", false)
				_assist(battle)
				tower.add_timed_buff({"attack": int(args[3]), "speed": int(args[4])}, float(args[5]))
				engine.towers_changed.emit()
			else:
				if int(args[1]) >= engine.enemies.size(): return _out("Creep index is out of range.", false)
				_assist(battle)
				engine.enemies[int(args[1])].add_positive_effect(int(args[2]), int(args[3]), float(args[4]))
		"tdspecial":
			if args.size() != 2 or not _ints(args.slice(0, 1), 1, 1, 4): return _usage(cmd)
			var card: CardDefinition = CardDatabase.get_card(StringName(args[1]))
			if not Specials.supports(card): return _out("Choose a supported TD Special ID.", false)
			var slots: Array[int] = []
			for index: int in engine.loadout.size():
				if engine.loadout[index].card_class == Constants.CardClass.SPECIAL: slots.append(index)
			var slot: int = int(args[0]) - 1
			if slot > slots.size(): return _out("Fill Special slots in order.", false)
			if engine.has_loadout_card(card) and (slot >= slots.size() or engine.loadout[slots[slot]] != card): return _out("That Special already occupies another slot.", false)
			_assist(battle)
			if slot < slots.size():
				var old: StringName = engine.loadout[slots[slot]].id
				engine.special_state.unlocked.erase(old)
				engine.special_state.cooldowns.erase(old)
				engine.loadout[slots[slot]] = card
			else: engine.loadout.append(card)
			engine.special_state.unlocked[card.id] = true
			battle._deck = engine.loadout.duplicate()
			battle._field.set_selected_card(null)
			battle._palette.setup(battle._deck)
			engine.specials_changed.emit()
		"tdready":
			if not args.is_empty(): return _usage(cmd)
			_assist(battle)
			for card: CardDefinition in engine.loadout:
				if card.card_class == Constants.CardClass.SPECIAL:
					engine.special_state.unlocked[card.id] = true
					engine.special_state.cooldowns[card.id] = 0.0
			engine.specials_changed.emit()
		"tdspeed", "tdstep":
			if args.size() != 1 or not args[0].is_valid_float(): return _usage(cmd)
			var value: float = float(args[0])
			if not is_finite(value) or value < 0 or value > (10.0 if cmd == "tdspeed" else 60.0): return _usage(cmd)
			_assist(battle)
			if cmd == "tdspeed":
				battle._selected_speed = value
				battle._speed_btn.text = "%.1fx" % value
				battle._apply_time_scale()
			else:
				while value > 0.000001 and not engine.game_over:
					var step: float = minf(value, 1.0 / 60.0)
					engine.update(step)
					value -= step
		"tdwin", "tdlose":
			if (cmd == "tdlose" and not args.is_empty()) or (cmd == "tdwin" and not args.is_empty() and not _ints(args, 1, 1, 3)): return _usage(cmd)
			if cmd == "tdwin" and engine.map_def.endless: return _out("Endless has no victory. Use /tdlose to test settlement.", false)
			_assist(battle)
			if cmd == "tdlose":
				engine.base_hp = 0
				engine.base_hp_changed.emit(0)
				engine._lose()
			else:
				var stars: int = int(args[0]) if not args.is_empty() else 3
				engine._leaks = 0 if stars == 3 else 1
				engine.base_hp = engine.map_def.base_hp if stars >= 2 else 1
				engine._win()
		_:
			return _out("Unknown command /%s. Type /help." % cmd, false)
	battle._refresh_labels()
	battle._field._refresh_preview()
	battle._field.queue_redraw()
	return _out("/%s applied. This attempt is assisted and grants no Campaign progress." % cmd)

static func _assist(battle: TDBattleController) -> void:
	if battle._run_session != null: battle._run_session.mark_developer()

static func _ints(args: PackedStringArray, count: int, low: int, high: int) -> bool:
	if args.size() != count: return false
	for value: String in args:
		if not value.is_valid_int() or int(value) < low or int(value) > high: return false
	return true

static func _usage(command: String) -> Array:
	for line: String in HELP:
		if line.strip_edges().begins_with("/" + command + " "): return _out("Usage: " + line.strip_edges(), false)
	return _out("Invalid arguments. Type /help.", false)

static func _out(message: String, ok: bool = true) -> Array:
	return [{"text": message, "level": "ok" if ok else "error"}]
