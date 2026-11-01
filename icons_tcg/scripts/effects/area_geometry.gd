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
	var columns: Array = [3, 5] if int(pos.slot) == 4 else [int(pos.slot)]
	for x: int in columns:
		var card := occupant(board, bool(pos.is_player), Constants.BoardRow.BACK, x)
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
