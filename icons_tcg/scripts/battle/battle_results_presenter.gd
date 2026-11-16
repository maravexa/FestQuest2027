## Renders committed match results through explicit presentation dependencies.
## The presenter owns formatting and effects; the controller supplies only square-aware names,
## refresh scheduling, and the current animation delay. Selection and gameplay stay outside it.
class_name BattleResultsPresenter
extends RefCounted

const PresentationLifecycleScript = preload("res://shared/util/presentation_lifecycle.gd")

const ElementDefaults = preload("res://shared/vfx/element_particle_defaults.gd")

var _game_board: GameBoardController
var _combat_log: CombatLogController
var _attack_arrows_overlay: AttackArrowsOverlay
var _floating_combat_text: FloatingCombatText
var _card_reference: Callable
var _refresh: Callable
var _cosmetic_refresh: Callable
var _animation_delay: Callable
var _face_hit_lifecycle: Node
var _generation: int = 0
var _face_hit_admission_open: bool = false
## Per synchronous face volley, each attacker cycles centre/right/left so repeated hits remain
## visually distinct while the total number of live tracer lanes stays bounded at three.
var _face_hit_tracer_counts: Dictionary = {}

func _init(board: GameBoardController, combat_log: CombatLogController,
		arrows: AttackArrowsOverlay, floating_text: FloatingCombatText,
		card_reference: Callable, refresh: Callable, animation_delay: Callable,
		cosmetic_refresh: Callable = Callable()) -> void:
	_game_board = board
	_combat_log = combat_log
	_attack_arrows_overlay = arrows
	_floating_combat_text = floating_text
	_card_reference = card_reference
	_refresh = refresh
	_cosmetic_refresh = cosmetic_refresh if cosmetic_refresh.is_valid() else refresh
	_animation_delay = animation_delay
	_face_hit_lifecycle = PresentationLifecycleScript.new()
	_face_hit_lifecycle.name = "FaceHitPresentationLifecycle"
	_face_hit_lifecycle.step_delay = _animation_delay
	# The established volley presents its first hit immediately and delays only between hits.
	_face_hit_lifecycle.pace_final_beat = false
	_face_hit_lifecycle.pace_before_followups = true
	_face_hit_lifecycle.effects_active = _face_hit_effects_active
	_face_hit_lifecycle.beat_started.connect(_on_face_hit_beat)
	_face_hit_lifecycle.finished.connect(_on_face_hits_finished)
	_game_board.add_child(_face_hit_lifecycle)

func _await_delay(scale: float = 1.0) -> bool:
	var generation := _generation
	var elapsed := 0.0
	while is_instance_valid(_game_board) and _game_board.is_inside_tree() \
			and not _game_board.is_queued_for_deletion() and generation == _generation:
		var delay := maxf(float(_animation_delay.call()) * scale, 0.0)
		if elapsed >= delay:
			return true
		var before := Time.get_ticks_usec()
		await _game_board.get_tree().process_frame
		elapsed += float(Time.get_ticks_usec() - before) / 1000000.0
	return false

func cancel_presentations() -> void:
	_generation += 1
	_face_hit_admission_open = false
	if is_instance_valid(_face_hit_lifecycle):
		_face_hit_lifecycle.cancel()
	if is_instance_valid(_attack_arrows_overlay):
		_attack_arrows_overlay.clear_all()

func _cref(card: TCGCardInstance) -> String:
	return _card_reference.call(card)

func _refresh_all() -> void:
	if _refresh.is_valid():
		_refresh.call()

## Multi-part results follow the current animation speed; 0.6 scales move delay to hop delay.
func _step_delay() -> float:
	return float(_animation_delay.call()) * 0.6

func on_attack_resolved(attacker: TCGCardInstance, target: TCGCardInstance, result: Dictionary) -> void:
	# Handle dodge
	if result.get("dodged", false):
		_combat_log.add_event("DODGE: %s evaded %s's attack!" % [_cref(target), _cref(attacker)], "keywords", "dodge")
		_log_keyword_events(result)
		if target != null:
			_spawn_dodge_text(_game_board.get_card_global_center(target))
		_refresh_all()
		return
	# Handle immunity (UNDEAD/FIRE_IMMUNE) and ROTBORN poison transmutation (heals instead).
	if result.get("immune", false):
		_log_keyword_events(result)
		var immune_heal: int = result.get("healed", 0)
		if immune_heal > 0 and target != null and _floating_combat_text != null:
			_floating_combat_text.spawn_text(
				_game_board.get_card_global_center(target),
				"+%d" % immune_heal,
				Color("#44FF44"),
				1.0
			)
		_refresh_all()
		return

	# CLEANSE result: attacker stripped negative tokens from a target (no damage/heal)
	var cleansed: int = result.get("cleansed", -1)
	if cleansed >= 0:
		var cleanse_name: String = _cref(target) if target != null else "unknown"
		_combat_log.add_event("CLEANSE: %s removes %d negative token(s) from %s" % [_cref(attacker), cleansed, cleanse_name], "keywords", "cleanse")
		_log_keyword_events(result)
		if _attack_arrows_overlay != null and target != null:
			var c_attacker_pos: Vector2 = _game_board.get_card_global_center(attacker)
			var c_target_pos: Vector2 = _game_board.get_card_global_center(target)
			_add_authored_tracer(c_attacker_pos, c_target_pos, maxi(cleansed, 1), Constants.ElementType.HEAL, attacker)
		_refresh_all()
		return

	# AMPLIFY (Tutelage) result: attacker permanently empowered a friendly creature (no damage/heal).
	# Show a green tracer, log the grants, and float a stat-coloured "+N" token per buffed stat.
	var research_buff: Array = result.get("research_buff", [])
	if not research_buff.is_empty():
		var rname: String = _cref(target) if target != null else "unknown"
		var parts: PackedStringArray = []
		for g: Dictionary in research_buff:
			parts.append("+%d %s" % [int(g.get("amount", 0)), _research_stat_label(String(g.get("stat", "")))])
		_combat_log.add_event("AMPLIFY: %s empowers %s (%s)" % [_cref(attacker), rname, ", ".join(parts)], "keywords", "research")
		_log_keyword_events(result)
		if _attack_arrows_overlay != null and target != null:
			var rs_from: Vector2 = _game_board.get_card_global_center(attacker)
			var rs_to: Vector2 = _game_board.get_card_global_center(target)
			_add_authored_tracer(rs_from, rs_to, 1, Constants.ElementType.HEAL, attacker)
		if _floating_combat_text != null and target != null:
			var rs_center: Vector2 = _game_board.get_card_global_center(target)
			var rs_i: int = 0
			for g: Dictionary in research_buff:
				# Spread multi-stat grants (e.g. Magic Scholar's +1 to all four) horizontally so the
				# tokens read side by side instead of stacking on one point.
				var rs_pos: Vector2 = rs_center + Vector2(float(rs_i) * 24.0 - float(research_buff.size() - 1) * 12.0, 0.0)
				_floating_combat_text.spawn_text(rs_pos, "+%d" % int(g.get("amount", 0)), _research_stat_color(String(g.get("stat", ""))), 1.0)
				rs_i += 1
		_refresh_all()
		return

	# HEAL result: attacker healed a target — show heal message, green tracer, and green text
	var healed: int = result.get("healed", 0)
	if healed > 0:
		var heal_name: String = _cref(target) if target != null else "unknown"
		_combat_log.add_event("HEAL: %s heals %s for %d HP" % [_cref(attacker), heal_name, healed], "keywords", "heal")
		_log_keyword_events(result)
		if _attack_arrows_overlay != null and target != null:
			var attacker_pos: Vector2 = _game_board.get_card_global_center(attacker)
			var target_pos: Vector2 = _game_board.get_card_global_center(target)
			_add_authored_tracer(attacker_pos, target_pos, healed, Constants.ElementType.HEAL, attacker)
		if _floating_combat_text != null and target != null:
			_floating_combat_text.spawn_text(
				_game_board.get_card_global_center(target),
				"+%d" % healed,
				Color("#44FF44"),
				1.0
			)
		_refresh_all()
		return

	var hp_lost: int = result.get("hp_lost", 0)
	var shield_abs: int = result.get("shield_absorbed", 0)
	var total_dmg: int = hp_lost + shield_abs
	# Chess-style move line: `<attacker> <sq> × <target> <sq> · N <element> damage`. The squares are
	# what tell two copies of the same card apart — see TCGNotation.
	var target_name: String = _cref(target) if target != null else "opponent"
	var atk_element: Constants.ElementType = result.get("element", attacker.get_active_element())
	var msg: String = "%s %s %s %s %d %s damage" % [
		_cref(attacker), TCGNotation.HIT, target_name, TCGNotation.SEP, total_dmg, _celem(atk_element)]
	if shield_abs > 0:
		if hp_lost > 0:
			msg += " (%d blocked by shield, %d to HP)" % [shield_abs, hp_lost]
		else:
			msg += " (fully blocked by shield)"
	if result.get("killed", false):
		msg += " %s KILLED!" % TCGNotation.KILL
	_combat_log.add_event(msg, "combat", "attack")

	# Log keyword events from the pipeline
	_log_keyword_events(result)

	# Flash arrow from attacker to target
	if _attack_arrows_overlay != null and not result.get("counterattack", false):
		var attacker_pos: Vector2 = _game_board.get_card_global_center(attacker)
		if attacker_pos == Vector2.ZERO:
			attacker_pos = _game_board.get_identity_global_center(attacker.owner_is_player)
		var target_pos: Vector2
		if target != null:
			# If the target was killed by this hit its slot position was captured before death.
			# Use it directly (same pattern as momentum chains) so the arrow points at the
			# square the creature occupied rather than defaulting to Vector2.ZERO.
			var pdp: Dictionary = result.get("pre_death_pos", {})
			if not pdp.is_empty():
				var is_front: bool = pdp["row"] == Constants.BoardRow.FRONT
				target_pos = _game_board.get_slot_global_position(pdp["slot"], is_front, pdp["is_player"])
			else:
				target_pos = _game_board.get_card_global_center(target)
		else:
			target_pos = _game_board.get_identity_global_center(false)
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
		_add_authored_tracer(attacker_pos, target_pos, flash_damage, element, attacker)

	# Floating damage numbers
	if _floating_combat_text != null:
		var ft_target_pos: Vector2
		if target != null:
			var pdp: Dictionary = result.get("pre_death_pos", {})
			if not pdp.is_empty():
				var is_front: bool = pdp["row"] == Constants.BoardRow.FRONT
				ft_target_pos = _game_board.get_slot_global_position(pdp["slot"], is_front, pdp["is_player"])
			else:
				ft_target_pos = _game_board.get_card_global_center(target)
		else:
			ft_target_pos = _game_board.get_identity_global_center(false)

		var ft_element: Constants.ElementType = result.get("element", attacker.get_active_element())

		if target == null:
			# Direct player damage — large white number
			if total_dmg > 0:
				_floating_combat_text.spawn_text(
					ft_target_pos,
					str(total_dmg),
					Color.WHITE,
					1.5
				)
		else:
			# Creature damage — element colored, with optional shield absorbed
			if shield_abs > 0:
				_floating_combat_text.spawn_text(
					ft_target_pos + Vector2(0, -10),
					"(%d)" % shield_abs,
					Color("#4488FF"),
					0.75
				)
			if hp_lost > 0:
				_floating_combat_text.spawn_text(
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
				_floating_combat_text.spawn_text(
					ft_target_pos + Vector2(0, -34),
					"RESIST %d" % resisted,
					CombatTextPalette.floating_text_color(ft_element),
					0.7
				)

	_refresh_all()

func on_momentum_chain(attacker: TCGCardInstance, _killed_target: TCGCardInstance, killed_pos: Dictionary, chain_results: Array[Dictionary]) -> void:
	if not await _await_delay(0.6):
		return
	# Resolve origin from the killed slot position — the card is already gone from the board
	# by the time this handler runs, so get_card_global_center would return zero.
	var chain_from: Vector2 = Vector2.ZERO
	if not killed_pos.is_empty():
		var is_front: bool = killed_pos["row"] == Constants.BoardRow.FRONT
		chain_from = _game_board.get_slot_global_position(killed_pos["slot"], is_front, killed_pos["is_player"])
	if chain_from == Vector2.ZERO:
		chain_from = _game_board.get_card_global_center(attacker)
	# Momentum inherits the element of the attack that triggered it.
	var attacker_element: Constants.ElementType = attacker.get_active_element()
	for cr: Dictionary in chain_results:
		var t: TCGCardInstance = cr.get("target")
		if t != null:
			_combat_log.add_event("MOMENTUM: %s %s %s (%d)" % [
				_cref(attacker), TCGNotation.ARROW, _cref(t), int(cr.get("damage", 0))], "combat", "momentum")
		# Light-gray DODGE text when a chain hop is evaded instead of taking damage.
		if cr.get("type", "") == "dodged" and t != null:
			_spawn_dodge_text(_game_board.get_card_global_center(t))
		# Flash arrow for each chain hop using the attacker's element
		if _attack_arrows_overlay != null:
			var hop_target_pos: Vector2
			if t != null:
				hop_target_pos = _game_board.get_card_global_center(t)
			else:
				hop_target_pos = _game_board.get_identity_global_center(false)
			var hop_damage: int = cr.get("damage", 0)
			_add_authored_tracer(chain_from, hop_target_pos, hop_damage, attacker_element, attacker)
			# Each hop originates from the previous target
			if t != null:
				chain_from = hop_target_pos

			# Floating momentum numbers colored by the attacker's element
			if _floating_combat_text != null and hop_damage > 0:
				_floating_combat_text.spawn_text(
					hop_target_pos,
					str(hop_damage),
					CombatTextPalette.floating_text_color(attacker_element),
					1.0
				)
	_refresh_all()

func on_splash_resolved(attacker: TCGCardInstance, primary_target: TCGCardInstance, splash_target: TCGCardInstance, result: Dictionary) -> void:
	# Capture positions NOW before await — primary_target and splash_target may be removed
	# from the board while we wait, causing get_card_global_center to return Vector2.ZERO.
	var from_pos: Vector2 = _game_board.get_card_global_center(attacker if int(result.get("area_pattern", 0)) == 3 else primary_target)
	var to_pos: Vector2 = _game_board.get_card_global_center(splash_target)
	# Names + squares captured before the await too — the splash target may leave the board mid-wait.
	var splash_target_ref: String = _cref(splash_target)
	var attacker_ref: String = _cref(attacker)
	if not await _await_delay(0.6):
		return
	if result.get("dodged", false):
		_combat_log.add_event("SPLASH DODGE: %s evaded splash from %s!" % [splash_target_ref, attacker_ref], "keywords", "dodge")
		_log_keyword_events(result)
		_spawn_dodge_text(to_pos)
		_refresh_all()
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
	_combat_log.add_event("SPLASH: %s takes %d %s splash damage from %s!" % [
		splash_target_ref, total_dmg, _celem(splash_element), attacker_ref], "combat", "splash")

	# Flash arrow from primary target to splash target (width = true damage value).
	if _attack_arrows_overlay != null and primary_target != null and splash_target != null:
		_add_authored_tracer(from_pos, to_pos, total_dmg, splash_element, attacker)

	# Floating damage numbers on splash target
	if _floating_combat_text != null and splash_target != null:
		if shield_abs > 0:
			_floating_combat_text.spawn_text(
				to_pos + Vector2(0, -10),
				"(%d)" % shield_abs,
				Color("#4488FF"),
				0.75
			)
		if hp_number > 0:
			_floating_combat_text.spawn_text(
				to_pos,
				str(hp_number),
				CombatTextPalette.floating_text_color(splash_element),
				1.0
			)
	_refresh_all()

func on_splash_heal_resolved(attacker: TCGCardInstance, primary_target: TCGCardInstance, splash_target: TCGCardInstance, healed: int) -> void:
	# Capture positions NOW before await — targets may be removed from the board while we wait.
	var from_pos: Vector2 = _game_board.get_card_global_center(primary_target)
	var to_pos: Vector2 = _game_board.get_card_global_center(splash_target)
	var splash_ref: String = _cref(splash_target)
	var attacker_ref: String = _cref(attacker)
	if not await _await_delay(0.6):
		return
	if healed <= 0:
		_refresh_all()
		return

	_combat_log.add_event("SPLASH HEAL: %s heals %s for %d HP (splash)" % [attacker_ref, splash_ref, healed], "keywords", "heal")

	# Flash arrow from primary target to splash target (width = heal value)
	if _attack_arrows_overlay != null and primary_target != null and splash_target != null:
		_add_authored_tracer(from_pos, to_pos, healed, Constants.ElementType.HEAL, attacker)

	# Floating heal number on splash target
	if _floating_combat_text != null and splash_target != null:
		_floating_combat_text.spawn_text(
			to_pos,
			"+%d" % healed,
			Color("#44FF44"),
			1.0
		)
	_refresh_all()

func on_creature_killed(card: TCGCardInstance) -> void:
	# _cref resolves the square through the manager's death-position capture — the corpse is
	# already in the graveyard when this fires.
	_combat_log.add_event("%s %s destroyed!" % [TCGNotation.KILL, _cref(card)], "combat", "death")
	_refresh_all()

func on_creature_stunned(card: TCGCardInstance) -> void:
	_combat_log.add_event("%s stunned!" % _cref(card), "combat", "stun")
	_refresh_all()

## END-phase recovery — the wear-off half of the stun/freeze lines above, so the log answers
## "why can it act again?" as clearly as it answered "why can't it act?".
func on_creature_status_cleared(card: TCGCardInstance, stun_cleared: bool, freeze_cleared: bool) -> void:
	if stun_cleared:
		_combat_log.add_event("%s recovers from the stun" % _cref(card), "combat", "stun")
	if freeze_cleared:
		_combat_log.add_event("%s thaws out" % _cref(card), "elements", "freeze")
	_refresh_all()

func on_creature_frozen(card: TCGCardInstance) -> void:
	_combat_log.add_event("%s frozen by %s!" % [_cref(card), _celem(Constants.ElementType.FROST)], "elements", "freeze")
	_refresh_all()

func on_element_applied(target: TCGCardInstance, element: Constants.ElementType, new_count: int) -> void:
	_combat_log.add_event("%s: %s stacks now %d" % [_cref(target), _celem(element), new_count], "elements", "element")
	_refresh_all()

func on_burn_tick(creature: TCGCardInstance, _stacks: int, result: Dictionary) -> void:
	var damage_dealt: int = result.get("hp_lost", 0)
	_combat_log.add_event("%s burns for %d %s damage" % [_cref(creature), damage_dealt, _celem(Constants.ElementType.FIRE)], "elements", "burn")
	if _floating_combat_text != null and damage_dealt > 0:
		var pos: Vector2 = _game_board.get_card_global_center(creature)
		_floating_combat_text.spawn_text(pos, str(damage_dealt), Color("#FF4400"), 0.9)
	_refresh_all()

func on_poison_tick(creature: TCGCardInstance, _stacks: int, result: Dictionary) -> void:
	# ROTBORN transmutes the poison tick into healing — show a green heal number instead.
	var healed: int = result.get("healed", 0)
	if healed > 0:
		_combat_log.add_event("%s absorbs %s and heals %d HP" % [_cref(creature), _celem(Constants.ElementType.POISON), healed], "elements", "poison")
		if _floating_combat_text != null:
			var heal_pos: Vector2 = _game_board.get_card_global_center(creature)
			_floating_combat_text.spawn_text(heal_pos, "+%d" % healed, Color("#44FF44"), 0.9)
		_refresh_all()
		return
	var damage_dealt: int = result.get("hp_lost", 0)
	_combat_log.add_event("%s takes %d %s true damage" % [_cref(creature), damage_dealt, _celem(Constants.ElementType.POISON)], "elements", "poison")
	if _floating_combat_text != null and damage_dealt > 0:
		var pos: Vector2 = _game_board.get_card_global_center(creature)
		_floating_combat_text.spawn_text(pos, str(damage_dealt), Color("#000000"), 0.9)
	_refresh_all()

func on_storm_tick(creature: TCGCardInstance, _stacks: int, result: Dictionary) -> void:
	var damage_dealt: int = result.get("hp_lost", 0) + result.get("shield_absorbed", 0)
	var source: TCGCardInstance = result.get("arc_source")
	if source != null and _attack_arrows_overlay != null:
		var arc := AttackArrowsOverlay.FlashRequest.new(_game_board.get_card_global_center(source), _game_board.get_card_global_center(creature), damage_dealt, Constants.ElementType.STORM)
		arc.attack_type = Constants.AttackType.SPELL
		arc.tracer_particle_id = ElementDefaults.tracer_for(Constants.ElementType.STORM)
		arc.impact_particle_id = ElementDefaults.impact_for(Constants.ElementType.STORM)
		_attack_arrows_overlay.add_flash_request(arc)
	# Storm always goes through the shield now (the true-damage coin flip is gone), so the line names
	# the pool it actually hit rather than reporting a branch that no longer exists.
	var kind: String = "shield damage" if result.get("shield_absorbed", 0) > 0 else "damage"
	_combat_log.add_event("%s shocked for %d %s %s" % [_cref(creature), damage_dealt, _celem(Constants.ElementType.STORM), kind], "elements", "shock")
	if _floating_combat_text != null and damage_dealt > 0:
		var pos: Vector2 = _game_board.get_card_global_center(creature)
		_floating_combat_text.spawn_text(pos, str(damage_dealt), Color("#FFDD00"), 0.9)
	_refresh_all()

func on_sanguine_drain(creature: TCGCardInstance, drained: int) -> void:
	_combat_log.add_event("%s %s blocks healing; %d HP lost" % [_cref(creature), _celem(Constants.ElementType.SANGUINE), drained], "elements", "drain")
	if _floating_combat_text != null and drained > 0:
		var pos: Vector2 = _game_board.get_card_global_center(creature)
		_floating_combat_text.spawn_text(pos, str(drained), Color("#CC0022"), 0.9)

func on_shield_reset(_card: TCGCardInstance, _shield_value: int) -> void:
	pass  # Bulk refresh handles this

func on_deckout(is_player: bool, damage: int) -> void:
	var who: String = "You" if is_player else "Opponent"
	_combat_log.add_event("%s take %d deckout damage!" % [who, damage], "error", "deckout")
	if _floating_combat_text != null:
		var pos: Vector2 = _game_board.get_identity_global_center(is_player)
		_floating_combat_text.spawn_text(pos, str(damage), Color.WHITE, 1.5)
	_refresh_all()

## SP_DRAIN — the enemy's Spore Blight carriers shrank this side's spawn-point refresh. Logged at the
## top of the turn, before the "Spawn points: N" line, so the smaller number is already explained by
## the time the player reads it.
func on_despawn_applied(is_player: bool, amount: int, remaining: int) -> void:
	var who: String = "You" if is_player else "Opponent"
	_combat_log.add_event("SP_DRAIN: %s lose %d spawn point%s this turn (%d left)" % [
		who, amount, "" if amount == 1 else "s", remaining], "keywords", "despawn")

func on_direct_damage_dealt(attacker: TCGCardInstance, target_is_player: bool, damage: int, element: Constants.ElementType) -> void:
	# Keep lanes stable across paced local hits as well as same-frame timeout volleys. Once every
	# tracer tail has retired, a later independent volley starts again on the centre lane.
	if _face_hit_lifecycle.is_idle():
		_face_hit_tracer_counts.clear()
	var tracer_lane: int = int(_face_hit_tracer_counts.get(attacker, 0)) \
		% AttackArrowsOverlay.MAX_PARALLEL_TRACERS
	_face_hit_tracer_counts[attacker] = int(_face_hit_tracer_counts.get(attacker, 0)) + 1
	var state: TCGBoardState = _game_board.board_state
	var hp_after: int = state.get_hp(target_is_player) if state != null else 0
	var max_hp: int = state.get_max_hp(target_is_player) if state != null else maxi(hp_after, 1)
	_face_hit_lifecycle.enqueue({
		"attacker": attacker,
		"target_is_player": target_is_player,
		"damage": damage,
		"element": element,
		"tracer_lane": tracer_lane,
		"hp_after": hp_after,
		"max_hp": max_hp,
	})
	if not _face_hit_admission_open:
		_face_hit_admission_open = true
		_close_face_hit_admission.call_deferred()
	_face_hit_lifecycle.start()

func _close_face_hit_admission() -> void:
	_face_hit_admission_open = false

func _face_hit_effects_active() -> bool:
	if _face_hit_admission_open:
		return true
	if not is_instance_valid(_attack_arrows_overlay) or _attack_arrows_overlay.is_idle():
		return false
	# Instant presentation retires visual tails synchronously so results cannot inherit a waiter.
	if float(_animation_delay.call()) <= 0.0:
		_attack_arrows_overlay.clear_all()
		return false
	return true

## Face attacks can resolve synchronously (timeout/remote volleys), while their tracers are meant to
## be staggered. Hold the identity square at each captured post-hit value until the next tracer; the
## board remains authoritative and is repainted once after the queue is exhausted.
func _on_face_hit_beat(beat: Array[Dictionary]) -> void:
	if not beat.is_empty():
		_present_face_hit(beat[0])

func _on_face_hits_finished() -> void:
	_face_hit_tracer_counts.clear()
	if is_instance_valid(_game_board) and _game_board.is_inside_tree() \
			and not _game_board.is_queued_for_deletion():
		_game_board.clear_presented_identity_hp(true)
		_game_board.clear_presented_identity_hp(false)
		# This retires visual HP overrides only; committed gameplay was refreshed by
		# its resolver. Do not manufacture another recovery request after animation.
		if _cosmetic_refresh.is_valid(): _cosmetic_refresh.call()

func wait_for_face_hits() -> bool:
	var generation := _generation
	if is_instance_valid(_face_hit_lifecycle):
		while generation == _generation and is_instance_valid(_face_hit_lifecycle) \
				and not _face_hit_lifecycle.is_idle():
			if not is_instance_valid(_game_board) or not _game_board.is_inside_tree() \
					or _game_board.is_queued_for_deletion():
				return false
			await _game_board.get_tree().process_frame
		return generation == _generation and is_instance_valid(_face_hit_lifecycle) \
			and is_instance_valid(_game_board) and _game_board.is_inside_tree() \
			and not _game_board.is_queued_for_deletion()
	return false

func _present_face_hit(hit: Dictionary) -> void:
	var attacker: TCGCardInstance = hit.attacker
	var target_is_player: bool = bool(hit.target_is_player)
	var damage: int = int(hit.damage)
	var element: Constants.ElementType = hit.element
	_game_board.present_identity_hp(target_is_player, int(hit.hp_after), int(hit.max_hp))
	# Flash arrow from attacker to target player
	if _attack_arrows_overlay != null:
		var attacker_pos: Vector2 = _game_board.get_card_global_center(attacker)
		var target_pos: Vector2 = _game_board.get_identity_global_center(target_is_player)
		if attacker_pos != Vector2.ZERO:
			var offset := AttackArrowsOverlay.parallel_offset(attacker_pos, target_pos,
				int(hit.get("tracer_lane", 0)))
			_add_authored_tracer(attacker_pos, target_pos, damage, element, attacker, offset)

	# Floating damage number at target player
	if _floating_combat_text != null and damage > 0:
		var pos: Vector2 = _game_board.get_identity_global_center(target_is_player)
		_floating_combat_text.spawn_text(pos, str(damage), Color.WHITE, 1.5)

	var face: String = TCGNotation.face_of(target_is_player)
	var who: String = "Opponent" if target_is_player else "You"
	_combat_log.add_event("%s %s %s (%s) %s %d %s direct damage" % [
		_cref(attacker), TCGNotation.HIT, face, who, TCGNotation.SEP, damage, _celem(element)], "combat", "attack")

## The 2D tracer shape for a creature's current attack — the raw authored projectile_shape from its
## active ability. AUTO (the default on every existing card) renders as the classic arrow, so the
## look is unchanged unless a card explicitly picks BALL/CONE/etc. Cosmetic only.
func _tracer_shape(attacker: TCGCardInstance) -> int:
	var ability := _tracer_ability(attacker)
	if ability == null:
		return ProjectileShape.Kind.BOLT
	return AbilityFx.shape_2d_for_ability(ability)

## The ability carrying authored presentation. Specials do not have an active creature stance, so
## they must read their dedicated ability instead of TCGCardInstance's attack fallback.
func _tracer_ability(attacker: TCGCardInstance) -> CardAbility:
	if attacker == null or attacker.definition == null:
		return null
	if attacker.definition.card_class == Constants.CardClass.SPECIAL:
		return attacker.definition.get_special_ability()
	return attacker.get_active_ability()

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
	var ability: CardAbility = _tracer_ability(attacker)
	return ability.vfx_scale if ability != null else 1.0

func _add_authored_tracer(from_pos: Vector2, to_pos: Vector2, damage: int,
		element: Constants.ElementType, attacker: TCGCardInstance,
		offset: Vector2 = Vector2.ZERO) -> void:
	if _attack_arrows_overlay == null:
		return
	var ability: CardAbility = _tracer_ability(attacker)
	var authored_tracer: StringName = ability.tracer_particle_id if ability != null else &""
	var tracer_id: StringName = ElementDefaults.tracer_for(element, authored_tracer)
	var authored_impact: StringName = ability.impact_particle_id if ability != null else &""
	var sound_id: StringName = ability.sound_effect_id if ability != null else &""
	var impact_id: StringName = ElementDefaults.impact_for(element, authored_impact)
	var request := AttackArrowsOverlay.FlashRequest.new(from_pos, to_pos, damage, element)
	request.offset = offset
	request.shape = _tracer_shape(attacker)
	request.vfx_scale = _tracer_vfx_scale(attacker)
	request.attack_type = _tracer_attack_type(attacker)
	request.tracer_particle_id = tracer_id
	request.impact_particle_id = impact_id
	request.sound_effect_id = sound_id
	var visual := preload("res://shared/vfx/tracer_configuration.gd").resolve(ability,element)
	request.shape=visual.shape;request.vfx_scale=visual.vfx_scale
	request.tracer_particle_id=visual.tracer_particle_id;request.impact_particle_id=visual.impact_particle_id
	request.tracer_options=visual.tracer_options
	if ability != null:
		request.cast_sound_id=ability.cast_sound_id
		request.authored_audio_at_impact = AudioMgr.hit_sound_uses_arrival(ability.sound_effect_id)
	_attack_arrows_overlay.add_flash_request(request)

func on_creature_state_changed(card: TCGCardInstance, new_state: Constants.CreatureState) -> void:
	var state_names: Array[String] = ["Sleeping", "Awakening", "Active"]
	var state_label: String = state_names[new_state] if new_state < state_names.size() else "?"
	_combat_log.add_event("%s is now %s" % [_cref(card), state_label], "normal", "state")

## An engine-driven stance flip — currently the AI surfacing a UNTARGETABLE creature to attack or
## diving it back under. The board is repainted so the BURROWED overlay and the card's
## attack/defense orientation follow the flip immediately instead of waiting for the next
## attack result.
func on_creature_stance_changed(card: TCGCardInstance, new_stance: Constants.Stance) -> void:
	var name_text: String = _cref(card)
	var hides: bool = card.has_intrinsic_keyword(&"UNTARGETABLE")
	var text: String = ""
	if new_stance == Constants.Stance.ATTACK:
		text = "%s broke cover to attack" % name_text if hides else "%s switched to ATTACK stance" % name_text
	else:
		text = "%s went untargetable" % name_text if hides else "%s switched to DEFENSE stance" % name_text
	_combat_log.add_event(text, "combat", "stance")
	_refresh_all()

func on_parry_resolved(defender: TCGCardInstance, attacker: TCGCardInstance, damage: int, element: Constants.ElementType) -> void:
	_fire_delayed_tracer(defender, attacker, damage, element, _step_delay())

## Fires a reverse parry arrow tracer after a delay, offset perpendicular to the attack arrow
## so it runs parallel without overlapping.
func _fire_delayed_tracer(from_creature: TCGCardInstance, to_creature: TCGCardInstance, damage: int, element: Constants.ElementType, delay: float) -> void:
	if not await _await_delay(0.6 if delay > 0.0 else 0.0):
		return
	if _attack_arrows_overlay == null:
		return
	var from_pos: Vector2 = _game_board.get_card_global_center(from_creature)
	var to_pos: Vector2 = _game_board.get_card_global_center(to_creature)
	if from_pos != Vector2.ZERO and to_pos != Vector2.ZERO:
		# The parry arrow travels defender→attacker (opposite of the original attack).
		# Offset perpendicular to the arrow direction so both arrows run side by side.
		var direction: Vector2 = (to_pos - from_pos).normalized()
		var perpendicular: Vector2 = Vector2(-direction.y, direction.x)
		var offset: Vector2 = perpendicular * 20.0
		_add_authored_tracer(from_pos, to_pos, damage, element, from_creature, offset)

# ---------------------------------------------------------------------------
# Draws, upkeep, turn-clock expiry, and kill/death-trigger feedback.
# ---------------------------------------------------------------------------

## Cards drawn during DRAW or a paid purchase, with the remaining deck count.
func on_cards_drawn(is_player: bool, count: int, deck_remaining: int) -> void:
	var who: String = "You draw" if is_player else "Opponent draws"
	_combat_log.add_event("%s %d card%s (deck: %d)" % [
		who, count, "" if count == 1 else "s", deck_remaining], "normal", "draw")

## One upkeep-keyword payout, after the engine resolves its healing, damage, and overheal.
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
	_combat_log.add_event("%s: %s %s" % [String(keyword), _cref(creature), ", ".join(parts)],
		"upkeep", "upkeep")
	if _floating_combat_text != null:
		var pos: Vector2 = _game_board.get_card_global_center(creature)
		if pos != Vector2.ZERO:
			if healed + overheal > 0:
				_floating_combat_text.spawn_text(pos, "+%d" % (healed + overheal), Color("#44FF44"), 0.9)
			elif damaged > 0:
				_floating_combat_text.spawn_text(pos, str(damaged), Color("#000000"), 0.9)
	_refresh_all()

## OVERHEAL_PER_UNSPENT_TURN banked unspent combat sub-turns as overheal at the end of the turn.
func on_take_root_banked(creature: TCGCardInstance, amount: int) -> void:
	_combat_log.add_event("OVERHEAL_PER_UNSPENT_TURN: %s banks +%d overheal from unspent turns" % [
		_cref(creature), amount], "upkeep", "upkeep")
	_refresh_all()

## The LAN turn clock ran out — explains the burst of automatic face attacks that can follow.
func on_turn_time_expired(is_player: bool) -> void:
	var who: String = "Your" if is_player else "Opponent's"
	_combat_log.add_event("%s turn clock ran out — turn is force-ended" % who, "warning", "clock")

## BLOODLUST: +1 permanent attack on a kill.
func on_overshield_on_kill_triggered(creature: TCGCardInstance, amount: int) -> void:
	_combat_log.add_event("Scraphunter: %s gains +%d OverSHD from the kill" % [_cref(creature), amount], "keywords", "keyword")
	_refresh_all()

func on_bloodlust_triggered(creature: TCGCardInstance) -> void:
	_combat_log.add_event("BLOODLUST: %s gains +%d DMG from the kill" % [_cref(creature), creature.get_keyword_count(&"BLOODLUST")],
		"keywords", "keyword")
	_refresh_all()

## SOUL_TRAP: grants the defeated creature's spawn cost directly into the active SP pool.
func on_soul_trap_triggered(creature: TCGCardInstance, spawn_points: int) -> void:
	_combat_log.add_event("SOUL TRAP: %s gains +%d SP from the kill" % [_cref(creature), spawn_points],
		"keywords", "keyword")
	_refresh_all()

## OVERSHIELD_ON_DEATH: +1 bone armour (overshield) to every carrier on any death.
func on_bonehunter_triggered(creature: TCGCardInstance) -> void:
	_combat_log.add_event("OVERSHIELD_ON_DEATH: %s picks the corpse for +1 bone armour" % _cref(creature),
		"keywords", "keyword")
	_refresh_all()

## HEAL_ON_KILL: the reaper restored its authored HP amount after a kill.
func on_soul_reaper_triggered(creature: TCGCardInstance, healed: int) -> void:
	_combat_log.add_event("HEAL_ON_KILL: %s reaps the soul for +%d HP" % [_cref(creature), healed],
		"keywords", "keyword")
	if _floating_combat_text != null and healed > 0:
		var pos: Vector2 = _game_board.get_card_global_center(creature)
		if pos != Vector2.ZERO:
			_floating_combat_text.spawn_text(pos, "+%d" % healed, Color("#44FF44"), 0.9)
	_refresh_all()

## LOOT: gear stolen off a fresh corpse into the killer's hand.
func on_gear_looted(attacker: TCGCardInstance, victim: TCGCardInstance, gear: TCGCardInstance) -> void:
	_combat_log.add_event("LOOT: %s takes %s from %s" % [
		_cref(attacker), _cname(gear), _cref(victim)], "keywords", "steal")
	_refresh_all()

## DISABLE_GEAR: gear WRECKED rather than taken. Reads deliberately differently from the LOOT line above,
## because the two outcomes look identical on the board and only the log says which happened —
## nothing entered anyone's hand here. `attacker` is null when a special did the wrecking.
func on_gear_disabled(attacker: TCGCardInstance, victim: TCGCardInstance, gear: TCGCardInstance) -> void:
	var what: String = _cname(gear) if gear != null else "a piece of gear"
	var line: String = ""
	if attacker != null:
		line = "DISABLE_GEAR: %s wrecks %s on %s" % [_cref(attacker), what, _cref(victim)]
	else:
		line = "DISABLE_GEAR: %s on %s is wrecked" % [what, _cref(victim)]
	_combat_log.add_event(line, "keywords", "steal")
	_refresh_all()

## OVERSHIELD_ON_GEAR_BREAK: +1 scrap armour (overshield) to every carrier when any gear is destroyed.
func on_scraphunter_triggered(creature: TCGCardInstance) -> void:
	_combat_log.add_event("OVERSHIELD_ON_GEAR_BREAK: %s works the debris for +1 scrap armour" % _cref(creature),
		"keywords", "keyword")
	_refresh_all()

func _log_keyword_events(result: Dictionary) -> void:
	var events: Array = result.get("keyword_events", [])
	for event: Dictionary in events:
		_combat_log.add_event(event.get("text", ""), "keywords", "keyword")

func _spawn_dodge_text(global_pos: Vector2) -> void:
	if _floating_combat_text != null and global_pos != Vector2.ZERO:
		_floating_combat_text.spawn_text(global_pos, "DODGE", Color("#CCCCCC"), 1.0)

func _research_stat_label(stat: String) -> String:
	match stat:
		"attack":
			return "DMG"
		"defense":
			return "SHD"
		"speed":
			return "SPD"
		"hp":
			return "HP"
	return stat.to_upper()

func _research_stat_color(stat: String) -> Color:
	match stat:
		"attack":
			return Constants.STAT_COLORS.get("dmg", Color.WHITE)
		"defense":
			return Constants.STAT_COLORS.get("shd", Color.WHITE)
		"speed":
			return Constants.STAT_COLORS.get("spd", Color.WHITE)
		"hp":
			return Constants.STAT_COLORS.get("hp", Color.WHITE)
	return Color.WHITE

func _cname(card: TCGCardInstance) -> String:
	if card == null or card.definition == null:
		return "unknown"
	return CombatLogController.fmt_card_reference(str(card.definition.id), CombatLogController.fmt_creature(card.definition.card_name, card.definition.faction))

func _celem(element: Constants.ElementType) -> String:
	return CombatLogController.fmt_element(element)

func on_environment_pulse(side: bool, effect: Dictionary, results: Dictionary) -> void:
	_game_board.pulse_environment(side)
	for hit: Dictionary in results.get("targets_hit", []):
		var creature: TCGCardInstance = hit.get("creature")
		if creature == null:
			continue
		var amount: int = int(hit.get("damage", 0))
		_combat_log.add_event("%s upkeep: %s takes %d damage" % [str(effect.name), _cref(creature), amount], "elements", "environment")
		if _floating_combat_text != null and amount > 0:
			_floating_combat_text.spawn_text(_game_board.get_card_global_center(creature), str(amount), CombatTextPalette.floating_text_color(int(effect.element)), 0.9)
	_refresh_all()
