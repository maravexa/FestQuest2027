## PlayerAvatar — builds the overworld player's body (the chosen character or the fallback
## humanoid) plus its wearable equipment, in code.
##
## One place builds the player's body so the live player (PlayerController's PlayerModel) and the
## inventory 3D loadout preview look identical. `build_player(model_root)` is the entry point both
## use: it instances the character chosen in the Character Creator (CharacterRoster, current
## selection held by the PlayerCharacter autoload) as a GLB model, and only falls back to the
## procedural capsule/sphere humanoid when that character has no model file yet. `build_entry`
## builds a specific roster entry (used by the Character Creator's preview of a highlighted, not-yet-
## saved character).
##
## The procedural humanoid also adds named attachment-point nodes (RightHand / LeftHand / Head /
## Chest / Neck / Back) that wearable equipment meshes mount onto. `apply_loadout(model_root,
## equipped)` (re)builds the equipment meshes to match an equipped dictionary ({ slot_int: item_id })
## — used by both the live player (on EquipmentMgr's loadout_changed) and the preview. The meshes
## themselves are simple primitives kept within the overworld scene budget (explicit low
## tessellation, ≤ a handful of MeshInstance3Ds each). A GLB character gets bone-followed attachment
## points built by HumanoidAttachments (same six names, mounted to the rig's hand/head/chest bones),
## so apply_loadout drives worn gear on the real animated characters too — apply_loadout finds the
## points recursively, matching both the procedural body's direct children and the GLB's bone mounts.
## (The held-item grip offsets are conservative starting values pending a per-rig editor tune.)
##
## build_humanoid / apply_loadout / _build_glb are pure (no autoload/scene-tree assumptions), so
## they work inside a SubViewport world as well as in the live overworld; only build_player consults
## the PlayerCharacter autoload for the current selection.
class_name PlayerAvatar

## The toon material the humanoid skin uses (shared, never mutated). Equipment colours are
## duplicates of it via _toon().
const APPLIED_TATTOO := &"player_avatar_tattoo"

const _SKIN_MAT: ShaderMaterial = preload("res://ff27/materials/toon_player.tres")

## Name given to each equipment mesh subtree so apply_loadout can find and clear it.
const EQUIP_NODE: StringName = &"EquipMesh"

## Prefix on skinned outfit-part nodes parented under the skeleton. Distinct from HumanoidCosmetics'
## hair/brow prefix so worn outfits and cosmetics clear independently of one another.
const WORN_PREFIX: String = "Worn_"

## The procedural eyeball shader bound to body_v1's MH_Eye surface (see _apply_eyes).
const EYE_SHADER: Shader = preload("res://plugin_api/character/procedural_eye.gdshader")


## Name given to an instanced character GLB under the model root.
const CHARACTER_NODE: StringName = &"CharacterModel"

## The attachment points build_humanoid creates and apply_loadout clears between rebuilds.
const ATTACH_POINTS: Array[StringName] = [
	&"RightHand", &"LeftHand", &"Head", &"Chest", &"Neck", &"Back",
]

## Emissive (unshaded, glowing) shader, shared by the held spell orbs. Cheap on the Compatibility
## renderer — no lighting, an optional TIME-driven pulse, within the toon scene budget.
const _EMISSIVE_SHADER: Shader = preload("res://ff27/shaders/emissive.gdshader")

# Equipment palette (toon-shaded).
const _STEEL: Color = Color(0.72, 0.74, 0.80)
const _DARK_STEEL: Color = Color(0.40, 0.42, 0.48)
const _WOOD: Color = Color(0.45, 0.30, 0.16)
const _LEATHER: Color = Color(0.50, 0.32, 0.18)
const _CHAIN_BLUE: Color = Color(0.32, 0.50, 0.85)
const _GEM_BLUE: Color = Color(0.20, 0.55, 1.00)
const _STRING: Color = Color(0.85, 0.82, 0.70)
const _FLETCH: Color = Color(0.80, 0.30, 0.25)


## Builds the player's body under `model_root` from the CURRENT selection (PlayerCharacter): the
## chosen character's GLB model when its file is present, otherwise the procedural humanoid, then
## applies the character's saved cosmetics (hair / brows / colours). This is the entry point the live
## overworld player and the CyberGIRL inventory preview both use, so they always render the same
## customised character. Returns the body's HumanoidAnimator (so the live player can drive locomotion /
## actions), or null when the body is the non-animated procedural placeholder.
static func build_player(model_root: Node3D) -> HumanoidAnimator:
	EquipmentMgr.ensure_player_outfit()
	var animator: HumanoidAnimator = build_entry(model_root, PlayerCharacter.get_selected())
	var sel: StringName = PlayerCharacter.get_selected_id()
	if CharacterRoster.is_playable(sel):
		apply_cosmetics(model_root, PlayerCharacter.get_cosmetics(sel))
	return animator


## Builds the body for a SPECIFIC roster entry (a normalised dict from CharacterRoster) under
## `model_root`: instances its GLB when the file is present (applying the entry's scale / y_offset /
## yaw_deg), else falls back to the procedural humanoid. Used by build_player and by the Character
## Creator's preview (which shows a highlighted character that isn't the saved selection yet). Returns
## the GLB body's HumanoidAnimator (already idling), or null for the procedural placeholder.
static func build_entry(model_root: Node3D, entry: Dictionary, prepare_rig: bool = true) -> HumanoidAnimator:
	if model_root == null:
		return null
	var glb: String = str(entry.get("glb", ""))
	if glb != "" and ResourceLoader.exists(glb):
		if _build_glb(model_root, glb,
				float(entry.get("scale", 1.0)),
				float(entry.get("y_offset", 0.0)),
				float(entry.get("yaw_deg", 0.0))):
			return _setup_rig(model_root) if prepare_rig else null
	# No model (none chosen / not dropped in yet / failed to load): procedural placeholder body.
	build_humanoid(model_root)
	return null


## Builds a standalone character model for use as a CARD'S 3D object — the builder UnitModelFactory's
## character seam calls (registered by the PlayerCharacter autoload). Instances the character's base
## rig, then applies its saved look (a custom core / mod CharacterDef carries authored cosmetics +
## worn loadout; a built-in playable rig uses the player's saved per-character cosmetics). The model
## is seated with its FEET at y=0 — the factory's "drop onto terrain by the feet" convention — rather
## than the overworld's capsule-centre y_offset, which would sink a unit below its footing. Returns
## null for an unknown character id so the factory falls back to the card's model_scene / primitive.
static func build_card_model(character_id: StringName, default_outfit: Dictionary = {}, default_palettes: Dictionary = {}) -> Node3D:
	var entry: Dictionary = CharacterRoster.get_by_id(character_id)
	if entry.is_empty():
		return null
	entry = entry.duplicate()
	entry["y_offset"] = 0.0
	var root := Node3D.new()
	root.name = "CharacterModel_%s" % str(character_id)
	build_entry(root, entry)
	var def: CharacterDef = CharacterRegistry.get_def(character_id)
	apply_cosmetics(root, def.cosmetics if def != null else PlayerCharacter.get_cosmetics(character_id))
	if def != null and (not def.loadout.is_empty() or default_outfit.is_empty()):
		apply_loadout(root, def.loadout, def.loadout_palettes)
	elif not default_outfit.is_empty():
		apply_loadout(root, default_outfit, default_palettes)
	return root


## Arena migrates only the two legacy stock bodies to the current overworld body_v1.
## Explicit authored character identities and custom scenes keep their original routing.
## Defaults are deterministic per source body; they never read the selected player avatar.
static func build_arena_card_model(card: CardDefinition) -> Node3D:
	if card == null: return null
	if card.model_character_id != &"": return build_card_model(card.model_character_id)
	if card.model_scene == null: return null
	var source := card.model_scene.resource_path
	var female := source == "res://ff27/assets/characters/Universal Base Characters[Standard]/Base Characters/Godot - UE/Superhero_Female_FullBody.gltf"
	var male := source == "res://ff27/assets/characters/Universal Base Characters[Standard]/Base Characters/Godot - UE/Superhero_Male_FullBody.gltf"
	if not female and not male: return null
	var root := Node3D.new()
	root.name = "ArenaOperative_" + String(card.id)
	root.set_meta(&"operative_id", card.id)
	root.set_meta(&"body_version", CharacterStandard.BODY_VERSION)
	var entry := CharacterRoster.get_by_id(&"makehuman").duplicate()
	entry["y_offset"] = 0.0
	build_entry(root, entry)
	var cosmetics := CosmeticsCatalog.default_for(&"makehuman")
	cosmetics["body_masc"] = 0.25 if female else 0.75
	apply_cosmetics(root, cosmetics)
	var palette := "earth"
	if card.attack_ability != null:
		palette = {Constants.ElementType.FIRE: "fire", Constants.ElementType.FROST: "ice", Constants.ElementType.STORM: "storm", Constants.ElementType.HEX: "hex", Constants.ElementType.SANGUINE: "sanguine", Constants.ElementType.MAGIC: "hex"}.get(card.attack_ability.element, "earth")
	apply_loadout(root, {3: "archmagetunic", 7: "leggings_highwaist_ankle", 8: "mh_culturalibre_male_boots"}, {3: palette})
	return root


## Wires the animation rig onto a freshly-instanced GLB body: discovers its AnimationPlayer/Skeleton3D
## via HumanoidAnimator, and builds bone-followed equipment mount points on the skeleton so worn gear
## tracks the animated bones. Returns the animator (null only if the GLB unexpectedly carried no
## AnimationPlayer, in which case the static model still renders — just unanimated).
static func _setup_rig(model_root: Node3D) -> HumanoidAnimator:
	var animator: HumanoidAnimator = HumanoidAnimator.attach(model_root)
	if animator != null:
		var skel: Skeleton3D = animator.get_skeleton()
		if skel != null:
			# Pass model_root so the mounts orient gear to the model's frame (face the front),
			# not each rig's arbitrary bone-rest orientation.
			HumanoidAttachments.build_mount_points(skel, model_root)
	return animator


## Instances a character GLB under `model_root`, named CHARACTER_NODE, applying the placement
## transform. Returns true on success, false (leaving `model_root` untouched) when the path doesn't
## load to a Node3D scene — so the caller can fall back to the humanoid.
static func _build_glb(model_root: Node3D, glb_path: String, scale: float, y_offset: float, yaw_deg: float) -> bool:
	var packed: PackedScene = load(glb_path) as PackedScene
	if packed == null:
		push_warning("PlayerAvatar: '%s' is not a loadable scene; using placeholder body." % glb_path)
		return false
	var inst: Node = packed.instantiate()
	var model: Node3D = inst as Node3D
	if model == null:
		push_warning("PlayerAvatar: '%s' did not instance a Node3D; using placeholder body." % glb_path)
		if inst != null:
			inst.queue_free()
		return false
	model.name = String(CHARACTER_NODE)
	model.scale = Vector3.ONE * scale
	model.position = Vector3(0.0, y_offset, 0.0)
	model.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	model_root.add_child(model)
	return true


## Builds the humanoid body (body, head, nose indicator, two arms) plus the six attachment-point
## nodes under `model_root`. Mirrors the mesh PlayerController used to build inline. Call once.
static func build_humanoid(model_root: Node3D) -> void:
	var skin_mat: ShaderMaterial = _SKIN_MAT
	var dark_mat: ShaderMaterial = _toon(Color(0.3, 0.3, 0.3))

	# Body — centered at the model origin (capsule center).
	var body := MeshInstance3D.new()
	body.name = "Body"
	var body_mesh := CapsuleMesh.new()
	body_mesh.radius = 0.25
	body_mesh.height = 1.2
	body_mesh.radial_segments = 10
	body_mesh.rings = 4
	body.mesh = body_mesh
	body.material_override = skin_mat
	model_root.add_child(body)

	# Head — sphere above the body.
	var head := MeshInstance3D.new()
	head.name = "Head"
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.2
	head_mesh.height = 0.4
	head_mesh.radial_segments = 10
	head_mesh.rings = 5
	head.mesh = head_mesh
	head.material_override = skin_mat
	head.position = Vector3(0.0, 0.8, 0.0)
	model_root.add_child(head)

	# Nose indicator — small box on the front of the head, pointing in local -Z (forward).
	var nose := MeshInstance3D.new()
	nose.name = "NoseIndicator"
	var nose_mesh := BoxMesh.new()
	nose_mesh.size = Vector3(0.08, 0.08, 0.15)
	nose.mesh = nose_mesh
	nose.material_override = dark_mat
	nose.position = Vector3(0.0, 0.8, -0.25)
	model_root.add_child(nose)

	# Shared arm mesh.
	var arm_mesh := CapsuleMesh.new()
	arm_mesh.radius = 0.08
	arm_mesh.height = 0.55
	arm_mesh.radial_segments = 8
	arm_mesh.rings = 3

	var left_arm := MeshInstance3D.new()
	left_arm.name = "LeftArm"
	left_arm.mesh = arm_mesh
	left_arm.material_override = skin_mat
	left_arm.position = Vector3(-0.35, 0.1, 0.0)
	left_arm.rotation_degrees = Vector3(0.0, 0.0, 20.0)
	model_root.add_child(left_arm)

	var right_arm := MeshInstance3D.new()
	right_arm.name = "RightArm"
	right_arm.mesh = arm_mesh
	right_arm.material_override = skin_mat
	right_arm.position = Vector3(0.35, 0.1, 0.0)
	right_arm.rotation_degrees = Vector3(0.0, 0.0, -20.0)
	model_root.add_child(right_arm)

	# Attachment points — empty Node3Ds equipment meshes mount onto. Positioned at the matching
	# body location (hands at the arm tips, head over the head sphere, etc.).
	_add_attach(model_root, &"RightHand", Vector3(0.46, -0.16, 0.02))
	_add_attach(model_root, &"LeftHand", Vector3(-0.46, -0.16, 0.02))
	_add_attach(model_root, &"Head", Vector3(0.0, 0.80, 0.0))
	_add_attach(model_root, &"Chest", Vector3(0.0, 0.05, 0.0))
	_add_attach(model_root, &"Neck", Vector3(0.0, 0.58, 0.0))
	_add_attach(model_root, &"Back", Vector3(0.0, 0.20, 0.20))


## (Re)builds the equipment meshes under `model_root` to match `equipped` ({ slot_int: item_id }).
## Clears any previously-attached equipment first, so calling it again fully resyncs the loadout.
## Safe to call on a model with no attachment points (older / partial builds) — it no-ops those.
## `palette_by_slot` ({ slot_int → palette_id(String) }, parallel to `equipped`) recolours a worn garment
## with a ClothingPalette colourway — so one base garment serves every colour without a per-colour item.
## Empty = every garment renders its own default look.
static func apply_loadout(model_root: Node3D, equipped: Dictionary, palette_by_slot: Dictionary = {}) -> void:
	if model_root == null:
		return
	var skel: Skeleton3D = _find_skeleton(model_root)
	# Clear existing rigid equipment from every attachment point.
	for attach_name: StringName in ATTACH_POINTS:
		var ap: Node = model_root.find_child(String(attach_name), true, false)
		if ap == null:
			continue
		var existing: Node = ap.get_node_or_null(NodePath(String(EQUIP_NODE)))
		if existing != null:
			existing.free()
	# Clear previously-worn skinned outfit parts. WORN_PREFIX is the legacy raw-parts namespace;
	# HumanoidOutfit.clear drops the character-Phase-2 (conformed) namespace. Both are distinct from
	# HumanoidCosmetics' hair/brow default prefix, so cosmetics are never disturbed.
	if skel != null:
		HumanoidCosmetics.clear(skel, WORN_PREFIX)
	HumanoidOutfit.clear(model_root)
	# Reset the base body to its full mesh before re-applying — so removing an outfit re-shows the body,
	# and switching outfits re-clips from a clean state.
	HumanoidBodyMask.restore(model_root)
	# Attach the current loadout. A skinned outfit takes the Phase-2 path when a baked, body_v1-conforming
	# OutfitItem exists for its id (conforms + follows the BUILD morphs), else the legacy raw-parts path.
	var phase2_items: Array[OutfitItem] = []
	var palette_by_item: Dictionary = {}   # item_id → palette_id, joined from palette_by_slot on the slot.
	var has_legacy_outfit: bool = false
	var attached_skinned: bool = false
	var clip_neck_offset: float = 0.0
	for slot_key: Variant in equipped:
		var item_id: String = str(equipped[slot_key])
		if palette_by_slot.has(slot_key) and str(palette_by_slot[slot_key]) != "":
			palette_by_item[item_id] = str(palette_by_slot[slot_key])
		# Overworld spells held in a hand (SPELL_RIGHT / SPELL_LEFT): mount a glowing orb of the spell's
		# colour. The hand comes from the SLOT (a spell can be held in either), so resolve the attach point
		# from the slot rather than the item id.
		if SpellData.is_spell(item_id):
			var spell_attach: StringName = EquipmentData.spell_attach_for_slot(int(slot_key))
			if spell_attach == &"":
				continue
			var spell_ap: Node = model_root.find_child(String(spell_attach), true, false)
			if spell_ap == null:
				continue
			var spell_visual: Node3D = _build_spell_visual(item_id)
			if spell_visual == null:
				continue
			spell_visual.name = String(EQUIP_NODE)
			spell_ap.add_child(spell_visual)
			continue
		# Skinned outfits rebind to the skeleton and deform with it (no single bone mount).
		if EquipmentData.is_skinned(item_id):
			attached_skinned = true
			var baked: OutfitItem = OutfitItemRegistry.get_item(StringName(item_id))
			if baked != null and baked.fits_current_body():
				phase2_items.append(baked)  # HumanoidOutfit handles attach + region-hide below.
			else:
				_attach_skinned_outfit(skel, item_id)  # legacy raw parts (no conform / morph-follow)
				if BodyRegion.hides_below_neck(EquipmentData.hides_for(item_id)):
					has_legacy_outfit = true
					clip_neck_offset = float(EquipmentData.fit_for(item_id).get("neck_offset", 0.0))
			continue
		# A held weapon/shield mounts on the hand its SLOT names (WEAPON/TWO_HANDED→right, OFFHAND→left), so a
		# hand-targeted weapon (1H in off-hand, single-wielded 2H) renders on the correct hand regardless of
		# the item's intrinsic attach. Non-hand slots (helmet/amulet/…) fall back to the item's own attach.
		var attach_name: StringName = EquipmentData.hand_attach_for_slot(int(slot_key))
		if attach_name == &"":
			attach_name = EquipmentData.attach_for(item_id)
		if attach_name == &"":
			continue
		var ap: Node = model_root.find_child(String(attach_name), true, false)
		if ap == null:
			continue
		var visual: Node3D = _build_equipment_visual(item_id)
		if visual == null:
			continue
		visual.name = String(EQUIP_NODE)
		ap.add_child(visual)
	# Phase-2 outfits: HumanoidOutfit reskins the conformed parts + clips the covered body regions.
	if not phase2_items.is_empty():
		HumanoidOutfit.apply(model_root, phase2_items, BodyRegion.NONE, palette_by_item)
	# Legacy skinned outfits clip the body at the rig's neck line (the body skin is one mesh incl. the head).
	if has_legacy_outfit:
		HumanoidBodyMask.apply_clip(model_root, clip_neck_offset)
	# Re-drive the morph pass so any freshly-attached garment blendshapes (Phase-2 conformed, or a legacy
	# part that happens to ship morph-id blendshapes) pick up the body's current morph weights.
	if attached_skinned:
		HumanoidBodyShape.redrive(model_root)


## Attaches a skinned outfit's parts onto the character `skel` so the clothing deforms with the animated
## body — reusing HumanoidCosmetics' name-based skin rebind (the same path hair/brows use), under the
## WORN_PREFIX namespace so each part clears independently of cosmetics. The bone-name rebind scale-
## normalises each part to THIS rig (a garment authored on the shared rig fits every character on it for
## free); the outfit's optional fit nudge (fit_scale / fit_offset) corrects an off-proportioned custom
## garment. The base body it covers is hidden by the caller (HumanoidBodyMask) so no normal-inflation is
## needed. No-op without a skeleton (the procedural placeholder body has none), so outfits show only on
## the real rigged characters.
static func _attach_skinned_outfit(skel: Skeleton3D, item_id: String) -> void:
	if skel == null:
		return
	var parts: Array = EquipmentData.parts_for(item_id)
	var fit: Dictionary = EquipmentData.fit_for(item_id)
	var fit_scale: float = float(fit.get("scale", 1.0))
	var fit_offset: Vector3 = fit.get("offset", Vector3.ZERO)
	for i: int in range(parts.size()):
		HumanoidCosmetics.attach(skel, String(parts[i]), "%s_%d" % [item_id, i], WORN_PREFIX, fit_scale, fit_offset)


## (Re)applies hair / eyebrow meshes and hair / eye / skin colour tints to a base character's model
## (`model_root` as built by build_entry / build_player). `cosmetics` is a CosmeticsCatalog dict
## ({ hair, hair_color, brows, eye_color, skin }). Clears any previously-applied cosmetics first, so it
## fully resyncs on every call (cheap — called on customisation changes, not per frame). No-op when the
## model has no Skeleton3D (the procedural placeholder body, or a non-base rig), so it's always safe to
## call regardless of which character is built.
static func apply_cosmetics(model_root: Node3D, cosmetics: Dictionary) -> void:
	if model_root == null:
		return
	var skel: Skeleton3D = _find_skeleton(model_root)
	if skel == null:
		return
	HumanoidCosmetics.clear(skel)
	var cos: Dictionary = CosmeticsCatalog.normalize(cosmetics)
	# Hair mesh (reskinned onto the character's head bone). On the MakeHuman body_v1 use the body_v1-CONFORMED
	# hairstyle (Surface-Deform-wrapped to the MakeHuman skull) instead of the raw UE asset, so it sits flush;
	# the conform binds to body_v1's own Head, so no fit offset is needed.
	var is_mh_body: bool = _has_region_body(model_root)
	if model_root.has_meta(APPLIED_TATTOO):
		HumanoidSkin.clear_tattoo(model_root)
		model_root.remove_meta(APPLIED_TATTOO)
	var hair_path: String = CosmeticsCatalog.hair_path(cos["hair"])
	if is_mh_body:
		hair_path = CosmeticsCatalog.fitted_cosmetic_path(hair_path)
	if hair_path != "":
		HumanoidCosmetics.attach(skel, hair_path, "Hair")
	# Eyebrows. "default" = the base body's natural brows: on the Quaternius bases that's their built-in
	# brow surface (shown here, attaching nothing); on the MakeHuman body_v1 — which has NO baked brows — it
	# is the conformed MH brow attached below. "none" omits brows. (The old Arched/Soft swaps were removed.)
	var brow_id: StringName = cos["brows"]
	_set_builtin_brows_visible(model_root, brow_id == &"default")
	var brow_path: String = CosmeticsCatalog.brow_path(brow_id)
	if is_mh_body and brow_id == &"default":
		# body_v1 ships no built-in brows, so its "default" resolves to the conformed MakeHuman brow.
		brow_path = CosmeticsCatalog.mh_default_brow_path()
	elif is_mh_body:
		brow_path = CosmeticsCatalog.fitted_cosmetic_path(brow_path)
	if brow_path != "":
		HumanoidCosmetics.attach(skel, brow_path, "Brows")
	# Lips / lipstick. "nude" = bare lips (attach nothing). Any other style attaches the conformed lip overlay
	# (MakeHuman body only); it carries the mouth/face morph blendshapes so HumanoidBodyShape drives it in
	# lockstep with the lips. _apply_lips (below) tints + finishes it per the chosen style.
	if is_mh_body and cos["lip_style"] != &"nude":
		var lip_path: String = CosmeticsCatalog.mh_lips_path()
		if lip_path != "":
			HumanoidCosmetics.attach(skel, lip_path, "Lips")
	# Colour tints LAST, so the freshly-attached hair / brow meshes are tinted in the same pass. Each
	# axis honours its custom hex override (Character Creator colour picker) when set, else its preset.
	_tint_cosmetics(model_root,
			CosmeticsCatalog.effective_hair_color(cos),
			CosmeticsCatalog.effective_brow_color(cos),
			CosmeticsCatalog.effective_eye_color(cos),
			CosmeticsCatalog.effective_skin_color(cos))
	# body_v1's procedural eyeballs (MH_Eye): style + colour from the cosmetics (overrides the generic tint).
	_apply_eyes(model_root, CosmeticsCatalog.effective_eye_color(cos),
			CosmeticsCatalog.eye_style_mode(cos.get("eye_style", &"human")))
	# Lipstick: tint + finish the lip overlay (no-op when the style is Nude / the overlay isn't attached).
	_apply_lips(model_root, CosmeticsCatalog.effective_lip_color(cos),
			CosmeticsCatalog.lip_finish(cos["lip_style"]))
	# Per-surface dye variant (Clothing Editor Hair mode): if the worn hair / brow carries a material_maps
	# dye, it wins over the single-colour tint above (a no-op for a plain hairstyle).
	_apply_cosmetic_dye(model_root, cos)
	# Body proportions: the interim gender-slider keys (body_shoulders/chest/hips) now route through the
	# morph compat shim to blendshape weights, and bones carry only height/limb skeletal scale (see
	# HumanoidBodyShape + plugin_api/character/body_shape_compat.gd). Passing the whole cosmetics dict lets
	# the shim read its legacy keys; neutral (0.5) sliders leave the body untouched, so defaults are safe.
	HumanoidBodyShape.attach(model_root, cos)
	if is_mh_body and cos.has("tattoo"):
		var design := TattooDesign.from_json(cos["tattoo"])
		if design != null and not design.is_empty():
			HumanoidSkin.apply_tattoo(model_root, TattooBaker.bake(design, 512))
			model_root.set_meta(APPLIED_TATTOO, true)


## Re-applies ONLY the hair / eye / skin colour tints to an already-built, already-cosmeticked model —
## no hair / brow mesh re-attach. Cheap enough for live colour-picker dragging (the Character Creator
## uses this for colour-only edits and the full apply_cosmetics only for hairstyle / eyebrow swaps).
## Each axis honours its custom hex override when set, else its palette preset. No-op without a
## Skeleton3D (the procedural placeholder body / a non-base rig), like apply_cosmetics.
static func retint_cosmetics(model_root: Node3D, cosmetics: Dictionary) -> void:
	if model_root == null or _find_skeleton(model_root) == null:
		return
	var cos: Dictionary = CosmeticsCatalog.normalize(cosmetics)
	_tint_cosmetics(model_root,
			CosmeticsCatalog.effective_hair_color(cos),
			CosmeticsCatalog.effective_brow_color(cos),
			CosmeticsCatalog.effective_eye_color(cos),
			CosmeticsCatalog.effective_skin_color(cos))
	_apply_eyes(model_root, CosmeticsCatalog.effective_eye_color(cos),
			CosmeticsCatalog.eye_style_mode(cos.get("eye_style", &"human")))
	_apply_lips(model_root, CosmeticsCatalog.effective_lip_color(cos),
			CosmeticsCatalog.lip_finish(cos["lip_style"]))
	_apply_cosmetic_dye(model_root, cos)


## Re-applies ONLY the body-shape bone scaling (the granular gender slider) to an already-built model —
## no hair/brow/tint work. Cheap enough for live slider dragging (the Character Creator uses this for
## body-shape edits and the full apply_cosmetics only for hairstyle / eyebrow swaps). No-op without a
## Skeleton3D (the procedural placeholder body / a non-base rig), like apply_cosmetics.
static func apply_body_shape(model_root: Node3D, cosmetics: Dictionary) -> void:
	if model_root == null:
		return
	HumanoidBodyShape.attach(model_root, CosmeticsCatalog.normalize(cosmetics))


# ── Internal builders ───────────────────────────────────────────────────────────────────

## True when this model is the MakeHuman body_v1 (its body mesh carries the per-vertex region attribute).
## Used to apply body_v1-only cosmetic fit nudges (e.g. hair) without touching the UE Superhero bodies.
static func _has_region_body(model_root: Node3D) -> bool:
	for n: Node in model_root.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi != null and mi.mesh != null and BodyRegionMap.has_region_data(mi.mesh):
			return true
	return false


## First Skeleton3D anywhere under `model_root`, or null (procedural body / no rig).
static func _find_skeleton(model_root: Node3D) -> Skeleton3D:
	var found: Array[Node] = model_root.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		return null
	return found[0] as Skeleton3D


## Shows / hides the base mesh's built-in "Eyebrows" surface (a separate MeshInstance3D on the
## Universal Base characters), used when the player swaps to a different brow style or removes them.
static func _set_builtin_brows_visible(model_root: Node3D, vis: bool) -> void:
	var brows: Node = model_root.find_child("Eyebrows", true, false)
	if brows is MeshInstance3D:
		(brows as MeshInstance3D).visible = vis


## Tints the character's hair / brow / eye / skin materials by overriding each matching surface with an
## albedo-tinted duplicate. ATTACHED cosmetics are matched by their node NAMESPACE — every surface under
## a "Cosmetic_Hair*" node takes the hair colour and every surface under a "Cosmetic_Brows*" node the brow
## colour, REGARDLESS of the imported material name. (This is the robust path: MakeHuman hairs are named
## "Human.<asset>" — only some contain "hair" — so a material-name match silently skipped half of them and
## any non-"hair" surface of a multi-part hairstyle; namespace matching colours them all.) Body-embedded
## surfaces (the base mesh's skin / eyes, and the Quaternius bases' built-in brows that are part of the
## head mesh, not an attached node) keep the material-name match. Re-runnable: tints a fresh duplicate and
## sets albedo absolutely, so repeated applies don't compound. A dyed hair VARIANT is repainted on top by
## _apply_cosmetic_dye, so its material_maps win over this single colour.
static func _tint_cosmetics(model_root: Node3D, hair: Color, brow: Color, eye: Color, skin: Color) -> void:
	var hair_ns: String = "%sHair" % HumanoidCosmetics.COSMETIC_PREFIX
	var brow_ns: String = "%sBrows" % HumanoidCosmetics.COSMETIC_PREFIX
	var lips_ns: String = "%sLips" % HumanoidCosmetics.COSMETIC_PREFIX
	var meshes: Array[Node] = model_root.find_children("*", "MeshInstance3D", true, false)
	for m: Node in meshes:
		var mi: MeshInstance3D = m as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var node_name: String = mi.name
		var is_hair_node: bool = node_name.begins_with(hair_ns)
		var is_brow_node: bool = node_name.begins_with(brow_ns)
		if node_name.begins_with(lips_ns):
			continue  # the lip overlay is tinted + finished by _apply_lips, not here.
		for s: int in range(mi.mesh.get_surface_count()):
			# Read the PRISTINE material off the (shared, unmutated) mesh — not get_active_material,
			# which would return a prior tint override on re-apply. This keeps the source name + base
			# colour stable across repeated applies, and naturally skips primitive equipment meshes
			# (whose colour lives in a material_override, so the mesh surface itself has none).
			var src: Material = mi.mesh.surface_get_material(s)
			if src == null:
				continue
			var col: Color
			if is_hair_node:
				col = hair  # robust: EVERY surface of an attached hairstyle, whatever its material name.
			elif is_brow_node:
				col = brow
			else:
				var mat_name: String = str(src.resource_name).to_lower()
				# Brows tint with their OWN colour. Match the SPECIFIC brow material names ("mh_brow" /
				# "eyebrow") — NOT a bare "brow" substring, which also matches unrelated colours like
				# "DarkBrown" (the amulet chain). Checked BEFORE "eye" since "eyebrow" contains "eye".
				if mat_name.contains("mh_brow") or mat_name.contains("eyebrow"):
					col = brow
				elif mat_name.contains("hair"):
					col = hair
				elif mat_name.contains("eye"):
					col = eye
				elif mat_name.contains("superhero") or mat_name.contains("skin") or mat_name.contains("body"):
					col = skin
				else:
					continue
			var dup: Material = src.duplicate() as Material
			_set_albedo(dup, col)
			mi.set_surface_override_material(s, dup)


## Applies a worn hair / brow's per-surface dye variant (CosmeticItem.material_maps) on top of the flat
## colour tint, so a Clothing-Editor hair variant renders its MAIN/ALT/ACCENT dye + finish. A no-op for a
## plain (un-dyed) hairstyle. Runs after _tint_cosmetics in both apply_cosmetics and retint_cosmetics so
## the variant always wins over the live colour picker.
static func _apply_cosmetic_dye(model_root: Node3D, cos: Dictionary) -> void:
	var hair_maps: Dictionary = CosmeticsCatalog.cosmetic_material_maps(cos.get("hair", &""))
	if not hair_maps.is_empty():
		ClothingDyer.apply_to_meshes(_cosmetic_meshes(model_root, "Hair"), hair_maps)
	var brow_maps: Dictionary = CosmeticsCatalog.cosmetic_material_maps(cos.get("brows", &""))
	if not brow_maps.is_empty():
		ClothingDyer.apply_to_meshes(_cosmetic_meshes(model_root, "Brows"), brow_maps)


## The MeshInstance3Ds of an attached cosmetic namespace ("Hair" / "Brows"), for per-surface dyeing.
static func _cosmetic_meshes(model_root: Node3D, label: String) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	var pattern: String = "%s%s*" % [HumanoidCosmetics.COSMETIC_PREFIX, label]
	for n: Node in model_root.find_children(pattern, "MeshInstance3D", true, false):
		out.append(n as MeshInstance3D)
	return out


## Binds the procedural eye shader to body_v1's eyeball surface (material 'MH_Eye' ONLY — the UE Superhero
## bodies' textured 'MI_Eyes' are left to the generic tint). `eye_mode` is procedural_eye.gdshader's mode
## (0 solid / 1 glowing / 2 human); `eye_color` drives the iris (human) / solid colour / glow. No-op when
## the body has no MH_Eye surface (Superhero bodies / procedural placeholder), so it's always safe.
static func _apply_eyes(model_root: Node3D, eye_color: Color, eye_mode: int) -> void:
	for n: Node in model_root.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		for s: int in range(mi.mesh.get_surface_count()):
			var src: Material = mi.mesh.surface_get_material(s)
			if src == null or not str(src.resource_name).to_lower().contains("mh_eye"):
				continue
			var mat := ShaderMaterial.new()
			mat.shader = EYE_SHADER
			mat.set_shader_parameter("eye_mode", eye_mode)
			mat.set_shader_parameter("eye_color", eye_color)
			mi.set_surface_override_material(s, mat)


## Tints + finishes body_v1's lip overlay (material 'MH_Lips' ONLY). `lip_color` is the lipstick colour;
## `finish` is { roughness, metallic } from the chosen lip style. No-op when no lip overlay is attached (the
## Nude style, or a non-MakeHuman body), so it's always safe to call.
static func _apply_lips(model_root: Node3D, lip_color: Color, finish: Dictionary) -> void:
	for n: Node in model_root.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		for s: int in range(mi.mesh.get_surface_count()):
			var src: Material = mi.mesh.surface_get_material(s)
			if src == null or not str(src.resource_name).to_lower().contains("mh_lips"):
				continue
			var mat := StandardMaterial3D.new()
			mat.albedo_color = lip_color
			mat.roughness = float(finish.get("roughness", 0.5))
			mat.metallic = float(finish.get("metallic", 0.0))
			mi.set_surface_override_material(s, mat)


## Sets a material's albedo tint, supporting both the glTF StandardMaterial3D / ORMMaterial3D and the
## toon ShaderMaterial used by the procedural body / equipment.
static func _set_albedo(mat: Material, col: Color) -> void:
	if mat is BaseMaterial3D:
		(mat as BaseMaterial3D).albedo_color = col
		# body_v1 carries a "region" COLOR_0 attribute (Phase 2 hide masks); Godot's glTF
		# importer auto-enables vertex_color_use_as_albedo when COLOR_0 is present, which
		# multiplies the skin by the near-black region colour → a pitch-black body that
		# ignores the tint. The region colour is data, never meant as albedo, so force it off.
		(mat as BaseMaterial3D).vertex_color_use_as_albedo = false
	elif mat is ShaderMaterial:
		(mat as ShaderMaterial).set_shader_parameter("albedo_color", col)


static func _add_attach(model_root: Node3D, attach_name: StringName, pos: Vector3) -> void:
	var node := Node3D.new()
	node.name = String(attach_name)
	node.position = pos
	model_root.add_child(node)


## A duplicate of the toon skin material with a custom albedo (so equipment shares the player's
## flat-shaded look). Duplicated per build — equipment changes are infrequent.
static func _toon(color: Color) -> ShaderMaterial:
	var mat: ShaderMaterial = _SKIN_MAT.duplicate() as ShaderMaterial
	mat.set_shader_parameter("albedo_color", color)
	return mat


static func _box(size: Vector3, pos: Vector3, mat: ShaderMaterial, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	return mi


static func _cyl(radius: float, height: float, radial: int, pos: Vector3, mat: ShaderMaterial, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = radial
	mesh.rings = 1
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	return mi


static func _sphere(radius: float, radial: int, rings: int, pos: Vector3, mat: ShaderMaterial) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = radial
	mesh.rings = rings
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	return mi


## Builds the 3D mesh subtree for a wearable item, oriented for its attachment point. Returns a
## Node3D root (named by the caller) or null for an unknown id.
static func _build_equipment_visual(item_id: String) -> Node3D:
	# Blacksmith-assembled weapon: build it from its components (WeaponAssembler) before the one-GLB
	# paths, since a blueprint has no single "model" path in EquipmentData.
	if WeaponBlueprintRegistry.is_blueprint(item_id):
		return _build_weapon_blueprint(item_id)
	# Prefer the GLB art model when the piece defines one in EquipmentData (sword / bow / shield /
	# armor / amulet). Fall back to the procedural primitive build when there is no model or it can't
	# load — helmet + arrow_quiver have no GLB in the asset set, so they always take the procedural path.
	var model: Node3D = _build_equipment_model(item_id)
	if model != null:
		return model
	match item_id:
		"shield":
			return _build_shield()
		"maras_amulet":
			return _build_amulet()
		"arrow_quiver":
			return _build_quiver()
	return null


## Builds a worn piece's GLB model (fitted + grip-offset) from its EquipmentData entry, or null when
## the piece has no "model" path or the GLB can't be loaded (caller then uses the procedural builder).
static func _build_equipment_model(item_id: String) -> Node3D:
	var data: Dictionary = EquipmentData.entry_for(item_id)
	var path: String = String(data.get("model", ""))
	if path == "":
		return null
	# Resolve the grip fit through GearFit: the EquipmentData (normalised) defaults with any saved per-item
	# "Adjust Fit" override layered on top, so core gear uses the convention and modded gear can be aligned.
	var fit: Dictionary = GearFit.get_fit(item_id)
	var model: Node3D = ModelMeshBuilder.build_fitted(path,
			float(fit.get("height", 0.0)),
			float(data.get("model_size", 0.0)),
			float(fit.get("scale", 1.0)))
	if model == null:
		return null
	model.position = fit["pos"] as Vector3
	# YZX (not Godot's default YXZ): with the held-gear -90° X baseline, YXZ would gimbal-lock the Y and Z
	# nudges onto one axis. YZX keeps X innermost so Y (yaw) and Z (roll) stay independent in the Adjust Fit
	# tool. Identical to YXZ for any rotation with Z=0, so existing tunes are unaffected. See EquipmentData.
	model.rotation_order = EULER_ORDER_YZX
	model.rotation_degrees = fit["rot"] as Vector3
	return model


## Builds a Blacksmith-assembled weapon (WeaponBlueprint) from its components and seats it in the hand
## like a one-piece weapon GLB: WeaponAssembler reconstructs the weapon (the split kept source coords, so
## the parts reassemble into the original normalised weapon), then it is sized to the blueprint's height
## and given the held-gear grip offset — all through the SAME GearFit path _build_equipment_model uses, so
## the -90° X / -15° Y baseline (and any "Adjust Fit" override) applies identically. Null on an unknown id.
static func _build_weapon_blueprint(item_id: String) -> Node3D:
	var bp: WeaponBlueprint = WeaponBlueprintRegistry.get_blueprint(StringName(item_id))
	if bp == null:
		return null
	var root: Node3D = WeaponAssembler.assemble(bp)
	if root == null:
		return null
	var fit: Dictionary = GearFit.get_fit(item_id)
	ModelMeshBuilder.fit_node(root, float(fit.get("height", 0.0)), 0.0, float(fit.get("scale", 1.0)))
	root.position = fit["pos"] as Vector3
	root.rotation_order = EULER_ORDER_YZX
	root.rotation_degrees = fit["rot"] as Vector3
	return root


## Shield — strapped to the left hand, face toward the model's front (-Z).
static func _build_shield() -> Node3D:
	var root := Node3D.new()
	var wood: ShaderMaterial = _toon(_WOOD)
	var dark: ShaderMaterial = _toon(_DARK_STEEL)
	root.position = Vector3(0.0, 0.12, 0.0)
	root.add_child(_box(Vector3(0.34, 0.46, 0.04), Vector3(0.0, 0.0, -0.04), wood))    # board
	root.add_child(_sphere(0.07, 8, 4, Vector3(0.0, 0.0, -0.08), dark))                # boss
	return root


## Mara's Amulet — a simple blue necklace: a thin ring around the neck with a blue gem pendant.
static func _build_amulet() -> Node3D:
	var root := Node3D.new()
	var chain: ShaderMaterial = _toon(_CHAIN_BLUE)
	var gem: ShaderMaterial = _toon(_GEM_BLUE)

	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.18
	torus.outer_radius = 0.22
	torus.rings = 16
	torus.ring_segments = 6
	ring.mesh = torus
	ring.material_override = chain
	root.add_child(ring)                                                              # ring (hole along Y)

	root.add_child(_sphere(0.045, 6, 4, Vector3(0.0, -0.14, -0.17), gem))             # pendant gem
	return root


## Spell orb — a small glowing sphere of the spell's colour, held hovering just above the palm. The
## visual for an overworld SpellData spell equipped into a hand (SPELL_RIGHT / SPELL_LEFT).
static func _build_spell_visual(spell_id: String) -> Node3D:
	var col: Color = SpellData.get_color(spell_id)
	var root := Node3D.new()
	var orb := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.07
	mesh.height = 0.14
	mesh.radial_segments = 8
	mesh.rings = 4
	orb.mesh = mesh
	orb.material_override = _emissive_mat(col, 2.2, 2.5, 0.5)
	orb.position = Vector3(0.0, 0.05, 0.0)   # hover just above the palm
	root.add_child(orb)
	return root


## Builds an unshaded emissive material (glowing) in `color`. pulse_speed > 0 makes it breathe between
## pulse_min and full energy (TIME-driven in the shader — no per-frame script work).
static func _emissive_mat(color: Color, energy: float, pulse_speed: float, pulse_min: float) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = _EMISSIVE_SHADER
	mat.set_shader_parameter("emission_color", color)
	mat.set_shader_parameter("emission_energy", energy)
	mat.set_shader_parameter("pulse_speed", pulse_speed)
	mat.set_shader_parameter("pulse_min", pulse_min)
	return mat


## Arrow quiver — a leather tube on the back with a few fletched arrows poking out the top.
static func _build_quiver() -> Node3D:
	var root := Node3D.new()
	var leather: ShaderMaterial = _toon(_LEATHER)
	var shaft: ShaderMaterial = _toon(Color(0.55, 0.40, 0.22))
	var fletch: ShaderMaterial = _toon(_FLETCH)
	# Tube tilted slightly so it reads as slung over the shoulder.
	root.rotation_degrees = Vector3(14.0, 0.0, 0.0)
	root.add_child(_cyl(0.075, 0.42, 8, Vector3(0.0, 0.0, 0.0), leather))             # tube
	var offsets: Array[float] = [-0.045, 0.0, 0.045]
	for ox: float in offsets:
		root.add_child(_box(Vector3(0.01, 0.34, 0.01), Vector3(ox, 0.32, 0.0), shaft))    # arrow shaft
		root.add_child(_box(Vector3(0.03, 0.06, 0.004), Vector3(ox, 0.46, 0.0), fletch))  # fletching
	return root
