extends RefCounted
## Board columns are visual left-to-right for both seats. The identity column is never a creature.
const ICON_COLUMNS := [2, 3, 5, 6]
const SPLASH := 1
const SWEEP := 2
const FAN := 3
static func column(row: int, slot: int) -> int:
	return slot if row == Constants.BoardRow.FRONT else ICON_COLUMNS[slot]
static func occupant(board: TCGBoardState, side: bool, row: int, x: int) -> TCGCardInstance:
	var slots: Array = board.get_front_row(side) if row == Constants.BoardRow.FRONT else board.get_back_row(side)
	var index := x if row == Constants.BoardRow.FRONT else ICON_COLUMNS.find(x)
	return slots[index] as TCGCardInstance if index >= 0 and index < slots.size() else null
static func collateral(card: TCGCardInstance, actor: bool) -> bool:
	# Body Double prevents direct selection, not collateral. Hard hiding and spawn protection remain.
	return card != null and card.is_alive() and card.is_targetable_by(actor)
static func entries(board: TCGBoardState, center: TCGCardInstance, pattern: int, radius := 1, distance := 2, width := 3, direction := 1) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var pos := board.find_card_position(center)
	if pos.is_empty(): return out
	var row := int(pos.row); var x := column(row, int(pos.slot)); var side := bool(pos.is_player)
	out.append({"creature": center, "row": row, "slot": int(pos.slot), "distance": 0})
	var cells: Array[Vector2i] = []
	if pattern == SWEEP:
		for hop in range(1, clampi(distance, 0, 8) + 1): cells.append(Vector2i(row, x + hop * (-1 if direction < 0 else 1)))
	else:
		var extent := clampi(radius, 1, 8) if pattern == SPLASH else int(clampi(width, 1, 9) / 2)
		for hop in range(1, extent + 1):
			for sign_x in [-1, 1]: cells.append(Vector2i(row, x + hop * sign_x))
		if pattern == SPLASH:
			var other := Constants.BoardRow.BACK if row == Constants.BoardRow.FRONT else Constants.BoardRow.FRONT
			for dx in range(-(extent - 1), extent): cells.append(Vector2i(other, x + dx))
	for cell in cells:
		var card := occupant(board, side, cell.x, cell.y)
		if not collateral(card, not side): continue
		var found := board.find_card_position(card)
		out.append({"creature": card, "row": cell.x, "slot": int(found.slot), "distance": absi(cell.y - x) + (0 if cell.x == row else 1)})
	return out
static func momentum_candidates(board: TCGBoardState, pos: Dictionary) -> Array[TCGCardInstance]:
	var out: Array[TCGCardInstance] = []
	if pos.is_empty() or int(pos.row) != Constants.BoardRow.FRONT: return out
	var card := occupant(board, bool(pos.is_player), Constants.BoardRow.BACK, int(pos.slot))
	if collateral(card, not bool(pos.is_player)): out.append(card)
	return out
static func pattern(attacker: TCGCardInstance) -> int:
	var ability := attacker.get_active_ability()
	if ability != null and ability.damage_pattern > 0: return ability.damage_pattern
	return SPLASH if attacker.has_keyword(&"SPLASH") else SWEEP if attacker.has_keyword(&"SWEEP") else FAN if attacker.has_keyword(&"FAN") else 0
static func attack_entries(board: TCGBoardState, attacker: TCGCardInstance, target: TCGCardInstance, direction := 1) -> Array[Dictionary]:
	var ability := attacker.get_active_ability()
	return entries(board, target, pattern(attacker), ability.area_radius if ability != null and ability.damage_pattern > 0 else maxi(1, attacker.definition.splash_radius), ability.sweep_distance if ability != null else 2, ability.fan_width if ability != null else 3, direction)

static func best_direction(board: TCGBoardState, attacker: TCGCardInstance, target: TCGCardInstance) -> int:
	var ability := attacker.get_active_ability()
	if ability == null or pattern(attacker) != SWEEP: return 1
	var best := 1; var best_score := -1.0
	for direction in [1, -1]:
		var score := 0.0
		for entry in attack_entries(board, attacker, target, direction):
			var raw := maxi(0, attacker.get_effective_attack() - int(entry.distance) * ability.sweep_decay)
			var resolved: Dictionary = entry.creature.resolve_incoming_damage(attacker.get_active_element(), raw, attacker.get_active_attack_type() == Constants.AttackType.MELEE, attacker.get_active_attack_type())
			score += minf(float(resolved.get("damage", 0)), entry.creature.current_hp + entry.creature.current_shield)
		if score > best_score: best_score = score; best = direction
	return best

## Opposing front bodies occlude rays to the back rank. Source front/back depths are 1/0,
## defending front/back depths 2/3. Friendly bodies do not occlude outgoing attacks.
## At an exact boundary either open neighbouring cell supplies a clear diagonal lane.
static func has_line_of_sight(board: TCGBoardState, attacker: TCGCardInstance, target: TCGCardInstance) -> bool:
	var destination := board.find_card_position(target)
	if destination.is_empty() or int(destination.row) == Constants.BoardRow.FRONT:
		return true
	var defending_side: bool = bool(destination.is_player)
	var origin := board.find_card_position(attacker)
	if origin.is_empty():
		# Off-board analysis has no ray origin; do not promise a lane past an occupied front.
		for x: int in range(9):
			if _screens_lane(board, defending_side, x, attacker.controller_is_player): return false
		return true
	var origin_depth: int = 1 if int(origin.row) == Constants.BoardRow.FRONT else 0
	var denominator: int = 3 - origin_depth
	var numerator: int = column(int(origin.row), int(origin.slot)) + (2 - origin_depth) * column(int(destination.row), int(destination.slot))
	var nearest: int = (2 * numerator + denominator) / (2 * denominator)
	if 2 * numerator % (2 * denominator) == denominator:
		return not _screens_lane(board, defending_side, nearest - 1, attacker.controller_is_player) or not _screens_lane(board, defending_side, nearest, attacker.controller_is_player)
	return not _screens_lane(board, defending_side, nearest, attacker.controller_is_player)

static func _screens_lane(board: TCGBoardState, side: bool, x: int, actor: bool) -> bool:
	var card := occupant(board, side, Constants.BoardRow.FRONT, x)
	return card != null and card.is_alive() and card.can_be_targeted_by(actor)

## A fixed-column strike never jumps to another lane or the player identity. Taunt/fixation
## may prevent a strike but never redirect an order sideways. DIRECT cannot skip a near body.
static func forward_target(board: TCGBoardState, actor: TCGCardInstance) -> TCGCardInstance:
	var origin := board.find_card_position(actor)
	if origin.is_empty(): return null
	var x := column(int(origin.row), int(origin.slot))
	for rank: int in [Constants.BoardRow.FRONT, Constants.BoardRow.BACK]:
		var target := occupant(board, not actor.controller_is_player, rank, x)
		if target == null or not target.is_alive() or not target.can_be_targeted_by(actor.controller_is_player): continue
		return target if target in board.get_ordinary_attack_targets(actor, actor.controller_is_player) else null
	return null

static func can_take_order(creature: TCGCardInstance) -> bool:
	if creature != null and creature.net_display: return creature.net_order_ready
	return creature != null and creature.is_alive() and creature.creature_state == Constants.CreatureState.AWAKE and not creature.environment_protected and not creature.is_frozen and not creature.has_active_stance_keyword(&"UNTARGETABLE") and creature.get_effective_speed() > 0

static func ordered_actors(board: TCGBoardState, side: bool, beasts_only := false) -> Array[TCGCardInstance]:
	var result: Array[TCGCardInstance] = []
	for row: Array in [board.get_front_row(side), board.get_back_row(side)]:
		for creature: TCGCardInstance in row:
			if not can_take_order(creature): continue
			if beasts_only and creature.definition.subclass.to_lower() != "beast": continue
			result.append(creature)
	return result

## Formation is sampled before the hit. A lethal primary never cancels follow-through.
static func adjacent_friend_count(board: TCGBoardState, target: TCGCardInstance) -> int:
	var pos := board.find_card_position(target)
	if pos.is_empty(): return 0
	var count := 0
	for ally: TCGCardInstance in board.get_adjacent_creatures(target):
		var other := board.find_card_position(ally)
		if ally.is_alive() and ally.controller_is_player == target.controller_is_player and not other.is_empty() and absi(column(int(other.row), int(other.slot)) - column(int(pos.row), int(pos.slot))) == 1: count += 1
	return count

static func cancels_momentum(board: TCGBoardState, target: TCGCardInstance) -> bool:
	return target != null and target.is_alive() and target.has_keyword(&"MOMENTUM_CANCEL") and adjacent_friend_count(board, target) >= maxi(1, target.get_keyword_count(&"MOMENTUM_CANCEL"))
