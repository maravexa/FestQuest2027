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

## Injected seam: build the body_v1 mesh under a model root.
##   Callable(model_root: Node3D, body_version: StringName) -> void
static var _body_builder: Callable = Callable()

## Injected seam: apply skin / cosmetics (hair, brows, tints, legacy body morphs) to a built model.
##   Callable(model_root: Node3D, skin: Dictionary) -> void
static var _cosmetics_applier: Callable = Callable()

## The def + model this instance currently owns (so reapply_skin can target the live model).
var _def: CharacterDefinition = null
var _model_root: Node3D = null


## Registers the body-mesh builder (ff27/PlayerAvatar supplies build_entry/build_humanoid through a small
## adapter). Idempotent; last registration wins.
static func register_body_builder(c: Callable) -> void:
	_body_builder = c


## Registers the cosmetics applier (ff27/PlayerAvatar.apply_cosmetics). Idempotent.
static func register_cosmetics_applier(c: Callable) -> void:
	_cosmetics_applier = c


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

	# 2. Skin / cosmetics through the existing pipeline (hair / brows / tint + legacy body_* morphs).
	if _cosmetics_applier.is_valid():
		_cosmetics_applier.call(model_root, def.skin)

	# 3. Full morph + skeletal pass — the body & face MorphSets plus height/limb scale. This reuses the
	#    HumanoidBodyShape node the cosmetics applier created (if any) and re-applies the COMPLETE set, so
	#    face morphs and skeletal scale (which the legacy cosmetics path doesn't carry) are included.
	HumanoidBodyShape.attach(model_root, _build_shape(def))

	character_assembled.emit(def.id)
	return model_root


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
	character_reassembled.emit(_def.id)


## The merged morph weights this def applies: body.* + face.* channels, resolved & clamped. Exposed so a
## portrait renderer can request just the face subset (it filters on the "face." namespace).
func resolved_morphs() -> Dictionary:
	return _merge_morphs(_def) if _def != null else {}


# ── Internal ──────────────────────────────────────────────────────────────────────────────────────────

## The shape dict HumanoidBodyShape consumes for a def: the skin/cosmetics keys (so the compat shim sees the
## legacy body_* sliders) PLUS an explicit "morphs" sub-dict (the resolved body+face channels) PLUS the
## height/limb skeletal multipliers. The explicit morphs take precedence over the legacy keys for any
## overlapping channel, so an authored MorphSet wins over a stale slider.
func _build_shape(def: CharacterDefinition) -> Dictionary:
	var shape: Dictionary = def.skin.duplicate(true)
	shape["morphs"] = _merge_morphs(def)
	for key: StringName in CharacterDefinition.SKELETAL_KEYS:
		shape[String(key)] = def.skeletal_scale(key)
	return shape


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
