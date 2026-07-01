## SkillEffects — aggregates unlocked skill-tree perks into per-channel gameplay modifiers.
##
## The coupling layer between CharacterProgression (which only knows WHICH node ids are unlocked) and
## the overworld systems that a perk modifies. On any change it rebuilds a per-channel total from every
## unlocked FF26 Vampirate node's SkillEffectDef list, then:
##   • PUSHES pool-size perks that nothing polls each frame — max health / max magic → PlayerVitals.
##   • Exposes get_mult() / get_add() / has_flag() so point-of-use consumers (movement, melee, magic,
##     vitals, crafting, shops, loot) PULL their modifier with a one-liner.
##
## Registered as an autoload AFTER CharacterProgression and PlayerVitals (see project.godot). Modelled on
## Empire Icon's EIUnit.apply_research_buffs() aggregation. Only FF26 trees carry effects today; FF25/FF27
## nodes have empty effect lists, so their unlocked ids contribute nothing.
extends Node

## The channel enum lives on SkillEffectDef (the dependency-free leaf) so authoring + consumers can
## reference SkillEffectDef.Channel.X without a cyclic class dependency. This autoload just aggregates by it.

## The per-channel totals recomputed each time. Emitted so open UI / systems can refresh.
signal effects_changed()

## node_id (String) -> Array[SkillEffectDef], built once from the FF26 trees.
var _lookup: Dictionary = {}
var _lookup_built: bool = false
## channel (int) -> summed magnitude, split by operation.
var _add_totals: Dictionary = {}
var _mult_totals: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Recompute whenever a node is unlocked (gameplay) or the progression is reloaded (a save load emits
	# skill_points_changed from CharacterProgression.deserialize). Both are infrequent, so an eager rebuild
	# is fine and keeps the pushed pools (max health/magic) correct without polling.
	CharacterProgression.node_unlocked.connect(_on_progression_changed)
	CharacterProgression.skill_points_changed.connect(_on_points_changed)
	_recompute()


func _on_progression_changed(_node_id: StringName) -> void:
	_recompute()


func _on_points_changed(_points: int) -> void:
	# A load restores the unlocked set wholesale (no per-node signal) and re-emits skill_points_changed;
	# spending a point also fires it (already covered by node_unlocked, so the extra rebuild is idempotent).
	_recompute()


# ---------------------------------------------------------------------------
# Public API — consumers pull their modifier at point of use
# ---------------------------------------------------------------------------

## Multiplier for a MULT channel: 1.0 + Σ(magnitudes). Clamped ≥ 0 so stacked cost reductions can reach
## "free" but never invert. A channel with no unlocked perks returns 1.0 (a no-op multiply).
func get_mult(channel: int) -> float:
	return maxf(0.0, 1.0 + float(_mult_totals.get(channel, 0.0)))


## Flat total for an ADD channel: Σ(magnitudes). 0.0 when nothing feeds it (a no-op add).
func get_add(channel: int) -> float:
	return float(_add_totals.get(channel, 0.0))


## True when any unlocked perk grants this flag channel (flags author as op = ADD, magnitude = 1).
func has_flag(channel: int) -> bool:
	return float(_add_totals.get(channel, 0.0)) > 0.0


# ---------------------------------------------------------------------------
# Aggregation
# ---------------------------------------------------------------------------

func _build_lookup() -> void:
	_lookup.clear()
	# FF25 guild + FF26 Vampirate trees carry effects (FF27 is a stub). Node ids are globally unique
	# (namespaced by tree), so one flat lookup spans both contexts without collision.
	for ctx: int in [SkillTreeLibrary.Context.FF25, SkillTreeLibrary.Context.FF26]:
		for tree: SkillTreeDef in SkillTreeLibrary.trees_for_context(ctx):
			for node: SkillNodeDef in tree.nodes:
				if not node.effects.is_empty():
					_lookup[String(node.id)] = node.effects
	_lookup_built = true


func _recompute() -> void:
	if not _lookup_built:
		_build_lookup()
	_add_totals.clear()
	_mult_totals.clear()
	for id_key: String in _lookup.keys():
		if not CharacterProgression.is_unlocked(StringName(id_key)):
			continue
		for effect: SkillEffectDef in _lookup[id_key]:
			var bucket: Dictionary = _mult_totals if effect.op == SkillEffectDef.Op.MULT else _add_totals
			bucket[effect.channel] = float(bucket.get(effect.channel, 0.0)) + effect.magnitude
	_apply_pool_perks()
	effects_changed.emit()


## Pushes perks that nothing polls each frame straight into their owning autoload. Everything else is
## pulled by the consumer. Base values are the pool defaults, so the max is always DEFAULT + skill bonus.
func _apply_pool_perks() -> void:
	PlayerVitals.set_max_health(PlayerVitals.DEFAULT_MAX_HEALTH + int(round(get_add(SkillEffectDef.Channel.MAX_HEALTH))))
	PlayerVitals.set_max_magic(PlayerVitals.DEFAULT_MAX_MAGIC + int(round(get_add(SkillEffectDef.Channel.MAX_MAGIC))))
	PlayerVitals.set_max_stamina(PlayerVitals.DEFAULT_MAX_STAMINA + int(round(get_add(SkillEffectDef.Channel.MAX_STAMINA))))
