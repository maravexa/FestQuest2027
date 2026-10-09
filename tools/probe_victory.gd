## probe_victory — headless gate for the Icons TCG post-game screen (PostGameController).
##
## Run: `godot --headless tools/probe_victory.tscn` (a SCENE, not --script: autoloads must be live
## and Godot 4.7 cannot dispatch GDScript statics under --script — see docs/games/icons-tcg/verification.md).
##
## Covers the tabbed rework: the three tabs and their default, Q / E cycling, the unified
## SPIN ALL → CONTINUE action button, the faction-coloured rich subtitle, and the review tab's
## charts actually receiving a height once their tab is shown (they are BUILT hidden, where a
## Control has no width — the exact trap that made the multiplayer hand render as slivers).
##
## Every check prints PASS/FAIL and the run ends in RESULT: PASS/FAIL, so it fails loudly rather
## than "passing" by never reaching an assertion.
extends Node

const SIZES: Array[Vector2i] = [
	Vector2i(1920, 1080), Vector2i(1600, 900), Vector2i(1280, 720),
	Vector2i(2400, 1080), Vector2i(1080, 2400), Vector2i(960, 540),
]

var _failures: int = 0
var _checks: int = 0


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String, detail: String = "") -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("%s  %s%s" % ["PASS" if ok else "FAIL", label, ("  — " + detail) if detail != "" else ""])


## A realistic stats payload — the shape TCGMatchStats.to_dict() produces, including the two
## board timelines the review's line charts read.
func _fake_stats() -> Dictionary:
	var mine: Array = []
	var theirs: Array = []
	for turn: int in range(1, 13):
		mine.append({"turn": turn, "atk": 3 + turn * 2, "hp": 10 + turn * 4,
			"shield": turn, "count": mini(turn, 6), "face_hp": 100 - turn * 3})
		theirs.append({"turn": turn, "atk": 4 + turn, "hp": 12 + turn * 3,
			"shield": turn / 2, "count": mini(turn, 5), "face_hp": 100 - turn * 6})
	return {
		"player_damage_dealt": 184, "opponent_damage_dealt": 121,
		"player_creatures_spawned": 11, "opponent_creatures_spawned": 9,
		"player_specials_used": 4, "opponent_specials_used": 2,
		"total_turns": 12,
		"player_damage_by_element": {0: 60, 1: 48, 3: 41, 5: 35},
		"opponent_damage_by_element": {0: 70, 2: 51},
		"enemy_slain_by_rarity": {0: 4, 1: 2}, "enemy_slain_by_class": {0: 1, 1: 5},
		"ally_slain_by_rarity": {0: 3}, "ally_slain_by_class": {1: 3},
		"elements_inflicted": {1: 6, 3: 2}, "elements_taken": {2: 4},
		"ally_resurrected_by_class": {1: 1}, "enemy_resurrected_by_class": {},
		"player_healing": 22, "player_damage_resisted": 17,
		"gear_equipped_by_subclass": {"weapon": 3, "potion": 1},
		"dodges_self": 2, "dodges_enemy": 1, "stuns_self": 1, "stuns_enemy": 3,
		"steals_self": 1, "steals_enemy": 0,
		"player_board_timeline": mine, "opponent_board_timeline": theirs,
	}


func _run() -> void:
	var win: Window = get_window()
	for s: Vector2i in SIZES:
		win.size = s
		var pg: PostGameController = PostGameController.new()
		get_tree().root.add_child(pg)
		var cards: Array = CardDatabase.get_all_cards().slice(0, 8)
		pg.show_results("victory", 0, 1, 18, null, _fake_stats(), 120, true, 2, cards,
			{"status_text": "Tournament Progress: 3 / 6 matches won"}, 0)
		for i: int in range(8):
			await get_tree().process_frame
		await _probe_one(s, pg)
		pg.queue_free()
		await get_tree().process_frame

	check_fit_math()
	print("\n%d checks, %d failures" % [_checks, _failures])
	print("RESULT: %s" % ("PASS" if _failures == 0 else "FAIL"))
	get_tree().quit(1 if _failures > 0 else 0)


func _probe_one(s: Vector2i, pg: PostGameController) -> void:
	var tag: String = "%dx%d" % [s.x, s.y]
	print("\n--- window %s ---" % tag)

	# --- Tabs -----------------------------------------------------------------
	_check(pg.column_bodies.size() == 3, "%s three tabs built" % tag,
		"got %d" % pg.column_bodies.size())
	_check(pg.active_tab() == PostGameController.TAB_SPOILS,
		"%s Spoils of War is the default tab" % tag, "active=%d" % pg.active_tab())
	var visible_count: int = 0
	for body: VBoxContainer in pg.column_bodies:
		if body.visible:
			visible_count += 1
	_check(visible_count == 1, "%s exactly one tab body visible" % tag, "got %d" % visible_count)

	# Q / E cycle, wrapping.
	pg.set_active_tab(pg.active_tab() + 1)
	_check(pg.active_tab() == PostGameController.TAB_REWARDS, "%s E advances to Rewards" % tag)
	pg.set_active_tab(pg.active_tab() + 1)
	_check(pg.active_tab() == PostGameController.TAB_REVIEW, "%s E wraps to Review" % tag)
	pg.set_active_tab(pg.active_tab() - 1)
	_check(pg.active_tab() == PostGameController.TAB_REWARDS, "%s Q steps back" % tag)

	# --- Subtitle -------------------------------------------------------------
	_check(pg.subtitle_rich != null and pg.subtitle_rich.visible,
		"%s rich subtitle is the visible one" % tag)
	_check(not pg.subtitle_label.visible, "%s plain subtitle hidden" % tag)
	var sub: String = pg.subtitle_rich.text if pg.subtitle_rich != null else ""
	_check(sub.count("[color=#") >= 2, "%s subtitle colours both factions" % tag, sub)
	_check(not sub.contains("turns"), "%s subtitle no longer carries the turn count" % tag, sub)

	# --- Action button --------------------------------------------------------
	var btn: Button = pg._action_btn
	_check(btn != null, "%s action button exists" % tag)
	if btn != null:
		_check(btn.text == "SPIN ALL", "%s button offers SPIN ALL while spins remain" % tag, btn.text)
	_check(not pg._slot_machine._spin_button.visible,
		"%s machine's own spin button suppressed" % tag)

	# The machine must FILL its tab, not float in it. It is centred, so "filled" means it uses most
	# of the shorter axis — height binds on any ordinary window.
	var spoils_body: VBoxContainer = pg.column_bodies[PostGameController.TAB_SPOILS]
	var machine_h: float = pg._slot_machine.size.y
	var fill: float = machine_h / spoils_body.size.y if spoils_body.size.y > 0.0 else 0.0
	_check(fill >= 0.6, "%s slot machine fills its tab (>=60%% of the height)" % tag,
		"machine=%.0f body=%.0f fill=%.0f%%" % [machine_h, spoils_body.size.y, fill * 100.0])
	_check(machine_h <= spoils_body.size.y + 1.0, "%s slot machine not clipped by its tab" % tag,
		"machine=%.0f body=%.0f" % [machine_h, spoils_body.size.y])
	_check(pg._slot_machine.size.x <= spoils_body.size.x + 1.0,
		"%s slot machine within the tab's width" % tag,
		"machine=%.0f body=%.0f" % [pg._slot_machine.size.x, spoils_body.size.x])
	_check(pg._spoils_stage.size.x <= spoils_body.size.x + 1.0,
		"%s reels and reward flash fit within the tab" % tag,
		"stage=%.0f body=%.0f" % [pg._spoils_stage.size.x, spoils_body.size.x])

	# One complete spin is sufficient here; this probe repeats at six viewport sizes and the reward
	# contract separately covers multi-spin sequencing.
	pg._slot_machine._spins_remaining = 1
	pg._slot_machine._update_status()
	# Spend the spin; the same button must become the way out.
	pg._on_action_pressed()
	_check(pg.active_tab() == PostGameController.TAB_SPOILS,
		"%s pressing SPIN ALL jumps to the Spoils tab" % tag)
	var waited: int = 0
	while pg._slot_machine.is_spinning() and waited < 1200:
		await get_tree().process_frame
		waited += 1
	await get_tree().process_frame
	_check(not pg._slot_machine.has_spins_remaining(), "%s all spins spent" % tag)
	if btn != null:
		_check(btn.text == "CONTINUE", "%s button becomes CONTINUE once spent" % tag, btn.text)
		_check(not btn.disabled, "%s button re-enabled after spinning" % tag)

	# --- Review tab charts ----------------------------------------------------
	pg.set_active_tab(PostGameController.TAB_REVIEW)
	for i: int in range(6):
		await get_tree().process_frame
	_check(pg._review_charts.size() >= 5, "%s review built its charts" % tag,
		"%d charts" % pg._review_charts.size())
	var flat: int = 0
	var narrow: int = 0
	var oversized: int = 0
	var tallest: float = 0.0
	# The whole point of the cap: no chart may be taller than the body it is read in.
	var body_h: float = pg.column_bodies[PostGameController.TAB_REVIEW].size.y
	for entry: Dictionary in pg._review_charts:
		var node: Control = entry["node"]
		tallest = maxf(tallest, node.size.y)
		if node.size.y < 40.0:
			flat += 1
		if node.size.x < 40.0:
			narrow += 1
		if node.size.y > body_h:
			oversized += 1
	_check(flat == 0, "%s every chart has a real height once shown" % tag,
		"%d flat" % flat)
	_check(narrow == 0, "%s every chart has a real width once shown" % tag,
		"%d narrow" % narrow)
	_check(oversized == 0, "%s no chart taller than the view window" % tag,
		"%d oversized, tallest=%.0f body=%.0f" % [oversized, tallest, body_h])

	# --- 70 / 30 split --------------------------------------------------------
	var tables_w: float = pg._review_tables.size.x
	var visuals_w: float = pg._review_visuals.size.x
	var total_w: float = tables_w + visuals_w
	var table_share: float = tables_w / total_w if total_w > 0.0 else 0.0
	_check(absf(table_share - 0.7) < 0.06, "%s tables take ~70%% of the review" % tag,
		"tables=%.0f visuals=%.0f share=%.2f" % [tables_w, visuals_w, table_share])
	_check(pg._review_visuals.get_child_count() > 0, "%s visuals column populated" % tag)
	# Every registered chart must live in the visuals column, not among the tables.
	var misplaced: int = 0
	for entry: Dictionary in pg._review_charts:
		if pg._review_tables.is_ancestor_of(entry["node"] as Node):
			misplaced += 1
	_check(misplaced == 0, "%s no chart stranded in the tables column" % tag,
		"%d misplaced" % misplaced)

	# Every section must have been built, in the column it belongs to. COMBAT DETAIL / GEAR EQUIPPED
	# are the LAST ones _build_review appends, so finding them proves the whole chain ran rather
	# than aborting part-way through a table.
	var table_titles: Array[String] = _section_titles(pg._table_sections)
	var visual_titles: Array[String] = _section_titles(pg._review_visuals)
	for want: String in ["ELEMENTAL EFFECTS", "CREATURES SLAIN — BY CLASS",
			"CREATURES SLAIN — BY RARITY", "RAISED FROM THE GRAVE", "COMBAT DETAIL",
			"GEAR EQUIPPED"]:
		_check(table_titles.has(want), "%s tables column has '%s'" % [tag, want])
	for want: String in ["DAMAGE BY ELEMENT", "KILLS BY RARITY", "EFFECTS INFLICTED",
			"BOARD OVER TIME"]:
		_check(visual_titles.has(want), "%s visuals column has '%s'" % [tag, want])

	# Both review columns scroll, and neither viewport runs past its tab body.
	var review_body: VBoxContainer = pg.column_bodies[PostGameController.TAB_REVIEW]
	for pair: Array in [["tables", pg._review_tables], ["visuals", pg._review_visuals]]:
		var column: Control = pair[1]
		var scroll: ScrollContainer = column.get_parent() as ScrollContainer
		_check(scroll != null, "%s %s column scrolls" % [tag, pair[0]])
		if scroll != null:
			_check(scroll.size.y <= review_body.size.y + 1.0,
				"%s %s viewport inside its tab body" % [tag, pair[0]],
				"scroll=%.0f body=%.0f" % [scroll.size.y, review_body.size.y])


## The section-title labels directly under a review column.
static func _section_titles(column: Node) -> Array[String]:
	var titles: Array[String] = []
	if column == null:
		return titles
	for child: Node in column.get_children():
		if child is Label:
			titles.append((child as Label).text)
	return titles


## Direct check of the two-axis fit rule at budgets headless cannot produce by resizing a window.
static func check_fit_math() -> void:
	var nat_w: float = SlotMachineController.natural_width()
	var nat_h: float = SlotMachineController.natural_height()
	print("\nFITMATH natural_w=%.0f natural_h=%.0f" % [nat_w, nat_h])
	for budget: float in [900.0, 658.0, 420.0, 300.0, 220.0, 160.0]:
		var fit: float = minf(600.0 / nat_w, budget / nat_h)
		var scale: float = clampf(fit, 0.55, SlotMachineController.REEL_SCALE_FULL)
		var h: float = nat_h * scale
		print("FITMATH budget=%.0f -> scale=%.2f machineH=%.0f %s" % [
			budget, scale, h, "FITS" if h <= budget + 0.5 else "OVERFLOWS"])
