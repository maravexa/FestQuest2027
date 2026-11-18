## UnitModelFactory — turns a CardDefinition into a 3D world model.
##
## Reusable across layers (Empire Icon RTS today; a future 3D TCG board could share it).
## A card's model is a geometry primitive whose FACES are painted the faction fill color and
## whose EDGE BORDER is an inverted-hull outline in the rarity color — cheap and friendly to
## the Compatibility renderer (no per-edge geometry, primitive tessellation held to the
## CLAUDE.md budgets). Built models have their origin at the model's FEET (y = 0) so callers
## can drop them straight onto sampled terrain height.
##
## Models are cached per (card_id, shape); build() returns a lightweight duplicate() that
## shares mesh/material sub-resources, so spawning hundreds of units stays cheap.
class_name UnitModelFactory
extends RefCounted

## Shape ids mirror CardDefinition.model_shape's @export_enum order.
enum Shape { AUTO = 0, CYLINDER = 1, BOX = 2, CAPSULE = 3, SPHERE = 4 }

## Outline scale-up factor for the rarity edge border.
const _OUTLINE_GROW: float = 1.09
## Authored body height (world units) so models read at a consistent RTS scale.
const _BODY_HEIGHT: float = 1.4
const _BODY_RADIUS: float = 0.45

## card_id+"_"+shape -> Node3D template
static var _cache: Dictionary = {}

## Optional character-model builder, injected by the ff27 layer (which owns the avatar pipeline) so
## this shared factory — and Empire Icon, the 3D Object Editor and the Card Editor that lean on it —
## stay free of any ff27 dependency (the "delete ff27/ and the shared layers still work" invariant).
## Given a character id it returns a freshly-built character Node3D (base rig + cosmetics + loadout),
## or null for an unknown id. When no builder is registered (e.g. ff27 stripped) a character-backed
## card falls back to its model_scene / primitive.
static var _character_builder: Callable = Callable()
static var _arena_builder: Callable = Callable()

## Optional Arena-only migration supplied by the avatar owner; other consumers keep build().
static func register_arena_builder(builder: Callable) -> void:
	_arena_builder = builder

static func build_arena(card: CardDefinition) -> Node3D:
	if _arena_builder.is_valid():
		var model: Node3D = _arena_builder.call(card)
		if model != null: return model
	return build(card)


## Registers the character-model builder (PlayerAvatar.build_card_model). Called once at startup by
## the ff27 layer. Idempotent — a later call replaces the hook.
static func register_character_builder(cb: Callable) -> void:
	_character_builder = cb


## True once a character builder has been registered (the ff27 avatar pipeline is present).
static func has_character_builder() -> bool:
	return _character_builder.is_valid()


## Builds the character with `id` via the injected builder (the ff27 avatar pipeline), or null when no
## builder is registered / the id is empty. Public seam for tools that hold a character id but no
## CardDefinition — the Card Editor's "My Characters" grid renders its thumbnails through this. Never
## cached: a character is a hero-tier model and the build pulls its live cosmetics + loadout.
## Callers can supply a default outfit for the character when it has no authored loadout.
static func build_character_by_id(id: StringName, default_outfit: Dictionary = {}, default_palettes: Dictionary = {}) -> Node3D:
	if id == &"" or not _character_builder.is_valid():
		return null
	if default_outfit.is_empty():
		return _character_builder.call(id) as Node3D
	return _character_builder.call(id, default_outfit, default_palettes) as Node3D


## Builds the character mapped onto `card` (model_character_id) via the injected builder, or null when
## the card maps no character / no builder is registered / the id is unknown — so callers fall through
## to model_scene / primitive.
static func _build_character(card: CardDefinition) -> Node3D:
	return build_character_by_id(card.model_character_id)


## Build (or fetch a cached) 3D model for a card. shape_override picks the primitive when
## the card itself is AUTO (the RTS uses this to vary villager/fighter/hero silhouettes that
## otherwise share a card_class). Returns a fresh node ready to add to the tree.
static func build(card: CardDefinition, shape_override: int = -1) -> Node3D:
	if card == null:
		return _fallback_model(Color.MAGENTA, Color.WHITE)

	# A mapped character wins outright (built fresh through the ff27 avatar pipeline).
	var character: Node3D = _build_character(card)
	if character != null:
		return character

	# Explicit authored scene wins next.
	if card.model_scene != null:
		return card.model_scene.instantiate()

	var shape: int = shape_override if shape_override >= 0 else card.model_shape
	if shape == Shape.AUTO:
		shape = _shape_for_class(card.card_class)

	var key: String = "%s_%d" % [str(card.id), shape]
	var template: Node3D = _cache.get(key, null)
	if template == null:
		template = _build_template(card, shape)
		_cache[key] = template
	return template.duplicate()


## Like build() but NEVER cached — for editor previews where the same card id is re-rendered as its
## faction / rarity / shape change underneath it (the cache key is only id+shape, so a cached template
## would keep the stale colours). Honors an explicit model_scene; otherwise builds a fresh primitive
## from the resolved shape with the card's current faction fill + rarity edge.
static func build_fresh(card: CardDefinition, shape_override: int = -1) -> Node3D:
	if card == null:
		return _fallback_model(Color.MAGENTA, Color.WHITE)
	var character: Node3D = _build_character(card)
	if character != null:
		return character
	if card.model_scene != null:
		return card.model_scene.instantiate()
	var shape: int = shape_override if shape_override >= 0 else card.model_shape
	if shape == Shape.AUTO:
		shape = _shape_for_class(card.card_class)
	return _build_template(card, shape)


## Standalone primitive (no card) — handy for buildings and placement ghosts.
static func build_primitive(shape: int, fill: Color, edge: Color, height: float = _BODY_HEIGHT, radius: float = _BODY_RADIUS) -> Node3D:
	var root := Node3D.new()
	var mesh: Mesh = _make_mesh(shape, height, radius)
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = mesh
	body.material_override = _fill_material(fill)
	body.position = Vector3(0.0, height * 0.5, 0.0)  # seat origin at feet
	root.add_child(body)

	var outline := MeshInstance3D.new()
	outline.name = "Outline"
	outline.mesh = mesh
	outline.material_override = _outline_material(edge)
	outline.position = body.position
	outline.scale = Vector3.ONE * _OUTLINE_GROW
	root.add_child(outline)
	return root


# ---------------------------------------------------------------------------
# Internal
# ---------------------------------------------------------------------------

static func _build_template(card: CardDefinition, shape: int) -> Node3D:
	var fill: Color = Constants.GUILD_FILL_COLORS.get(card.faction, Color(0.5, 0.5, 0.5))
	var edge: Color = Constants.RARITY_COLORS.get(card.rarity, Color.WHITE)
	# Heroes (rare/exotic) read a touch taller; villagers a touch shorter.
	var height: float = _BODY_HEIGHT
	match card.rarity:
		Constants.Rarity.RARE, Constants.Rarity.EXOTIC:
			height = _BODY_HEIGHT * 1.25
		Constants.Rarity.COMMON:
			height = _BODY_HEIGHT * 0.85
	var node := build_primitive(shape, fill, edge, height, _BODY_RADIUS)
	node.name = "Model_%s" % str(card.id)
	return node


static func _shape_for_class(card_class: int) -> int:
	match card_class:
		Constants.CardClass.ICON:
			return Shape.CAPSULE
		Constants.CardClass.MINION:
			return Shape.CYLINDER
		Constants.CardClass.GEAR:
			return Shape.BOX
		Constants.CardClass.SPECIAL:
			return Shape.SPHERE
		_:
			return Shape.BOX


static func _make_mesh(shape: int, height: float, radius: float) -> Mesh:
	match shape:
		Shape.CYLINDER:
			var cyl := CylinderMesh.new()
			cyl.top_radius = radius
			cyl.bottom_radius = radius
			cyl.height = height
			cyl.radial_segments = 10
			cyl.rings = 1
			return cyl
		Shape.BOX:
			var box := BoxMesh.new()
			box.size = Vector3(radius * 2.0, height, radius * 2.0)
			return box
		Shape.CAPSULE:
			var cap := CapsuleMesh.new()
			cap.radius = radius
			cap.height = height
			cap.radial_segments = 10
			cap.rings = 4
			return cap
		Shape.SPHERE:
			var sph := SphereMesh.new()
			sph.radius = radius
			sph.height = height
			sph.radial_segments = 8
			sph.rings = 4
			return sph
		_:
			var fallback := BoxMesh.new()
			fallback.size = Vector3(radius * 2.0, height, radius * 2.0)
			return fallback


static func _fill_material(fill: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = fill
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat.roughness = 0.9
	mat.metallic = 0.0
	return mat


static func _outline_material(edge: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = edge
	# Render only back faces and skip lighting → a clean colored silhouette behind the body.
	mat.cull_mode = BaseMaterial3D.CULL_FRONT
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return mat


static func _fallback_model(fill: Color, edge: Color) -> Node3D:
	return build_primitive(Shape.BOX, fill, edge)
