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
## Emitted once per resolved tower hit (primary + each splash target) carrying the field-local
## from/to positions, the firing tower's cosmetic look (shape / vfx_scale / attack_type) and the full
## damage breakdown (damage, dodged, immune, heal, hp_lost, shield_absorbed, resisted, stunned, crit).
## TDField listens and drives the shared Icons & Minions tracer + floating-combat-text overlays from
## it, so the simulation never renders projectiles itself, and TDBattleAudioPresenter turns the same
## payload into the element hit sound.
signal hit_landed(info: Dictionary)
## Emitted once per creep death, whatever killed it — a tower hit OR an element damage-over-time tick
## (which lands nowhere near hit_landed). Carries the field-local death position and whether it was a
## boss (icon) creep, so presenters don't have to re-derive either from the corpse.
signal creep_killed(pos: Vector2, is_boss: bool)
## Emitted when a creep reaches the base and takes leak_damage off it, carrying the creep's active
## element and the HP it cost. The IconsTD counterpart of the card game's direct_damage_dealt: the
## element is what the base was hit WITH, so the leak sounds like the creep that caused it.
signal base_leaked(element: Constants.ElementType, damage: int)
## Emitted when a placed tower gains a level from earned XP (field-local position + the new level), so
## TDField can float a rarity-coloured "LV N" note on it. Tower stats update through towers_changed.
signal tower_leveled(pos: Vector2, new_level: int)

# Tuning (kill essence, splash fraction, tick interval, …) lives in the Constants facade as
# Constants.TD_* (autoloads/constants/tower_defense_constants.gd).

# --- Level / layout ---------------------------------------------------------
var map_def: TDMapDef = null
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

# Wave scheduling (the queue, the active wave, the spawn cadence) lives in TDWaveDirector; the
# engine spawns the creeps it schedules and owns win/lose. wave_index stays readable as
# engine.wave_index for the HUD.
var _wave_director: TDWaveDirector = TDWaveDirector.new()
var wave_index: int:
	get:
		return _wave_director.wave_index

var game_over: bool = false
var won: bool = false
var kills: int = 0

# Resolves wave creatures from the shared S25 card database (no hard-coded ids).
var _enemy_pool: TDEnemyPool = TDEnemyPool.new()

# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

func setup(def: TDMapDef) -> void:
	map_def = def
	cols = def.cols
	rows = def.rows
	base_hp = def.base_hp
	essence = def.start_essence
	_wave_director.setup(def.waves)
	_path_cells.assign(def.path)
	_path_cell_set.clear()
	for c: Vector2i in _path_cells:
		_path_cell_set[c] = true
	# Each map draws its creeps from a single guild (def.creep_faction; -1 = any) so a level fields one
	# faction's roster end to end — Imperial, then Mages, etc. The pool falls back to unfiltered if the
	# faction has no S25 creatures.
	_enemy_pool.build(def.creep_faction)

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
	return map_def.cell_colors if map_def != null else {}

## Per-cell texture overrides keyed "x,y" → res:// path String.
func cell_textures() -> Dictionary:
	return map_def.cell_textures if map_def != null else {}

## Map-wide default path color (alpha 0 = use TDPalette.PATH).
func map_path_color() -> Color:
	return map_def.path_color if map_def != null else Color(0, 0, 0, 0)

## Map-wide default tower/build color (alpha 0 = use TDPalette.BUILD).
func map_tower_color() -> Color:
	return map_def.tower_color if map_def != null else Color(0, 0, 0, 0)

# ---------------------------------------------------------------------------
# Waves
# ---------------------------------------------------------------------------

func total_waves() -> int:
	return _wave_director.total()

func is_wave_active() -> bool:
	return _wave_director.is_active()

## True when the player may launch the next wave (idle between waves, game still going).
func can_start_wave() -> bool:
	return not game_over and _wave_director.can_start()

## Starts the next wave. No-op if a wave is already running or none remain.
func start_next_wave() -> void:
	if game_over:
		return
	var wave: Dictionary = _wave_director.start_next()
	if wave.is_empty():
		return
	wave_changed.emit(_wave_director.wave_index, _wave_director.total())
	status_message.emit("Wave %d / %d" % [_wave_director.wave_index + 1, _wave_director.total()])

# ---------------------------------------------------------------------------
# Tower placement
# ---------------------------------------------------------------------------

## Essence cost of the NEXT tower to place. Escalates with the board: TOWER_COST_BASE for the first
## tower, then +TOWER_COST_STEP for each tower already deployed (100 → 150 → 200 → …). Selling drops
## the field count, so the next placement is cheaper again. The HUD palette reads this to price + grey
## the Icons, and try_place_tower banks it on the placed tower (paid_cost) for the sell refund.
func next_tower_cost() -> int:
	return Constants.TD_TOWER_COST_BASE + Constants.TD_TOWER_COST_STEP * towers.size()

## Attempts to place an Icon tower on a cell. Returns true on success (cell buildable and
## the player can afford it). Spends Essence.
func try_place_tower(cell: Vector2i, card_def: CardDefinition) -> bool:
	if game_over or card_def == null or not is_buildable(cell):
		return false
	# One of each Icon per match: an Icon already on the field can't be deployed again (sell it to
	# free the slot). With the 8-Icon roster this caps the field at 8 towers at any one time.
	if has_tower_with_card(card_def):
		status_message.emit("%s is already deployed" % card_def.card_name)
		return false
	var cost: int = next_tower_cost()
	if essence < cost:
		status_message.emit("Not enough Essence (need %d)" % cost)
		return false
	var tower: TDTower = TDTower.new(card_def)
	tower.cell = cell
	tower.world_pos = cell_to_world(cell)
	tower.paid_cost = cost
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

## True if an Icon built from this card is already on the field (one of each Icon per match).
func has_tower_with_card(card_def: CardDefinition) -> bool:
	if card_def == null:
		return false
	for t: TDTower in towers:
		if t.definition != null and t.definition.id == card_def.id:
			return true
	return false

## The set of card_ids currently deployed (card_id → true), so the tower palette can disable the
## Icons already on the field (they can't be placed again until sold).
func placed_card_ids() -> Dictionary:
	var out: Dictionary = {}
	for t: TDTower in towers:
		if t.definition != null:
			out[t.definition.id] = true
	return out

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
		return
	_update_spawning(delta)
	_update_enemies(delta)
	_update_towers(delta)
	_cleanup_enemies()
	_check_wave_completion()

func _update_spawning(delta: float) -> void:
	# The director owns the cadence; it returns the next creep's spec dict when one is due (a wave is
	# now a sequence of groups — minions then any icons — flattened into a per-creep spawn queue).
	var spec: Dictionary = _wave_director.tick(delta)
	if not spec.is_empty():
		_spawn_one(spec)

func _spawn_one(spec: Dictionary) -> void:
	var is_boss: bool = bool(spec.get("boss", false))
	var rarity: int = int(spec.get("rarity", Constants.Rarity.COMMON))
	var card_def: CardDefinition = _enemy_pool.pick(rarity, is_boss)
	if card_def == null:
		return
	var speed_cells: float = float(spec.get("speed", 1.0 if is_boss else 1.7))
	var hp_mult: float = float(spec.get("hp_mult", 1.0))
	var enemy: TDEnemy = TDEnemy.new(card_def, _path_points, speed_cells, hp_mult)
	enemy.leak_damage = 3 if is_boss else 1
	enemy.is_boss = is_boss
	enemies.append(enemy)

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
		# Towers fire in BOTH stances now — the stance reshapes damage/control (see TDTower), not
		# whether the tower shoots. Just gate on the fire cooldown.
		if not t.can_fire():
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
	# Damage triangle: MELEE towers roll a stance-dependent STUN on each hit; RANGED towers roll a
	# stance-dependent CRIT (+50% damage). Crit is rolled once for the whole shot so the splash
	# inherits the boosted damage; the stun chance is rolled per target inside apply_hit.
	var stun_chance: float = t.get_stun_chance()
	var crit_chance: float = t.get_crit_chance()
	var is_crit: bool = crit_chance > 0.0 and randf() < crit_chance
	if is_crit:
		dmg = maxi(1, int(round(float(dmg) * Constants.TD_CRIT_DAMAGE_MULT)))

	# Capture the impact point before the hit (a killed creep is cleaned up later, but its world_pos
	# stays valid this frame) so the tracer + floating number land on the square the creep occupied.
	var impact: Vector2 = target.world_pos
	var shape: int = t.get_projectile_shape()
	var vfx_scale: float = t.get_vfx_scale()
	# The tower's damage type picks the tracer silhouette (MELEE bar / RANGED darts / SPELL wave).
	# It is the SAME get_attack_type() the damage triangle above keys off, so what the tracer draws is
	# what the shot actually rolled — a stun-rolling melee tower can never draw as a spell.
	var attack_type: int = int(t.get_attack_type())
	var primary: Dictionary = target.apply_hit(dmg, element, is_melee, proc, stacks, stun_chance)
	_emit_hit(t.world_pos, impact, element, primary, is_crit, shape, vfx_scale, attack_type)
	_award_tower_damage_xp(t, primary)
	if bool(primary.get("killed", false)):
		_on_enemy_killed(target)
		t.kills += 1
		_level_tower(t, t.add_kill_xp())

	if t.has_splash():
		var splash_px: float = t.get_splash_radius_px(cell_size)
		var splash_dmg: int = maxi(1, int(round(float(dmg) * Constants.TD_SPLASH_FRACTION)))
		var splash_sq: float = splash_px * splash_px
		for e: TDEnemy in enemies:
			if e == target or not e.is_alive():
				continue
			if e.world_pos.distance_squared_to(impact) <= splash_sq:
				var splash_impact: Vector2 = e.world_pos
				var hit: Dictionary = e.apply_hit(splash_dmg, element, is_melee, proc, stacks, stun_chance)
				# Splash radiates from the primary impact to each neighbour, mirroring the card game.
				# The CRIT callout stays on the primary target to keep the splash numbers uncluttered.
				_emit_hit(impact, splash_impact, element, hit, false, shape, vfx_scale, attack_type)
				_award_tower_damage_xp(t, hit)
				if bool(hit.get("killed", false)):
					_on_enemy_killed(e)
					t.kills += 1
					_level_tower(t, t.add_kill_xp())

## Packages a resolved hit's positions + breakdown and emits hit_landed for the field overlays.
## `crit` flags a RANGED critical shot so the field floats a CRIT callout on the target.
## `attack_type` is a Constants.AttackType (-1 = the overlay's classic arrow) picking the tracer
## silhouette, so an IconsTD zap reads as the same melee bar / dart run / spell wave the card game
## draws for that damage type. Cosmetic only.
func _emit_hit(from: Vector2, to: Vector2, element: Constants.ElementType, hit: Dictionary, crit: bool = false, shape: int = ProjectileShape.Kind.BOLT, vfx_scale: float = 1.0, attack_type: int = -1) -> void:
	var info: Dictionary = hit.duplicate()
	info["from"] = from
	info["to"] = to
	info["element"] = element
	info["crit"] = crit
	info["shape"] = shape
	info["vfx_scale"] = vfx_scale
	info["attack_type"] = attack_type
	hit_landed.emit(info)

## Banks XP on `t` for the damage a hit actually inflicted (HP lost + shield absorbed), leveling it up
## if the award crosses a threshold. Called for both the primary hit and each splash hit.
func _award_tower_damage_xp(t: TDTower, hit: Dictionary) -> void:
	var dealt: int = int(hit.get("hp_lost", 0)) + int(hit.get("shield_absorbed", 0))
	if dealt > 0:
		_level_tower(t, t.add_damage_xp(dealt))

## Announces a tower level-up (when `gained` > 0): a float on the board + a tower refresh so the HUD /
## info popup pick up the higher stats.
func _level_tower(t: TDTower, gained: int) -> void:
	if gained <= 0:
		return
	tower_leveled.emit(t.world_pos, t.level)
	towers_changed.emit()

# ---------------------------------------------------------------------------
# Kills, leaks, cleanup, win/lose
# ---------------------------------------------------------------------------

func _on_enemy_killed(e: TDEnemy) -> void:
	# Guard against double-credit: mark via a sentinel on the instance.
	if e.has_meta("td_credited"):
		return
	e.set_meta("td_credited", true)
	kills += 1
	creep_killed.emit(e.world_pos, e.is_boss)
	_add_essence(_kill_essence(e.is_boss))

## Essence a killed creep pays, scaling every TD_KILL_ESSENCE_BLOCK_WAVES (10) waves: a minion starts
## at TD_MINION_KILL_ESSENCE_BASE (1) and an icon (boss creep) at TD_ICON_KILL_ESSENCE_BASE (10), each
## stepping up per 10-wave block (+1 / +10) — so by wave 30 a minion pays 4 and an icon 40. wave_index
## is 0-based, so its 1-based wave number drives the block (wave 10 is the first step). A creep can only
## be killed during its own active wave, so wave_index is the wave it spawned in. The wave-clear bonus
## comes separately from the wave's reward.
func _kill_essence(is_boss: bool) -> int:
	var block: int = (wave_index + 1) / Constants.TD_KILL_ESSENCE_BLOCK_WAVES
	if is_boss:
		return Constants.TD_ICON_KILL_ESSENCE_BASE + Constants.TD_ICON_KILL_ESSENCE_PER_BLOCK * block
	return Constants.TD_MINION_KILL_ESSENCE_BASE + Constants.TD_MINION_KILL_ESSENCE_PER_BLOCK * block

func _leak(e: TDEnemy) -> void:
	if e.has_meta("td_leaked"):
		return
	e.set_meta("td_leaked", true)
	var leaked: int = mini(e.leak_damage, base_hp)
	base_hp = maxi(0, base_hp - e.leak_damage)
	base_hp_changed.emit(base_hp)
	base_leaked.emit(e.get_element(), leaked)
	if base_hp <= 0:
		_lose()

func _cleanup_enemies() -> void:
	var keep: Array[TDEnemy] = []
	for e: TDEnemy in enemies:
		if e.is_alive() and not e.reached_end():
			keep.append(e)
	enemies = keep

func _check_wave_completion() -> void:
	if game_over or not _wave_director.is_active():
		return
	if not _wave_director.spawn_done() or not enemies.is_empty():
		return
	# Wave fully cleared — grant its reward, then win or wait for the next.
	_add_essence(_wave_director.mark_cleared())
	if not _wave_director.has_more():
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
	var max_hp: int = map_def.base_hp if map_def != null else 20
	if base_hp >= max_hp:
		return 3
	if base_hp * 2 >= max_hp:
		return 2
	return 1
