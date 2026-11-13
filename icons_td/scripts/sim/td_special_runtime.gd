## TD-owned casting and real-time effect state. Callers pass the engine explicitly;
## no retained engine reference forms a RefCounted ownership cycle.
extends RefCounted

const Catalog = preload("res://icons_td/scripts/sim/td_special_catalog.gd")
const TDPresentation = preload("res://icons_td/scripts/render/td_authored_presentation.gd")
const CORPSE_SECONDS: float = 30.0
const SUPPORT_SECONDS: float = 15.0
const SUPPORT_CAP: int = 3
var unlocked: Dictionary = {}
var cooldowns: Dictionary = {}
var _prune_timer: float = 0.0
var base_buffs: Array[Dictionary] = []
var collection_buffs: Array[Dictionary] = []
var zones: Array[Dictionary] = []
var cast_records: Dictionary = {}
var cast_ids: Array[StringName] = []
var max_cast_kills: int = 0
var _next_cast: int = 0
var _earned_fraction: float = 0.0
var _leak_fraction: float = 0.0

func info(card: CardDefinition, active: bool) -> Dictionary:
	var data: Dictionary = Catalog.describe(card)
	if data.is_empty():
		return {"supported": false, "unlocked": false, "ready": false, "cost": 0, "radius_cells": 0.0, "cooldown_remaining": 0.0, "cooldown_seconds": 0.0, "description": "Unsupported TD Special"}
	data.supported = true
	data.unlocked = unlocked.has(card.id)
	data.cooldown_remaining = float(cooldowns.get(card.id, 0.0))
	data.ready = data.unlocked and data.cooldown_remaining <= 0.000001 and active
	return data

func preview(engine: Variant, card: CardDefinition, position: Vector2, aux: Dictionary = {}) -> Dictionary:
	var data: Dictionary = Catalog.describe(card)
	var out: Dictionary = {"valid": false, "reason": "Unsupported Special", "radius_cells": float(data.get("radius_cells", 0.0)), "enemies": [], "towers": [], "base": false, "needs_destination": false}
	if data.is_empty(): return out
	if engine.game_over: out.reason = "Match has ended"; return out
	if not engine.has_loadout_card(card): out.reason = "Special is not in this loadout"; return out
	if not engine.is_wave_active(): out.reason = "Start a wave before casting"; return out
	if not engine.in_bounds(engine.world_to_cell(position)): out.reason = "Aim inside the map"; return out
	if not unlocked.has(card.id): out.reason = "Unlock this Special first"; return out
	if float(cooldowns.get(card.id, 0.0)) > 0.000001: out.reason = "Special is cooling down"; return out
	var radius: float = float(data.radius_cells) * engine.cell_size
	for enemy: TDEnemy in engine.enemies:
		if enemy.is_alive() and not enemy.reached_end() and enemy.overlaps_circle(position, radius, engine.cell_size):
			out.enemies.append(enemy)
	for tower: TDTower in engine.towers:
		if tower.world_pos.distance_to(position) <= radius + engine.cell_size * 0.4:
			out.towers.append(tower)
	out.base = engine.base_position().distance_to(position) <= radius + TDEnemy.body_radius_px(engine.cell_size)
	match String(data.kind):
		"damage":
			if data.get("elemental_surge", false):
				out.towers = out.towers.filter(func(t: TDTower) -> bool: return t.element_for_stance(Constants.Stance.ATTACK) == int(data.element) or t.element_for_stance(Constants.Stance.DEFENSE) == int(data.element))
			else: out.towers = []
			out.base = out.base and data.has("ally_overheal")
			out.valid = not out.enemies.is_empty() or not out.towers.is_empty() or out.base
		"steal":
			out.towers = []
			out.base = false
			out.valid = not out.enemies.is_empty()
		"control":
			out.towers = []
			out.base = false
			out.enemies = out.enemies.filter(func(e: TDEnemy) -> bool: return e.inst.get_effective_living_type() != Constants.LivingType.MECH)
			out.valid = not out.enemies.is_empty()
		"dispel":
			out.towers = []
			out.base = false
			out.enemies = out.enemies.filter(func(e: TDEnemy) -> bool: return not e.positive_effects.is_empty())
			out.valid = not out.enemies.is_empty()
		"buff":
			out.towers = out.towers.filter(func(t: TDTower) -> bool: return _tower_eligible(t, data))
			if data.get("both_sides", false):
				out.enemies = out.enemies.filter(func(e: TDEnemy) -> bool: return _shadow_enemy(e))
			else: out.enemies = []
			out.base = out.base and _has_base_payload(data)
			out.valid = not out.towers.is_empty() or out.base or not out.enemies.is_empty()
		"defense", "economy":
			out.enemies = []
			out.towers = []
			out.valid = out.base
		"heal":
			out.enemies = []
			out.towers = []
			out.valid = out.base and (bool(data.get("cleanse_overheal", false)) or base_missing_hp(engine) > 0)
		"feast", "noxmist":
			out.towers = []
			out.valid = not out.enemies.is_empty() or out.base
		"ritual":
			out.enemies = []
			out.base = false
			out.towers = out.towers.filter(func(t: TDTower) -> bool: return not t.is_support)
			out.valid = not out.towers.is_empty()
			if out.valid: out.towers = [_nearest_tower(out.towers, position)]
		"recall":
			out.enemies = []
			out.base = false
			if aux.has("source_cell"):
				var source: TDTower = engine.get_tower_at(aux.source_cell)
				out.towers = [source] if source != null else []
				out.source_cell = aux.source_cell
				out.valid = source != null and not source.is_support and engine.is_buildable(engine.world_to_cell(position))
			else:
				out.towers = out.towers.filter(func(t: TDTower) -> bool: return not t.is_support)
				out.valid = not out.towers.is_empty()
				out.needs_destination = out.valid
				if out.valid:
					out.towers = [_nearest_tower(out.towers, position)]
					out.source_cell = out.towers[0].cell
		"grave", "necro":
			out.enemies = []
			out.towers = []
			out.base = false
			out.corpses = _corpses_in_circle(engine, position, radius, data.kind == "necro")
			out.valid = not out.corpses.is_empty()
			if data.kind == "necro":
				out.build_cells = _support_cells(engine, position, radius)
				out.valid = out.valid and engine.support_count() < SUPPORT_CAP and not out.build_cells.is_empty()
		"regrowth":
			out.enemies = []
			out.towers = []
			out.base = false
			out.sacrificed = []
			for tower: TDTower in engine.sacrificed_towers:
				if engine.cell_to_world(tower.cell).distance_to(position) <= radius and engine.is_buildable(tower.cell) and not engine.has_tower_with_card(tower.definition):
					out.sacrificed.append(tower)
			out.valid = not out.sacrificed.is_empty() and engine.icon_count() < 4
			if out.valid: out.towers = [out.sacrificed[0]]
	out.reason = "" if out.valid else "No eligible target in the circle"
	return out

func cast(engine: Variant, card: CardDefinition, position: Vector2, aux: Dictionary = {}) -> Dictionary:
	var selection: Dictionary = preview(engine, card, position, aux)
	if not selection.valid or selection.needs_destination: return {}
	var data: Dictionary = Catalog.describe(card)
	cooldowns[card.id] = float(data.cooldown_seconds)
	_next_cast += 1
	var cast_id: int = _next_cast
	cast_records[cast_id] = {"kills": 0, "card_id": card.id}
	if card.id not in cast_ids: cast_ids.append(card.id)
	_apply(engine, card, data, selection, position, cast_id)
	var presentation: Dictionary = TDPresentation.for_special(card, int(data.element))
	return {"card_id": card.id, "card_name": card.card_name, "position": position, "radius_cells": data.radius_cells, "targets_hit": selection.enemies.size() + selection.towers.size() + (1 if selection.base else 0), "kills": int(cast_records[cast_id].kills), "description": data.description,
		"element": int(data.element), "presents_on_hit": String(data.kind) in ["damage", "feast", "noxmist"],
		"tracer_particle_id": presentation.tracer_particle_id,
		"impact_particle_id": presentation.impact_particle_id,
		"sound_effect_id": presentation.sound_effect_id,
		"cast_sound_id": presentation.cast_sound_id,
		"shape": presentation.shape, "vfx_scale": presentation.vfx_scale,
		"tracer_options": presentation.tracer_options}

func _apply(engine: Variant, card: CardDefinition, data: Dictionary, selection: Dictionary, position: Vector2, cast_id: int) -> void:
	match String(data.kind):
		"damage":
			var primary: TDEnemy = null
			if data.has("splash_stacks"):
				for enemy: TDEnemy in selection.enemies:
					if primary == null or enemy.world_pos.distance_squared_to(position) < primary.world_pos.distance_squared_to(position): primary = enemy
			for enemy: TDEnemy in selection.enemies:
				var payload: Dictionary = data
				if data.has("splash_stacks") and enemy != primary:
					payload = data.duplicate(true)
					payload.damage = int(data.damage) / 2
					payload.stacks = int(data.splash_stacks)
				_damage(engine, card, payload, enemy, position, cast_id)
			if selection.base and data.has("ally_overheal"):
				_grant_base_buffer(engine, int(data.ally_overheal), 0, -1.0)
			if data.get("elemental_surge", false):
				for tower: TDTower in selection.towers:
					tower.add_timed_buff({"attack": 1, "proc": 100, "element": int(data.element)}, 5.0)
		"control":
			for enemy: TDEnemy in selection.enemies: enemy.apply_timed_stun(float(data.stun))
		"buff", "defense":
			for tower: TDTower in selection.towers:
				if _tower_eligible(tower, data): tower.add_timed_buff(_tower_values(data), float(data.seconds))
			if selection.base: _grant_base(engine, data)
			if data.get("both_sides", false):
				for enemy: TDEnemy in selection.enemies: enemy.add_positive_effect(2, 2, float(data.seconds))
			if data.has("ally_sp_bonus"):
				collection_buffs.append({"amount": float(data.ally_sp_bonus) * 0.25, "remaining": float(data.economy_turns) * 5.0})
		"economy": collection_buffs.append({"amount": float(data.collection_bonus), "remaining": float(data.collection_seconds)})
		"heal":
			if data.get("cleanse_overheal", false): _grant_base_buffer(engine, 1, 0, -1.0)
			elif data.get("heal_to_full", false): heal_base(engine, engine.map_def.base_hp)
			else: heal_base(engine, int(data.get("heal", 3)))
		"feast", "noxmist":
			var ability: CardAbility = card.get_special_ability()
			var zone: Dictionary = {"kind": data.kind, "center": (position - engine.origin) / engine.cell_size, "radius": data.radius_cells, "pulses": 3 if data.kind == "feast" else 2, "until_pulse": 0.0, "cast_id": cast_id,
				"shape": AbilityFx.shape_2d_for_ability(ability), "vfx_scale": ability.vfx_scale if ability != null else 1.0,
				"presentation": TDPresentation.for_special(card, int(data.element))}
			if data.kind == "noxmist" and selection.base:
				base_buffs.append({"dodge": 0.3, "remaining": 10.0})
			if data.kind == "feast":
				for enemy: TDEnemy in selection.enemies: enemy.apply_timed_stun(3.0)
			_pulse(engine, zone)
			zones.append(zone)
		"ritual":
			var tower: TDTower = _nearest_tower(selection.towers, position)
			engine.towers.erase(tower)
			tower.set_meta("sacrificed_wave", engine.wave_index)
			engine.sacrificed_towers.append(tower)
			var hp: int = tower.definition.hp
			var ability: CardAbility = tower.definition.attack_ability if tower.stance == Constants.Stance.ATTACK else tower.definition.defense_ability
			if ability != null: hp += ability.health_modifier
			collection_buffs.append({"amount": minf(1.0, float(maxi(1, hp)) * 0.25), "remaining": 5.0})
			engine.towers_changed.emit()
		"recall":
			var tower: TDTower = engine.get_tower_at(selection.source_cell)
			tower.cell = engine.world_to_cell(position)
			tower.world_pos = engine.cell_to_world(tower.cell)
			engine.towers_changed.emit()
		"regrowth":
			var tower: TDTower = selection.sacrificed[0]
			engine.sacrificed_towers.erase(tower)
			engine.towers.append(tower)
			tower.world_pos = engine.cell_to_world(tower.cell)
			engine.towers_changed.emit()
		"dispel":
			for enemy: TDEnemy in selection.enemies: enemy.dispel_positive_effects()
		"steal":
			for enemy: TDEnemy in selection.enemies: enemy.apply_timed_stun(1.0)
			engine._add_essence(mini(10, selection.enemies.size() * 2))
		"grave":
			var reward: int = 0
			for corpse: Dictionary in selection.corpses:
				if reward >= 20: break
				corpse.consumed = true
				reward = mini(20, reward + (10 if corpse.boss else 1))
			engine._add_essence(reward)
		"necro":
			var count: int = mini(mini(SUPPORT_CAP - engine.support_count(), selection.corpses.size()), selection.build_cells.size())
			for index: int in count:
				var corpse: Dictionary = selection.corpses[index]
				corpse.consumed = true
				var tower := TDTower.new(corpse.definition)
				tower.is_support = true
				tower.remaining_lifetime = SUPPORT_SECONDS
				tower.cell = selection.build_cells[index]
				tower.world_pos = engine.cell_to_world(tower.cell)
				engine.towers.append(tower)
			engine.towers_changed.emit()

func _damage(engine: Variant, card: CardDefinition, data: Dictionary, enemy: TDEnemy, center: Vector2, cast_id: int) -> void:
	var damage: int = int(data.get("damage", 0))
	var chance: int = int(data.get("stack_chance", 100))
	var distance: float = enemy.world_pos.distance_to(center) / engine.cell_size
	if data.has("splash_falloff"):
		var band: int = clampi(int(floorf(distance / (Catalog.MEDIUM / 3.0))), 0, 2)
		damage = int(data.splash_falloff[band])
		chance = 100 if band == 0 else 50
	elif card.id == &"bc_special_pyrotechnics" and distance > 1.0:
		damage = floori(float(damage) * 0.5)
	var hit: Dictionary = enemy.apply_hit(damage, data.element, int(data.attack_type) == Constants.AttackType.MELEE, chance if int(data.get("stacks", 0)) > 0 else 0, int(data.get("stacks", 0)), 0.0, data.attack_type, bool(data.get("true_damage", false)), cast_id)
	if not hit.get("dodged", false) and not hit.get("immune", false) and enemy.is_alive():
		if data.has("stun") and engine.match_rng.randf() < float(data.get("stun_chance", 1.0)): hit.stunned = enemy.apply_timed_stun(float(data.stun))
		if data.get("turn_undead", false):
			enemy.inst._living_type_overridden = true
			enemy.inst.current_living_type = Constants.LivingType.UNDEAD
			enemy.inst.clear_undead_immune_pips()
		if data.get("force_attack_stance", false): enemy.force_attack_stance()
		if data.get("bounty_bonus", false): enemy.bounty_bonus_remaining = maxf(enemy.bounty_bonus_remaining, 5.0)
	var ability: CardAbility = card.get_special_ability()
	engine._emit_hit(center, enemy.world_pos, data.element, hit, false,
		AbilityFx.shape_2d_for_ability(ability), ability.vfx_scale if ability != null else 1.0,
		data.attack_type, TDPresentation.for_special(card, int(data.element)))
	if not enemy.is_alive(): engine._on_enemy_killed(enemy, cast_id)

func _pulse(engine: Variant, zone: Dictionary) -> void:
	var center: Vector2 = engine.origin + zone.center * engine.cell_size
	var radius: float = float(zone.radius) * engine.cell_size
	if zone.kind == "feast" and engine.base_position().distance_to(center) <= radius + TDEnemy.body_radius_px(engine.cell_size):
		heal_base(engine, 3)
	for enemy: TDEnemy in engine.enemies:
		if not enemy.is_alive() or enemy.reached_end() or not enemy.overlaps_circle(center, radius, engine.cell_size): continue
		var hit: Dictionary = enemy.apply_heal(3, true) if zone.kind == "feast" else enemy.apply_hit(1, Constants.ElementType.POISON, false, 0, 0, 0.0, Constants.AttackType.SPELL)
		engine._emit_hit(center, enemy.world_pos, Constants.ElementType.HEAL if zone.kind == "feast" else Constants.ElementType.POISON, hit, false,
			int(zone.get("shape", ProjectileShape.Kind.BURST)), float(zone.get("vfx_scale", 1.0)),
			Constants.AttackType.SPELL, zone.get("presentation", {}))
		if not enemy.is_alive(): engine._on_enemy_killed(enemy, int(zone.cast_id))
	zone.pulses -= 1
	zone.until_pulse += 1.0

func tick(engine: Variant, delta: float) -> void:
	var changed: bool = false
	for id: StringName in cooldowns:
		var before: float = float(cooldowns[id])
		cooldowns[id] = maxf(0.0, before - delta)
		if before > 0.000001 and float(cooldowns[id]) <= 0.000001: changed = true
	_prune_timer += delta
	if _prune_timer >= 1.0:
		_prune_timer = 0.0
		_prune_cast_records(engine)
	for index: int in range(base_buffs.size() - 1, -1, -1):
		var buff: Dictionary = base_buffs[index]
		if float(buff.remaining) < 0.0: continue
		buff.remaining -= delta
		if float(buff.remaining) <= 0.000001:
			engine.base_hp = maxi(0, engine.base_hp - int(buff.get("hp", 0)))
			changed = true
			base_buffs.remove_at(index)
			engine.base_hp_changed.emit(engine.base_hp)
			if engine.base_hp <= 0:
				engine._lose()
				return
	for index: int in range(collection_buffs.size() - 1, -1, -1):
		collection_buffs[index].remaining -= delta
		if float(collection_buffs[index].remaining) <= 0.000001:
			collection_buffs.remove_at(index)
			changed = true
	for index: int in range(zones.size() - 1, -1, -1):
		var zone: Dictionary = zones[index]
		zone.until_pulse -= delta
		while int(zone.pulses) > 0 and float(zone.until_pulse) <= 0.000001 and not engine.game_over:
			_pulse(engine, zone)
		if int(zone.pulses) <= 0: zones.remove_at(index)
	if changed: engine.specials_changed.emit()

## Keep ongoing damage attribution and a small recent tail across arbitrarily long runs.
func _prune_cast_records(engine: Variant) -> void:
	if cast_records.size() <= 128: return
	var active: Dictionary = {}
	for enemy: TDEnemy in engine.enemies:
		if enemy.is_alive(): active[enemy.last_dot_cast_id] = true
	for zone: Dictionary in zones: active[int(zone.cast_id)] = true
	for id: int in cast_records.keys():
		if id <= _next_cast - 128 and not active.has(id): cast_records.erase(id)

func record_kill(cast_id: int) -> void:
	if cast_id <= 0 or not cast_records.has(cast_id): return
	cast_records[cast_id].kills += 1
	max_cast_kills = maxi(max_cast_kills, int(cast_records[cast_id].kills))

func collection_multiplier() -> float:
	var bonus: float = 1.0
	for buff: Dictionary in collection_buffs: bonus += float(buff.amount)
	return bonus

func earned_amount(base: int, additional_bonus: float = 0.0) -> int:
	var total: float = float(base) * (collection_multiplier() + additional_bonus) + _earned_fraction
	var whole: int = floori(total + 0.000001)
	_earned_fraction = maxf(0.0, total - float(whole))
	return whole

func base_status(engine: Variant) -> Dictionary:
	var out: Dictionary = {"hp": engine.base_hp, "max_hp": engine.map_def.base_hp if engine.map_def != null else 20, "shield": 0, "overheal": 0, "resist": 0.0, "dodge": 0.0, "collection_multiplier": collection_multiplier()}
	for buff: Dictionary in base_buffs:
		out.shield += int(buff.get("shield", 0))
		out.overheal += int(buff.get("hp", 0))
		out.resist = maxf(float(out.resist), float(buff.get("resist", 0.0)))
		out.dodge = maxf(float(out.dodge), float(buff.get("dodge", 0.0)))
	return out

func absorb_leak(engine: Variant, raw: int) -> int:
	var status: Dictionary = base_status(engine)
	if float(status.dodge) > 0.0 and engine.match_rng.randf() < float(status.dodge): return 0
	var scaled: float = float(raw) * (1.0 - clampf(float(status.resist), 0.0, 1.0)) + _leak_fraction
	var damage: int = floori(scaled + 0.000001)
	_leak_fraction = maxf(0.0, scaled - float(damage))
	for buff: Dictionary in base_buffs:
		var absorbed: int = mini(damage, int(buff.get("shield", 0)))
		buff.shield = int(buff.get("shield", 0)) - absorbed
		damage -= absorbed
	var hp_damage: int = damage
	for buff: Dictionary in base_buffs:
		var absorbed: int = mini(damage, int(buff.get("hp", 0)))
		buff.hp = int(buff.get("hp", 0)) - absorbed
		damage -= absorbed
	return hp_damage

func base_missing_hp(engine: Variant) -> int:
	var buffer: int = 0
	for buff: Dictionary in base_buffs: buffer += int(buff.get("hp", 0))
	return maxi(0, engine.map_def.base_hp - (engine.base_hp - buffer))

func heal_base(engine: Variant, amount: int) -> int:
	if engine.game_over: return 0
	var healed: int = mini(maxi(0, amount), base_missing_hp(engine))
	if healed > 0:
		engine.base_hp += healed
		engine.base_hp_changed.emit(engine.base_hp)
	return healed

func _grant_base(engine: Variant, data: Dictionary) -> void:
	var buff: Dictionary = {"remaining": data.seconds}
	for entry: Dictionary in data.get("buffs", []):
		match String(entry.stat):
			"hp": buff.hp = int(entry.amount)
			"defense": buff.shield = int(entry.amount)
			"resist", "dodge": buff[entry.stat] = float(entry.amount) / 100.0
	if buff.size() <= 1: return
	engine.base_hp += int(buff.get("hp", 0))
	base_buffs.append(buff)
	engine.base_hp_changed.emit(engine.base_hp)

func _grant_base_buffer(engine: Variant, hp: int, shield: int, seconds: float) -> void:
	base_buffs.append({"hp": hp, "shield": shield, "remaining": seconds})
	engine.base_hp += hp
	engine.base_hp_changed.emit(engine.base_hp)

func _tower_values(data: Dictionary) -> Dictionary:
	var values: Dictionary = {}
	if data.has("lifesteal_multiplier"): values.lifesteal_multiplier = int(data.lifesteal_multiplier)
	for entry: Dictionary in data.get("buffs", []):
		if entry.stat in ["attack", "speed"]: values[entry.stat] = entry.amount
	return values

func _has_base_payload(data: Dictionary) -> bool:
	for entry: Dictionary in data.get("buffs", []):
		if entry.stat in ["hp", "defense", "resist", "dodge"]: return true
	return false

func _tower_eligible(tower: TDTower, data: Dictionary) -> bool:
	if data.get("spell_attackers_only", false) and tower.get_attack_type() != Constants.AttackType.SPELL: return false
	if data.get("shadow_or_undead_only", false):
		return tower.definition.faction == Constants.GuildFaction.SHADOW_LEGION or tower.get_living_type() == Constants.LivingType.UNDEAD
	return true

func _shadow_enemy(enemy: TDEnemy) -> bool:
	return enemy.inst.definition.faction == Constants.GuildFaction.SHADOW_LEGION or enemy.inst.is_undead()

func _nearest_tower(towers: Array, center: Vector2) -> TDTower:
	var best: TDTower = towers[0]
	for tower: TDTower in towers:
		if tower.world_pos.distance_squared_to(center) < best.world_pos.distance_squared_to(center): best = tower
	return best

func _corpses_in_circle(engine: Variant, center: Vector2, radius: float, common_only: bool) -> Array:
	var found: Array = []
	for corpse: Dictionary in engine.corpses:
		if corpse.consumed: continue
		var definition: CardDefinition = corpse.definition
		if common_only and (definition.card_class != Constants.CardClass.MINION or definition.rarity != Constants.Rarity.COMMON): continue
		var pos: Vector2 = engine.origin + corpse.center * engine.cell_size
		if pos.distance_to(center) <= radius + TDEnemy.body_radius_px(engine.cell_size): found.append(corpse)
	return found

func _support_cells(engine: Variant, center: Vector2, radius: float) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for y: int in engine.rows:
		for x: int in engine.cols:
			var cell := Vector2i(x, y)
			if engine.is_buildable(cell) and engine.cell_to_world(cell).distance_to(center) <= radius: cells.append(cell)
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return engine.cell_to_world(a).distance_squared_to(center) < engine.cell_to_world(b).distance_squared_to(center))
	return cells
