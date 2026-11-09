## verify_tutorial.gd — headless checks for the Icons TCG Tutorial (Icons 101).
##
## What it gates:
##   1. The TutorialLevels registry: five well-formed lessons, every trigger type known, every
##      card id (decks, poster faces, demo boards) resolving in CardDatabase, every lesson deck
##      loading from shared/data/decks/tutorial/.
##   2. The popup surface: a TutorialPopup builds for EVERY hint (markup + icon expansion), and
##      every TutorialDemoBoard step executes without error (arrows, floats, stat mutations).
##   3. The economy seam: a lesson pays a flat purse on a win, charges nothing on a loss, and — the
##      load-bearing one — records NO campaign win or loss either way, which is what keeps
##      "First Blood" and the faction-win achievements campaign achievements.
##   4. The live wiring, through the real battle scene: a tutorial match plays the trainer deck
##      UNSHUFFLED (opening hand = the deck's first seven cards), pins the trainer to 20 HP,
##      stands up the TutorialDirector, fires the match_start hint, HOLDS the AI on the action
##      gate while the popup is up, releases it on dismissal, and honours the Basic Gameplay
##      2-spawns-per-turn cap across the AI's first turn.
##
##   godot --headless tools/verify_tutorial.tscn
extends Node

class QueueDirector extends TutorialDirector:
	func _show_next_if_idle() -> void:
		pass

var _failures: int = 0
var _fixture_profile_id: String = ""

## Sections that must run to completion. A GDScript runtime error aborts the enclosing function
## silently, so without this a section that died half-way would report as a clean pass.
const REQUIRED_SECTIONS: Array[String] = ["registry", "popups + demos", "campaign board", "live match", "economy", "director", "popup containment"]
var _completed: Array[String] = []

## Trigger vocabulary TutorialDirector interprets — a typo'd `when.type` would otherwise just
## never fire, invisibly.
const KNOWN_TRIGGERS: Array[String] = [
	"match_start", "player_ready_attack", "enemy_board_empty", "enemy_spawn",
	"element_applied", "special_played", "stance_change", "parry", "stun",
	"momentum", "multi_attack",
	"gear_equipped", "splash", "dodge", "resisted", "heal",
]

## Gear slots the `gear_equipped` trigger's `gear` filter may name — the four permanent subclasses
## as authored, plus "potion" for the consumable slot.
const KNOWN_GEAR_SLOTS: Array[String] = ["weapon", "shield", "armor", "amulet", "potion"]

## Step vocabulary TutorialDemoBoard executes.
const KNOWN_STEPS: Array[String] = [
	"attack", "direct", "stance", "spawn", "equip", "cast", "end_turn", "round", "recycle",
	"caption", "highlight",
]

func _ready() -> void:
	# Currency mutations intentionally require a profile-backed persistence scope. Contract runners
	# use an empty user-data directory, so create and later remove a fixture instead of relying on
	# CurrencyMgr's no-profile fallback state.
	if not ProfileMgr.has_profile():
		ProfileMgr.create_profile("Tutorial verification",
			"res://shared/data/decks/s25_starter_decks/imperial_legion.tres")
		_fixture_profile_id = ProfileMgr.get_profile_id()
	await get_tree().process_frame
	_check_registry()
	await _check_popups_and_demos()
	await _check_campaign_board()
	await _check_live_match()
	await _check_economy()
	_check_director_contracts()
	await _check_popup_containment()
	for section: String in REQUIRED_SECTIONS:
		if section not in _completed:
			_failures += 1
			print("  FAIL section '%s' did not run to completion" % section)
	print("\n%d checks failed" % _failures)
	print("RESULT: %s" % ("FAIL" if _failures > 0 else "PASS"))
	if _fixture_profile_id != "":
		ProfileMgr.delete_profile(_fixture_profile_id)
	AudioMgr.request_quit(1 if _failures > 0 else 0)

func _ok(label: String, condition: bool, detail: String = "") -> void:
	if condition:
		print("  ok   %s" % label)
	else:
		_failures += 1
		print("  FAIL %s%s" % [label, ("  <- " + detail) if detail != "" else ""])

# ---------------------------------------------------------------------------
# 1. Registry
# ---------------------------------------------------------------------------

func _check_registry() -> void:
	print("\n-- registry --")
	_ok("five lessons", TutorialLevels.LEVELS.size() == 5, str(TutorialLevels.LEVELS.size()))
	var lesson_number: int = 0
	for level: Dictionary in TutorialLevels.LEVELS:
		lesson_number += 1
		var level_id: String = str(level.get("id", ""))
		_ok("%s: id matches its position" % level_id, level_id == "tutorial_%d" % lesson_number)
		_ok("%s: recognised by is_tutorial_tier" % level_id, TutorialLevels.is_tutorial_tier(level_id))
		for key: String in ["label", "title", "blurb", "deck_path", "guild", "profile_card_id", "ai_mode", "ai_max_spawns_per_turn", "hints"]:
			if not level.has(key):
				_ok("%s: field '%s' present" % [level_id, key], false)

		var deck: DeckDefinition = load(str(level.get("deck_path", ""))) as DeckDefinition
		_ok("%s: trainer deck loads" % level_id, deck != null, str(level.get("deck_path", "")))
		if deck != null:
			var missing: int = 0
			for cid: StringName in deck.card_ids:
				if CardDatabase.get_card(cid) == null:
					missing += 1
					_ok("%s: deck card '%s' exists" % [level_id, cid], false)
			_ok("%s: all %d deck cards resolve" % [level_id, deck.card_ids.size()], missing == 0)
		_ok("%s: poster face '%s' exists" % [level_id, level.get("profile_card_id", &"")],
			CardDatabase.get_card(level.get("profile_card_id", &"")) != null)

		var hints: Array = level.get("hints", [])
		_ok("%s: has hints" % level_id, not hints.is_empty())
		for hint: Dictionary in hints:
			var hint_id: String = str(hint.get("id", ""))
			_ok("%s: hint has title+body" % hint_id,
				str(hint.get("title", "")) != "" and str(hint.get("body", "")) != "")
			var when: Dictionary = hint.get("when", {})
			_ok("%s: trigger '%s' known" % [hint_id, when.get("type", "")],
				str(when.get("type", "")) in KNOWN_TRIGGERS)
			for cid: Variant in when.get("cards", []):
				_ok("%s: trigger card '%s' exists" % [hint_id, cid],
					CardDatabase.get_card(cid) != null)
			for slot_name: Variant in when.get("gear", []):
				_ok("%s: gear filter '%s' is a real slot" % [hint_id, slot_name],
					str(slot_name) in KNOWN_GEAR_SLOTS)
			# The load-bearing one: a hint whose trigger nothing in its own lesson can raise is a
			# hint the player never sees, and nothing else in the build would ever say so.
			if deck != null:
				var gap: String = _trigger_gap(when, deck)
				_ok("%s: this lesson's trainer deck can raise '%s'" % [hint_id, when.get("type", "")],
					gap == "", gap)
			var demo: Dictionary = TutorialLevels.demo_for_hint(hint)
			for side_key: String in ["enemy", "enemy_back", "ally", "ally_back"]:
				for entry: Dictionary in demo.get(side_key, []):
					_ok("%s: demo card '%s' exists" % [hint_id, entry.get("card", &"")],
						CardDatabase.get_card(entry.get("card", &"")) != null)
			if demo.has("face_profile"):
				_ok("%s: face profile '%s' exists" % [hint_id, demo["face_profile"]],
					CardDatabase.get_card(demo["face_profile"]) != null)
			_ok("%s: enemy_back needs the three-rank shape" % hint_id,
				demo.get("enemy_back", []).is_empty() or bool(demo.get("enemy_face", false)))
			var addresses: Array[String] = _valid_addresses(demo)
			for step: Dictionary in demo.get("steps", []):
				if str(step.get("do", "")) not in KNOWN_STEPS:
					_ok("%s: demo step '%s' known" % [hint_id, step.get("do", "")], false)
				if step.has("card"):
					_ok("%s: step spawn card '%s' exists" % [hint_id, step.get("card", &"")],
						CardDatabase.get_card(step.get("card", &"")) != null)
				# A step aimed at an address this scenario's shape does not have is silently
				# skipped at run time — the beat just does not happen.
				for key: String in ["at", "from", "to"]:
					if not step.has(key):
						continue
					var addr: String = str(step[key])
					if addr.is_empty():
						continue  # "clear every highlight"
					_ok("%s: step %s '%s' is a real slot" % [hint_id, key, addr],
						addr in addresses, "shape has %s" % str(addresses))
	_completed.append("registry")


## Every slot address a demo scenario can legally name, given its shape.
func _valid_addresses(demo: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for i: int in 5:
		out.append("e%d" % i)
		out.append("a%d" % i)
	if bool(demo.get("enemy_face", false)):
		out.append("eface")
		for i: int in 5:
			if i != TutorialDemoBoard.FACE_CELL:
				out.append("b%d" % i)
	if not demo.get("ally_back", []).is_empty():
		for i: int in 5:
			if i != TutorialDemoBoard.FACE_CELL:
				out.append("c%d" % i)
	return out


## "" when this lesson's own trainer deck contains something that can raise `when`'s trigger, else
## a sentence naming what is missing. Only the statically decidable triggers are judged — a
## board-state trigger (match_start, enemy_board_empty, momentum, …) always passes.
func _trigger_gap(when: Dictionary, deck: DeckDefinition) -> String:
	var kind: String = str(when.get("type", ""))
	match kind:
		"gear_equipped":
			var wanted: Array = when.get("gear", [])
			for cid: StringName in deck.card_ids:
				var def: CardDefinition = CardDatabase.get_card(cid)
				if def == null or def.card_class != Constants.CardClass.GEAR:
					continue
				var slot: String = "potion" if TCGCardInstance.is_consumable_gear(def) \
					else def.subclass.to_lower()
				if wanted.is_empty() or slot in wanted:
					return ""
			return "no %s gear in the trainer deck" % ("any" if wanted.is_empty() else str(wanted))
		"special_played":
			var cards: Array = when.get("cards", [])
			for cid: StringName in deck.card_ids:
				var def: CardDefinition = CardDatabase.get_card(cid)
				if def == null or def.card_class != Constants.CardClass.SPECIAL:
					continue
				if cards.is_empty() or cid in cards:
					return ""
			return "no matching SPECIAL in the trainer deck"
		"enemy_spawn":
			var cards2: Array = when.get("cards", [])
			if cards2.is_empty():
				return ""
			for cid: StringName in deck.card_ids:
				if cid in cards2:
					return ""
			return "trainer deck spawns none of %s" % str(cards2)
		"dodge":
			return "" if _deck_has(deck, func(inst: TCGCardInstance) -> bool:
				return inst.get_dodge_chance() > 0.0) else "nothing in the trainer deck dodges"
		"resisted":
			return "" if _deck_has(deck, func(inst: TCGCardInstance) -> bool:
				return inst.has_keyword(&"RESIST")) else "nothing in the trainer deck resists"
		"heal":
			return "" if _deck_has(deck, _heals) else "nothing in the trainer deck heals"
	return ""


func _deck_has(deck: DeckDefinition, predicate: Callable) -> bool:
	for cid: StringName in deck.card_ids:
		var def: CardDefinition = CardDatabase.get_card(cid)
		if def == null:
			continue
		if bool(predicate.call(TCGCardInstance.create_from_definition(def, false))):
			return true
	return false


## A card that can put HP back on something: any of its abilities carries the HEAL element (a heal
## mage's attack, a heal staff), or a SPECIAL whose ability text says it heals. The description
## lives on the ABILITY — CardDefinition has no `description` of its own.
func _heals(inst: TCGCardInstance) -> bool:
	var def: CardDefinition = inst.definition
	for ability: CardAbility in [def.attack_ability, def.defense_ability, def.passive_ability,
			def.gear_ability, def.special_ability]:
		if ability == null:
			continue
		if ability.element == Constants.ElementType.HEAL:
			return true
		if def.card_class == Constants.CardClass.SPECIAL and ability.description.to_lower().contains("heal"):
			return true
	return false

# ---------------------------------------------------------------------------
# 2. Popups + demo boards
# ---------------------------------------------------------------------------

## Builds a real TutorialPopup for every hint, and force-runs every authored demo step so a bad
## address, element or card id dies here instead of mid-lesson.
func _check_popups_and_demos() -> void:
	print("\n-- popups + demos --")
	var purse_before: int = CurrencyMgr.get_doubloons_raw()
	var campaign_before: int = StatsMgr.get_total_campaign_wins()
	for level: Dictionary in TutorialLevels.LEVELS:
		for hint: Dictionary in level.get("hints", []):
			var hint_id: String = str(hint.get("id", ""))
			var popup: TutorialPopup = TutorialPopup.new()
			add_child(popup)
			popup.setup(hint)
			await get_tree().process_frame
			var demo_config: Dictionary = TutorialLevels.demo_for_hint(hint)
			var demo: TutorialDemoBoard = popup._demo
			_ok("%s: popup built (demo %s)" % [hint_id, "yes" if not demo_config.is_empty() else "no"],
				demo_config.is_empty() == (demo == null))
			if demo != null:
				demo.set_process(false)
				# The three-rank shape's identity square is a REAL IdentitySquare, which assembles
				# its children in `_ready` — so its guild/picture/HP have to be applied AFTER it is
				# parented. Asserting the rendered HP bar catches the ordering slip that a bare
				# "did the popup build" check sleeps through: the errors land as push_error, the
				# widget silently keeps its defaults, and the demo still "passes".
				if bool(demo_config.get("enemy_face", false)):
					var face: IdentitySquare = demo._face
					_ok("%s: identity square built" % hint_id, face != null and face.is_inside_tree())
					if face != null:
						var want: int = int(demo_config.get("face_hp", 20))
						_ok("%s: identity square shows %d HP" % [hint_id, want],
							face._current_hp == want, "shows %d" % face._current_hp)
						_ok("%s: identity square carries a profile picture" % hint_id,
							not demo_config.has("face_profile") or face._profile_source != null)
				var frames: Array[Dictionary] = []
				var hits: Array[Dictionary] = []
				for step: Dictionary in demo_config.get("steps", []):
					var before_shield: int = (demo._cards["a2"] as TCGCardInstance).current_shield if hint_id == "t5_assassinate" and step.get("do") == "cast" else 0
					_ok("%s: manager accepts %s" % [hint_id, step.get("do", "")], demo._execute_step(step))
					if step.get("do") not in ["caption", "highlight"]:
						frames.append(_demo_snapshot(demo))
						hits.append_array(demo.simulation.events.duplicate(true))
					if hint_id == "t5_assassinate" and step.get("do") == "cast":
						var hit: Dictionary = demo.simulation.events[0].get("result", {})
						_ok("Assassinate demo bypasses a positive shield", before_shield > 0 and int(hit.get("shield_absorbed", -1)) == 0 and not demo._cards.has("a2"))
				_ok("%s: scenario completed without rejected gameplay" % hint_id, demo.simulation.errors.is_empty(), str(demo.simulation.errors))
				_check_demo_outcome(hint_id, demo, frames, hits)
				await get_tree().process_frame
			popup.dismiss()
			await get_tree().process_frame
	_ok("all popups and demo steps executed", true)
	_ok("private demo matches do not award currency or Campaign progress", CurrencyMgr.get_doubloons_raw() == purse_before and StatsMgr.get_total_campaign_wins() == campaign_before)
	_completed.append("popups + demos")

# ---------------------------------------------------------------------------
# 3. Campaign board — the Tutorial page exists, sits left of the landing page,
#    fields five lesson posters, and a pressed poster emits a tutorial tier
# ---------------------------------------------------------------------------

func _check_campaign_board() -> void:
	print("\n-- campaign board --")
	var board: CampaignMainController = load("res://icons_tcg/scenes/campaign_main.tscn").instantiate()
	add_child(board)
	# Campaign pages materialize on navigation; wait for the visible landing page
	# before exercising the same page change used by Q / the previous-page arrow.
	var ready_deadline := Time.get_ticks_msec() + 10000
	while not bool(board.get_meta("menu_ready", false)) and Time.get_ticks_msec() < ready_deadline:
		await get_tree().process_frame
	_ok("campaign landing page becomes ready", bool(board.get_meta("menu_ready", false)))

	_ok("tutorial page is the FIRST visible page",
		not board._visible_seasons.is_empty()
		and CampaignMainController._is_tutorial_page(board._visible_seasons[0]))
	_ok("board lands on the page AFTER the tutorial (Q reaches it)",
		board._active_page == 1, "active page %d" % board._active_page)

	board._change_season(0)
	var page_deadline := Time.get_ticks_msec() + 10000
	while board._season_sliding and Time.get_ticks_msec() < page_deadline:
		await get_tree().process_frame
	_ok("tutorial navigation materializes its page", board._active_page == 0 and not board._season_sliding)
	var tiers_box := board._live_boards.get(board._visible_seasons[0], null) as GridContainer
	var posters: Array = tiers_box.get_children() if tiers_box != null else []
	_ok("tutorial page fields five lesson posters", posters.size() == 5, str(posters.size()))

	var selected: Array = []
	board.tier_selected.connect(func(tier_id: String, mult: float, deck: DeckDefinition, pic: StringName, season: int) -> void:
		selected.append({"tier_id": tier_id, "mult": mult, "deck": deck, "pic": pic, "season": season}))
	if not posters.is_empty():
		(posters[0] as Button).pressed.emit()
	var got: Dictionary = selected[0] if not selected.is_empty() else {}
	_ok("pressing lesson 1 selects tutorial_1", str(got.get("tier_id", "")) == "tutorial_1")
	_ok("lesson 1 carries its fixed trainer deck", got.get("deck", null) != null)
	_ok("lesson 1 pays no doubloon multiplier", float(got.get("mult", -1.0)) == 0.0)
	_ok("lesson 1 reports Season 25", int(got.get("season", -1)) == Constants.Season.S25)

	board.queue_free()
	await get_tree().process_frame
	_completed.append("campaign board")

# ---------------------------------------------------------------------------
# 4. Live match — Basic Gameplay through the real battle scene
# ---------------------------------------------------------------------------

func _check_live_match() -> void:
	print("\n-- live match --")
	var level: Dictionary = TutorialLevels.get_level("tutorial_1")
	var trainer_deck: DeckDefinition = load(str(level["deck_path"]))
	var player_deck: DeckDefinition = load("res://shared/data/decks/s25_starter_decks/imperial_legion.tres")
	_ok("decks loaded", trainer_deck != null and player_deck != null)

	var battle: CardBattleController = load("res://icons_tcg/scenes/card_battle.tscn").instantiate()
	battle.opening_presentation_overrides = {"spin_duration": 0.0, "result_duration": 0.0, "flip_count": 0}
	add_child(battle)
	var personality: AIPersonality = AIPersonality.new()
	personality.mode = Constants.AIPersonalityMode.ALL_IN
	personality.difficulty_tier = 1
	battle.tutorial_level = level
	battle.setup_match(player_deck, trainer_deck, personality, [Constants.Season.S25])
	await get_tree().process_frame
	await get_tree().process_frame

	var mm: TCGMatchManager = battle.match_manager
	if mm == null:
		_ok("match manager came up", false)
		return
	mm.ai_action_delay = 0.0

	_ok("trainer pinned to tutorial HP",
		mm.board_state.opponent_hp == TutorialLevels.AI_HP
		and mm.board_state.opponent_max_hp == TutorialLevels.AI_HP,
		"hp %d/%d" % [mm.board_state.opponent_hp, mm.board_state.opponent_max_hp])
	_ok("scripted deck flag set", mm.scripted_opponent_deck)
	_ok("spawn cap carried", mm.ai_max_spawns_per_turn == 2, str(mm.ai_max_spawns_per_turn))

	var director: TutorialDirector = battle._tutorial
	_ok("director present", director != null)
	if director == null:
		return
	_ok("match_start hint popped", director.is_popup_open())
	_ok("action gate installed + held",
		mm.action_gate.is_valid() and bool(mm.action_gate.call()))

	# The gate froze the trainer before its first action, so its hand must still be exactly the
	# deck's first seven cards, in authored order — the whole point of the scripted deck.
	var authored: Array[StringName] = trainer_deck.card_ids
	var ai_hand: Array[TCGCardInstance] = mm.board_state.get_hand(false)
	var hand_in_order: bool = ai_hand.size() == Constants.TCG_OPENING_HAND_SIZE
	for i: int in ai_hand.size():
		if i >= authored.size() or ai_hand[i].definition.id != authored[i]:
			hand_in_order = false
	_ok("trainer's opening hand is the deck's first seven cards, in order", hand_in_order)
	var next_draw_ok: bool = not mm.board_state.opponent_deck.is_empty() \
		and mm.board_state.opponent_deck.back().definition.id == authored[ai_hand.size()]
	_ok("next trainer draw is the eighth authored card", next_draw_ok)

	# Dismiss every queued hint: the gate must release and the parked AI resume its turn.
	var guard: int = 0
	while director.is_popup_open() and guard < 10:
		guard += 1
		director.dismiss_current_popup()
		await get_tree().process_frame
	_ok("all opening hints dismissed", not director.is_popup_open())
	_ok("gate released", not bool(mm.action_gate.call()))

	# Run until the trainer has completed EXACTLY ONE turn, whichever side won the opening coin
	# flip: `is_player_turn and current_turn >= 2` is that moment in both orders — trainer-first
	# stops at game turn 2 (the player's first), player-first at game turn 3 (their second).
	# Any hint that pops en route is dismissed; the player's own turns are simply ended.
	guard = 0
	while guard < 900 and mm.match_state == TCGMatchManager.MatchState.IN_PROGRESS \
			and not (mm.is_player_turn and mm.current_turn >= 2):
		guard += 1
		if director.is_popup_open():
			director.dismiss_current_popup()
		elif mm.is_player_turn and mm.current_phase == Constants.TurnPhase.PLAY:
			mm.request_end_play_phase()
		await get_tree().process_frame
	var trainer_bodies: int = 0
	for creature: TCGCardInstance in mm.board_state.get_all_creatures(false):
		if creature.is_alive():
			trainer_bodies += 1
	_ok("trainer fielded creatures on its first turn", trainer_bodies >= 1, str(trainer_bodies))
	_ok("trainer honoured the 2-spawn cap on its first turn", trainer_bodies <= 2,
		"%d bodies after one trainer turn" % trainer_bodies)

	battle.queue_free()
	await get_tree().process_frame
	_completed.append("live match")


# ---------------------------------------------------------------------------
# 5. Economy — the purse, and the campaign counters a lesson must NOT touch
# ---------------------------------------------------------------------------

## Drives the real reward path (TCGMainController._award_match_doubloons) with a real finished
## match, because that function IS the rule: everything about a lesson's payout and about which
## counters it leaves alone is decided in its tutorial branch and nowhere else.
func _check_economy() -> void:
	print("\n-- economy --")
	var level: Dictionary = TutorialLevels.get_level("tutorial_1")
	var battle: CardBattleController = load("res://icons_tcg/scenes/card_battle.tscn").instantiate()
	battle.opening_presentation_overrides = {"spin_duration": 0.0, "result_duration": 0.0, "flip_count": 0}
	add_child(battle)
	battle.tutorial_level = level
	battle.setup_match(
		load("res://shared/data/decks/s25_starter_decks/imperial_legion.tres") as DeckDefinition,
		load(str(level["deck_path"])) as DeckDefinition,
		AIPersonality.new(), [Constants.Season.S25])
	await get_tree().process_frame
	var mm: TCGMatchManager = battle.match_manager
	if mm == null:
		_ok("economy: match manager came up", false)
		return

	var host: TCGMainController = load("res://icons_tcg/scenes/tcg_main.tscn").instantiate() as TCGMainController
	add_child(host)
	await get_tree().process_frame
	host._tutorial_level_id = "tutorial_1"

	# This section is the only one that WRITES: it runs the real reward path, which banks stats and
	# doubloons on the live profile. Snapshot both and put them back afterwards, so running the
	# gate on a dev machine never quietly credits the dev's own save.
	var stats_snapshot: Dictionary = StatsMgr.serialize()
	var purse_snapshot: int = CurrencyMgr.get_doubloons_raw()

	var wins_before: int = StatsMgr.get_total_campaign_wins()
	var losses_before: int = StatsMgr.get_total_campaign_losses()
	var purse_before: int = CurrencyMgr.get_doubloons_raw()

	mm.match_state = TCGMatchManager.MatchState.VICTORY
	var paid: int = host._award_match_doubloons("victory", mm)
	_ok("a cleared lesson pays the flat purse (%d)" % TutorialLevels.COMPLETION_DOUBLOONS,
		paid == TutorialLevels.COMPLETION_DOUBLOONS, "paid %d" % paid)
	var purse_delta: int = CurrencyMgr.get_doubloons_raw() - purse_before
	_ok("...and the doubloons actually land",
		purse_delta == TutorialLevels.COMPLETION_DOUBLOONS, "purse moved by %d" % purse_delta)
	_ok("...and the lesson is marked complete", StatsMgr.is_tutorial_completed("tutorial_1"))
	_ok("THE GUARD: a tutorial win records no campaign win (%d)" % wins_before,
		StatsMgr.get_total_campaign_wins() == wins_before,
		"went to %d" % StatsMgr.get_total_campaign_wins())
	# first_blood reads get_total_campaign_wins(), so the check above is what actually holds it
	# shut — this asserts the achievement itself, in case that condition is ever rewritten.
	# Stated as an EQUIVALENCE rather than as "still locked", so it holds on a fresh profile and on
	# a dev save with 200 campaign wins alike: First Blood must track campaign wins and nothing
	# else. Rewrite it to read match results — which a lesson DOES feed — and this fails.
	_ok("First Blood tracks campaign wins, which a lesson never moves",
		AchievementMgr._is_condition_met(&"first_blood") == (StatsMgr.get_total_campaign_wins() >= 1))

	mm.match_state = TCGMatchManager.MatchState.DEFEAT
	var purse_mid: int = CurrencyMgr.get_doubloons_raw()
	_ok("a lost lesson pays nothing", host._award_match_doubloons("defeat", mm) == 0)
	_ok("...and is charged no loss penalty", CurrencyMgr.get_doubloons_raw() == purse_mid)
	_ok("...and records no campaign loss", StatsMgr.get_total_campaign_losses() == losses_before)

	# The reels: a lesson never spins them. is_campaign_mode is false for a tutorial (so the
	# post-game gate would refuse anyway), and _show_post_game withholds the trainer's cards on
	# top of that — belt and braces, because either one alone is one refactor from silently
	# handing the player a card for reading a tooltip.
	_ok("a tutorial battle is not campaign mode", not battle.is_campaign_mode)

	StatsMgr.deserialize(stats_snapshot)
	CurrencyMgr.set_doubloons(purse_snapshot)
	_ok("the profile is left exactly as it was found",
		CurrencyMgr.get_doubloons_raw() == purse_snapshot
			and StatsMgr.get_total_campaign_wins() == wins_before)

	host.queue_free()
	battle.queue_free()
	await get_tree().process_frame
	_completed.append("economy")

## Numerical expectations are independent of the scenario action lists. Changing a named card's
## kit can invalidate a lesson even if all its inputs remain legal and the popup still renders.
func _demo_snapshot(demo: TutorialDemoBoard) -> Dictionary:
	var snapshot: Dictionary = {}
	for address: String in demo._cards:
		var card: TCGCardInstance = demo._cards[address]
		snapshot[address] = {"hp": card.current_hp, "max_hp": card.max_hp,
			"shield": card.current_shield, "damage": card.get_effective_attack(),
			"speed": card.get_effective_speed(), "frozen": card.is_frozen,
			"stacks": card.element_stacks.duplicate(), "actions": card.combat_turns_remaining}
	return snapshot

func _check_demo_outcome(id: String, demo: TutorialDemoBoard, frames: Array[Dictionary], hits: Array[Dictionary]) -> void:
	var cards: Dictionary = demo._cards
	var board: TCGBoardState = demo.simulation.manager.board_state
	var ok: bool = false
	match id:
		"t1_welcome":
			ok = cards["a1"].can_attack() and cards["a3"].can_attack() and demo.simulation.manager.active_spawn_points == 4
		"t1_attack":
			ok = cards["a1"].combat_turns_remaining == 0 and cards["a3"].combat_turns_remaining == 0 and not cards.has("e2")
		"t1_face":
			ok = board.opponent_hp == 0 and demo.simulation.manager.match_state == TCGMatchManager.MatchState.VICTORY
		"t1_stance":
			# The depleted guard gains its flat +2 DEFENSE bonus immediately; upkeep stays capped.
			ok = frames[0]["a2"].shield == 0 and frames[1]["a2"].shield == 2 and cards["a2"].current_shield == 2
		"t1_gear":
			ok = cards["a2"].equipped_armor != null and cards["a2"].equipped_amulet != null and cards["a2"].max_hp == 4
		"t1_potion":
			ok = frames[0]["a2"].hp == 3 and cards["a2"].current_hp == 5 and cards["a2"].max_hp == 4 and cards["a2"].equipped_consumable == null
		"t2_fire":
			ok = frames[0]["a2"].hp == 3 and frames[1]["a2"].hp == 3 and cards["a2"].current_hp == 5 and cards["a2"].heal_suppression_remaining == 0
		"t2_frost":
			ok = frames[0]["a2"].frozen and not cards["a2"].is_frozen
		"t2_storm":
			ok = cards["a2"].current_hp == 2 and cards["a2"].current_shield == 2
		"t2_resist":
			ok = int(hits[0].result.get("resisted", 0)) == 1 and int(hits[1].result.get("resisted", 0)) == 0
		"t2_heal":
			ok = cards["a3"].current_hp == 4 and cards["a3"].max_hp == 4 and cards["a1"].current_hp == 4 and cards["a1"].max_hp == 3
		"t3_poison":
			ok = cards["a2"].current_hp == 2 and cards["a2"].current_shield == 2
		"t3_burrow":
			ok = cards["e2"].stance == Constants.Stance.DEFENSE and not cards["e2"].can_attack() and cards["a2"].current_hp == 2
		"t3_herd":
			ok = cards["e2"].current_hp == 4 and cards["e2"].get_effective_speed() == 5 and cards["a2"].current_hp == 2
		"t3_speed":
			ok = cards["e2"].combat_turns_remaining == 0 and cards["a1"].current_hp == 2 and cards["a3"].current_hp == 2
		"t3_counter":
			ok = frames[0]["a2"].hp == 3 and frames[0]["a2"].stacks.get(Constants.ElementType.POISON, 0) == 1 and cards["a2"].current_hp == 2
		"t3_weapon":
			ok = cards["a2"].get_active_attack_type() == Constants.AttackType.RANGED and cards["a2"].element_stacks.get(Constants.ElementType.POISON, 0) == 0
		"t3_momentum":
			ok = not cards.has("a1") and not cards.has("a2")
		"t3_spacing":
			ok = not cards.has("a0") and cards["a2"].current_hp == 2
		"t4_specials":
			ok = board.get_all_creatures(false).size() == 1 and cards["e2"].current_hp == 1 and cards["a2"].get_effective_attack() == 4 and cards["a2"].get_effective_shield() == 1
		"t4_hex":
			ok = cards["a2"].get_effective_attack() == 5 and cards["a2"].element_stacks.get(Constants.ElementType.HEX, 0) == 1
		"t4_stun":
			ok = frames[0]["a2"].speed == 1 and cards["a2"].combat_turns_remaining == 0 and cards["e2"].current_hp == 1
		"t4_aura":
			ok = frames[0]["e1"].damage == 4 and not cards.has("b0") and cards["e1"]._cached_aura_bonuses.get("damage", 0) == 0
		"t5_sanguine":
			ok = cards["a2"].current_hp == 4 and cards["a2"].max_hp == 5 and cards["a2"].get_healing_ceiling() == 4 and cards["e2"].current_hp == 4
		"t5_undead":
			ok = int(hits[0].result.get("resisted", 0)) == 1 and not cards.has("e2")
		"t5_loot":
			ok = cards["e2"].equipped_weapon == null and cards["e2"].lost_turn_count == 1 and board.player_hand.size() == 2 and cards["a2"].combat_turns_remaining == 0
		"t5_shred":
			ok = cards["a2"].element_stacks.get(Constants.ElementType.SHRED, 0) == 1 and cards["a2"].get_effective_shield() == 1
		"t5_direct":
			ok = cards["a0"].current_hp == 4 and cards["c0"].current_shield == 2 and cards["c0"].element_stacks.get(Constants.ElementType.POISON, 0) == 1 and board.player_hp == 100
		"t5_assassinate":
			ok = not cards.has("a2") and int(hits[0].result.get("shield_absorbed", -1)) == 0
		"t5_blight":
			ok = demo.simulation.manager.active_spawn_points == 6 and cards["a1"].current_hp == 3 and cards["a3"].current_hp == 3
		"t5_necromancy":
			ok = cards["a0"].is_undead() and cards["a0"].controller_is_player and board.opponent_graveyard.size() == 1 and board.opponent_graveyard[0].definition.id == &"il_royal_guard"
		"t5_dodge":
			var dodges: int = 0
			for hit: Dictionary in hits:
				if hit.result.get("dodged", false):
					dodges += 1
			ok = dodges == 1 and hits.size() == 2 and cards["a1"].combat_turns_remaining == 0 and cards["a3"].combat_turns_remaining == 0
		_:
			_ok("scenario has an independent contract: " + id, false)
			return
	_ok(id + ": demonstrated outcome matches the lesson", ok, str(frames.back()))

func _check_director_contracts() -> void:
	var model = preload("res://icons_tcg/scripts/tutorial/tutorial_demo_match.gd").new()
	model.setup(TutorialLevels.demo_for_hint(TutorialLevels.get_level("tutorial_1")["hints"][1]))
	var host := CardBattleController.new()
	host.match_manager = model.manager
	var director := QueueDirector.new()
	add_child(director)
	director.setup(host, {"hints": [
		{"id": "first", "when": {"type": "momentum"}},
		{"id": "second", "when": {"type": "momentum"}},
		{"id": "ready", "when": {"type": "player_ready_attack"}},
		{"id": "enemy", "when": {"type": "enemy_spawn", "cards": [&"il_huntress"]}},
		{"id": "speed", "when": {"type": "multi_attack"}},
		{"id": "stun", "when": {"type": "stun"}},
		{"id": "fire", "when": {"type": "element_applied", "element": Constants.ElementType.FIRE}},
	]})
	var card: TCGCardInstance = model.cards["a1"]
	var victim: TCGCardInstance = model.cards["e2"]
	var chain: Array[Dictionary] = []
	model.manager.momentum_chain.emit(card, victim, {}, chain)
	model.manager.momentum_chain.emit(card, victim, {}, chain)
	_ok("director queues shared triggers once in authored order", director._queue.size() == 2 and director._queue[0].id == "first" and director._queue[1].id == "second" and director._gate_held())
	director._queue.clear()
	for creature: TCGCardInstance in model.manager.board_state.get_all_creatures(true):
		creature.apply_freeze()
	director._eval_player_turn_conditions()
	_ok("awake but frozen creatures do not trigger ready-to-attack advice", not director._fired.has("ready"))
	card.clear_freeze()
	director._eval_player_turn_conditions()
	_ok("legal available attacks do trigger readiness advice", director._fired.has("ready"))
	card.controller_is_player = false
	model.manager.creature_spawned.emit(card, Constants.BoardRow.FRONT, 0)
	_ok("spawn hints follow controller rather than original owner", director._fired.has("enemy"))
	model.manager.is_player_turn = false
	model.manager.attack_resolved.emit(card, victim, {"counterattack": true})
	model.manager.attack_resolved.emit(card, victim, {"counterattack": true})
	_ok("counterattacks do not pretend the AI spent two combat actions", not director._fired.has("speed"))
	model.manager.attack_resolved.emit(card, victim, {})
	_ok("one ordinary attack does not trigger multi-attack advice", not director._fired.has("speed"))
	model.manager.attack_resolved.emit(card, victim, {})
	_ok("two ordinary attacks trigger multi-attack advice", director._fired.has("speed"))
	var lullaby := TCGCardInstance.create_from_definition(CardDatabase.get_card(&"bc_special_lullaby"), false)
	model.manager.special_played.emit(lullaby, {})
	_ok("an ineffective Special does not fabricate a stun lesson event", not director._fired.has("stun"))
	victim.apply_stun()
	model.manager.creature_stunned.emit(victim)
	_ok("actual stun event triggers its lesson", director._fired.has("stun"))
	model.manager.element_stack_applied.emit(victim, Constants.ElementType.FIRE, 0)
	_ok("zero remaining pips do not claim an element was applied", not director._fired.has("fire"))
	model.manager.element_stack_applied.emit(victim, Constants.ElementType.FIRE, 1)
	_ok("positive applied pips trigger the lesson", director._fired.has("fire"))
	director._on_match_ended("defeat")
	_ok("match end clears the queue and releases the action gate", director._queue.is_empty() and not director._gate_held())
	director.free()
	_ok("director teardown releases its installed gate", not model.manager.action_gate.is_valid())
	host.free()
	model.close()
	_completed.append("director")

func _check_popup_containment() -> void:
	var old_size: Vector2i = get_viewport().size
	var old_scale: Vector2i = get_window().content_scale_size
	for viewport_size: Vector2i in [Vector2i(390, 844), Vector2i(1024, 600)]:
		get_viewport().size = viewport_size
		get_window().content_scale_size = viewport_size
		var popup := TutorialPopup.new()
		add_child(popup)
		popup.setup(TutorialLevels.get_level("tutorial_5")["hints"][1])
		popup._demo.set_process(false)
		await get_tree().process_frame
		await get_tree().process_frame
		var button: Button = null
		for node: Node in popup.find_children("*", "Button", true, false):
			if node.text == "CONTINUE":
				button = node
		_ok("%s keeps Continue inside the viewport" % viewport_size, button != null and button.global_position.y >= 0 and button.global_position.y + button.size.y <= viewport_size.y, "button=%s panel=%s viewport=%s" % [button.get_global_rect(), popup._panel.get_global_rect(), popup.get_viewport_rect()])
		_ok("%s bounds the popup width" % viewport_size, popup._panel.size.x <= viewport_size.x, str(popup._panel.size))
		_ok("%s scrolls long content without hiding the button" % viewport_size, popup._scroll != null and popup._scroll.size.y > 0)
		popup.dismiss()
		popup.dismiss()
		await get_tree().process_frame
	get_viewport().size = old_size
	get_window().content_scale_size = old_scale
	_completed.append("popup containment")
