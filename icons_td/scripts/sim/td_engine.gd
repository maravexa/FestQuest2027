## TD simulation: fixed-step movement/combat, validated loadout actions, spatial
## Specials, Essence and terminal results. TDField supplies elapsed simulation time.
## Card damage/healing/element helpers are shared; TD owns their real-time adapters.
class_name TDEngine
extends RefCounted

const SpecialRuntime = preload("res://icons_td/scripts/sim/td_special_runtime.gd")
const SpecialCatalog = preload("res://icons_td/scripts/sim/td_special_catalog.gd")
const FIXED_STEP: float = 1.0 / 60.0
const MAX_STEPS_PER_UPDATE: int = 240
const WorkMetrics = preload("res://shared/util/runtime_work_metrics.gd")
## Mobile scheduling retains pending simulation time; never drops fixed steps.
var simulation_budget_us: int = 2000 if OS.has_feature("mobile") else 0
var max_steps_per_update: int = 24 if OS.has_feature("mobile") else MAX_STEPS_PER_UPDATE
var _living_by_wave: Dictionary = {}

signal specials_changed
signal special_cast(info: Dictionary)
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

var debug_base_invulnerable: bool = false
var game_over: bool = false
var won: bool = false
var kills: int = 0
var match_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var loadout: Array[CardDefinition] = []
var corpses: Array[Dictionary] = []
var sacrificed_towers: Array[TDTower] = []
var special_state = SpecialRuntime.new()
var _time_carry: float = 0.0
var _boss_kills: int = 0
var _max_tower_level: int = 0
var _early_waves: int = 0
var _forfeited: bool = false
var _leaks: int = 0

# Resolves wave creatures from the shared card database (no hard-coded ids).
var _enemy_pool: TDEnemyPool = TDEnemyPool.new()

# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

func setup(def: TDMapDef, approved_loadout: Array[CardDefinition] = [], rng_seed: int = -1) -> void:
	towers.clear()
	enemies.clear()
	corpses.clear()
	sacrificed_towers.clear()
	game_over = false
	debug_base_invulnerable = false
	won = false
	kills = 0
	_boss_kills = 0
	_max_tower_level = 0
	_early_waves = 0
	_forfeited = false
	_leaks = 0
	_time_carry = 0.0
	special_state = SpecialRuntime.new()
	if rng_seed >= 0: match_rng.seed = rng_seed
	else: match_rng.randomize()
	loadout.clear()
	map_def = def
	cols = def.cols
	rows = def.rows
	base_hp = def.base_hp
	essence = def.start_essence
	_wave_director.setup(def.waves, def.endless)
	set_loadout(approved_loadout)
	_path_cells.assign(def.path)
	_path_cell_set.clear()
	for c: Vector2i in _path_cells:
		_path_cell_set[c] = true
	# Named commanders select their pillar deck; other maps use the season/faction pool.
	_enemy_pool.build(def.creep_faction, def.opponent_id, def.season)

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
	var old_points: Array[Vector2] = _path_points
	_path_points = []
	for c: Vector2i in _path_cells:
		_path_points.append(cell_to_world(c))
	for t: TDTower in towers + sacrificed_towers:
		t.world_pos = cell_to_world(t.cell)
	if not old_points.is_empty():
		for enemy: TDEnemy in enemies:
			enemy.reproject_path(_path_points)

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

## A wave may overlap survivors once the current spawn queue is exhausted.
func can_start_wave() -> bool:
	return not game_over and _wave_director.can_start()

func early_wave_bonus() -> int:
	if not can_start_wave(): return 0
	var survivors: int = 0
	for enemy: TDEnemy in enemies:
		if enemy.is_alive() and not enemy.reached_end(): survivors += 1
	return mini(Constants.TD_EARLY_WAVE_BONUS_CAP, survivors * Constants.TD_EARLY_WAVE_BONUS_PER_CREEP)

func wave_label() -> String:
	var shown: int = maxi(0, wave_index + 1)
	return "WAVE %d · ENDLESS" % shown if map_def.endless else "WAVE %d / %d" % [shown, total_waves()]

func start_next_wave() -> bool:
	if not loadout.any(func(card: CardDefinition) -> bool: return card.card_class == Constants.CardClass.ICON):
		status_message.emit("Choose at least one Icon before starting")
		return false
	if not can_start_wave(): return false
	var bonus: int = early_wave_bonus()
	var wave: Dictionary = _wave_director.start_next()
	if wave.is_empty(): return false
	if bonus > 0:
		_early_waves += 1
		_add_essence(bonus)
		status_message.emit("Early wave: +%d Essence. Surviving creeps remain in play." % bonus)
	specials_changed.emit()
	wave_changed.emit(wave_index, total_waves())
	status_message.emit(wave_label())
	return true

# ---------------------------------------------------------------------------
# Tower placement
# ---------------------------------------------------------------------------

## Essence cost of the NEXT tower to place. Escalates with the board: TOWER_COST_BASE for the first
## tower, then +TOWER_COST_STEP for each tower already deployed (100 → 150 → 200 → …). Selling drops
## the field count, so the next placement is cheaper again. The HUD palette reads this to price + grey
## the Icons, and try_place_tower banks it on the placed tower (paid_cost) for the sell refund.
func next_tower_cost() -> int:
	return Constants.TD_TOWER_COST_BASE + Constants.TD_TOWER_COST_STEP * icon_count()

## Attempts to place an Icon tower on a cell. Returns true on success (cell buildable and
## the player can afford it). Spends Essence.
func try_place_tower(cell: Vector2i, card_def: CardDefinition) -> bool:
	if game_over or card_def == null or not is_buildable(cell) or card_def.card_class != Constants.CardClass.ICON or not has_loadout_card(card_def) or icon_count() >= 4:
		return false
	for sacrificed: TDTower in sacrificed_towers:
		if sacrificed.definition.id == card_def.id and int(sacrificed.get_meta("sacrificed_wave", -1)) == wave_index:
			status_message.emit("Use Regrowth to restore this sacrificed Icon")
			return false
	# One of each Icon per match: an Icon already on the field can't be deployed again (sell it to
	# free the slot). Permanent Icon towers are capped separately from temporary support.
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
	_max_tower_level = maxi(_max_tower_level, tower.level)
	_add_essence(-cost)
	towers_changed.emit()
	return true

## Sells the tower on a cell, refunding part of its cost. Returns true if one was removed.
func sell_tower(cell: Vector2i) -> bool:
	if game_over: return false
	for i: int in range(towers.size()):
		if towers[i].cell == cell and not towers[i].is_support:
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
## found and flipped. Both stances fire with their corresponding combat profile.
func toggle_tower_stance(cell: Vector2i) -> bool:
	if game_over: return false
	var t: TDTower = get_tower_at(cell)
	if t == null:
		return false
	if not t.toggle_stance():
		status_message.emit("Stance ready in %.1f s" % t.stance_switch_remaining)
		return false
	towers_changed.emit()
	return true

# ---------------------------------------------------------------------------
# Main update
# ---------------------------------------------------------------------------

func update(delta: float) -> void:
	if game_over or delta <= 0.0 or not is_finite(delta):
		return
	var started := Time.get_ticks_usec()
	_time_carry += delta
	var steps: int = 0
	while _time_carry + 0.0000001 >= FIXED_STEP and steps < maxi(1, max_steps_per_update) and not game_over:
		_time_carry -= FIXED_STEP
		steps += 1
		_update_step(FIXED_STEP)
		if simulation_budget_us > 0 and Time.get_ticks_usec() - started >= simulation_budget_us: break
	if WorkMetrics.enabled:
		WorkMetrics.record(&"td.update", Time.get_ticks_usec() - started, {"steps": steps, "pending_seconds": _time_carry, "enemies": enemies.size()})

func _update_step(delta: float) -> void:
	special_state.tick(self, delta)
	if game_over: return
	for index: int in range(corpses.size() - 1, -1, -1):
		corpses[index].age += delta
		if float(corpses[index].age) >= SpecialRuntime.CORPSE_SECONDS: corpses.remove_at(index)
	for index: int in range(towers.size() - 1, -1, -1):
		var previous_buffs: int = towers[index].timed_buffs.size()
		towers[index].tick_effects(delta)
		if previous_buffs != towers[index].timed_buffs.size(): towers_changed.emit()
		if towers[index].is_support and towers[index].remaining_lifetime <= 0.000001:
			towers.remove_at(index)
			towers_changed.emit()
	_update_spawning(delta)
	_update_enemies(delta)
	if game_over: return
	_update_towers(delta)
	if game_over: return
	_cleanup_enemies()
	_check_wave_completion(_living_by_wave)

func _update_spawning(delta: float) -> void:
	# The director owns the cadence; it returns the next creep's spec dict when one is due (a wave is
	# now a sequence of groups — minions then any icons — flattened into a per-creep spawn queue).
	var spec: Dictionary = _wave_director.tick(delta)
	if not spec.is_empty():
		_spawn_one(spec)

func _spawn_one(spec: Dictionary) -> void:
	var is_boss: bool = bool(spec.get("boss", false))
	var rarity: int = int(spec.get("rarity", Constants.Rarity.COMMON))
	var card_def: CardDefinition = _enemy_pool.pick(rarity, is_boss, match_rng)
	if card_def == null:
		return
	var speed_cells: float = float(spec.get("speed", 1.0 if is_boss else 1.7))
	var hp_mult: float = float(spec.get("hp_mult", 1.0))
	var enemy: TDEnemy = TDEnemy.new(card_def, _path_points, speed_cells, hp_mult, match_rng)
	enemy.leak_damage = 3 if is_boss else 1
	enemy.is_boss = is_boss
	enemy.set_meta("spawn_wave", int(spec.get("wave_index", wave_index)))
	enemies.append(enemy)

func _update_enemies(delta: float) -> void:
	for e: TDEnemy in enemies:
		if not e.is_alive():
			continue
		if e.tick_elements(delta):
			_on_enemy_killed(e, e.last_dot_cast_id)
			continue
		if e.advance(delta, cell_size):
			_leak(e)
			if game_over: return

func _update_towers(delta: float) -> void:
	for t: TDTower in towers:
		t.tick_cooldown(delta)
		# Towers fire in BOTH stances now — the stance reshapes damage/control (see TDTower), not
		# whether the tower shoots. Just gate on the fire cooldown.
		if not t.can_fire():
			continue
		if t.get_element() == Constants.ElementType.HEAL and special_state.base_missing_hp(self) > 0 and t.world_pos.distance_to(base_position()) <= t.get_range_px(cell_size) + TDEnemy.body_radius_px(cell_size):
			var healed: int = special_state.heal_base(self, t.heal_power())
			if healed > 0:
				_emit_hit(t.world_pos, base_position(), Constants.ElementType.HEAL, {"heal": healed, "damage": 0, "hp_lost": 0, "shield_absorbed": 0, "dodged": false, "immune": false, "killed": false}, false, t.get_projectile_shape(), t.get_vfx_scale(), t.get_attack_type(), t.get_authored_presentation(), true)
				t.reset_cooldown()
				continue
		var target: TDEnemy = _acquire_target(t)
		if target == null:
			continue
		_fire(t, target)
		if game_over: return
		t.reset_cooldown()

## Picks the most-advanced living creep whose body intersects the tower's range circle.
func _acquire_target(t: TDTower) -> TDEnemy:
	var range_px: float = t.get_range_px(cell_size)
	var best: TDEnemy = null
	var best_progress: float = -1.0
	for e: TDEnemy in enemies:
		if not e.is_alive() or e.reached_end():
			continue
		if t.get_element() == Constants.ElementType.HEAL and not e.inst.is_undead():
			continue
		if not e.overlaps_circle(t.world_pos, range_px, cell_size):
			continue
		var p: float = e.get_path_progress()
		if p > best_progress:
			best_progress = p
			best = e
	return best

func _fire(t: TDTower, target: TDEnemy) -> void:
	if game_over: return
	var element: Constants.ElementType = t.get_element()
	var dmg: int = t.heal_power() if element == Constants.ElementType.HEAL else t.get_damage()
	var is_melee: bool = t.is_melee()
	var proc: int = t.get_proc_chance()
	var stacks: int = t.get_stack_count()
	# Damage triangle: MELEE towers roll a stance-dependent STUN on each hit; RANGED towers roll a
	# stance-dependent CRIT (+50% damage). Crit is rolled once for the whole shot so the splash
	# inherits the boosted damage; the stun chance is rolled per target inside apply_hit.
	var stun_chance: float = 0.0 if element == Constants.ElementType.HEAL else t.get_stun_chance()
	var crit_chance: float = 0.0 if element == Constants.ElementType.HEAL else t.get_crit_chance()
	var is_crit: bool = crit_chance > 0.0 and match_rng.randf() < crit_chance
	var primary_dmg: int = dmg
	var execution: bool = t.execution_applies(target)
	if execution:
		primary_dmg = maxi(1, roundi(float(primary_dmg) * Constants.TD_EXECUTION_DAMAGE_MULT))
	if is_crit:
		dmg = maxi(1, int(round(float(dmg) * Constants.TD_CRIT_DAMAGE_MULT)))
		primary_dmg = maxi(1, roundi(float(primary_dmg) * Constants.TD_CRIT_DAMAGE_MULT))

	# Capture the impact point before the hit (a killed creep is cleaned up later, but its world_pos
	# stays valid this frame) so the tracer + floating number land on the square the creep occupied.
	var impact: Vector2 = target.world_pos
	var shape: int = t.get_projectile_shape()
	var vfx_scale: float = t.get_vfx_scale()
	# The tower's damage type picks the tracer silhouette (MELEE bar / RANGED darts / SPELL wave).
	# It is the SAME get_attack_type() the damage triangle above keys off, so what the tracer draws is
	# what the shot actually rolled — a stun-rolling melee tower can never draw as a spell.
	var attack_type: int = int(t.get_attack_type())
	var stun_seconds := t.stun_seconds_for_stance(t.stance)
	var primary: Dictionary = target.apply_hit(primary_dmg, element, is_melee, proc, stacks, stun_chance, attack_type, false, 0, stun_seconds)
	primary["execution"] = execution
	var presentation: Dictionary = t.get_authored_presentation()
	_emit_hit(t.world_pos, impact, element, primary, is_crit, shape, vfx_scale, attack_type, presentation, true)
	if game_over: return
	_apply_lifesteal(t, target, primary)
	_award_tower_damage_xp(t, primary)
	if bool(primary.get("killed", false)):
		_on_enemy_killed(target)
		t.kills += 1
		_level_tower(t, t.add_kill_xp())

	if t.has_splash():
		var splash_px: float = t.get_splash_radius_px(cell_size)
		var splash_dmg: int = maxi(1, int(round(float(dmg) * Constants.TD_SPLASH_FRACTION)))
		for e: TDEnemy in enemies:
			if e == target or not e.is_alive() or e.reached_end():
				continue
			if element == Constants.ElementType.HEAL and not e.inst.is_undead(): continue
			if e.overlaps_circle(impact, splash_px, cell_size):
				var splash_impact: Vector2 = e.world_pos
				var hit: Dictionary = e.apply_hit(splash_dmg, element, is_melee, proc, stacks, stun_chance, attack_type, false, 0, stun_seconds)
				# Splash radiates from the primary impact to each neighbour, mirroring the card game.
				# The CRIT callout stays on the primary target to keep the splash numbers uncluttered.
				_emit_hit(impact, splash_impact, element, hit, false, shape, vfx_scale, attack_type, presentation)
				if game_over: return
				_apply_lifesteal(t, e, hit)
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
func _emit_hit(from: Vector2, to: Vector2, element: Constants.ElementType, hit: Dictionary, crit: bool = false, shape: int = ProjectileShape.Kind.BOLT, vfx_scale: float = 1.0, attack_type: int = -1, presentation: Dictionary = {}, starts_shot: bool = false) -> void:
	var info: Dictionary = hit.duplicate()
	info["from"] = from
	info["to"] = to
	info["element"] = element
	info["crit"] = crit
	info["shape"] = presentation.get("shape", shape)
	info["vfx_scale"] = presentation.get("vfx_scale", vfx_scale)
	info["attack_type"] = attack_type
	info["tracer_particle_id"] = presentation.get("tracer_particle_id", &"")
	info["impact_particle_id"] = presentation.get("impact_particle_id", &"")
	info["sound_effect_id"] = presentation.get("sound_effect_id", &"")
	info["tracer_options"] = (presentation.get("tracer_options", {}) as Dictionary).duplicate()
	# A tower cast belongs to the primary delivery, never each splash recipient.
	# Specials own their once-only cue on special_cast, including delayed zones.
	info["cast_sound_id"] = presentation.get("cast_sound_id", &"") if starts_shot else &""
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
	_max_tower_level = maxi(_max_tower_level, t.level)
	if gained <= 0:
		return
	tower_leveled.emit(t.world_pos, t.level)
	towers_changed.emit()

# ---------------------------------------------------------------------------
# Kills, leaks, cleanup, win/lose
# ---------------------------------------------------------------------------

func _on_enemy_killed(e: TDEnemy, cast_id: int = 0) -> void:
	if game_over: return
	# Guard against double-credit: mark via a sentinel on the instance.
	if e.has_meta("td_credited"):
		return
	e.set_meta("td_credited", true)
	kills += 1
	if e.is_boss: _boss_kills += 1
	special_state.record_kill(cast_id)
	corpses.append({"definition": e.inst.definition, "center": (e.world_pos - origin) / cell_size, "age": 0.0, "consumed": false, "boss": e.is_boss})
	if corpses.size() > 128: corpses.pop_front()
	creep_killed.emit(e.world_pos, e.is_boss)
	_add_essence(special_state.earned_amount(_kill_essence(e.is_boss, int(e.get_meta("spawn_wave", wave_index))), 0.25 if e.bounty_bonus_remaining > 0.0 else 0.0))

## Kill rewards use the creep's originating wave, even after an early dispatch.
func _kill_essence(is_boss: bool, originating_wave: int = -1) -> int:
	var block: int = ((wave_index if originating_wave < 0 else originating_wave) + 1) / Constants.TD_KILL_ESSENCE_BLOCK_WAVES
	if is_boss:
		return Constants.TD_ICON_KILL_ESSENCE_BASE + Constants.TD_ICON_KILL_ESSENCE_PER_BLOCK * block
	return Constants.TD_MINION_KILL_ESSENCE_BASE + Constants.TD_MINION_KILL_ESSENCE_PER_BLOCK * block

func _leak(e: TDEnemy) -> void:
	if game_over: return
	if e.has_meta("td_leaked"):
		return
	e.set_meta("td_leaked", true)
	_leaks += 1
	var damage: int = 0 if debug_base_invulnerable else special_state.absorb_leak(self, e.effective_leak_damage())
	var leaked: int = mini(damage, base_hp)
	base_hp = maxi(0, base_hp - damage)
	base_hp_changed.emit(base_hp)
	base_leaked.emit(e.get_element(), leaked)
	if base_hp <= 0:
		_lose()

func _cleanup_enemies() -> void:
	_living_by_wave.clear()
	var write_index := 0
	for enemy: TDEnemy in enemies:
		if not enemy.is_alive() or enemy.reached_end(): continue
		enemies[write_index] = enemy
		write_index += 1
		var source: int = int(enemy.get_meta("spawn_wave", wave_index))
		_living_by_wave[source] = int(_living_by_wave.get(source, 0)) + 1
	enemies.resize(write_index)

func _check_wave_completion(living_counts: Variant = null) -> void:
	if game_over or not _wave_director.is_active(): return
	var living: Dictionary = {}
	if living_counts is Dictionary:
		living = living_counts
	else:
		# Direct callers need a fresh count; only the fixed-step path reuses cleanup's scan.
		for enemy: TDEnemy in enemies:
			if not enemy.is_alive() or enemy.reached_end(): continue
			var source: int = int(enemy.get_meta("spawn_wave", wave_index))
			living[source] = int(living.get(source, 0)) + 1
	var rewards: Array[int] = _wave_director.collect_cleared_rewards(living)
	for reward: int in rewards:
		_add_essence(special_state.earned_amount(reward))
	if rewards.is_empty(): return
	if not _wave_director.is_active():
		if not _wave_director.has_more(): _win()
		else: status_message.emit("Wave cleared! Press Space for the next wave.")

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
	if game_over or amount == 0:
		return
	essence = maxi(0, essence + amount)
	essence_changed.emit(essence)

## Stars earned: 3 = no leaks, 2 = base above half, 1 = survived.
func compute_stars() -> int:
	if not won:
		return 0
	var max_hp: int = map_def.base_hp if map_def != null else 20
	if _leaks == 0:
		return 3
	if base_hp * 2 >= max_hp:
		return 2
	return 1


## Launch accepts a policy-approved roster; the engine independently enforces class,
## season, distinct identity and caps at its action boundary.
func set_loadout(cards: Array[CardDefinition]) -> bool:
	if game_over or not towers.is_empty() or wave_index >= 0 or not special_state.unlocked.is_empty(): return false
	var accepted: Array[CardDefinition] = []
	var ids: Dictionary = {}
	var counts: Dictionary = {Constants.CardClass.ICON: 0, Constants.CardClass.SPECIAL: 0}
	for card: CardDefinition in cards:
		if card == null or card.id == &"" or ids.has(card.id) or not TDRosterPolicy.supports(card): return false
		if not counts.has(card.card_class): return false
		if card.card_class == Constants.CardClass.SPECIAL and not SpecialCatalog.supports(card): return false
		counts[card.card_class] += 1
		if int(counts[card.card_class]) > 4: return false
		accepted.append(card)
		ids[card.id] = true
	loadout = accepted
	return true

func has_loadout_card(card: CardDefinition) -> bool:
	if card == null: return false
	for registered: CardDefinition in loadout:
		if registered == card: return true
	return false

func icon_count() -> int:
	var count: int = 0
	for tower: TDTower in towers:
		if not tower.is_support: count += 1
	return count

func support_count() -> int:
	return towers.size() - icon_count()

func base_position() -> Vector2:
	return _path_points[-1] if not _path_points.is_empty() else cell_to_world(Vector2i(cols - 1, rows - 1))

func next_special_cost() -> int:
	return Constants.TD_SPECIAL_UNLOCK_BASE + Constants.TD_SPECIAL_UNLOCK_STEP * special_state.unlocked.size()

func try_unlock_special(card: CardDefinition) -> bool:
	if game_over or not has_loadout_card(card) or not SpecialCatalog.supports(card): return false
	if special_state.unlocked.has(card.id): return false
	if icon_count() == 0:
		status_message.emit("Place an Icon tower before buying a Special")
		return false
	var price: int = next_special_cost()
	if essence < price:
		status_message.emit("Need %d Essence to unlock %s" % [price, card.card_name])
		return false
	special_state.unlocked[card.id] = true
	_add_essence(-price)
	specials_changed.emit()
	status_message.emit("Unlocked %s · %.0fs cooldown" % [card.card_name, float(SpecialCatalog.describe(card).cooldown_seconds)])
	return true

func get_special_info(card: CardDefinition) -> Dictionary:
	var info: Dictionary = special_state.info(card, is_wave_active() and not game_over)
	info.cost = 0 if bool(info.get("unlocked", false)) else next_special_cost()
	info.unlock_blocked = not bool(info.get("unlocked", false)) and icon_count() == 0
	return info

func preview_special(card: CardDefinition, position: Vector2, aux: Dictionary = {}) -> Dictionary:
	return special_state.preview(self, card, position, aux)

func try_cast_special(card: CardDefinition, position: Vector2, aux: Dictionary = {}) -> bool:
	var result: Dictionary = special_state.cast(self, card, position, aux)
	if result.is_empty(): return false
	special_cast.emit(result)
	specials_changed.emit()
	return true

func get_base_status() -> Dictionary:
	return special_state.base_status(self)

func get_run_summary() -> Dictionary:
	return {"boss_kills": _boss_kills, "max_tower_level": _max_tower_level,
		"early_waves": _early_waves, "specials_unlocked": special_state.unlocked.size(), "forfeited": _forfeited,
		"distinct_specials_cast": special_state.cast_ids.duplicate(), "max_special_kills": special_state.max_cast_kills,
		"leaks": _leaks, "total_kills": kills, "cleared_waves": _wave_director.cleared_waves, "highest_wave": maxi(0, wave_index + 1)}

func forfeit() -> void:
	if game_over: return
	_forfeited = true
	_lose()

func _apply_lifesteal(tower: TDTower, target: TDEnemy, hit: Dictionary) -> void:
	if target.inst.is_undead() or int(hit.get("hp_lost", 0)) + int(hit.get("shield_absorbed", 0)) <= 0: return
	var amount: int = tower.lifesteal_amount()
	if amount > 0: special_state.heal_base(self, amount)
