## LAN and replay presentation snapshots. These dictionaries cannot resume a live match.
## Preserve additive field defaults and the host-computed stats; decoding never applies gear bonuses.
extends RefCounted

static func encode(card: TCGCardInstance, inst_id: int) -> Dictionary:
	var elements: Dictionary = {}
	for element: Constants.ElementType in card.element_stacks:
		elements[int(element)] = int(card.element_stacks[element])
	# All FIVE slots including the consumable — from_net_view re-slots by subclass, so the potion
	# rides the same list. Its countdown travels separately as `potion_turns` since a card id
	# alone can't carry it.
	var gear_ids: Array = []
	for gear: Variant in [card.equipped_weapon, card.equipped_shield_gear, card.equipped_armor, card.equipped_amulet, card.equipped_consumable]:
		var gear_card: TCGCardInstance = gear as TCGCardInstance
		if gear_card != null and gear_card.definition != null:
			gear_ids.append(String(gear_card.definition.id))
	return {
		"inst": inst_id,
		"card_id": String(card.definition.id) if card.definition != null else "",
		"hp": card.current_hp,
		"max_hp": card.max_hp,
		"overheal": card.overheal,
		"living_type": int(card.get_effective_living_type()),
		"atk": card.get_effective_attack(),
		"shield": card.current_shield,
		"speed": card.get_effective_speed(),
		"stance": int(card.stance),
		"state": int(card.creature_state),
		"targetable_while_spawning": card.targetable_while_spawning,
		"can_act": card.can_attack(),
		"order_ready": preload("res://icons_tcg/scripts/effects/area_geometry.gd").can_take_order(card),
		"environment_protected": card.environment_protected,
		"can_surface": card.can_surface_to_attack(),
		# Status flags are presentation state as well as rules state. Viewers receive the already
		# reduced effective speed above, but CardSlot needs these fields to paint the same STUNNED /
		# FROZEN plate and CardPreviewController needs the attribution shown by the campaign UI.
		"stunned": card.is_stunned,
		"stun_turns": card.lost_turn_count,
		"stun_source": card.stun_source,
		"stun_source_kind": card.stun_source_kind,
		"frozen": card.is_frozen,
		"frozen_source": card.frozen_source,
		"frozen_source_kind": card.frozen_source_kind,
		"elements": elements,
		"gear": gear_ids,
		"potion_turns": card.consumable_turns_remaining,
		"feast_heal": card.feast_heal_amount,
		"feast_turns": card.feast_heal_turns,
		"feast_source": card.feast_heal_source,
		"damage_over_time": card.damage_over_time_effects.duplicate(true),
		"board_auras": card.board_aura_effects.duplicate(true),
	}

static func decode(view: Dictionary, owner_is_player_side: bool) -> TCGCardInstance:
	var card_id: StringName = StringName(String(view.get("card_id", "")))
	var card_def: CardDefinition = CardDatabase.get_card(card_id)
	if card_def == null:
		push_warning("TCGCardInstance.from_net_view: unknown card_id '%s'" % card_id)
		return null
	var inst: TCGCardInstance = TCGCardInstance.new()
	inst.definition = card_def
	inst.net_display = true
	inst.net_id = int(view.get("inst", 0))
	inst.current_hp = int(view.get("hp", 0))
	inst.max_hp = int(view.get("max_hp", inst.current_hp))
	inst.overheal = int(view.get("overheal", 0))
	inst.net_attack = int(view.get("atk", 0))
	inst.current_attack = inst.net_attack
	inst.current_shield = int(view.get("shield", 0))
	inst.net_shield = inst.current_shield
	inst.base_shield = inst.current_shield
	inst.net_speed = int(view.get("speed", 0))
	inst.current_speed = inst.net_speed
	inst.stance = view.get("stance", Constants.Stance.DEFENSE)
	inst.creature_state = view.get("state", Constants.CreatureState.AWAKE)
	# Older snapshots predate configurable spawn protection: Icons were protected and Minions were
	# targetable. Preserve that historical presentation when the additive field is absent.
	inst.targetable_while_spawning = bool(view.get("targetable_while_spawning",
		card_def.card_class == Constants.CardClass.MINION))
	inst.net_can_attack = bool(view.get("can_act", false))
	inst.net_order_ready = bool(view.get("order_ready", false))
	inst.environment_protected = bool(view.get("environment_protected", false))
	inst.net_can_surface = bool(view.get("can_surface", false))
	inst.net_spawn_cost = int(view.get("spawn_cost", -1))
	inst.is_stunned = bool(view.get("stunned", false))
	inst.lost_turn_count = int(view.get("stun_turns", 0))
	inst.stun_source = String(view.get("stun_source", ""))
	inst.stun_source_kind = String(view.get("stun_source_kind", ""))
	inst.is_frozen = bool(view.get("frozen", false))
	inst.frozen_source = String(view.get("frozen_source", ""))
	inst.frozen_source_kind = String(view.get("frozen_source_kind", ""))
	inst.owner_is_player = owner_is_player_side
	inst.controller_is_player = owner_is_player_side
	inst.current_living_type = int(view.get("living_type", card_def.living_type))
	inst._living_type_overridden = true
	var elements: Dictionary = view.get("elements", {})
	for key: Variant in elements:
		inst.element_stacks[int(key)] = int(elements[key])
	# Best-effort gear reconstruction for the slot icon — display only, no stat math applied
	# (the authoritative atk/shield/speed already include gear). Slot by subclass.
	for gear_id: Variant in view.get("gear", []):
		var gear_def: CardDefinition = CardDatabase.get_card(StringName(String(gear_id)))
		if gear_def == null:
			continue
		var gear_inst: TCGCardInstance = TCGCardInstance.new()
		gear_inst.definition = gear_def
		gear_inst.net_display = true
		match gear_def.subclass.to_lower():
			"weapon":
				inst.equipped_weapon = gear_inst
			"shield":
				inst.equipped_shield_gear = gear_inst
			"armor":
				inst.equipped_armor = gear_inst
			"amulet":
				inst.equipped_amulet = gear_inst
			"potion":
				inst.equipped_consumable = gear_inst
	# Rounds left on the potion, so the viewer's preview shows the same countdown badge the host
	# does. Display only: the viewer never runs the end phase, so this is never ticked locally —
	# each snapshot restamps it. Defaults to 0 for pre-potion_turns snapshots.
	inst.consumable_turns_remaining = int(view.get("potion_turns", 0))
	inst.feast_heal_amount = int(view.get("feast_heal", 0))
	inst.feast_heal_turns = int(view.get("feast_turns", 0))
	inst.feast_heal_source = String(view.get("feast_source", ""))
	inst.feast_heal_source_kind = EffectSource.SPECIAL if inst.feast_heal_source != "" else ""
	inst.damage_over_time_effects = _effect_rows(view.get("damage_over_time", []))
	inst.board_aura_effects = _effect_rows(view.get("board_auras", []))
	return inst

## Older replays lack these additive arrays; typed model arrays also reject untyped empty arrays.
static func _effect_rows(raw: Variant) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if raw is Array:
		for entry: Variant in raw:
			if entry is Dictionary:
				rows.append(entry.duplicate(true))
	return rows
