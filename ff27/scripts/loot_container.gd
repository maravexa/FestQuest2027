## LootContainer — a beach chest or barrel the castaway loots for materials on [E]. Self-contained: it
## builds its own body mesh (chest / barrel), collider, interaction trigger and prompt in code (like
## Trapdoor / SharkCreature), so it needs no .tscn. On open it grants its rolled loot (wood / stone /
## coconuts + Credits) to the inventory, and — for the FIRST container looted anywhere on the island —
## always an Iron Cutlass on top, so the stranded player is armed straight away.
class_name LootContainer
extends Interactable

## Visual style — a chest or a barrel.
const KIND_CHEST: StringName = &"chest"
const KIND_BARREL: StringName = &"barrel"

## The blueprint granted, ONCE, in the first container the player opens on the island (armed by IslandMap
## when it builds the tutorial beach). Cleared the moment it's granted, and gated by _guaranteed_granted so
## re-entering the island never mints a duplicate.
static var _guaranteed_bp: StringName = &""
static var _guaranteed_granted: bool = false


## Arms the one-time guaranteed weapon for the first container opened. No-op once one has been granted, so
## re-building the island (e.g. returning from the trapdoor dungeon) doesn't hand out extras.
static func arm_guaranteed_weapon(bp_id: StringName) -> void:
	if _guaranteed_granted:
		return
	_guaranteed_bp = bp_id


## This container's visual style + rolled contents (set by the spawner BEFORE it enters the tree).
@export var kind: StringName = KIND_CHEST
## Rolled item stacks: each {"item_id": String, "quantity": int}.
@export var loot_items: Array[Dictionary] = []
## Credits granted on open (0 = none).
@export var credits: int = 0

var _opened: bool = false


func _enter_tree() -> void:
	if has_node("InteractionArea"):
		return   # already built (e.g. re-entering the tree)
	_build_visual()
	# Interaction trigger (Area3D mask 1 catches the player, like Portal / Trapdoor).
	var area: Area3D = Area3D.new()
	area.name = "InteractionArea"
	area.collision_layer = 0
	area.collision_mask = 1
	var acol: CollisionShape3D = CollisionShape3D.new()
	var asphere: SphereShape3D = SphereShape3D.new()
	asphere.radius = 2.6
	acol.shape = asphere
	acol.position.y = 0.6
	area.add_child(acol)
	add_child(area)
	# Floating prompt label.
	var label: Label3D = Label3D.new()
	label.name = "PromptLabel"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.position.y = 1.4
	label.outline_modulate = Color(0, 0, 0, 0.9)
	label.outline_size = 12
	add_child(label)
	# Loot readout (flashed on open).
	var msg: Label3D = Label3D.new()
	msg.name = "MessageLabel"
	msg.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	msg.no_depth_test = true
	msg.position.y = 1.7
	msg.modulate = Color(1, 1, 0.7)
	msg.outline_modulate = Color(0, 0, 0, 0.9)
	msg.outline_size = 10
	msg.width = 300.0
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	msg.visible = false
	add_child(msg)


func _ready() -> void:
	super._ready()
	display_name = "Barrel" if kind == KIND_BARREL else "Chest"
	prompt_text = "[E] Open %s" % display_name


func _on_interact() -> void:
	if _opened:
		return
	_opened = true
	interaction_enabled = false
	prompt_label.visible = false
	super._on_interact()
	_give_loot()
	_complete_interaction()


## Grants the rolled contents: the one-time guaranteed weapon (first container only), then Credits, then
## each rolled item stack. Flashes a "Found: ..." readout above the container.
func _give_loot() -> void:
	var lines: PackedStringArray = PackedStringArray()
	if _guaranteed_bp != &"" and not _guaranteed_granted:
		var bp: WeaponBlueprint = WeaponBlueprintRegistry.get_blueprint(_guaranteed_bp)
		BlacksmithManager.grant_blueprint(_guaranteed_bp)
		_guaranteed_granted = true
		_guaranteed_bp = &""
		if bp != null:
			lines.append(bp.display_name)
	if credits > 0:
		# Greed GOLD_FIND scales coin from this loot source (×1.0 with no perk).
		var granted_credits: int = int(round(credits * SkillEffects.get_mult(SkillEffectDef.Channel.GOLD_FIND)))
		CurrencyMgr.add_credits(granted_credits, "Loot reward", "ff27")
		lines.append("%d Credits" % granted_credits)
	# Greed LOOT_QUANTITY scales each rolled item stack (×1.0 with no perk; a real stack never drops below 1).
	var loot_mult: float = SkillEffects.get_mult(SkillEffectDef.Channel.LOOT_QUANTITY)
	for entry: Dictionary in loot_items:
		var iid: String = String(entry.get("item_id", ""))
		var qty: int = int(entry.get("quantity", 0))
		if iid == "" or qty <= 0:
			continue
		qty = maxi(1, int(round(qty * loot_mult)))
		InventoryManager.add_item(iid, qty)
		var item: Dictionary = ItemDatabase.get_item(iid)
		lines.append("%s x%d" % [item.get("name", iid), qty])
	_flash_loot(lines)


## Briefly shows the loot summary above the container, then fades it out.
func _flash_loot(lines: PackedStringArray) -> void:
	var msg: Label3D = get_node_or_null("MessageLabel") as Label3D
	if msg == null:
		return
	msg.text = ("Found:\n" + "\n".join(lines)) if not lines.is_empty() else "Empty..."
	msg.visible = true
	msg.modulate.a = 1.0
	var tween: Tween = create_tween()
	tween.tween_interval(2.5)
	tween.tween_property(msg, "modulate:a", 0.0, 1.0)
	tween.tween_callback(func() -> void: msg.visible = false)


# ── Visual (built in code so no .tscn is needed) ──────────────────────────────────────────────────

func _build_visual() -> void:
	if kind == KIND_BARREL:
		_build_barrel()
	else:
		_build_chest()
	# Solid body collider so the container blocks the player (inherits the StaticBody's world layer).
	var col: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(0.9, 0.7, 0.7)
	col.shape = box
	col.position.y = 0.35
	add_child(col)


func _build_chest() -> void:
	var body: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = Vector3(0.9, 0.5, 0.6)
	body.mesh = bm
	body.material_override = _wood_material(Color(0.42, 0.28, 0.14))
	body.position.y = 0.25
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(body)
	var lid: MeshInstance3D = MeshInstance3D.new()
	var lm: BoxMesh = BoxMesh.new()
	lm.size = Vector3(0.94, 0.18, 0.64)
	lid.mesh = lm
	lid.material_override = _wood_material(Color(0.30, 0.20, 0.10))
	lid.position.y = 0.59
	lid.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lid)


func _build_barrel() -> void:
	var body: MeshInstance3D = MeshInstance3D.new()
	var cm: CylinderMesh = CylinderMesh.new()
	cm.radial_segments = 10
	cm.top_radius = 0.34
	cm.bottom_radius = 0.34
	cm.height = 0.8
	body.mesh = cm
	body.material_override = _wood_material(Color(0.45, 0.32, 0.18))
	body.position.y = 0.4
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(body)
	var band: MeshInstance3D = MeshInstance3D.new()
	var bandm: CylinderMesh = CylinderMesh.new()
	bandm.radial_segments = 10
	bandm.top_radius = 0.36
	bandm.bottom_radius = 0.36
	bandm.height = 0.08
	band.mesh = bandm
	band.material_override = _wood_material(Color(0.28, 0.22, 0.16))
	band.position.y = 0.4
	band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(band)


static func _wood_material(color: Color) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.9
	return m
