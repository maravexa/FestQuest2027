extends Node

## Regression guard for the SIMPLE board card's HP / SHIELD segment bars. Run headless:
##
##     godot --headless tools/verify_card_slot_bars.tscn
##
## The bug this exists for: CardSlot.update_display early-outs on a change signature, and that
## signature listed a creature's CURRENT hp/shield but not the DERIVED maxima the bars size their
## segment count from (get_effective_max_hp / get_effective_shield, which fold in auras,
## bonus_shield, spellweave and the stance ability). A modifier that raised the ceiling without
## moving the current value therefore left the bar showing a stale cell count — which read as "the
## count is wrong after a stance switch", since a stance flip moves current_shield and so was often
## what eventually corrected it.

var _fail: int = 0
var _checks: int = 0
var _slot: CardSlot = null
var _inst: TCGCardInstance = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	print("=== SIMPLE card bar verification ===")
	get_viewport().size = Vector2i(1920, 1080)

	# A creature whose defense ability moves its shield, so stance genuinely changes the ceiling.
	var def: CardDefinition = null
	for card: CardDefinition in CardDatabase.get_all_cards():
		if card.card_class == Constants.CardClass.MINION and card.defense_ability != null \
				and card.defense_ability.shield_modifier != 0:
			def = card
			break
	if def == null:
		print("  FAIL  no creature with a stance shield modifier to test against")
		get_tree().quit(1)
		return
	print("  using '%s' (defense shield_modifier %+d)" % [def.card_name, def.defense_ability.shield_modifier])

	_inst = TCGCardInstance.create_from_definition(def, true)

	# A flat +2 stance modifier applies to depleted and empty pools alike.
	var ratio_def: CardDefinition = CardDefinition.new()
	ratio_def.hp = 5
	ratio_def.defense = 5
	ratio_def.defense_ability = CardAbility.new()
	ratio_def.defense_ability.shield_modifier = 2
	var ratio_inst: TCGCardInstance = TCGCardInstance.create_from_definition(ratio_def, true)
	ratio_inst.switch_stance(Constants.Stance.ATTACK)
	ratio_inst.current_shield = 2
	ratio_inst.switch_stance(Constants.Stance.DEFENSE)
	_expect(ratio_inst.current_shield == 4 and ratio_inst.get_effective_shield() == 7,
		"stance adds two SHD (2/5 -> %d/7)" % ratio_inst.current_shield)
	ratio_inst.switch_stance(Constants.Stance.ATTACK)
	_expect(ratio_inst.current_shield == 2,
		"leaving DEF removes two SHD (%d/5)" % ratio_inst.current_shield)
	ratio_inst.current_shield = 0
	ratio_inst.switch_stance(Constants.Stance.DEFENSE)
	_expect(ratio_inst.current_shield == 2,
		"switching an empty SHD pool to DEFENSE instantly grants two SHD")
	ratio_inst.switch_stance(Constants.Stance.DEFENSE)
	_expect(ratio_inst.current_shield == 2, "selecting the current stance does not grant SHD again")
	ratio_inst.take_damage(1)
	ratio_inst.switch_stance(Constants.Stance.ATTACK)
	_expect(ratio_inst.current_shield == 0, "leaving damaged DEF floors SHD at zero")
	ratio_inst.switch_stance(Constants.Stance.DEFENSE)
	_expect(ratio_inst.current_shield == 2, "reentering DEF grants its modifier after damage")
	ratio_inst.switch_stance(Constants.Stance.ATTACK)
	ratio_inst.spellweave_active = true
	ratio_inst.switch_stance(Constants.Stance.DEFENSE)
	_expect(ratio_inst.current_shield == 4, "doubled stance ability grants four SHD")
	ratio_inst.switch_stance(Constants.Stance.ATTACK)
	_expect(ratio_inst.current_shield == 0, "leaving doubled DEF removes four SHD")
	ratio_inst.spellweave_active = false
	ratio_inst.overshield = 3
	ratio_inst.current_shield = 8
	ratio_inst.switch_stance(Constants.Stance.DEFENSE)
	_expect(ratio_inst.current_shield == 10 and ratio_inst.overshield == 3,
		"DEF adds its modifier without scaling overshield")
	ratio_inst.switch_stance(Constants.Stance.ATTACK)
	_expect(ratio_inst.current_shield == 8 and ratio_inst.overshield == 3,
		"leaving DEF preserves overshield")

	var host := Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(host)
	_slot = preload("res://icons_tcg/ui/card_slot.tscn").instantiate()
	_slot.custom_minimum_size = Vector2(150, 150)
	host.add_child(_slot)
	await get_tree().process_frame
	await get_tree().process_frame

	# SPAWNING is a distinct presentation state: a looping rainbow orbit, bounded by TCG quality.
	var particle_quality_before := MiniGameSettings.video_index(&"tcg", &"particle_quality")
	MiniGameSettings.set_video(&"tcg", &"particle_quality", 3)
	_inst.creature_state = Constants.CreatureState.SLEEPING
	await _repaint()
	_expect(_slot._spawn_orbit.visible and _slot._spawn_orbit.emitting
		and not _slot._spawn_orbit.one_shot
		and _slot._spawn_orbit.color_initial_ramp.colors.size() >= 6,
		"SPAWNING plate runs the rainbow orbit particle overlay")
	_inst.creature_state = Constants.CreatureState.AWAKE
	await _repaint()
	_expect(not _slot._spawn_orbit.visible and not _slot._spawn_orbit.emitting,
		"rainbow orbit retires when spawning ends")
	MiniGameSettings.set_video(&"tcg", &"particle_quality", particle_quality_before)

	# --- the bars track the live stats ---
	for stance: int in [Constants.Stance.ATTACK, Constants.Stance.DEFENSE, Constants.Stance.ATTACK]:
		_inst.switch_stance(stance)
		await _repaint()
		var label: String = "ATTACK" if stance == Constants.Stance.ATTACK else "DEFENSE"
		_expect(_shd()._total == StatSegmentBar.segment_count(
				_inst.current_shield, _inst.get_effective_shield()),
			"%s: shield cells (%d) match the live ceiling (%d)" % [label, _shd()._total, _inst.get_effective_shield()])
		_expect(_hp()._total == StatSegmentBar.segment_count(
				_inst.current_hp, _inst.get_effective_max_hp()),
			"%s: hp cells (%d) match effective max hp (%d)" % [label, _hp()._total, _inst.get_effective_max_hp()])
		_expect(_shd()._filled == _inst.current_shield,
			"%s: shield fill line follows the live shield (%d)" % [label, _shd()._filled])

	# --- the two bars share one cell width ---
	_expect(_hp()._scale_total == _shd()._scale_total and _hp()._scale_total >= _hp()._total,
		"hp and shield bars share a denominator (%d), so a cell is one width" % _hp()._scale_total)

	# --- THE REGRESSION: a ceiling raised without the current value moving ---
	_inst.switch_stance(Constants.Stance.DEFENSE)
	await _repaint()
	var before: int = _shd()._total
	_inst._cached_aura_bonuses["shield"] = 3  # what a neighbouring shield aura arriving does
	await _repaint()
	_expect(_shd()._total > before and _shd()._total == StatSegmentBar.segment_count(
			_inst.current_shield, _inst.get_effective_shield()),
		"an aura raising the shield ceiling regrows the bar (%d -> %d cells)" % [before, _shd()._total])
	_expect(_shd()._filled == _inst.current_shield,
		"the filled count still reads the live shield (%d)" % _shd()._filled)

	_inst._cached_aura_bonuses["shield"] = 0
	await _repaint()
	_expect(_shd()._total == before, "removing the aura shrinks it back")

	# --- SHIELD regeneration dashes, and STORM blocking them ---
	print("-- shield regen --")
	_inst.reset_shields()
	var full_shield: int = _inst.current_shield
	_inst.current_shield = 0
	# In a live match the manager caches this forecast during aura/upkeep reconciliation. This
	# isolated widget probe supplies the same engine projection explicitly.
	_inst.project_shield_upkeep(full_shield)
	await _repaint()
	_expect(_shd()._regen == full_shield,
		"an empty shield marks all %d cells as coming back" % full_shield)
	_expect(_inst.shield_after_regeneration(full_shield) == full_shield,
		"...which is exactly what upkeep will restore (%d)" % _inst.projected_upkeep_shield)

	# One storm pip blocks one point of recharge — the whole reason the dash exists.
	_inst.apply_element_stack(Constants.ElementType.STORM, 1)
	_inst.project_shield_upkeep(full_shield)
	await _repaint()
	_expect(_shd()._regen == maxi(full_shield - 1, 0),
		"1 storm pip blocks 1 cell (%d marked)" % _shd()._regen)
	_inst.apply_element_stack(Constants.ElementType.STORM, 2)
	_inst.project_shield_upkeep(full_shield)
	await _repaint()
	_expect(_shd()._regen == maxi(full_shield - 3, 0),
		"3 storm pips block 3 (%d marked of %d)" % [_shd()._regen, full_shield])

	_expect(_shd()._blocked == mini(3, full_shield), "Storm marks blocked cells separately from blue regen dashes")
	_expect(_shd().blocked_color == Constants.ELEMENT_COLORS[Constants.ElementType.STORM], "Storm blocked cells use yellow")

	# The engine's signed regeneration lands exactly where the bar promised.
	var promised: int = _shd()._regen
	_inst.regenerate_shields(full_shield)
	_expect(_inst.current_shield == promised,
		"upkeep restores exactly the marked cells (%d)" % _inst.current_shield)
	_expect(_inst.current_shield < full_shield,
		"...which is short of a full refill (%d < %d)" % [_inst.current_shield, full_shield])

	# Nonnegative recharge never removes held shield, even when Storm prevents all recovery.
	_inst.element_stacks[Constants.ElementType.STORM] = mini(3, full_shield)
	_inst.current_shield = full_shield
	_inst.regenerate_shields(full_shield)
	_inst.project_shield_upkeep(full_shield)
	_expect(_inst.current_shield == full_shield, "nonnegative recharge preserves held shield")
	await _repaint()
	_expect(_shd()._blocked == 0, "Storm never draws blocked dashes over filled shield cells")
	for _i: int in 4:
		_inst.decay_element_stacks()
	await _repaint()

	# --- HP regeneration dashes ---
	print("-- hp regen --")
	_inst.current_hp = maxi(_inst.max_hp - 3, 1)
	_inst.projected_upkeep_heal = 0
	await _repaint()
	_expect(_hp()._regen == 0, "a creature with no upkeep healing marks nothing")
	_inst.projected_upkeep_heal = 2
	await _repaint()
	var expected_hp_regen: int = mini(2, _hp()._total - _hp()._filled)
	_expect(_hp()._regen == expected_hp_regen,
		"a projected 2 HP heal marks the available %d cells (%d)" % [expected_hp_regen, _hp()._regen])
	# The mark is an annotation on EMPTY cells, so it can never exceed the hole it fills.
	_inst.projected_upkeep_heal = 99
	await _repaint()
	_expect(_hp()._regen == _hp()._total - _hp()._filled,
		"an oversized projection marks the hole and no more (%d)" % _hp()._regen)
	_inst.projected_upkeep_heal = 0

	# --- element pips sit ON the art, not off the slot's bottom edge ---
	print("-- pips --")
	_inst.apply_element_stack(Constants.ElementType.FIRE, 2)
	await _repaint()
	await get_tree().process_frame
	var art: Control = _slot._portrait_art_panel
	var pips: Control = _slot._pip_overlay
	_expect(pips.get_parent() == art, "the pip overlay is parented to the card art")
	_expect(_slot._pip_column.alignment == BoxContainer.ALIGNMENT_CENTER,
		"pips grow from the centre of the art rather than stacking up from an edge")
	var art_rect: Rect2 = art.get_global_rect()
	var pip_rect: Rect2 = pips.get_global_rect()
	_expect(art_rect.encloses(pip_rect) or art_rect.abs().intersects(pip_rect),
		"...and the pips land inside the art (%s in %s)" % [str(pip_rect), str(art_rect)])
	for _i: int in 3:
		_inst.decay_element_stacks()
	await _repaint()

	# --- damage preview splits shield-then-hp across the two bars ---
	_slot.set_damage_preview(2, 1)
	_expect(_shd()._preview == mini(2, _shd()._filled), "shield bar flashes the shield share of a hit")
	_expect(_hp()._preview == 1, "hp bar flashes the hp share of a hit")
	_slot.clear_damage_preview()
	_expect(_shd()._preview == 0 and _hp()._preview == 0, "clearing the preview stops both flashes")

	# --- equipped gear rows spend their expanded lower space on landscape card art ---
	print("-- gear preview art --")
	var gear_def: CardDefinition = null
	for candidate: CardDefinition in CardDatabase.get_all_cards():
		if candidate.card_class == Constants.CardClass.GEAR \
				and CardDatabase.get_active_card_texture(candidate.id) != null:
			gear_def = candidate
			break
	if gear_def == null:
		_expect(false, "an authored gear card with art exists for the preview test")
	else:
		var gear_slot: GearSlotDisplay = GearSlotDisplay.new()
		gear_slot.position = Vector2(300, 20)
		gear_slot.size = Vector2(220, 150)
		host.add_child(gear_slot)
		await get_tree().process_frame
		gear_slot.update_slot(TCGCardInstance.create_from_definition(gear_def, true), "Weapon", "")
		await get_tree().process_frame
		await get_tree().process_frame
		_expect(gear_slot._art_rect.visible and gear_slot._art_rect.texture != null,
			"equipped gear shows its card art beneath the label and modifiers")
		_expect(gear_slot._art_rect.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_CENTERED,
			"gear illustration fits without cropping or changing the slot width")

	print("---")
	if _fail == 0:
		print("RESULT: PASS (%d checks)" % _checks)
	else:
		print("RESULT: FAIL — %d of %d checks failed" % [_fail, _checks])
	get_tree().quit(1 if _fail > 0 else 0)


func _repaint() -> void:
	_slot.update_display(_inst)
	await get_tree().process_frame


func _hp() -> StatSegmentBar:
	return _slot._simple_hp_bar


func _shd() -> StatSegmentBar:
	return _slot._simple_shd_bar


func _expect(condition: bool, label: String) -> void:
	_checks += 1
	if condition:
		print("  ok    %s" % label)
	else:
		_fail += 1
		print("  FAIL  %s" % label)
