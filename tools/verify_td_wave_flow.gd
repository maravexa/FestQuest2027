## Overlapping wave rewards, finite tiers, generated Endless and independent unlock economies.
extends Node
const MapValidation = preload("res://icons_td/scripts/util/td_map_validation.gd")
var failures: int = 0

func check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1

func _ready() -> void:
	await get_tree().process_frame
	_tiers()
	_overlap()
	_unlocks()
	_endless()
	print("TD WAVES: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)

func icon() -> CardDefinition:
	for card: CardDefinition in CardDatabase.query([Constants.Season.S25], [], &""):
		if card.card_class == Constants.CardClass.ICON: return card
	return null

func fixture() -> TDEngine:
	var map := TDMapDef.new()
	map.cols = 12
	map.rows = 8
	map.start_essence = 5000
	for x: int in 12: map.path.append(Vector2i(x, 3))
	map.waves = [{"count": 2, "interval": 0.5, "reward": 7, "speed": 0.0}, {"count": 1, "interval": 0.5, "reward": 11, "speed": 0.0}]
	var engine := TDEngine.new()
	engine.setup(map, [icon()], 1729)
	engine.set_layout(Vector2(1200, 800))
	return engine

func _tiers() -> void:
	var expected: Array[int] = [30, 40, 50, 60]
	for index: int in 4:
		var map: TDMapDef = TDLevelLibrary.get_level(IconsTDSaveManager.CAMPAIGN_IDS[index])
		check("finite Campaign wave count %d" % expected[index], map.waves.size() == expected[index] and not map.endless and MapValidation.errors(map).is_empty())
	var endless: TDMapDef = TDLevelLibrary.get_level(IconsTDSaveManager.ENDLESS_ID)
	check("fifth map is valid Endless with stable ID", endless.endless and endless.waves.is_empty() and endless.display_name == "Endless Mode" and MapValidation.errors(endless).is_empty())

func _overlap() -> void:
	var engine := fixture()
	check("first wave has no rush bonus", engine.start_next_wave() and engine.essence == 5000)
	engine.update(1.0 / 60.0)
	check("cannot dispatch while creeps still spawning", engine.enemies.size() == 1 and not engine.can_start_wave() and not engine.start_next_wave())
	for step: int in 35: engine.update(1.0 / 60.0)
	var old_creeps: Array[TDEnemy] = engine.enemies.duplicate()
	check("all spawned enables dispatch despite survivors", old_creeps.size() == 2 and engine.can_start_wave() and engine.early_wave_bonus() == 4)
	check("dispatch grants reward and preserves survivors", engine.start_next_wave() and engine.essence == 5004 and engine.enemies == old_creeps)
	check("repeated dispatch cannot farm bonus", not engine.start_next_wave() and engine.essence == 5004)
	check("only an accepted overlapping dispatch increments the achievement metric", engine.get_run_summary().early_waves == 1)
	engine.update(1.0 / 60.0)
	check("next wave joins previous creeps", engine.enemies.size() == 3 and int(engine.enemies[-1].get_meta("spawn_wave")) == 1)
	engine.enemies[-1].inst.current_hp = 0
	engine._cleanup_enemies()
	engine._check_wave_completion()
	check("newer wave can clear first without winning", not engine.game_over and engine.essence == 5015 and engine.get_run_summary().cleared_waves == 1)
	engine._check_wave_completion()
	check("cleared wave pays exactly once", engine.essence == 5015)
	for enemy: TDEnemy in old_creeps: enemy.inst.current_hp = 0
	engine._cleanup_enemies()
	engine._check_wave_completion()
	check("final victory waits for all overlapping waves", engine.game_over and engine.won and engine.essence == 5022 and engine.get_run_summary().cleared_waves == 2)
	engine = fixture()
	engine._wave_director.wave_index = 9
	engine._spawn_one({"wave_index": 8, "speed": 0.0})
	var enemy: TDEnemy = engine.enemies[0]
	enemy.inst.current_hp = 0
	var before: int = engine.essence
	engine._on_enemy_killed(enemy)
	check("old creep keeps pre-transition kill bounty", engine.essence - before == engine._kill_essence(false, 8) and engine._kill_essence(false, 8) < engine._kill_essence(false, 9))

func _unlocks() -> void:
	var engine := fixture()
	var cards: Array[CardDefinition] = [icon()]
	for id: StringName in [&"il_special_bombard", &"mg_special_blizzard", &"mg_special_firestorm", &"mg_special_recall"]: cards.append(CardDatabase.get_card(id))
	engine.set_loadout(cards)
	check("both purchase types begin at 100", engine.next_tower_cost() == 100 and engine.next_special_cost() == 100)
	check("Special-first purchase cannot strand the player", not engine.try_unlock_special(cards[1]) and engine.essence == 5000 and not engine.get_special_info(cards[1]).unlocked)
	check("Icon purchase does not increase Special price", engine.try_place_tower(Vector2i(0, 0), cards[0]) and engine.essence == 4900 and engine.next_special_cost() == 100 and engine.next_tower_cost() == 150)
	check("first Special costs 100 without changing Icon price", engine.try_unlock_special(cards[1]) and engine.essence == 4800 and engine.next_tower_cost() == 150 and engine.next_special_cost() == 150)
	check("an unlocked Special is recorded even before any cast", engine.get_run_summary().specials_unlocked == 1 and engine.get_run_summary().distinct_specials_cast.is_empty())
	check("unlock locks the roster against replacement", not engine.set_loadout([cards[0]]))
	check("repeated or foreign unlock costs nothing", not engine.try_unlock_special(cards[1]) and not engine.try_unlock_special(cards[2].duplicate()) and engine.essence == 4800)
	for index: int in range(2, 5):
		var price: int = 50 + index * 50
		var before: int = engine.essence
		check("Special unlock step %d" % price, engine.try_unlock_special(cards[index]) and engine.essence == before - price and engine.next_tower_cost() == 150)
	engine = fixture()
	engine.set_loadout(cards)
	engine.try_place_tower(Vector2i(0, 0), cards[0])
	engine.essence = 99
	check("insufficient Essence does not partially unlock", not engine.try_unlock_special(cards[1]) and not engine.get_special_info(cards[1]).unlocked and engine.essence == 99)
	check("locked Special cannot cast", not engine.try_cast_special(cards[1], engine.cell_to_world(Vector2i(0, 3))))

func _endless() -> void:
	var map: TDMapDef = TDLevelLibrary.get_level(IconsTDSaveManager.ENDLESS_ID)
	var engine := TDEngine.new()
	engine.setup(map, [icon()], 1729)
	engine.set_layout(Vector2(1200, 800))
	for number: int in range(1, 102):
		if not engine.start_next_wave():
			check("Endless can dispatch wave %d" % number, false)
			break
		# Clear each generated queue in isolation; this tests termination, not campaign balance.
		engine._wave_director._spawn_index = engine._wave_director._spawn_queue.size()
		engine._check_wave_completion()
	check("Endless continues past 100 without a victory", not engine.game_over and engine.wave_index == 100 and engine.can_start_wave() and engine.get_run_summary().cleared_waves == 101)
	var far: Dictionary = TDLevelLibrary.generated_wave(10000)
	check("Endless pressure grows with bounded spawn count", far.hp_mult > TDLevelLibrary.generated_wave(100).hp_mult and far.groups[0].count <= 200 and far.groups[1].count <= 12 and far.interval >= 0.1)
	engine._spawn_one({"speed": 0.0})
	engine.base_hp = 1
	engine._leak(engine.enemies[0])
	check("Endless ends on base defeat", engine.game_over and not engine.won and engine.base_hp == 0)
