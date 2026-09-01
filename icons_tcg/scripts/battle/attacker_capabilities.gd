class_name AttackerCapabilities
extends RefCounted

## Stateless "what can this attacker do?" questions, asked by the battle screen while routing a
## combat click: does this creature heal, research, recycle, raise from a graveyard, or commit its
## swing to the opponent's face?
##
## These were inline in CardBattleController. They are pure functions over a TCGCardInstance (plus,
## for the two availability questions, a TCGBoardState), touching no controller state at all, which
## is why they could be lifted out when the surrounding interaction handlers could not: the combat
## and play handlers share the InteractionState machine with the rest of the controller, so moving
## THEM would only produce a facade over the controller's internals. Nothing here has that problem.
##
## PRESENTATION STAYS BEHIND. The matching highlight-colour and stat-label/colour helpers remain on
## the controller: they answer "how should this be drawn?", not "what is legal?", and splitting a
## rules helper from a drawing helper is the whole point of this file existing.
##
## Every predicate is deliberately STANCE-INDEPENDENT unless its comment says otherwise, because the
## player can flip stance after selecting a creature; and every one reads LIVE gear-aware state, so
## equipping or stripping a weapon changes the answer the moment the gear lands, with nothing cached
## to go stale.


## True if the attacker carries a graveyard-recycle keyword: RECYCLE (gear only) or the stronger
## REUSE (gear + special). Both let the creature "attack" a graveyard to return a card to hand.
static func attacker_has_recycle(attacker: TCGCardInstance) -> bool:
	return attacker.has_intrinsic_keyword(&"RECYCLE") or attacker.has_intrinsic_keyword(&"REUSE")


## True if the creature would attack with the HEAL element in EITHER stance right now — the
## "is this a healer?" capability question (highlight colour, click routing), asked stance-
## independently because the player can right-click to flip into the healing stance.
##
## Live and gear-aware: it resolves through TCGCardInstance.get_element_for_stance, so equipping a
## fire staff (or any weapon with a non-PHYSICAL element) STOPS a healer reading as a healer, and
## equipping a heal staff MAKES a plain fighter read as one — both from the moment the gear lands,
## with no cached state to go stale. It deliberately does NOT look at the passive ability: a passive
## ability is never what a creature attacks with, so a HEAL-element one could never be directed at
## an ally and only ever produced a dead-end blue highlight.
static func creature_has_heal_ability(creature: TCGCardInstance) -> bool:
	return creature != null and creature.can_heal_in_any_stance()


## True if the creature's attack in its CURRENT stance is a heal (gear-aware). This is the live
## question — "if this creature swings right now, does it heal?" — and it is what the direct-attack
## paths use to keep healers off the opponent's face (see TCGMatchManager._auto_attack_undefended_player
## and the End-Phase forfeit path), so the arrow preview's default toggle reads it too.
static func creature_attacks_with_heal(creature: TCGCardInstance) -> bool:
	return creature != null and creature.attacks_with_heal()


## True when the creature may commit its attack to the OPPONENT'S FACE. A HEAL-element swing never
## can: healing a player square is meaningless, and every other direct-attack path already refuses it
## (TCGMatchManager._auto_attack_undefended_player and the End-Phase forfeit path both drop
## get_active_element() == HEAL). Routing the arrow preview, the toggle, and the sequential resolve
## through this one predicate is what keeps them from disagreeing — and because it reads the LIVE
## element, swapping a fire staff onto a healer (now a face attacker) or a heal staff onto a fighter
## (no longer one) takes effect at once, as does a stance flip mid-preview.
static func can_attack_face(creature: TCGCardInstance) -> bool:
	return creature != null and creature.is_alive() and not creature_attacks_with_heal(creature)


## True if the creature carries a RESEARCH (Tutelage) ability — it can "attack" a friendly Icon to
## permanently empower it instead of dealing damage. Stance-independent, like creature_has_heal_ability,
## but keyword-based: no gear grants RESEARCH, so it is read straight off the printed abilities.
static func creature_has_research_ability(creature: TCGCardInstance) -> bool:
	if creature == null:
		return false
	var def: CardDefinition = creature.definition
	for ability: Variant in [def.attack_ability, def.defense_ability, def.passive_ability]:
		var ab: CardAbility = ability as CardAbility
		if ab != null and ab.keyword == &"RESEARCH":
			return true
	return false


## True if the creature has any non-damage combat action available to it — the question that decides
## whether it paints as an "ability" attacker rather than a plain one.
static func creature_has_nondamage_ability(creature: TCGCardInstance) -> bool:
	if creature == null:
		return false
	return creature_has_heal_ability(creature) \
		or creature_has_research_ability(creature) \
		or creature.has_intrinsic_keyword(&"GRAVE_ROB") \
		or attacker_has_recycle(creature)


## True if the attacker has a RESEARCH ability AND a friendly Icon it could empower is on the board
## (awake / targetable). Used to decide whether clicking the Scholar directs research vs toggles attack.
static func attacker_has_research_target(attacker: TCGCardInstance, board_state: TCGBoardState) -> bool:
	if not creature_has_research_ability(attacker):
		return false
	if board_state == null:
		return false
	for ally: TCGCardInstance in board_state.get_all_creatures(true):
		if ally == attacker or not ally.is_alive():
			continue
		if ally.definition.card_class != Constants.CardClass.ICON:
			continue
		if not ally.is_targetable_by(true):
			continue
		return true
	return false


## True if the attacker has a useful combat action that does NOT require an enemy creature:
## raising a creature via Conjure Minion (GRAVE_ROB), recycling from a graveyard, or healing an
## injured ally (HEAL in either stance INCLUDING an equipped weapon's element — checked stance-
## independently, since the player can toggle stance to use the heal ability after selecting the
## creature; see creature_has_heal_ability).
static func attacker_has_ally_or_graveyard_action(attacker: TCGCardInstance, board_state: TCGBoardState) -> bool:
	if board_state == null:
		return false
	# Conjure Minion — raise from the opponent's graveyard.
	if attacker.has_intrinsic_keyword(&"GRAVE_ROB") and GraveyardResolver.can_conjure_from_graveyard(board_state, true):
		return true
	# Recycle / Re-use — return a card from either graveyard to hand (needs hand space to land).
	if attacker_has_recycle(attacker) \
			and GraveyardResolver.can_recycle_from_graveyard(board_state, attacker.has_intrinsic_keyword(&"REUSE")) \
			and GraveyardResolver.can_receive_recycled_card(board_state, true):
		return true
	# Heal — only relevant if this creature actually has a HEAL ability and an injured ally exists.
	if creature_has_heal_ability(attacker):
		for ally: TCGCardInstance in board_state.get_all_creatures(true):
			if ally == attacker or not ally.is_alive():
				continue
			if ally.definition.living_type == Constants.LivingType.MECH:
				continue
			if ally.current_hp < ally.max_hp:
				return true
	# Research (Tutelage) — relevant if this creature has a RESEARCH ability and a friendly Icon
	# is available to empower.
	if attacker_has_research_target(attacker, board_state):
		return true
	return false


## True when a creature that has already acted may still dive back into BURROW.
##
## It does not reopen the exploit the post-attack lock exists to stop. Diving costs the creature
## the rest of its combat: BURROW blocks attacking, so the moment it is back in DEFENSE it cannot
## swing again with the sub-turn count it earned in ATTACK stance. A creature WITHOUT a stance-gated
## BURROW would gain the defense ability's shield for free after swinging, so it stays locked.
##
## can_release_burrow() is a pure question about the card definition — which ability the keyword is
## printed on — despite living beside the AI's risk math; the engine's own dive branch calls it too.
static func can_reburrow_after_acting(creature: TCGCardInstance) -> bool:
	return creature.stance == Constants.Stance.ATTACK and AIBurrowPlanner.can_release_burrow(creature)


## The default attack toggle for a creature entering the arrow preview. Plain attackers default ON
## (their face tracers show immediately). A creature whose CURRENT attack is a heal defaults OFF —
## its heal is the point, and the direct-attack paths refuse to send a HEAL swing at the face
## anyway — as does a Scholar (RESEARCH). Read live via creature_attacks_with_heal, so a healer
## carrying a fire staff defaults ON (it really is a damage attacker now) and a fighter carrying a
## heal staff defaults OFF. GRAVE_ROB / RECYCLE creatures keep a normal damage attack → ON.
static func default_attack_toggle(creature: TCGCardInstance) -> bool:
	return can_attack_face(creature) and not creature_has_research_ability(creature)
