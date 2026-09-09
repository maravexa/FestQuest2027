## BattleResultsPresenter — the combat-result presentation layer of CardBattleController.
## Turns TCGMatchManager's combat / effect result signals into on-board feedback: combat-log lines,
## flash arrows (AttackArrowsOverlay) and floating damage / heal numbers (FloatingCombatText). It owns
## NO game state and makes NO gameplay decisions — every method is a signal handler that reads a
## result Dictionary the engine already computed and renders it. Telemetry / stats stay in
## TCGMatchManager; the shared formatting / refresh helpers (_cname / _celem / _refresh_all /
## _log_keyword_events / _spawn_dodge_text / _research_stat_*) stay on CardBattleController and are
## reached back through _bc. Connected in CardBattleController._connect_signals and built once in
## _ready (single-player / host path only — a viewer renders from snapshots and never connects these).
class_name BattleResultsPresenter
extends RefCounted

var _bc: CardBattleController

func _init(bc: CardBattleController) -> void:
	_bc = bc

## Seconds between the hops of a multi-part resolution (momentum chain, splash spatter, parry
## return). Scaled off the player's Animation Speed pick so the whole match obeys the one pacing
## knob: at the Fast default (0.5 s between moves) this is exactly the 0.3 s these waits were
## hardcoded to, Slow stretches it to 0.6 s, and Instant collapses it to a single frame.
func _step_delay() -> float:
	return CardBattleController.animation_delay() * 0.6

func on_attack_resolved(attacker: TCGCardInstance, target: TCGCardInstance, result: Dictionary) -> void:
	# Handle dodge
	if result.get("dodged", false):
		_bc._combat_log.add_event("DODGE: %s evaded %s's attack!" % [_bc._cref(target), _bc._cref(attacker)], "keywords", "dodge")
		_bc._log_keyword_events(result)
		if target != null:
			_bc._spawn_dodge_text(_bc._game_board.get_card_global_center(target))
		_bc._refresh_all()
		return
	# Handle immunity (UNDEAD/FIRE_IMMUNE) and ROTBORN poison transmutation (heals instead).
	if result.get("immune", false):
		_bc._log_keyword_events(result)
		var immune_heal: int = result.get("healed", 0)
		if immune_heal > 0 and target != null and _bc._floating_combat_text != null:
			_bc._floating_combat_text.spawn_text(
				_bc._game_board.get_card_global_center(target),
				"+%d" % immune_heal,
				Color("#44FF44"),
				1.0
			)
		_bc._refresh_all()
		return

	# CLEANSE result: attacker stripped negative tokens from a target (no damage/heal)
	var cleansed: int = result.get("cleansed", -1)
	if cleansed >= 0:
		var cleanse_name: String = _bc._cref(target) if target != null else "unknown"
		_bc._combat_log.add_event("CLEANSE: %s removes %d negative token(s) from %s" % [_bc._cref(attacker), cleansed, cleanse_name], "keywords", "cleanse")
		_bc._log_keyword_events(result)
		if _bc._attack_arrows_overlay != null and target != null:
			var c_attacker_pos: Vector2 = _bc._game_board.get_card_global_center(attacker)
			var c_target_pos: Vector2 = _bc._game_board.get_card_global_center(target)
			_bc._attack_arrows_overlay.add_flash_arrow(c_attacker_pos, c_target_pos, maxi(cleansed, 1), Constants.ElementType.HEAL)
		_bc._refresh_all()
		return

	# AMPLIFY (Tutelage) result: attacker permanently empowered a friendly creature (no damage/heal).
	# Show a green tracer, log the grants, and float a stat-coloured "+N" token per buffed stat.
	var research_buff: Array = result.get("research_buff", [])
	if not research_buff.is_empty():
		var rname: String = _bc._cref(target) if target != null else "unknown"
		var parts: PackedStringArray = []
		for g: Dictionary in research_buff:
			parts.append("+%d %s" % [int(g.get("amount", 0)), _bc._research_stat_label(String(g.get("stat", "")))])
		_bc._combat_log.add_event("AMPLIFY: %s empowers %s (%s)" % [_bc._cref(attacker), rname, ", ".join(parts)], "keywords", "research")
		_bc._log_keyword_events(result)
		if _bc._attack_arrows_overlay != null and target != null:
			var rs_from: Vector2 = _bc._game_board.get_card_global_center(attacker)
			var rs_to: Vector2 = _bc._game_board.get_card_global_center(target)
			_bc._attack_arrows_overlay.add_flash_arrow(rs_from, rs_to, 1, Constants.ElementType.HEAL)
		if _bc._floating_combat_text != null and target != null:
			var rs_center: Vector2 = _bc._game_board.get_card_global_center(target)
			var rs_i: int = 0
			for g: Dictionary in research_buff:
				# Spread multi-stat grants (e.g. Magic Scholar's +1 to all four) horizontally so the
				# tokens read side by side instead of stacking on one point.
				var rs_pos: Vector2 = rs_center + Vector2(float(rs_i) * 24.0 - float(research_buff.size() - 1) * 12.0, 0.0)
				_bc._floating_combat_text.spawn_text(rs_pos, "+%d" % int(g.get("amount", 0)), _bc._research_stat_color(String(g.get("stat", ""))), 1.0)
				rs_i += 1
		_bc._refresh_all()
		return

	# HEAL result: attacker healed a target — show heal message, green tracer, and green text
	var healed: int = result.get("healed", 0)
	if healed > 0:
		var heal_name: String = _bc._cref(target) if target != null else "unknown"
		_bc._combat_log.add_event("HEAL: %s heals %s for %d HP" % [_bc._cref(attacker), heal_name, healed], "keywords", "heal")
		_bc._log_keyword_events(result)
		if _bc._attack_arrows_overlay != null and target != null:
			var attacker_pos: Vector2 = _bc._game_board.get_card_global_center(attacker)
			var target_pos: Vector2 = _bc._game_board.get_card_global_center(target)
			_bc._attack_arrows_overlay.add_flash_arrow(attacker_pos, target_pos, healed, Constants.ElementType.HEAL)
		if _bc._floating_combat_text != null and target != null:
			_bc._floating_combat_text.spawn_text(
				_bc._game_board.get_card_global_center(target),
				"+%d" % healed,
				Color("#44FF44"),
				1.0
			)
		_bc._refresh_all()
		return

	var hp_lost: int = result.get("hp_lost", 0)
	var shield_abs: int = result.get("shield_absorbed", 0)
	var total_dmg: int = hp_lost + shield_abs
	# Chess-style move line: `<attacker> <sq> × <target> <sq> · N <element> damage`. The squares are
	# what tell two copies of the same card apart — see TCGNotation.
	var target_name: String = _bc._cref(target) if target != null else "opponent"
	var atk_element: Constants.ElementType = result.get("element", attacker.get_active_element())
	var msg: String = "%s %s %s %s %d %s damage" % [
		_bc._cref(attacker), TCGNotation.HIT, target_name, TCGNotation.SEP, total_dmg, _bc._celem(atk_element)]
	if shield_abs > 0:
		if hp_lost > 0:
			msg += " (%d blocked by shield, %d to HP)" % [shield_abs, hp_lost]
		else:
			msg += " (fully blocked by shield)"
	if result.get("killed", false):
		msg += " %s KILLED!" % TCGNotation.KILL
	_bc._combat_log.add_event(msg, "combat", "attack")

	# Log keyword events from the pipeline
	_bc._log_keyword_events(result)

	# Flash arrow from attacker to target
	if _bc._attack_arrows_overlay != null:
		var attacker_pos: Vector2 = _bc._game_board.get_card_global_center(attacker)
		if attacker_pos == Vector2.ZERO:
			attacker_pos = _bc._game_board.get_identity_global_center(attacker.owner_is_player)
		var target_pos: Vector2
		if target != null:
			# If the target was killed by this hit its slot position was captured before death.
			# Use it directly (same pattern as momentum chains) so the arrow points at the
			# square the creature occupied rather than defaulting to Vector2.ZERO.
			var pdp: Dictionary = result.get("pre_death_pos", {})
			if not pdp.is_empty():
				var is_front: bool = pdp["row"] == Constants.BoardRow.FRONT
				target_pos = _bc._game_board.get_slot_global_position(pdp["slot"], is_front, pdp["is_player"])
			else:
				target_pos = _bc._game_board.get_card_global_center(target)
		else:
			target_pos = _bc._game_board.get_identity_global_center(false)
		# The tracer number/width reflects the attack's full post-resist punch including
		# wasted overkill (matching the hover preview and the SPLASH tracer), so a small
		# number reads as resistance rather than the target merely being low on HP. MOMENTUM
		# is the exception: its overkill isn't wasted — it chains onward as its own hop
		# arrows (see on_momentum_chain) — so the primary stays capped to what landed here.
		var flash_damage: int = total_dmg
		if not (attacker.has_keyword(&"MOMENTUM") and result.get("overkill", 0) > 0):
			flash_damage = result.get("total_damage", total_dmg)
		# Specials stamp their element into the result (their card instance reports PHYSICAL from
		# get_active_element()); creature attacks carry no "element" key and fall back correctly.
		var element: Constants.ElementType = result.get("element", attacker.get_active_element())
		_bc._attack_arrows_overlay.add_flash_arrow(attacker_pos, target_pos, flash_damage, element, Vector2.ZERO, 1.0, _tracer_shape(attacker), _tracer_vfx_scale(attacker), _tracer_attack_type(attacker))

	# Floating damage numbers
	if _bc._floating_combat_text != null:
		var ft_target_pos: Vector2
		if target != null:
			var pdp: Dictionary = result.get("pre_death_pos", {})
			if not pdp.is_empty():
				var is_front: bool = pdp["row"] == Constants.BoardRow.FRONT
				ft_target_pos = _bc._game_board.get_slot_global_position(pdp["slot"], is_front, pdp["is_player"])
			else:
				ft_target_pos = _bc._game_board.get_card_global_center(target)
		else:
			ft_target_pos = _bc._game_board.get_identity_global_center(false)

		var ft_element: Constants.ElementType = result.get("element", attacker.get_active_element())

		if target == null:
			# Direct player damage — large white number
			if total_dmg > 0:
				_bc._floating_combat_text.spawn_text(
					ft_target_pos,
					str(total_dmg),
					Color.WHITE,
					1.5
				)
		else:
			# Creature damage — element colored, with optional shield absorbed
			if shield_abs > 0:
				_bc._floating_combat_text.spawn_text(
					ft_target_pos + Vector2(0, -10),
					"(%d)" % shield_abs,
					Color("#4488FF"),
					0.75
				)
			if hp_lost > 0:
				_bc._floating_combat_text.spawn_text(
					ft_target_pos,
					str(hp_lost),
					CombatTextPalette.floating_text_color(ft_element),
					1.0
				)

			# Resist text — whenever defensive resistances reduced the incoming damage,
			# float a separate "RESIST N" line in the attack's element color, above the
			# damage number so the two don't overlap.
			var resisted: int = result.get("resisted", 0)
			if resisted > 0:
				_bc._floating_combat_text.spawn_text(
					ft_target_pos + Vector2(0, -34),
					"RESIST %d" % resisted,
					CombatTextPalette.floating_text_color(ft_element),
					0.7
				)

	_bc._refresh_all()

func on_momentum_chain(attacker: TCGCardInstance, _killed_target: TCGCardInstance, killed_pos: Dictionary, chain_results: Array[Dictionary]) -> void:
	await _bc.get_tree().create_timer(_step_delay()).timeout
	# Resolve origin from the killed slot position — the card is already gone from the board
	# by the time this handler runs, so get_card_global_center would return zero.
	var chain_from: Vector2 = Vector2.ZERO
	if not killed_pos.is_empty():
		var is_front: bool = killed_pos["row"] == Constants.BoardRow.FRONT
		chain_from = _bc._game_board.get_slot_global_position(killed_pos["slot"], is_front, killed_pos["is_player"])
	if chain_from == Vector2.ZERO:
		chain_from = _bc._game_board.get_card_global_center(attacker)
	# Momentum inherits the element of the attack that triggered it.
	var attacker_element: Constants.ElementType = attacker.get_active_element()
	for cr: Dictionary in chain_results:
		var t: TCGCardInstance = cr.get("target")
		if t != null:
			_bc._combat_log.add_event("MOMENTUM: %s %s %s (%d)" % [
				_bc._cref(attacker), TCGNotation.ARROW, _bc._cref(t), int(cr.get("damage", 0))], "combat", "momentum")
		# Light-gray DODGE text when a chain hop is evaded instead of taking damage.
		if cr.get("type", "") == "dodged" and t != null:
			_bc._spawn_dodge_text(_bc._game_board.get_card_global_center(t))
		# Flash arrow for each chain hop using the attacker's element
		if _bc._attack_arrows_overlay != null:
			var hop_target_pos: Vector2
			if t != null:
				hop_target_pos = _bc._game_board.get_card_global_center(t)
			else:
				hop_target_pos = _bc._game_board.get_identity_global_center(false)
			var hop_damage: int = cr.get("damage", 0)
			_bc._attack_arrows_overlay.add_flash_arrow(chain_from, hop_target_pos, hop_damage, attacker_element, Vector2.ZERO, 1.0, _tracer_shape(attacker), _tracer_vfx_scale(attacker), _tracer_attack_type(attacker))
			# Each hop originates from the previous target
			if t != null:
				chain_from = hop_target_pos

			# Floating momentum numbers colored by the attacker's element
			if _bc._floating_combat_text != null and hop_damage > 0:
				_bc._floating_combat_text.spawn_text(
					hop_target_pos,
					str(hop_damage),
					CombatTextPalette.floating_text_color(attacker_element),
					1.0
				)
	_bc._refresh_all()

func on_splash_resolved(attacker: TCGCardInstance, primary_target: TCGCardInstance, splash_target: TCGCardInstance, result: Dictionary) -> void:
	# Capture positions NOW before await — primary_target and splash_target may be removed
	# from the board while we wait, causing get_card_global_center to return Vector2.ZERO.
	var from_pos: Vector2 = _bc._game_board.get_card_global_center(primary_target)
	var to_pos: Vector2 = _bc._game_board.get_card_global_center(splash_target)
	# Names + squares captured before the await too — the splash target may leave the board mid-wait.
	var splash_target_ref: String = _bc._cref(splash_target)
	var attacker_ref: String = _bc._cref(attacker)
	await _bc.get_tree().create_timer(_step_delay()).timeout
	if result.get("dodged", false):
		_bc._combat_log.add_event("SPLASH DODGE: %s evaded splash from %s!" % [splash_target_ref, attacker_ref], "keywords", "dodge")
		_bc._log_keyword_events(result)
		_bc._spawn_dodge_text(to_pos)
		_bc._refresh_all()
		return

	var shield_abs: int = result.get("shield_absorbed", 0)
	# Use the TRUE splash damage — the full intended value including any overkill
	# remainder — not just what the target had room to absorb. Otherwise a splash
	# onto a nearly-dead creature logged/drew a smaller number (e.g. 1 instead of
	# the real 5), and the tracer width shrank with the leftover damage.
	var total_dmg: int = result.get("total_damage", result.get("hp_lost", 0) + shield_abs)
	# HP-directed portion of the true damage (includes overkill beyond the shield).
	var hp_number: int = maxi(0, total_dmg - shield_abs)
	# Specials stamp their element into the splash result; creature splashes fall back to the
	# attacker's element. Computed here so both the log chip and the flash arrow share it.
	var splash_element: Constants.ElementType = result.get("element", attacker.get_active_element())
	_bc._combat_log.add_event("SPLASH: %s takes %d %s splash damage from %s!" % [
		splash_target_ref, total_dmg, _bc._celem(splash_element), attacker_ref], "combat", "splash")

	# Flash arrow from primary target to splash target (width = true damage value).
	if _bc._attack_arrows_overlay != null and primary_target != null and splash_target != null:
		_bc._attack_arrows_overlay.add_flash_arrow(from_pos, to_pos, total_dmg, splash_element, Vector2.ZERO, 1.0, _tracer_shape(attacker), _tracer_vfx_scale(attacker), _tracer_attack_type(attacker))

	# Floating damage numbers on splash target
	if _bc._floating_combat_text != null and splash_target != null:
		if shield_abs > 0:
			_bc._floating_combat_text.spawn_text(
				to_pos + Vector2(0, -10),
				"(%d)" % shield_abs,
				Color("#4488FF"),
				0.75
			)
		if hp_number > 0:
			_bc._floating_combat_text.spawn_text(
				to_pos,
				str(hp_number),
				CombatTextPalette.floating_text_color(splash_element),
				1.0
			)
	_bc._refresh_all()

func on_splash_heal_resolved(attacker: TCGCardInstance, primary_target: TCGCardInstance, splash_target: TCGCardInstance, healed: int) -> void:
	# Capture positions NOW before await — targets may be removed from the board while we wait.
	var from_pos: Vector2 = _bc._game_board.get_card_global_center(primary_target)
	var to_pos: Vector2 = _bc._game_board.get_card_global_center(splash_target)
	var splash_ref: String = _bc._cref(splash_target)
	var attacker_ref: String = _bc._cref(attacker)
	await _bc.get_tree().create_timer(_step_delay()).timeout
	if healed <= 0:
		_bc._refresh_all()
		return

	_bc._combat_log.add_event("SPLASH HEAL: %s heals %s for %d HP (splash)" % [attacker_ref, splash_ref, healed], "keywords", "heal")

	# Flash arrow from primary target to splash target (width = heal value)
	if _bc._attack_arrows_overlay != null and primary_target != null and splash_target != null:
		_bc._attack_arrows_overlay.add_flash_arrow(from_pos, to_pos, healed, Constants.ElementType.HEAL)

	# Floating heal number on splash target
	if _bc._floating_combat_text != null and splash_target != null:
		_bc._floating_combat_text.spawn_text(
			to_pos,
			"+%d" % healed,
			Color("#44FF44"),
			1.0
		)
	_bc._refresh_all()

func on_creature_killed(card: TCGCardInstance) -> void:
	# _cref resolves the square through the manager's death-position capture — the corpse is
	# already in the graveyard when this fires.
	_bc._combat_log.add_event("%s %s destroyed!" % [TCGNotation.KILL, _bc._cref(card)], "combat", "death")
	_bc._refresh_all()

func on_creature_stunned(card: TCGCardInstance) -> void:
	_bc._combat_log.add_event("%s stunned!" % _bc._cref(card), "combat", "stun")
	_bc._refresh_all()

## END-phase recovery — the wear-off half of the stun/freeze lines above, so the log answers
## "why can it act again?" as clearly as it answered "why can't it act?".
func on_creature_status_cleared(card: TCGCardInstance, stun_cleared: bool, freeze_cleared: bool) -> void:
	if stun_cleared:
		_bc._combat_log.add_event("%s recovers from the stun" % _bc._cref(card), "combat", "stun")
	if freeze_cleared:
		_bc._combat_log.add_event("%s thaws out" % _bc._cref(card), "elements", "freeze")
	_bc._refresh_all()

func on_creature_frozen(card: TCGCardInstance) -> void:
	_bc._combat_log.add_event("%s frozen by %s!" % [_bc._cref(card), _bc._celem(Constants.ElementType.FROST)], "elements", "freeze")
	_bc._refresh_all()

func on_element_applied(target: TCGCardInstance, element: Constants.ElementType, new_count: int) -> void:
	_bc._combat_log.add_event("%s: %s stacks now %d" % [_bc._cref(target), _bc._celem(element), new_count], "elements", "element")
	_bc._refresh_all()

func on_burn_tick(creature: TCGCardInstance, _stacks: int, result: Dictionary) -> void:
	var damage_dealt: int = result.get("hp_lost", 0)
	_bc._combat_log.add_event("%s burns for %d %s damage" % [_bc._cref(creature), damage_dealt, _bc._celem(Constants.ElementType.FIRE)], "elements", "burn")
	if _bc._floating_combat_text != null and damage_dealt > 0:
		var pos: Vector2 = _bc._game_board.get_card_global_center(creature)
		_bc._floating_combat_text.spawn_text(pos, str(damage_dealt), Color("#FF4400"), 0.9)
	_bc._refresh_all()

func on_poison_tick(creature: TCGCardInstance, _stacks: int, result: Dictionary) -> void:
	# ROTBORN transmutes the poison tick into healing — show a green heal number instead.
	var healed: int = result.get("healed", 0)
	if healed > 0:
		_bc._combat_log.add_event("%s absorbs %s and heals %d HP" % [_bc._cref(creature), _bc._celem(Constants.ElementType.POISON), healed], "elements", "poison")
		if _bc._floating_combat_text != null:
			var heal_pos: Vector2 = _bc._game_board.get_card_global_center(creature)
			_bc._floating_combat_text.spawn_text(heal_pos, "+%d" % healed, Color("#44FF44"), 0.9)
		_bc._refresh_all()
		return
	var damage_dealt: int = result.get("hp_lost", 0)
	_bc._combat_log.add_event("%s takes %d %s true damage" % [_bc._cref(creature), damage_dealt, _bc._celem(Constants.ElementType.POISON)], "elements", "poison")
	if _bc._floating_combat_text != null and damage_dealt > 0:
		var pos: Vector2 = _bc._game_board.get_card_global_center(creature)
		_bc._floating_combat_text.spawn_text(pos, str(damage_dealt), Color("#000000"), 0.9)
	_bc._refresh_all()

func on_storm_tick(creature: TCGCardInstance, _stacks: int, result: Dictionary) -> void:
	var damage_dealt: int = result.get("hp_lost", 0) + result.get("shield_absorbed", 0)
	# Storm always goes through the shield now (the true-damage coin flip is gone), so the line names
	# the pool it actually hit rather than reporting a branch that no longer exists.
	var kind: String = "shield damage" if result.get("shield_absorbed", 0) > 0 else "damage"
	_bc._combat_log.add_event("%s shocked for %d %s %s" % [_bc._cref(creature), damage_dealt, _bc._celem(Constants.ElementType.STORM), kind], "elements", "shock")
	if _bc._floating_combat_text != null and damage_dealt > 0:
		var pos: Vector2 = _bc._game_board.get_card_global_center(creature)
		_bc._floating_combat_text.spawn_text(pos, str(damage_dealt), Color("#FFDD00"), 0.9)
	_bc._refresh_all()

func on_sanguine_drain(creature: TCGCardInstance, drained: int) -> void:
	_bc._combat_log.add_event("%s %s-drained %d max HP" % [_bc._cref(creature), _bc._celem(Constants.ElementType.SANGUINE), drained], "elements", "drain")
	if _bc._floating_combat_text != null and drained > 0:
		var pos: Vector2 = _bc._game_board.get_card_global_center(creature)
		_bc._floating_combat_text.spawn_text(pos, str(drained), Color("#CC0022"), 0.9)

func on_shield_reset(_card: TCGCardInstance, _shield_value: int) -> void:
	pass  # Bulk refresh handles this

func on_deckout(is_player: bool, damage: int) -> void:
	var who: String = "You" if is_player else "Opponent"
	_bc._combat_log.add_event("%s take %d deckout damage!" % [who, damage], "error", "deckout")
	if _bc._floating_combat_text != null:
		var pos: Vector2 = _bc._game_board.get_identity_global_center(is_player)
		_bc._floating_combat_text.spawn_text(pos, str(damage), Color.WHITE, 1.5)
	_bc._refresh_all()

## SP_DRAIN — the enemy's Spore Blight carriers shrank this side's spawn-point refresh. Logged at the
## top of the turn, before the "Spawn points: N" line, so the smaller number is already explained by
## the time the player reads it.
func on_despawn_applied(is_player: bool, amount: int, remaining: int) -> void:
	var who: String = "You" if is_player else "Opponent"
	_bc._combat_log.add_event("SP_DRAIN: %s lose %d spawn point%s this turn (%d left)" % [
		who, amount, "" if amount == 1 else "s", remaining], "keywords", "despawn")

func on_direct_damage_dealt(attacker: TCGCardInstance, target_is_player: bool, damage: int, element: Constants.ElementType) -> void:
	# Flash arrow from attacker to target player
	if _bc._attack_arrows_overlay != null:
		var attacker_pos: Vector2 = _bc._game_board.get_card_global_center(attacker)
		var target_pos: Vector2 = _bc._game_board.get_identity_global_center(target_is_player)
		if attacker_pos != Vector2.ZERO:
			_bc._attack_arrows_overlay.add_flash_arrow(attacker_pos, target_pos, damage, element, Vector2.ZERO, 1.0, _tracer_shape(attacker), _tracer_vfx_scale(attacker), _tracer_attack_type(attacker))

	# Floating damage number at target player
	if _bc._floating_combat_text != null and damage > 0:
		var pos: Vector2 = _bc._game_board.get_identity_global_center(target_is_player)
		_bc._floating_combat_text.spawn_text(pos, str(damage), Color.WHITE, 1.5)

	var face: String = TCGNotation.face_of(target_is_player)
	var who: String = "Opponent" if target_is_player else "You"
	_bc._combat_log.add_event("%s %s %s (%s) %s %d %s direct damage" % [
		_bc._cref(attacker), TCGNotation.HIT, face, who, TCGNotation.SEP, damage, _bc._celem(element)], "combat", "attack")
	_bc._refresh_all()

## The 2D tracer shape for a creature's current attack — the raw authored projectile_shape from its
## active ability. AUTO (the default on every existing card) renders as the classic arrow, so the
## look is unchanged unless a card explicitly picks BALL/CONE/etc. Cosmetic only.
func _tracer_shape(attacker: TCGCardInstance) -> int:
	if attacker == null:
		return ProjectileShape.Kind.BOLT
	return AbilityFx.shape_2d_for_ability(attacker.get_active_ability())

## The damage type driving a creature's tracer silhouette (MELEE bar / RANGED darts / SPELL wave).
## A SPECIAL card carries its type on `special_ability` — NOT `attack_ability` — so reading it through
## get_active_attack_type() would fall back to MELEE and draw every spell as a bar; specials with no
## ability at all read as SPELL. -1 (no attacker) leaves the classic arrow. Cosmetic only.
func _tracer_attack_type(attacker: TCGCardInstance) -> int:
	if attacker == null:
		return -1
	if attacker.definition != null and attacker.definition.card_class == Constants.CardClass.SPECIAL:
		var special: CardAbility = attacker.definition.get_special_ability()
		return int(special.attack_type) if special != null else int(Constants.AttackType.SPELL)
	return int(attacker.get_active_attack_type())

## The authored VFX size multiplier for a creature's current attack, sizing its 2D palette particles.
## Defaults to 1.0 when there's no active ability. Cosmetic only.
func _tracer_vfx_scale(attacker: TCGCardInstance) -> float:
	if attacker == null:
		return 1.0
	var ability: CardAbility = attacker.get_active_ability()
	return ability.vfx_scale if ability != null else 1.0

func on_creature_state_changed(card: TCGCardInstance, new_state: Constants.CreatureState) -> void:
	var state_names: Array[String] = ["Sleeping", "Awakening", "Active"]
	var state_label: String = state_names[new_state] if new_state < state_names.size() else "?"
	_bc._combat_log.add_event("%s is now %s" % [_bc._cref(card), state_label], "normal", "state")

## An engine-driven stance flip — currently the AI surfacing a UNTARGETABLE creature to attack or
## diving it back under. The board is repainted so the BURROWED overlay and the card's
## attack/defense orientation follow the flip immediately instead of waiting for the next
## attack result.
func on_creature_stance_changed(card: TCGCardInstance, new_stance: Constants.Stance) -> void:
	var name_text: String = _bc._cref(card)
	var hides: bool = card.has_intrinsic_keyword(&"UNTARGETABLE")
	var text: String = ""
	if new_stance == Constants.Stance.ATTACK:
		text = "%s broke cover to attack" % name_text if hides else "%s switched to ATTACK stance" % name_text
	else:
		text = "%s went untargetable" % name_text if hides else "%s switched to DEFENSE stance" % name_text
	_bc._combat_log.add_event(text, "combat", "stance")
	_bc._refresh_all()

func on_parry_resolved(defender: TCGCardInstance, attacker: TCGCardInstance, damage: int, element: Constants.ElementType) -> void:
	_fire_delayed_tracer(defender, attacker, damage, element, _step_delay())

## Fires a reverse parry arrow tracer after a delay, offset perpendicular to the attack arrow
## so it runs parallel without overlapping.
func _fire_delayed_tracer(from_creature: TCGCardInstance, to_creature: TCGCardInstance, damage: int, element: Constants.ElementType, delay: float) -> void:
	await _bc.get_tree().create_timer(delay).timeout
	if _bc._attack_arrows_overlay == null:
		return
	var from_pos: Vector2 = _bc._game_board.get_card_global_center(from_creature)
	var to_pos: Vector2 = _bc._game_board.get_card_global_center(to_creature)
	if from_pos != Vector2.ZERO and to_pos != Vector2.ZERO:
		# The parry arrow travels defender→attacker (opposite of the original attack).
		# Offset perpendicular to the arrow direction so both arrows run side by side.
		var direction: Vector2 = (to_pos - from_pos).normalized()
		var perpendicular: Vector2 = Vector2(-direction.y, direction.x)
		var offset: Vector2 = perpendicular * 20.0
		_bc._attack_arrows_overlay.add_flash_arrow(from_pos, to_pos, damage, element, offset, 1.0, _tracer_shape(from_creature), _tracer_vfx_scale(from_creature), _tracer_attack_type(from_creature))

# ---------------------------------------------------------------------------
# Coverage additions (0.5.6) — the events the combat-log audit found missing:
# hand refills, upkeep-keyword payouts, OVERHEAL_PER_UNSPENT_TURN, the turn-clock timeout, and
# the four kill/death-trigger signals nothing ever rendered.
# ---------------------------------------------------------------------------

## The DRAW-phase hand refill. One line per turn, so the deck's drain is visible in the log.
func on_cards_drawn(is_player: bool, count: int, deck_remaining: int) -> void:
	var who: String = "You draw" if is_player else "Opponent draws"
	_bc._combat_log.add_event("%s %d card%s (deck: %d)" % [
		who, count, "" if count == 1 else "s", deck_remaining], "normal", "draw")

## One upkeep-keyword payout (MAX_HEAL / REGENERATE / REGENERATE / REGENERATE_ADJACENT / OVERHEAL_PER_TURN / MENDING).
## These were the one per-turn HP source the log could not explain before.
func on_upkeep_resolved(creature: TCGCardInstance, keyword: StringName, healed: int, damaged: int, overheal: int) -> void:
	var parts: PackedStringArray = []
	if healed > 0:
		parts.append("+%d HP" % healed)
	if damaged > 0:
		parts.append("takes %d damage (undead)" % damaged)
	if overheal > 0:
		parts.append("+%d overheal" % overheal)
	if parts.is_empty():
		return
	_bc._combat_log.add_event("%s: %s %s" % [String(keyword), _bc._cref(creature), ", ".join(parts)],
		"upkeep", "upkeep")
	if _bc._floating_combat_text != null:
		var pos: Vector2 = _bc._game_board.get_card_global_center(creature)
		if pos != Vector2.ZERO:
			if healed + overheal > 0:
				_bc._floating_combat_text.spawn_text(pos, "+%d" % (healed + overheal), Color("#44FF44"), 0.9)
			elif damaged > 0:
				_bc._floating_combat_text.spawn_text(pos, str(damaged), Color("#000000"), 0.9)
	_bc._refresh_all()

## OVERHEAL_PER_UNSPENT_TURN banked unspent combat sub-turns as overheal at the end of the turn.
func on_take_root_banked(creature: TCGCardInstance, amount: int) -> void:
	_bc._combat_log.add_event("OVERHEAL_PER_UNSPENT_TURN: %s banks +%d overheal from unspent turns" % [
		_bc._cref(creature), amount], "upkeep", "upkeep")
	_bc._refresh_all()

## The LAN turn clock ran out — explains the burst of automatic face attacks that can follow.
func on_turn_time_expired(is_player: bool) -> void:
	var who: String = "Your" if is_player else "Opponent's"
	_bc._combat_log.add_event("%s turn clock ran out — turn is force-ended" % who, "warning", "clock")

## BLOODLUST: +1 permanent attack on a kill.
func on_bloodlust_triggered(creature: TCGCardInstance) -> void:
	_bc._combat_log.add_event("BLOODLUST: %s gains +1 ATK from the kill" % _bc._cref(creature),
		"keywords", "keyword")
	_bc._refresh_all()

## OVERSHIELD_ON_DEATH: +1 bone armour (overshield) to every carrier on any death.
func on_bonehunter_triggered(creature: TCGCardInstance) -> void:
	_bc._combat_log.add_event("OVERSHIELD_ON_DEATH: %s picks the corpse for +1 bone armour" % _bc._cref(creature),
		"keywords", "keyword")
	_bc._refresh_all()

## HEAL_ON_KILL: the reaper restored its authored HP amount after a kill.
func on_soul_reaper_triggered(creature: TCGCardInstance, healed: int) -> void:
	_bc._combat_log.add_event("HEAL_ON_KILL: %s reaps the soul for +%d HP" % [_bc._cref(creature), healed],
		"keywords", "keyword")
	if _bc._floating_combat_text != null and healed > 0:
		var pos: Vector2 = _bc._game_board.get_card_global_center(creature)
		if pos != Vector2.ZERO:
			_bc._floating_combat_text.spawn_text(pos, "+%d" % healed, Color("#44FF44"), 0.9)
	_bc._refresh_all()

## LOOT: gear stolen off a fresh corpse into the killer's hand.
func on_gear_looted(attacker: TCGCardInstance, victim: TCGCardInstance, gear: TCGCardInstance) -> void:
	_bc._combat_log.add_event("LOOT: %s takes %s from %s" % [
		_bc._cref(attacker), _bc._cname(gear), _bc._cref(victim)], "keywords", "steal")
	_bc._refresh_all()

## DISABLE_GEAR: gear WRECKED rather than taken. Reads deliberately differently from the LOOT line above,
## because the two outcomes look identical on the board and only the log says which happened —
## nothing entered anyone's hand here. `attacker` is null when a special did the wrecking.
func on_gear_disabled(attacker: TCGCardInstance, victim: TCGCardInstance, gear: TCGCardInstance) -> void:
	var what: String = _bc._cname(gear) if gear != null else "a piece of gear"
	var line: String = ""
	if attacker != null:
		line = "DISABLE_GEAR: %s wrecks %s on %s" % [_bc._cref(attacker), what, _bc._cref(victim)]
	else:
		line = "DISABLE_GEAR: %s on %s is wrecked" % [what, _bc._cref(victim)]
	_bc._combat_log.add_event(line, "keywords", "steal")
	_bc._refresh_all()

## OVERSHIELD_ON_GEAR_BREAK: +1 scrap armour (overshield) to every carrier when any gear is destroyed.
func on_scraphunter_triggered(creature: TCGCardInstance) -> void:
	_bc._combat_log.add_event("OVERSHIELD_ON_GEAR_BREAK: %s works the debris for +1 scrap armour" % _bc._cref(creature),
		"keywords", "keyword")
	_bc._refresh_all()
