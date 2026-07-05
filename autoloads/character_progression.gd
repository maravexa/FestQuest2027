## CharacterProgression — the player character's level, XP, and skill-point spend state.
##
## One shared level/XP track and one skill-point pool for the overworld character. Levelling up
## grants exactly one skill point; points are spent to unlock skill-tree nodes (see SkillTreeLibrary
## and the Character Level menu opened with P). Unlocked nodes are stored as a flat set of node ids —
## node ids are globally unique (namespaced by tree, e.g. "ff25_might_n3"), so one set spans every
## context and tree.
##
## Persisted PER SAVE by FF27SaveManager (serialize/deserialize), reset by its new_game(). Registered
## as an autoload so the menu and any future XP source (combat, quests) can reach it from anywhere.
## Kept decoupled from the SkillNodeDef type on purpose — can_unlock()/try_unlock() take the id +
## prerequisites + cost as plain values, so this autoload has no load-order dependency on the tree data.
extends Node

## XP and level changed (a plain XP gain that did NOT cross a level boundary, or after level-ups).
signal xp_changed(xp: int, xp_to_next: int, level: int)
## A level was gained. Fires once per level crossed, after the skill point for it is granted.
signal leveled_up(level: int, skill_points: int)
## The spendable skill-point pool changed (level-up granted one, or one was spent).
signal skill_points_changed(skill_points: int)
## A skill-tree node was unlocked (a point was spent on `node_id`).
signal node_unlocked(node_id: StringName)
## The Friend of the Sea relationship changed (harming sea creatures pushes it toward the negative).
signal sea_relationship_changed(value: float)

## XP required to advance FROM `level` to `level + 1`.
const XP_BASE: int = 100
const XP_PER_LEVEL: int = 50

## XP rewards for the overworld activities that now feed the level track (combat / harvest / exploration).
const XP_CREATURE_HIT: int = 2     # per damaging hit landed on a creature (shark) or ship
const XP_CREATURE_KILL: int = 12   # bonus when a creature is slain
const XP_HARVEST: int = 3          # per resource piece harvested (tree / rock / bush) or flower picked
const XP_DUNGEON: int = 40         # one-time reward for entering a dungeon never explored before

## Friend of the Sea relationship (the Painted Sirens faction track). Runs SEA_REL_MIN..SEA_REL_MAX with
## 0 = NEUTRAL, the default. Harming sea creatures pushes it DOWN (toward the sirens' enmity); it never
## rises yet (no sea-friendly deeds exist so far). Serialized per save. See adjust_sea_relationship.
const SEA_REL_MIN: float = -1.0
const SEA_REL_MAX: float = 1.0
const SEA_REL_HARM_PER_HIT: float = 0.03    # each damaging hit on a sea creature
const SEA_REL_HARM_PER_KILL: float = 0.12   # extra drop when a sea creature is slain

var level: int = 1
var xp: int = 0
var skill_points: int = 0

## Friend of the Sea standing (SEA_REL_MIN..SEA_REL_MAX, 0 = neutral). See the SEA_REL_* constants.
var sea_relationship: float = 0.0

## node_id (String) -> true for every unlocked skill-tree node.
var _unlocked: Dictionary = {}

## dungeon map_id (String) -> true for every dungeon the player has entered (dedupes explore XP).
var _visited_dungeons: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


# ---------------------------------------------------------------------------
# XP / levelling
# ---------------------------------------------------------------------------

## XP needed to go from `lvl` to `lvl + 1`. Grows linearly so later levels cost more.
func xp_to_next(lvl: int) -> int:
	return XP_BASE + maxi(0, lvl - 1) * XP_PER_LEVEL


## XP needed to finish the CURRENT level (drives the header progress bar's max).
func current_xp_to_next() -> int:
	return xp_to_next(level)


## Adds `amount` XP, rolling over as many level boundaries as it crosses. Each level grants one skill
## point. Negative amounts are ignored. Emits leveled_up per level gained, then a single xp_changed.
func add_xp(amount: int) -> void:
	if amount <= 0:
		return
	xp += amount
	var gained: bool = false
	while xp >= xp_to_next(level):
		xp -= xp_to_next(level)
		level += 1
		skill_points += 1
		gained = true
		leveled_up.emit(level, skill_points)
	if gained:
		skill_points_changed.emit(skill_points)
	xp_changed.emit(xp, current_xp_to_next(), level)


## Cheat helper (the `maxlevel` console command): force the level + spendable skill-point pool to at
## least the given values and reset the XP bar, emitting the usual signals so the Character menu + save
## refresh. Never lowers an already-higher level / point balance.
func debug_set_level(new_level: int, new_points: int) -> void:
	level = maxi(level, maxi(1, new_level))
	skill_points = maxi(skill_points, maxi(0, new_points))
	xp = 0
	leveled_up.emit(level, skill_points)
	skill_points_changed.emit(skill_points)
	xp_changed.emit(xp, current_xp_to_next(), level)


# ---------------------------------------------------------------------------
# Friend of the Sea relationship (Painted Sirens faction track)
# ---------------------------------------------------------------------------

## Nudges the Friend of the Sea standing by `delta` (clamped to [SEA_REL_MIN, SEA_REL_MAX]) and emits
## sea_relationship_changed when it actually moves. Negative deltas = harming the sea.
func adjust_sea_relationship(delta: float) -> void:
	var next: float = clampf(sea_relationship + delta, SEA_REL_MIN, SEA_REL_MAX)
	if is_equal_approx(next, sea_relationship):
		return
	sea_relationship = next
	sea_relationship_changed.emit(sea_relationship)


## Registers harm done to a sea creature: drops the Friend of the Sea standing (more for a kill). The
## Painted Sirens read this later — the more sea creatures harmed, the further it falls into the negative.
func harm_sea_creature(killed: bool = false) -> void:
	adjust_sea_relationship(-(SEA_REL_HARM_PER_KILL if killed else SEA_REL_HARM_PER_HIT))


# ---------------------------------------------------------------------------
# Dungeon exploration
# ---------------------------------------------------------------------------

## Marks a dungeon (by map_id) as entered. Returns true the FIRST time a given dungeon is seen, so the
## caller can grant one-time explore XP; false on re-entry (or an empty id).
func mark_dungeon_visited(dungeon_id: StringName) -> bool:
	var key: String = String(dungeon_id)
	if key == "" or _visited_dungeons.has(key):
		return false
	_visited_dungeons[key] = true
	return true


# ---------------------------------------------------------------------------
# Skill unlocks
# ---------------------------------------------------------------------------

func is_unlocked(node_id: StringName) -> bool:
	return _unlocked.has(String(node_id))


## True when every prerequisite id is already unlocked (an empty prereq list = a root, always met).
func prerequisites_met(prerequisites: Array) -> bool:
	for pre: Variant in prerequisites:
		if not _unlocked.has(String(pre)):
			return false
	return true


## True when `node_id` can still be unlocked: not already owned and all prerequisites satisfied.
## Does NOT check the point balance — that's affordability (see can_afford), kept separate so the UI
## can show "reachable but you need points" distinctly from "locked behind prerequisites".
func can_unlock(node_id: StringName, prerequisites: Array) -> bool:
	if _unlocked.has(String(node_id)):
		return false
	return prerequisites_met(prerequisites)


func can_afford(cost: int) -> bool:
	return skill_points >= maxi(0, cost)


## Spends `cost` points to unlock `node_id` when it's reachable and affordable. Returns true on success
## (emits node_unlocked + skill_points_changed), false when blocked (already owned, prereqs unmet, or
## not enough points) so the caller can give feedback.
func try_unlock(node_id: StringName, prerequisites: Array, cost: int = 1) -> bool:
	if not can_unlock(node_id, prerequisites) or not can_afford(cost):
		return false
	skill_points -= maxi(0, cost)
	_unlocked[String(node_id)] = true
	node_unlocked.emit(node_id)
	skill_points_changed.emit(skill_points)
	return true


## Count of unlocked nodes whose ids start with `prefix` (e.g. a tree id) — used for per-tree summaries.
func unlocked_count_with_prefix(prefix: String) -> int:
	var n: int = 0
	for key: String in _unlocked.keys():
		if key.begins_with(prefix):
			n += 1
	return n


# ---------------------------------------------------------------------------
# Persistence
# ---------------------------------------------------------------------------

func serialize() -> Dictionary:
	return {
		"level": level,
		"xp": xp,
		"skill_points": skill_points,
		"unlocked": _unlocked.keys(),
		"sea_relationship": sea_relationship,
		"visited_dungeons": _visited_dungeons.keys(),
	}


func deserialize(data: Dictionary) -> void:
	level = maxi(1, int(data.get("level", 1)))
	xp = maxi(0, int(data.get("xp", 0)))
	skill_points = maxi(0, int(data.get("skill_points", 0)))
	sea_relationship = clampf(float(data.get("sea_relationship", 0.0)), SEA_REL_MIN, SEA_REL_MAX)
	_unlocked.clear()
	var ids: Variant = data.get("unlocked", [])
	if ids is Array:
		for id: Variant in ids:
			_unlocked[String(id)] = true
	_visited_dungeons.clear()
	var visited: Variant = data.get("visited_dungeons", [])
	if visited is Array:
		for vid: Variant in visited:
			_visited_dungeons[String(vid)] = true
	# Broadcast so any open UI rebinds to the restored state.
	skill_points_changed.emit(skill_points)
	xp_changed.emit(xp, current_xp_to_next(), level)
	sea_relationship_changed.emit(sea_relationship)


## Resets to a fresh level-1 character with no points spent (called by FF27SaveManager.new_game()).
func reset_new_game() -> void:
	deserialize({})
