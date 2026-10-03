extends Node
var failures: int = 0
func check(label: String, condition: bool) -> void:
	print("%s %s" % ["PASS" if condition else "FAIL", label])
	if not condition: failures += 1
func body(side: bool) -> TCGCardInstance:
	var d := CardDefinition.new()
	d.hp = 10
	d.attack = 2
	d.defense = 0
	var c := TCGCardInstance.create_from_definition(d, side)
	c.creature_state = Constants.CreatureState.AWAKE
	c.stance = Constants.Stance.ATTACK
	c.prepare_for_combat()
	return c
func _ready() -> void:
	await get_tree().process_frame
	var c := body(true)
	c.apply_element_stack(Constants.ElementType.SANGUINE, 3)
	check("Three pips lock three cells immediately without max HP loss", c.current_hp == 7 and c.max_hp == 10 and c.get_sanguine_blocked_hp() == 3)
	check("Healing and overheal cannot bypass locked cells", c.heal_up_to_max(9) == 0 and c.add_overheal(9) == 0 and c.current_hp == 7)
	EffectElements.resolve_element_ticks(c)
	check("Tick does not repeatedly drain HP", c.current_hp == 7 and c.max_hp == 10)
	c.decay_element_stacks()
	check("Decay unlocks one cell without restoring HP", c.current_hp == 7 and c.get_healing_ceiling() == 8 and c.get_sanguine_blocked_hp() == 2)
	check("Only unlocked missing HP can heal", c.heal_up_to_max(9) == 1 and c.current_hp == 8)
	c.take_true_damage(3)
	check("Damage below cap remains healable", c.current_hp == 5 and c.heal_up_to_max(9) == 3 and c.current_hp == 8)
	c.decay_element_stacks()
	c.decay_element_stacks()
	check("Final pip expires without auto-healing or max HP change", c.current_hp == 8 and c.max_hp == 10 and c.get_healable_missing_hp() == 2)
	check("Normal healing returns after expiry", c.heal_up_to_max(9) == 2)
	check("Overheal returns after expiry", c.add_overheal(2) == 2 and c.current_hp == 12)
	c.apply_element_stack(Constants.ElementType.SANGUINE, 3)
	check("Existing overheal cells can be locked without reducing maximum", c.current_hp == 9 and c.max_hp == 10 and c.overheal == 2)
	c.decay_element_stacks()
	check("Overheal lock also decays without healing", c.current_hp == 9 and c.get_healing_ceiling() == 10)
	var bar := StatSegmentBar.new()
	bar.fill_color = Constants.STAT_COLORS.hp
	bar.set_values(5, 10, 4, 3)
	check("HP bar reserves rightmost crimson dashes and caps regen", bar._filled == 5 and bar._blocked == 3 and bar._regen == 2 and bar.blocked_color == Constants.ELEMENT_COLORS[Constants.ElementType.SANGUINE])
	bar.set_values(5, 10, 0, 2)
	check("HP-bar decay leaves empty healable gap", bar._filled == 5 and bar._total == 10 and bar._blocked == 2 and bar._regen == 0)
	bar.free()
	var board := TCGBoardState.new()
	var hunter := body(true)
	hunter.definition.passive_ability = CardAbility.new()
	hunter.definition.passive_ability.keyword = &"BLOOD_IN_THE_WATER"
	hunter.definition.passive_ability.keyword_value = 1
	hunter.invalidate_printed_keywords()
	board.place_creature(hunter, Constants.BoardRow.FRONT, 0, true)
	var target := body(false)
	board.place_creature(target, Constants.BoardRow.FRONT, 0, false)
	var hook: CardDefinition = CardDatabase.get_card(&"s26_ra_special_boarding_hook")
	check("AI values AoE setting up ready Blood in the Water", AIPlayScorer.blood_in_water_setup_bonus(hook, board, true) > 0)
	target.current_shield = 10
	check("AI does not reward shield-only chip", AIPlayScorer.blood_in_water_setup_bonus(hook, board, true) == 0)
	target.current_shield = 0
	hunter.combat_turns_remaining = 0
	check("AI does not reward unavailable follow-up attacks", AIPlayScorer.blood_in_water_setup_bonus(hook, board, true) == 0)
	var a := CardAbility.new()
	a.keyword = &"LIFESTEAL"
	a.keyword_value = 1
	check("Lifesteal auto text stays concise", AbilityText.auto_description(a) == "+1 HP on hit")
	check("Redfang deck labels use crimson", GuildSelectController._deck_label_color(Constants.GuildFaction.REDFANG_ARMADA) == Color("#DC143C"))
	var saw: CardDefinition = CardDatabase.get_card(&"s26_ra_sea_saw")
	check("Sea Saw grants two actual attack points", saw.attack == 2)
	print("Sanguine/AI/UI failures: ", failures)
	if "--capture" in OS.get_cmdline_user_args():
		await capture_bars()
	get_tree().quit(1 if failures else 0)

func capture_bars() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var background := ColorRect.new()
	background.color = Color("#17191e")
	background.size = Vector2(1000, 500)
	layer.add_child(background)
	var rows: Array = [[7, 3, "3 Sanguine pips: 7 HP, 3 locked cells"], [5, 2, "After damage and decay: 5 HP, 3 healable empty cells, 2 locked"], [5, 0, "After all pips expire: HP stays at 5; all missing cells can heal"]]
	for i: int in range(rows.size()):
		var label := Label.new()
		label.text = rows[i][2]
		label.position = Vector2(30, 25 + 145 * i)
		label.add_theme_font_size_override("font_size", 22)
		layer.add_child(label)
		var bar := StatSegmentBar.new()
		bar.position = Vector2(30, 65 + 145 * i)
		bar.size = Vector2(900, 55)
		bar.fill_color = Constants.STAT_COLORS.hp
		bar.set_values(rows[i][0], 10, 0, rows[i][1])
		layer.add_child(bar)
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/tmp/ra-sanguine-bars.png")
