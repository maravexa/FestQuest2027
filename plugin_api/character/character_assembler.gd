## CharacterAssembler — assembles a renderable character from a CharacterDefinition.
##
## The single entry point that turns the versioned data (CharacterDefinition + MorphSet + skin) into a live
## model under a parent Node3D:
##   1. validates the def targets the current frozen standard (skeleton_v1 / body_v1),
##   2. instantiates the body_v1 mesh (falling back to a registered builder, e.g. the procedural body, when
##      the sculpted export isn't present yet),
##   3. applies the body + face MorphSet weights as blendshape weights (via HumanoidBodyShape's morph path),
##   4. applies skin / cosmetics through the EXISTING avatar pipeline,
##   5. and tracks the def so a later cosmetics edit re-applies (reapply_skin) — this is how it plugs into
##      the existing `cosmetics_changed` → apply_cosmetics flow without breaking the live propagation to the
##      overworld player, the inventory preview, and card-rendered characters.
##
## LAYERING: this lives in the stable plugin_api/ interface layer, so it does NOT hard-reference any game
## layer (ff27/…). The two impure operations — building the body mesh and applying cosmetics — are injected
## as Callables through register_body_builder() / register_cosmetics_applier(). ff27 (PlayerAvatar) registers
## the real implementations; in their absence the assembler still applies morphs + skeletal scale via the
## shared HumanoidBodyShape, so it degrades cleanly and stays testable headless.
class_name CharacterAssembler
extends Node

## Emitted right after assemble() finishes building `id`.
signal character_assembled(id: StringName)
## Emitted after reapply_skin() re-runs cosmetics on the already-built model.
signal character_reassembled(id: StringName)
## Emitted after the worn outfit set changes (equip/unequip).
signal outfit_changed()

## Injected seam: build the body_v1 mesh under a model root.
##   Callable(model_root: Node3D, body_version: StringName) -> void
static var _body_builder: Callable = Callable()

## Injected seam: apply skin / cosmetics (hair, brows, tints, legacy body morphs) to a built model.
##   Callable(model_root: Node3D, skin: Dictionary) -> void
static var _cosmetics_applier: Callable = Callable()

## Injected seam: resolve an outfit id (from CharacterDefinition.equipment) to an OutfitItem.
##   Callable(id: StringName) -> OutfitItem   (returns null when unknown)
static var _outfit_resolver: Callable = Callable()

## Injected seam: build the face_v1 head meshes under the body skeleton (demo / headless fallback for the
## absent GLB).  Callable(skel: Skeleton3D, prefix: String) -> Array[MeshInstance3D]
static var _head_builder: Callable = Callable()

## True once a separate face_v1 head has been welded on (so the body's built-in head is hidden at the seam).
var _head_welded: bool = false

## The resolution the tattoo layer bakes at (paint-grade native by default; lower for a retro context).
var _tattoo_resolution: int = TattooBaker.NATIVE_RESOLUTION

## The def + model this instance currently owns (so reapply_skin can target the live model).
var _def: CharacterDefinition = null
var _model_root: Node3D = null

## Worn outfit: SlotRegistry slot id (StringName) → OutfitItem. An item occupying several slots appears under
## each; _worn_items() dedupes. Equipping into an occupied slot evicts the prior occupant of that slot.
var _equipped: Dictionary = {}


## Registers the body-mesh builder (ff27/PlayerAvatar supplies build_entry/build_humanoid through a small
## adapter). Idempotent; last registration wins.
static func register_body_builder(c: Callable) -> void:
	_body_builder = c


## Registers the cosmetics applier (ff27/PlayerAvatar.apply_cosmetics). Idempotent.
static func register_cosmetics_applier(c: Callable) -> void:
	_cosmetics_applier = c


## Registers the outfit resolver (id → OutfitItem) so assemble() can equip a def's `equipment` map and
## callers can equip by id. Idempotent.
static func register_outfit_resolver(c: Callable) -> void:
	_outfit_resolver = c


## Registers the head builder (skel, prefix → Array[MeshInstance3D]) used when the face_v1 GLB is absent
## (demo / headless). Idempotent.
static func register_head_builder(c: Callable) -> void:
	_head_builder = c


## Assembles `def` under `parent`, returning the model root Node3D (added as a child of `parent`). The
## model root holds the body mesh and the HumanoidBodyShape node driving morphs + skeletal scale.
func assemble(def: CharacterDefinition, parent: Node3D) -> Node3D:
	if def == null or parent == null:
		push_warning("CharacterAssembler: assemble() needs a non-null def and parent.")
		return null
	if not def.targets_current_standard():
		push_warning("CharacterAssembler: '%s' targets skeleton=%s body=%s, not the current standard (%s / %s); assembling best-effort." % [
			def.id, def.skeleton_version, def.body_version, CharacterStandard.SKELETON_VERSION, CharacterStandard.BODY_VERSION])

	_def = def
	var model_root := Node3D.new()
	model_root.name = "Character_%s" % (String(def.id) if def.id != &"" else "unnamed")
	parent.add_child(model_root)
	_model_root = model_root

	# 1. Body mesh — the injected builder, else the canonical body_v1 GLB, else nothing (caller may have
	#    pre-built a placeholder; morphs/scale then no-op cleanly).
	if _body_builder.is_valid():
		_body_builder.call(model_root, def.body_version)
	else:
		_default_build_body(model_root, def.body_version)

	# 2. Head (Phase 3): weld the separate face_v1 head onto the skeleton and tag meshes so face.* morphs
	#    route to the head and body.* to the body. When welded, the body's built-in head is hidden at the
	#    neck seam by folding BodyRegion.HEAD into the outfit hide mask (step 4). No-op (false) on a
	#    procedural/rigless body or when no head is available — the body then keeps its own head.
	_head_welded = HumanoidHead.attach(model_root, CharacterStandard.FACE_V1_SCENE, _head_builder)

	# 3. Skin / cosmetics through the existing pipeline (hair / brows / tint + legacy body_* morphs).
	if _cosmetics_applier.is_valid():
		_cosmetics_applier.call(model_root, def.skin)

	# 4. Worn outfit (Phase 2): equip the def's equipment map so garments attach BEFORE the morph pass (the
	#    freshly-skinned cloth blendshapes then get driven too). `_base_hide()` clips the body's head when a
	#    separate head is welded. Always called so the head-clip applies even with no outfit.
	_equip_from_def(def)
	HumanoidOutfit.apply(model_root, _worn_items(), _base_hide())

	# 5. Full morph + skeletal pass — body & face MorphSets + height/limb scale, applied per mesh by
	#    blendshape NAME and routed by namespace (face.* → head, body.* → body), so head, body, and worn cloth
	#    all reshape from one weight set, in lockstep.
	HumanoidBodyShape.attach(model_root, _build_shape(def))

	# 6. Tattoo (Phase 4): bake the stroke list → texture and composite it onto the body + head skin (one
	#    atlas spans the seam). In UV space, so it rides the morphs applied above.
	_apply_tattoo(def)

	character_assembled.emit(def.id)
	return model_root


## Sets the tattoo bake resolution (e.g. TattooBaker.RETRO_RESOLUTION for an in-VR retro context). Re-bakes
## on the next apply.
func set_tattoo_resolution(res: int) -> void:
	_tattoo_resolution = maxi(8, res)


## Re-bakes + re-applies the current def's tattoo to the live model (call after the design changes, e.g. from
## the paint UI). No-op without a model.
func repaint_tattoo() -> void:
	if _model_root != null and is_instance_valid(_model_root):
		_apply_tattoo(_def)


## Equips an OutfitItem onto the live model: registers it under each slot it occupies (evicting prior
## occupants), re-attaches the worn set, and re-drives morphs so the new cloth follows. No-op without a model.
func equip(item: OutfitItem) -> void:
	if item == null or _model_root == null or not is_instance_valid(_model_root):
		return
	# Evict any currently-worn item that shares ANY slot with the newcomer (a multi-slot occupant is removed
	# from all of its slots, not just the contested one), then register the newcomer under each of its slots.
	for slot: StringName in item.occupied_slots:
		var cur: Variant = _equipped.get(slot, null)
		if cur != null and cur != item:
			for s: StringName in _equipped.keys():
				if _equipped[s] == cur:
					_equipped.erase(s)
	for slot: StringName in item.occupied_slots:
		_equipped[slot] = item
	_refresh_outfits()


## Unequips whatever occupies `slot` (and every other slot that item also held). No-op when the slot is empty.
func unequip_slot(slot: StringName) -> void:
	var item: Variant = _equipped.get(slot, null)
	if item == null:
		return
	for s: StringName in _equipped.keys():
		if _equipped[s] == item:
			_equipped.erase(s)
	_refresh_outfits()


## Removes every worn outfit.
func unequip_all() -> void:
	if _equipped.is_empty():
		return
	_equipped.clear()
	_refresh_outfits()


## The deduped set of currently-worn OutfitItems (an item spanning several slots appears once).
func equipped_items() -> Array[OutfitItem]:
	return _worn_items()


## Re-applies skin + morphs to the ALREADY-built model with a new skin dict — the hook the owner connects
## to PlayerCharacter.cosmetics_changed so live customisation edits propagate (overworld player / preview /
## card models all re-render). No-op when nothing has been assembled yet.
func reapply_skin(new_skin: Dictionary) -> void:
	if _def == null or _model_root == null or not is_instance_valid(_model_root):
		return
	_def.skin = new_skin.duplicate(true)
	if _cosmetics_applier.is_valid():
		_cosmetics_applier.call(_model_root, _def.skin)
	HumanoidBodyShape.attach(_model_root, _build_shape(_def))
	_apply_tattoo(_def)  # cosmetics re-tint changed the skin override — re-composite the tattoo over it.
	character_reassembled.emit(_def.id)


## The merged morph weights this def applies: body.* + face.* channels, resolved & clamped. Exposed so a
## portrait renderer can request just the face subset (it filters on the "face." namespace).
func resolved_morphs() -> Dictionary:
	return _merge_morphs(_def) if _def != null else {}


# ── Internal ──────────────────────────────────────────────────────────────────────────────────────────

## The shape dict HumanoidBodyShape consumes for a def: the skin/cosmetics keys (so the compat layer sees any
## legacy body_* sliders) PLUS an explicit "morphs" sub-dict (the resolved body+face channel VALUES, 0–1)
## PLUS the normalized skeletal keys (body_scale / body_height / body_arm / body_leg). The explicit morphs take precedence over the
## legacy cosmetics keys for any overlapping channel, so an authored MorphSet wins over a stale slider.
func _build_shape(def: CharacterDefinition) -> Dictionary:
	var shape: Dictionary = def.skin.duplicate(true)
	shape["morphs"] = _merge_morphs(def)
	shape.merge(def.skeletal_shape(), true)
	return shape


## Re-attaches the worn outfit set and re-drives morphs (so cloth follows). Shared by equip/unequip. The
## head weld persists across outfit changes, so its head-clip is folded back in via _base_hide().
func _refresh_outfits() -> void:
	if _model_root == null or not is_instance_valid(_model_root):
		return
	HumanoidOutfit.apply(_model_root, _worn_items(), _base_hide())
	if _def != null:
		HumanoidBodyShape.attach(_model_root, _build_shape(_def))
	outfit_changed.emit()


## The non-outfit body-region hide: BodyRegion.HEAD when a separate head is welded (so the body's built-in
## head is clipped at the neck seam), else NONE.
func _base_hide() -> int:
	return BodyRegion.HEAD if _head_welded else BodyRegion.NONE


## Bakes the def's tattoo stroke list (if any, and it fits the current body) and composites it onto the skin;
## clears the tattoo layer otherwise. The bake is cached by TattooBaker, so repeated calls are cheap.
func _apply_tattoo(def: CharacterDefinition) -> void:
	if def == null or _model_root == null:
		return
	if def.tattoo != null and not def.tattoo.is_empty() and def.tattoo.fits_current_body():
		var tex: ImageTexture = TattooBaker.bake(def.tattoo, _tattoo_resolution)
		HumanoidSkin.apply_tattoo(_model_root, tex)
	else:
		HumanoidSkin.clear_tattoo(_model_root)


## The deduped worn OutfitItems (preserves no particular order; HumanoidOutfit re-sorts by layer).
func _worn_items() -> Array[OutfitItem]:
	var out: Array[OutfitItem] = []
	for slot: StringName in _equipped:
		var item: OutfitItem = _equipped[slot]
		if item != null and not out.has(item):
			out.append(item)
	return out


## Equips the def's `equipment` map ({slot id : outfit id}) through the registered resolver. No-op without a
## resolver (the equipment stays declarative until something can turn ids into OutfitItems).
func _equip_from_def(def: CharacterDefinition) -> void:
	_equipped.clear()
	# Use the explicitly-registered resolver if present, else fall back to the baked-outfit registry so a
	# def's `equipment` ids resolve to their conformed OutfitItems with no extra startup wiring.
	for slot: Variant in def.equipment:
		var oid := StringName(str(def.equipment[slot]))
		var item: Variant = _outfit_resolver.call(oid) if _outfit_resolver.is_valid() else OutfitItemRegistry.get_item(oid)
		if item is OutfitItem:
			for s: StringName in (item as OutfitItem).occupied_slots:
				_equipped[s] = item


## body.* + face.* resolved channel weights merged into one { id : weight } dict.
static func _merge_morphs(def: CharacterDefinition) -> Dictionary:
	var out: Dictionary = def.body_morphs().resolved()
	var face_weights: Dictionary = def.face_morphs().resolved()
	for id: Variant in face_weights:
		out[id] = face_weights[id]
	return out


## Default body build: instantiate the canonical body_v1 GLB when it exists. Returns true on success. When
## the export isn't present yet (Phase 0), returns false and leaves the root empty for the caller to fill —
## the demo registers the procedural-body builder so the pipeline still renders something.
static func _default_build_body(model_root: Node3D, _body_version: StringName) -> bool:
	if not ResourceLoader.exists(CharacterStandard.BODY_V1_SCENE):
		return false
	var packed: PackedScene = load(CharacterStandard.BODY_V1_SCENE) as PackedScene
	if packed == null:
		return false
	var inst: Node = packed.instantiate()
	if inst == null:
		return false
	inst.name = "BodyV1"
	model_root.add_child(inst)
	return true
