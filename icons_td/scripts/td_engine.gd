## TDEngine — the IconsTD simulation: grid layout, wave spawning, creep movement,
## tower targeting/firing, ward slow bubbles, the Essence economy, and win/lose state.
##
## Pure simulation (RefCounted, not in the scene tree). TDField drives it by calling
## update(delta) each frame and reads its state to render; the battle controller listens
## to its signals to drive the HUD. All combat math is delegated to the shared Icons &
## Minions pipeline through TDTower / TDEnemy, so IconsTD never re-implements elements,
## resistances, or damage-over-time.
class_name TDEngine
extends RefCounted

signal essence_changed(amount: int)
signal base_hp_changed(amount: int)
signal wave_changed(index: int, total: int)
signal status_message(text: String)
signal towers_changed
signal level_won
signal level_lost

## Visual lifetime (seconds) of a projectile tracer / spell ring.
const PROJECTILE_LIFE: float = 0.18
## Essence granted per creep killed (wave-completion bonuses come from the wave's reward).
const KILL_ESSENCE: int = 1

# --- Level / layout ---------------------------------------------------------
var level: Dictionary = {}
var cols: int = 12
var rows: int = 8
var cell_size: float = 48.0
var origin: Vector2 = Vector2.ZERO

var _path_cells: Array[Vector2i] = []
var _path_cell_set: Dictionary = {}      # Vector2i → true, for O(1) path tests
var _path_points: Array[Vector2] = []    # world centres of each path cell

# --- Runtime state ----------------------------------------------------------
var essence: int = 0
var base_hp: int = 20
var towers: Array[TDTower] = []
var enemies: Array[TDEnemy] = []
var projectiles: Array[Dictionary] = []

var _waves: Array = []
var wave_index: int = -1                  # -1 before the first wave starts
var _wave_active: bool = false
var _spawn_remaining: int = 0
var _spawn_timer: float = 0.0
var _current_wave: Dictionary = {}

var game_over: bool = false
var won: bool = false
var kills: int = 0

# --- Enemy resolution pools (built once from the S25 card pool) --------------
var _minion_pool_by_rarity: Dictionary = {}   # Rarity → Array[CardDefinition]
var _icon_pool: Array[CardDefinition] = []

# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

func setup(level_data: Dictionary) -> void:
	level = level_data
	cols = int(level.get("cols", 12))
	rows = int(level.get("rows", 8))
	base_hp = int(level.get("base_hp", 20))
	essence = int(level.get("start_essence", 8))
	_waves = level.get("waves", [])
	_path_cells.assign(level.get("path", []))
	_path_cell_set.clear()
	for c: Vector2i in _path_cells:
		_path_cell_set[c] = true
	_build_enemy_pools()

## Recomputes pixel layout for a given field size, centring the grid. Call on setup and
## whenever the field resizes. Rebuilds path world-points and re-pins tower positions.
func set_layout(field_size: Vector2) -> void:
	if cols <= 0 or rows <= 0:
		return
	cell_size = floorf(minf(field_size.x / float(cols), field_size.y / float(rows)))
	cell_size = maxf(cell_size, 8.0)
	var grid_w: float = cell_size * float(cols)
	var grid_h: float = cell_size * float(rows)
	origin = Vector2((field_size.x - grid_w) * 0.5, (field_size.y - grid_h) * 0.5)
	_path_points.clear()
	for c: Vector2i in _path_cells:
		_path_points.append(cell_to_world(c))
	for t: TDTower in towers:
		t.world_pos = cell_to_world(t.cell)

# ---------------------------------------------------------------------------
# Grid helpers
# ---------------------------------------------------------------------------

func cell_to_world(cell: Vector2i) -> Vector2:
	return origin + Vector2((float(cell.x) + 0.5) * cell_size, (float(cell.y) + 0.5) * cell_size)

func world_to_cell(pos: Vector2) -> Vector2i:
	var local: Vector2 = pos - origin
	return Vector2i(int(floorf(local.x / cell_size)), int(floorf(local.y / cell_size)))

func in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < cols and cell.y < rows

func is_path_cell(cell: Vector2i) -> bool:
	return _path_cell_set.has(cell)

func is_occupied(cell: Vector2i) -> bool:
	for t: TDTower in towers:
		if t.cell == cell:
			return true
	return false

## A cell is buildable if it is on the grid, not on the path, and not already occupied.
func is_buildable(cell: Vector2i) -> bool:
	return in_bounds(cell) and not is_path_cell(cell) and not is_occupied(cell)

func get_path_points() -> Array[Vector2]:
	return _path_points

## Ordered path cells (entry → exit) — for per-cell rendering (TDField styles each path square).
func get_path_cells() -> Array[Vector2i]:
	return _path_cells

# --- Per-cell appearance (authored in the Map Editor; empty/unset → TDField defaults) -------------

## Per-cell color overrides keyed "x,y" → Color.
func cell_colors() -> Dictionary:
	return level.get("cell_colors", {})

## Per-cell texture overrides keyed "x,y" → res:// path String.
func cell_textures() -> Dictionary:
	return level.get("cell_textures", {})

## Map-wide default path color (alpha 0 = use TDField.COLOR_PATH).
func map_path_color() -> Color:
	return level.get("path_color", Color(0, 0, 0, 0))

## Map-wide default tower/build color (alpha 0 = use TDField.COLOR_BUILD).
func map_tower_color() -> Color:
	return level.get("tower_color", Color(0, 0, 0, 0))

# ---------------------------------------------------------------------------
# Waves
# ---------------------------------------------------------------------------

func total_waves() -> int:
	return _waves.size()

func is_wave_active() -> bool:
	return _wave_active

## True when the player may launch the next wave (idle between waves, game still going).
func can_start_wave() -> bool:
	return not game_over and not _wave_active and (wave_index + 1) < _waves.size()

## Starts the next wave. No-op if a wave is already running or none remain.
func start_next_wave() -> void:
	if not can_start_wave():
		return
	wave_index += 1
	_current_wave = _waves[wave_index]
	_spawn_remaining = int(_current_wave.get("count", 1))
	_spawn_timer = 0.0
	_wave_active = true
	wave_changed.emit(wave_index, _waves.size())
	status_message.emit("Wave %d / %d" % [wave_index + 1, _waves.size()])

# ---------------------------------------------------------------------------
# Tower placement
# ---------------------------------------------------------------------------

## Attempts to place an Icon tower on a cell. Returns true on success (cell buildable and
## the player can afford it). Spends Essence.
func try_place_tower(cell: Vector2i, card_def: CardDefinition) -> bool:
	if game_over or card_def == null or not is_buildable(cell):
		return false
	var cost: int = TDTower.cost_for(card_def)
	if essence < cost:
		status_message.emit("Not enough Essence (need %d)" % cost)
		return false
	var tower: TDTower = TDTower.new(card_def)
	tower.cell = cell
	tower.world_pos = cell_to_world(cell)
	towers.append(tower)
	_add_essence(-cost)
	towers_changed.emit()
	return true

## Sells the tower on a cell, refunding part of its cost. Returns true if one was removed.
func sell_tower(cell: Vector2i) -> bool:
	for i: int in range(towers.size()):
		if towers[i].cell == cell:
			var refund: int = int(floorf(float(towers[i].get_cost()) * 0.5))
			towers.remove_at(i)
			_add_essence(refund)
			towers_changed.emit()
			return true
	return false

func get_tower_at(cell: Vector2i) -> TDTower:
	for t: TDTower in towers:
		if t.cell == cell:
			return t
	return null

## Toggles the stance (ATTACK ⇄ DEFENSE) of the tower on a cell. Returns true if one was
## found and flipped. ATTACK towers fire on creeps; DEFENSE towers project a slow bubble.
func toggle_tower_stance(cell: Vector2i) -> bool:
	var t: TDTower = get_tower_at(cell)
	if t == null:
		return false
	t.toggle_stance()
	towers_changed.emit()
	return true

# ---------------------------------------------------------------------------
# Main update
# ---------------------------------------------------------------------------

func update(delta: float) -> void:
	if game_over:
		_advance_projectiles(delta)
		return
	_update_spawning(delta)
	_apply_ward_bubbles()
	_update_enemies(delta)
	_update_towers(delta)
	_advance_projectiles(delta)
	_cleanup_enemies()
	_check_wave_completion()

func _update_spawning(delta: float) -> void:
	if not _wave_active or _spawn_remaining <= 0:
		return
	_spawn_timer -= delta
	if _spawn_timer <= 0.0:
		_spawn_one()
		_spawn_remaining -= 1
		_spawn_timer = float(_current_wave.get("interval", 1.0))

func _spawn_one() -> void:
	var is_boss: bool = bool(_current_wave.get("boss", false))
	var rarity: int = int(_current_wave.get("rarity", Constants.Rarity.COMMON))
	var card_def: CardDefinition = _pick_creature(rarity, is_boss)
	if card_def == null:
		return
	var speed_cells: float = float(_current_wave.get("speed", 1.0 if is_boss else 1.7))
	var hp_mult: float = float(_current_wave.get("hp_mult", 1.0))
	var enemy: TDEnemy = TDEnemy.new(card_def, _path_points, speed_cells, hp_mult)
	enemy.leak_damage = 3 if is_boss else 1
	enemies.append(enemy)

func _apply_ward_bubbles() -> void:
	for e: TDEnemy in enemies:
		e.slow_pct = 0.0
	for t: TDTower in towers:
		if not t.has_slow():
			continue
		var radius: float = t.get_slow_radius_px(cell_size)
		var pct: float = t.get_slow_pct()
		var r_sq: float = radius * radius
		for e: TDEnemy in enemies:
			if e.world_pos.distance_squared_to(t.world_pos) <= r_sq:
				e.slow_pct = maxf(e.slow_pct, pct)

func _update_enemies(delta: float) -> void:
	for e: TDEnemy in enemies:
		if not e.is_alive():
			continue
		if e.tick_elements(delta):
			_on_enemy_killed(e)
			continue
		if e.advance(delta, cell_size):
			_leak(e)

func _update_towers(delta: float) -> void:
	for t: TDTower in towers:
		t.tick_cooldown(delta)
		# DEFENSE-stance towers hold and slow instead of firing (their ward bubble is applied
		# in _apply_ward_bubbles); only ATTACK-stance towers shoot.
		if not t.is_attacking() or not t.can_fire():
			continue
		var target: TDEnemy = _acquire_target(t)
		if target == null:
			continue
		_fire(t, target)
		t.reset_cooldown()

## Picks the most-advanced living creep within the tower's range ("first" targeting).
func _acquire_target(t: TDTower) -> TDEnemy:
	var range_sq: float = t.get_range_px(cell_size)
	range_sq *= range_sq
	var best: TDEnemy = null
	var best_progress: float = -1.0
	for e: TDEnemy in enemies:
		if not e.is_alive() or e.reached_end():
			continue
		if e.world_pos.distance_squared_to(t.world_pos) > range_sq:
			continue
		var p: float = e.get_path_progress()
		if p > best_progress:
			best_progress = p
			best = e
	return best

func _fire(t: TDTower, target: TDEnemy) -> void:
	var element: Constants.ElementType = t.get_element()
	var dmg: int = t.get_damage()
	var is_melee: bool = t.is_melee()
	var proc: int = t.get_proc_chance()
	var stacks: int = t.get_stack_count()

	var primary: Dictionary = target.apply_hit(dmg, element, is_melee, proc, stacks)
	if bool(primary.get("killed", false)):
		_on_enemy_killed(target)

	var splash_px: float = 0.0
	if t.has_splash():
		splash_px = t.get_splash_radius_px(cell_size)
		var splash_dmg: int = maxi(1, int(round(float(dmg) * TDTower.SPLASH_FRACTION)))
		var splash_sq: float = splash_px * splash_px
		for e: TDEnemy in enemies:
			if e == target or not e.is_alive():
				continue
			if e.world_pos.distance_squared_to(target.world_pos) <= splash_sq:
				var hit: Dictionary = e.apply_hit(splash_dmg, element, is_melee, proc, stacks)
				if bool(hit.get("killed", false)):
					_on_enemy_killed(e)

	projectiles.append({
		"from": t.world_pos,
		"to": target.world_pos,
		"color": Constants.ELEMENT_COLORS.get(element, Color.WHITE),
		"t": 0.0,
		"life": PROJECTILE_LIFE,
		"splash_px": splash_px,
		# Beam thickness (px) equals the hit's damage, so harder-hitting towers fire visibly
		# fatter beams. Floored at 1 so a 0-damage edge case still renders a hairline.
		"width": float(maxi(dmg, 1)),
	})
	t.kills += 1 if bool(primary.get("killed", false)) else 0

func _advance_projectiles(delta: float) -> void:
	var keep: Array[Dictionary] = []
	for p: Dictionary in projectiles:
		p["t"] = float(p["t"]) + delta
		if float(p["t"]) < float(p["life"]):
			keep.append(p)
	projectiles = keep

# ---------------------------------------------------------------------------
# Kills, leaks, cleanup, win/lose
# ---------------------------------------------------------------------------

func _on_enemy_killed(e: TDEnemy) -> void:
	# Guard against double-credit: mark via a sentinel on the instance.
	if e.has_meta("td_credited"):
		return
	e.set_meta("td_credited", true)
	kills += 1
	_add_essence(KILL_ESSENCE)

func _leak(e: TDEnemy) -> void:
	if e.has_meta("td_leaked"):
		return
	e.set_meta("td_leaked", true)
	base_hp = maxi(0, base_hp - e.leak_damage)
	base_hp_changed.emit(base_hp)
	if base_hp <= 0:
		_lose()

func _cleanup_enemies() -> void:
	var keep: Array[TDEnemy] = []
	for e: TDEnemy in enemies:
		if e.is_alive() and not e.reached_end():
			keep.append(e)
	enemies = keep

func _check_wave_completion() -> void:
	if game_over or not _wave_active:
		return
	if _spawn_remaining > 0 or not enemies.is_empty():
		return
	# Wave fully cleared.
	_wave_active = false
	_add_essence(int(_current_wave.get("reward", 0)))
	if (wave_index + 1) >= _waves.size():
		_win()
	else:
		status_message.emit("Wave cleared! Press Start for the next wave.")

func _win() -> void:
	if game_over:
		return
	game_over = true
	won = true
	status_message.emit("Victory!")
	level_won.emit()

func _lose() -> void:
	if game_over:
		return
	game_over = true
	won = false
	status_message.emit("The base has fallen...")
	level_lost.emit()

func _add_essence(amount: int) -> void:
	if amount == 0:
		return
	essence = maxi(0, essence + amount)
	essence_changed.emit(essence)

## Stars earned: 3 = no leaks, 2 = base above half, 1 = survived.
func compute_stars() -> int:
	if not won:
		return 0
	var max_hp: int = int(level.get("base_hp", 20))
	if base_hp >= max_hp:
		return 3
	if base_hp * 2 >= max_hp:
		return 2
	return 1

# ---------------------------------------------------------------------------
# Enemy pools — resolved from the shared S25 card database (no hard-coded ids)
# ---------------------------------------------------------------------------

func _build_enemy_pools() -> void:
	_minion_pool_by_rarity.clear()
	_icon_pool.clear()
	var all: Array = CardDatabase.query([Constants.Season.S25], [], &"")
	for card: CardDefinition in all:
		if card == null:
			continue
		match card.card_class:
			Constants.CardClass.MINION:
				var bucket: Array = _minion_pool_by_rarity.get(card.rarity, [])
				bucket.append(card)
				_minion_pool_by_rarity[card.rarity] = bucket
			Constants.CardClass.ICON:
				_icon_pool.append(card)

## Picks a creature definition for a wave entry. Bosses draw from the Icon pool; normal
## creeps draw from the minion pool at the requested rarity, falling back to any minion.
func _pick_creature(rarity: int, is_boss: bool) -> CardDefinition:
	if is_boss and not _icon_pool.is_empty():
		return _icon_pool[randi() % _icon_pool.size()]
	var bucket: Array = _minion_pool_by_rarity.get(rarity, [])
	if not bucket.is_empty():
		return bucket[randi() % bucket.size()]
	# Fall back to the nearest non-empty minion bucket, then any creature.
	for r: int in [Constants.Rarity.COMMON, Constants.Rarity.ODD, Constants.Rarity.RARE, Constants.Rarity.EXOTIC]:
		var b: Array = _minion_pool_by_rarity.get(r, [])
		if not b.is_empty():
			return b[randi() % b.size()]
	if not _icon_pool.is_empty():
		return _icon_pool[randi() % _icon_pool.size()]
	return null
