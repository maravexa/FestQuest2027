## HarvestableStructure — the reusable, data-driven base for every harvestable resource node
## (bushes, trees, rocks, ore veins, gem deposits, and anything added later). It owns the entire
## generic lifecycle so subclasses never duplicate it:
##
##   • GENERATE  — build a deterministic Array[HarvestPieceData] from a seed (subclass fills in
##                 `_generate_pieces`), then spawn one shared-mesh MeshInstance3D per live piece.
##   • HARVEST   — remove one piece at a time (`harvest()`), drop its resource through a DropTable,
##                 update visuals, fire the subclass phase hook.
##   • SAVE      — persist ONLY seed / growth_stage / tree_state / harvested flags; regenerate the
##                 rest from the seed on load (regenerate-then-apply).
##   • LOD       — swap the full per-piece geometry for a cheap MultiMesh silhouette at distance,
##                 and route everything through WorldBuilder.apply_distance_culling.
##
## Extends Interactable, so the player's existing [E] interaction drives `_on_interact` → `harvest`.
## CARDINAL RULE: never build one from a bare StaticBody3D.new() — Interactable._ready() hard-refs
## $InteractionArea/$PromptLabel. Always instantiate from the .tscn skeleton (which provides them
## plus $MessageLabel, $Pieces, $LOD).
class_name HarvestableStructure
extends Interactable

## How often the LOD distance check runs (seconds) — far cheaper than a per-frame poll.
const LOD_POLL_INTERVAL: float = 0.5
const SAVE_GROUP: StringName = &"saveable_harvestable"

## Combat harvesting: the body is also placed on the DAMAGEABLE physics layer (3) so the melee
## sphere-cast (OverworldMelee, layer-3 mask) and spell projectiles (SpellProjectile, layers 1|3) can
## hit it via apply_damage — the same seam TargetDummy uses. Attacking a node is an alternative to the
## [E] harvest: HP scales with the node's size, and reaching 0 fells/breaks it for its full size-scaled
## yield through the normal harvest pipeline (so removal-persistence is unchanged).
const DAMAGEABLE_LAYER: int = 3

@export_group("Generation")
## 0 ⇒ derive a stable seed from the node's world position at _ready (so scattered, unconfigured
## instances are still deterministic). Any non-zero value pins the layout.
@export var structure_seed: int = 0
@export var growth_stage: int = 3

@export_group("Integration")
## Stable id for save/load; falls back to a position hash when left blank.
@export var save_id: String = ""
## Which Performance-panel category this structure's draw cost is attributed to.
@export var profiler_group: StringName = ProfilerGroups.PROPS

@export_group("LOD")
## Below this camera distance the full per-piece geometry shows; beyond it, the MultiMesh.
@export var lod_distance: float = 18.0

# Required scene-skeleton children (see class docstring).
@onready var pieces_root: Node3D = $Pieces
@onready var lod_node: MultiMeshInstance3D = $LOD
@onready var message_label: Label3D = $MessageLabel

## The generated structure. Authoritative source of truth for what remains.
var data: HarvestableStructureData
## Index-aligned with data.pieces; null once a piece is harvested (slot is kept for save indexing).
var _piece_nodes: Array[Node3D] = []

var _drop_table: DropTable = DropTable.new()
var _inventory_adapter: HarvestInventoryAdapter = HarvestInventoryAdapter.new()
var _lod_accum: float = 0.0
var _showing_lod: bool = false
# Combat HP (size-scaled). Lazily-shown floating health bar; dead once destroyed by damage.
var _combat_max_hp: int = 1
var _combat_hp: int = 1
var _combat_dead: bool = false
var _combat_bar: WorldHealthBar = null
## The single live fade tween for the floating "+N" message. Reused (killed + remade) per
## harvest so rapid gathering never piles up one tween per gather.
var _msg_tween: Tween = null


func _ready() -> void:
	super._ready()  # connects InteractionArea + initialises PromptLabel
	add_to_group(profiler_group)
	add_to_group(SAVE_GROUP)
	if message_label:
		message_label.visible = false
	_inventory_adapter.attach(_drop_table)
	if structure_seed == 0:
		structure_seed = _seed_from_position(global_position)
	data = _generate_structure(structure_seed, growth_stage)
	_spawn_piece_nodes()
	_apply_culling()
	_refresh_lod()
	_refresh_prompt()
	# Combat-harvest: join the damageable layer and size the HP pool (bigger nodes take more hits).
	set_collision_layer_value(DAMAGEABLE_LAYER, true)
	_combat_max_hp = maxi(1, _combat_base_hp() * SceneAssetRegistry.growth_units_for(_growth_mult()))
	_combat_hp = _combat_max_hp


func _process(delta: float) -> void:
	# Cheap distance-driven LOD swap; full geometry near, MultiMesh silhouette far.
	_lod_accum += delta
	if _lod_accum < LOD_POLL_INTERVAL:
		return
	_lod_accum = 0.0
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null:
		return
	var want_lod: bool = global_position.distance_to(cam.global_position) > lod_distance
	if want_lod != _showing_lod:
		_set_lod_visible(want_lod)


# ── Generation ─────────────────────────────────────────────────────────────────

## Builds a fresh structure from (seed, stage). Generation is PURE in these inputs — the RNG is
## seeded from `seed` alone, never from global randf()/Time — so the result is identical across
## launches, which is what lets saved `harvested` flags line up on load.
func _generate_structure(seed_value: int, stage: int) -> HarvestableStructureData:
	var d: HarvestableStructureData = HarvestableStructureData.new()
	d.structure_seed = seed_value
	d.growth_stage = stage
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	d.pieces = _generate_pieces(rng, stage)
	return d


## VIRTUAL — subclasses return the ordered piece list for this structure. Must be deterministic
## in (rng, stage): seed the rng only from the structure seed, never global randomness.
func _generate_pieces(_rng: RandomNumberGenerator, _stage: int) -> Array[HarvestPieceData]:
	return []


## Rebuilds the per-piece MeshInstance3D children from `data`. Idempotent: clears existing
## children first, so calling it after a load (regenerate-then-apply) never duplicates geometry.
## Harvested pieces keep their array slot as a null node so indices stay save-stable.
func _spawn_piece_nodes() -> void:
	for child: Node in pieces_root.get_children():
		child.queue_free()
	_piece_nodes.clear()
	_piece_nodes.resize(data.pieces.size())
	for i: int in data.pieces.size():
		var p: HarvestPieceData = data.pieces[i]
		if p.harvested:
			_piece_nodes[i] = null
			continue
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.mesh = HarvestMeshLibrary.mesh_for(p)
		mi.material_override = HarvestMeshLibrary.material_for(p)
		mi.transform = p.local_transform()
		pieces_root.add_child(mi)
		_piece_nodes[i] = mi


# ── Harvest ──────────────────────────────────────────────────────────────────

func _on_interact() -> void:
	harvest()


## Removes one piece, drops its resource, updates visuals. Returns true if a piece was taken.
func harvest() -> bool:
	if not interaction_enabled or is_depleted():
		return false
	if not _can_harvest_now():
		return false
	var i: int = _pick_next_piece()
	if i < 0:
		return false
	var p: HarvestPieceData = data.pieces[i]
	p.harvested = true
	_hide_piece(i)
	_drop_piece(p)
	_on_piece_harvested(p)
	interaction_started.emit(self)
	_complete_interaction()
	_refresh_lod()
	_refresh_prompt()
	if is_depleted():
		_on_depleted()
	_request_auto_save()
	CharacterProgression.add_xp(CharacterProgression.XP_HARVEST)   # harvesting a resource piece feeds the level track
	return true


func get_remaining_pieces() -> int:
	var n: int = 0
	for p: HarvestPieceData in data.pieces:
		if not p.harvested:
			n += 1
	return n


## VIRTUAL-ish — true when no live pieces remain. Trees additionally require the FELLED state.
func is_depleted() -> bool:
	return get_remaining_pieces() == 0


## VIRTUAL — gate harvesting (Tree returns false while STANDING). Default: always harvestable.
func _can_harvest_now() -> bool:
	return true


## VIRTUAL — chooses the next piece index among the un-harvested. Default: highest `order`
## (outer/top pieces first). Returns -1 when nothing is harvestable.
func _pick_next_piece() -> int:
	var best: int = -1
	var best_order: int = -2147483648
	for i: int in data.pieces.size():
		var p: HarvestPieceData = data.pieces[i]
		if p.harvested:
			continue
		if p.order > best_order:
			best_order = p.order
			best = i
	return best


## VIRTUAL — per-piece phase hook (Tree switches branch→log phase / sets DEPLETED here).
func _on_piece_harvested(_piece: HarvestPieceData) -> void:
	pass


## VIRTUAL — called once when the last piece is taken. Default: disable interaction and queue
## free. Trees override to leave a stump.
func _on_depleted() -> void:
	interaction_enabled = false
	if prompt_label:
		prompt_label.visible = false
	queue_free()


func _hide_piece(i: int) -> void:
	if i >= 0 and i < _piece_nodes.size() and _piece_nodes[i] != null:
		_piece_nodes[i].queue_free()
		_piece_nodes[i] = null


func _drop_piece(piece: HarvestPieceData) -> void:
	var amount: int = _yield_amount(piece)
	_drop_table.spawn_drop(piece.resource_type, amount, _piece_world_pos(piece))
	_flash_message("+%d %s" % [ResourceType.amount_for(piece.resource_type) * amount, ResourceType.display_name_for(piece.resource_type)])


func _piece_world_pos(piece: HarvestPieceData) -> Vector3:
	return to_global(piece.local_position)


## Yield for one piece. Base = piece.amount. Scattered instances that were resized at spawn
## (carrying GROWTH_MULT_META, like bushes/flowers) scale up with size via the shared
## SceneAssetRegistry curve; hand-placed scene instances (no meta) stay at the base amount.
func _yield_amount(piece: HarvestPieceData) -> int:
	var mult: float = _growth_mult()
	var base: int = piece.amount
	if not is_equal_approx(mult, 1.0):
		var units: int = SceneAssetRegistry.growth_units_for(mult)  # 1..10, 2 == 100%
		base = maxi(piece.amount, int(round(piece.amount * float(units) / 2.0)))
	# Envy/Sustain HARVEST_YIELD perks scale the piece yield (×1.0 with no perk; a real piece stays ≥1).
	if base <= 0:
		return base
	return maxi(1, int(round(base * SkillEffects.get_mult(SkillEffectDef.Channel.HARVEST_YIELD))))


## Size multiplier of this instance: growth meta (scattered spawns) → build-placement scale → 1.0.
## Mirrors HarvestableBush._growth_mult so yields match the shipped curve.
func _growth_mult() -> float:
	if has_meta(SceneAssetRegistry.GROWTH_MULT_META):
		return float(get_meta(SceneAssetRegistry.GROWTH_MULT_META))
	return float(get_meta(&"build_scale_mult", 1.0))


# ── Prompt / message UI ─────────────────────────────────────────────────────

func _refresh_prompt() -> void:
	prompt_text = _build_prompt()
	if prompt_label:
		prompt_label.text = prompt_text
		if is_player_nearby and interaction_enabled:
			prompt_label.visible = true


## VIRTUAL — the [E] prompt text for the current state.
func _build_prompt() -> String:
	return "[E] Harvest (%d left)" % get_remaining_pieces()


## Floating "+N Resource" feedback, reusing the bush's fade tween.
func _flash_message(text: String) -> void:
	if message_label == null:
		return
	message_label.text = text
	message_label.visible = true
	message_label.modulate.a = 1.0
	if _msg_tween != null and _msg_tween.is_valid():
		_msg_tween.kill()
	_msg_tween = create_tween()
	_msg_tween.tween_interval(1.2)
	_msg_tween.tween_property(message_label, "modulate:a", 0.0, 0.8)
	_msg_tween.tween_callback(func() -> void: message_label.visible = false)


# ── LOD ──────────────────────────────────────────────────────────────────────

## Rebuilds the distant MultiMesh silhouette from the live pieces. Cheap (≤ ~12 instances);
## because harvested pieces are gone from the list, the far view reflects depletion automatically.
func _refresh_lod() -> void:
	if lod_node == null:
		return
	var live: Array[int] = []
	for i: int in data.pieces.size():
		if not data.pieces[i].harvested:
			live.append(i)
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = HarvestMeshLibrary.lod_mesh_for(data.pieces)
	mm.instance_count = live.size()
	for j: int in live.size():
		mm.set_instance_transform(j, data.pieces[live[j]].local_transform())
	lod_node.multimesh = mm
	if not data.pieces.is_empty():
		lod_node.material_override = HarvestMeshLibrary.material_for(data.pieces[0])
	# Keep the far view consistent with whichever LOD state we're in.
	lod_node.visible = _showing_lod


func _set_lod_visible(show_lod: bool) -> void:
	_showing_lod = show_lod
	if pieces_root:
		pieces_root.visible = not show_lod
	if lod_node:
		lod_node.visible = show_lod


func _apply_culling() -> void:
	WorldBuilder.apply_distance_culling(self, WorldBuilder.VEG_VISIBILITY_RANGE, WorldBuilder.VEG_VISIBILITY_MARGIN)


# ── Save / load (duck-typed Saveable contract; see ff27/scripts/saveable.gd) ──

func get_save_id() -> String:
	if save_id != "":
		return save_id
	return "harvest_%d" % _seed_from_position(global_position)


## Minimal snapshot: seed / growth_stage / tree_state / harvested flags only.
func get_save_state() -> Dictionary:
	return data.serialize()


## Reset to a pristine, fully-grown, un-harvested structure (used as the load STEP-1 default).
func force_reset() -> void:
	data = _generate_structure(structure_seed, growth_stage)
	_apply_loaded_tree_state(data.tree_state)
	_spawn_piece_nodes()
	interaction_enabled = true
	_apply_culling()
	_set_lod_visible(_showing_lod)
	_refresh_lod()
	_refresh_prompt()


## Regenerate-then-apply: rebuild the identical layout from the saved seed, then carve out the
## pieces that were already taken and restore subtype state (e.g. a felled tree's pose) WITHOUT
## animating it.
func apply_save_state(snapshot: Dictionary) -> void:
	structure_seed = int(snapshot.get("seed", structure_seed))
	growth_stage = int(snapshot.get("growth_stage", growth_stage))
	data = _generate_structure(structure_seed, growth_stage)
	data.deserialize(snapshot)
	_apply_loaded_tree_state(data.tree_state)
	_spawn_piece_nodes()
	_apply_culling()
	_refresh_lod()
	_refresh_prompt()
	if is_depleted():
		_on_depleted()


## VIRTUAL — apply a loaded subtype state immediately (no tween). Tree snaps its fallen rotation.
func _apply_loaded_tree_state(_state: int) -> void:
	pass


# ── Combat harvest (attack to fell/break) ────────────────────────────────────

## Damage seam — the melee sphere-cast and spell projectiles call this when they hit the body's
## layer-3 collider. Reduces HP (showing a floating bar), and at 0 destroys the node for its full
## size-scaled yield via the normal harvest pipeline. No-op once depleted / already destroyed.
func apply_damage(amount: int, _source: Node = null) -> void:
	if _combat_dead or amount <= 0 or is_depleted():
		return
	_combat_hp = maxi(_combat_hp - amount, 0)
	_show_combat_bar()
	# Debug-feel: pop the damage amount in red above the struck node (it has a combat health bar).
	FloatingDamageText.spawn_above(self, amount, _combat_bar_height())
	if _combat_hp <= 0:
		_combat_dead = true
		if _combat_bar != null and is_instance_valid(_combat_bar):
			_combat_bar.queue_free()
		_combat_bar = null
		_combat_destroy()


## VIRTUAL — how the node dies to combat. Default: strip every piece at once (the full size-scaled
## yield), then deplete. Trees override to FELL first (their pieces only harvest once felled).
func _combat_destroy() -> void:
	_harvest_all()


## Repeatedly harvests until nothing remains — grants the whole node's (size-scaled) yield in one go.
## Bounded so a malformed piece list can never loop forever.
func _harvest_all() -> void:
	var guard: int = 0
	while not is_depleted() and guard < 256:
		if not harvest():
			break
		guard += 1


## Creates (once) and updates the floating combat health bar above the node.
func _show_combat_bar() -> void:
	if _combat_bar == null or not is_instance_valid(_combat_bar):
		_combat_bar = WorldHealthBar.new()
		add_child(_combat_bar)
		_combat_bar.position = Vector3(0.0, _combat_bar_height(), 0.0)
	_combat_bar.set_fraction(float(_combat_hp) / float(_combat_max_hp))


## VIRTUAL — base HP per growth-unit (×1..10 by size). Tuned per subtype (tree/bush/rock).
func _combat_base_hp() -> int:
	return 6


## VIRTUAL — height above the node origin to float the combat health bar.
func _combat_bar_height() -> float:
	return 2.5


# ── Helpers ──────────────────────────────────────────────────────────────────

## Stable per-position seed, matching RockMeshBuilder.dress's hashing trick (+ a salt so a node
## sitting exactly at the origin still gets a non-zero seed).
func _seed_from_position(pos: Vector3) -> int:
	return absi(int(round(pos.x * 31.0 + pos.z * 17.0))) + 1


func _request_auto_save() -> void:
	var sm: Node = get_node_or_null("/root/FF27SaveManager")
	if sm != null and sm.has_method("auto_save"):
		sm.auto_save()
