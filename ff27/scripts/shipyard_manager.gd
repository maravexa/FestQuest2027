## ShipyardManager — owns the player's FLEET: the unique pirate ships they have bought and customised.
## The ship counterpart of BlacksmithManager (player-forged weapons), and the economy seam the Shipyard
## menu drives.
##
## Each owned ship is a runtime ShipBlueprint with a unique id ("ship_owned_N") and the player's typed
## name. Buying a hull spends Credits (CurrencyMgr) and mints a new ship pre-fitted with the FREE base rig
## (a main mast + a wheel — enough to sail); every other socket is an optional paid upgrade installed
## later. Owned ships register into ShipRegistry as runtime blueprints so the island dock + Boat render
## them through the SAME ShipAssembler path as the dev-authored ones.
##
## Persisted by FF27SaveManager under the "shipyard" key. Players start with an EMPTY fleet (no ships).
extends Node

## Emitted after a hull is bought (a new ship id), an upgrade/rename/recolour changes a ship, or a
## purchase is refused (with a human-readable reason for the menu's status line).
signal ship_purchased(ship_id: StringName)
signal ship_changed(ship_id: StringName)
signal purchase_failed(reason: String)

## The free base rig installed with every hull purchase: the socket classes filled for free so a
## freshly-bought ship can always sail. A sail + a wheel (both exist on all five archetypes). The
## cheap procedural Canvas Sail is the free starter; premium GLB sails are bought as upgrades.
const BASE_RIG_CLASSES: Array[StringName] = [&"sail", &"wheel"]

var _fleet: Array[ShipBlueprint] = []
var _next_index: int = 0


# ── Queries ─────────────────────────────────────────────────────────────────────────────────────────

## Every owned ship, in purchase order.
func owned_ships() -> Array[ShipBlueprint]:
	return _fleet


func get_ship(ship_id: StringName) -> ShipBlueprint:
	for bp: ShipBlueprint in _fleet:
		if bp.id == ship_id:
			return bp
	return null


func owns_any() -> bool:
	return not _fleet.is_empty()


func can_afford(amount: int) -> bool:
	return CurrencyMgr.get_credits() >= amount


# ── Buy a hull (mints a new unique ship) ────────────────────────────────────────────────────────────

## Buys `hull_id` for its Credit cost and mints a new owned ship named `ship_name` (falling back to the
## hull's display name when blank), pre-fitted with the free base rig. Returns the new ship id, or &""
## when the hull is unknown or the player can't afford it (purchase_failed carries the reason).
func buy_hull(hull_id: StringName, ship_name: String) -> StringName:
	var hull: ShipHull = ShipRegistry.get_hull(hull_id)
	if hull == null:
		purchase_failed.emit("That hull no longer exists.")
		return &""
	if not CurrencyMgr.spend_credits(hull.cost, "Shipyard purchase", "ff27"):
		purchase_failed.emit("Not enough Credits — the %s costs %d." % [hull.display_name, hull.cost])
		return &""

	_next_index += 1
	var bp := ShipBlueprint.new()
	bp.id = StringName("ship_owned_%d" % _next_index)
	bp.display_name = ship_name.strip_edges() if ship_name.strip_edges() != "" else hull.display_name
	bp.hull_id = hull_id
	bp.parts = _base_rig(hull)
	bp.tint_hull = false
	bp.hull_color = Color(0.46, 0.33, 0.20)
	bp.sail_color = Color(0.93, 0.90, 0.82)

	_fleet.append(bp)
	ShipRegistry.register_runtime(bp)
	ship_purchased.emit(bp.id)
	return bp.id


## The free starter rigging for a freshly-bought `hull`: the first available part of each BASE_RIG class,
## seated on the first socket of that class the hull declares. { socket_id -> part_id }.
func _base_rig(hull: ShipHull) -> Dictionary:
	# The cheapest part of each base-rig class (the procedural base) — so adding premium parts to the
	# catalogue never changes what a hull purchase includes for free.
	var base_part: Dictionary = {}  # socket_class -> part_id
	for cls: StringName in BASE_RIG_CLASSES:
		var parts: Array[ShipPart] = ShipRegistry.parts_for_class(String(cls))
		if parts.is_empty():
			continue
		var cheapest: ShipPart = parts[0]
		for p: ShipPart in parts:
			if p.cost < cheapest.cost:
				cheapest = p
		base_part[String(cls)] = String(cheapest.id)
	# Rig EVERY socket of a base-rig class, so a freshly-bought multi-mast ship arrives fully sailed
	# (each mast gets the free Canvas Sail); premium sails are then bought per mast.
	var rig: Dictionary = {}
	for socket_id: String in hull.ordered_socket_ids():
		var cls: String = hull.socket_class(socket_id)
		if base_part.has(cls):
			rig[socket_id] = base_part[cls]
	return rig


## A throwaway (un-owned) blueprint showing the base rig a hull purchase would include — drives the
## Shipyard's "what you'd get" preview before buying.
func preview_base_blueprint(hull_id: StringName) -> ShipBlueprint:
	var hull: ShipHull = ShipRegistry.get_hull(hull_id)
	if hull == null:
		return null
	var bp := ShipBlueprint.new()
	bp.id = &"__shipyard_preview"
	bp.hull_id = hull_id
	bp.parts = _base_rig(hull)
	return bp


func _first_socket_of_class(hull: ShipHull, socket_class: String) -> String:
	for socket_id: String in hull.ordered_socket_ids():
		if hull.socket_class(socket_id) == socket_class:
			return socket_id
	return ""


# ── Upgrade / customise an owned ship ───────────────────────────────────────────────────────────────

## Installs `part_id` into `socket_id` of owned ship `ship_id`, spending the part's Credit cost. Validates
## the socket exists on the hull and the part fits its class. Returns false (with purchase_failed) on a
## bad socket/part, an already-installed part, or insufficient Credits.
func install_part(ship_id: StringName, socket_id: String, part_id: StringName) -> bool:
	var bp: ShipBlueprint = get_ship(ship_id)
	if bp == null:
		return false
	var hull: ShipHull = ShipRegistry.get_hull(bp.hull_id)
	if hull == null or not hull.sockets.has(socket_id):
		purchase_failed.emit("That ship has no such fitting.")
		return false
	var part: ShipPart = ShipRegistry.get_part(part_id)
	if part == null or not part.fits_socket(hull.socket_class(socket_id)):
		purchase_failed.emit("That upgrade doesn't fit there.")
		return false
	if bp.part_for(socket_id) == String(part_id):
		return false  # already installed — no charge, no change.
	if part.cost > 0 and not CurrencyMgr.spend_credits(part.cost, "Shipyard purchase", "ff27"):
		purchase_failed.emit("Not enough Credits — %s costs %d." % [part.display_name, part.cost])
		return false
	bp.parts[socket_id] = String(part_id)
	ShipRegistry.register_runtime(bp)
	ship_changed.emit(ship_id)
	return true


## Strips the fitting at `socket_id` (no refund). Returns true when something was removed.
func remove_part(ship_id: StringName, socket_id: String) -> bool:
	var bp: ShipBlueprint = get_ship(ship_id)
	if bp == null or not bp.parts.has(socket_id):
		return false
	bp.parts.erase(socket_id)
	ShipRegistry.register_runtime(bp)
	ship_changed.emit(ship_id)
	return true


## Renames an owned ship (free). Blank names are ignored.
func rename_ship(ship_id: StringName, new_name: String) -> bool:
	var bp: ShipBlueprint = get_ship(ship_id)
	if bp == null or new_name.strip_edges() == "":
		return false
	bp.display_name = new_name.strip_edges()
	ship_changed.emit(ship_id)
	return true


## Recolours an owned ship's hull + sails (free, cosmetic).
func set_colors(ship_id: StringName, tint_hull: bool, hull_color: Color, sail_color: Color) -> bool:
	var bp: ShipBlueprint = get_ship(ship_id)
	if bp == null:
		return false
	bp.tint_hull = tint_hull
	bp.hull_color = hull_color
	bp.sail_color = sail_color
	ShipRegistry.register_runtime(bp)
	ship_changed.emit(ship_id)
	return true


# ── Persistence (FF27SaveManager "shipyard" key) ────────────────────────────────────────────────────

func serialize() -> Dictionary:
	var arr: Array = []
	for bp: ShipBlueprint in _fleet:
		arr.append(_bp_to_dict(bp))
	return {"fleet": arr, "next_index": _next_index}


func deserialize(data: Dictionary) -> void:
	_fleet.clear()
	_next_index = int(data.get("next_index", 0))
	for d: Variant in data.get("fleet", []):
		if not (d is Dictionary):
			continue
		var bp: ShipBlueprint = _bp_from_dict(d)
		if bp != null:
			_fleet.append(bp)
			ShipRegistry.register_runtime(bp)


func _bp_to_dict(bp: ShipBlueprint) -> Dictionary:
	return {
		"id": String(bp.id),
		"display_name": bp.display_name,
		"hull_id": String(bp.hull_id),
		"parts": bp.parts.duplicate(true),
		"tint_hull": bp.tint_hull,
		"hull_color": bp.hull_color.to_html(true),
		"sail_color": bp.sail_color.to_html(true),
	}


func _bp_from_dict(d: Dictionary) -> ShipBlueprint:
	var bp := ShipBlueprint.new()
	bp.id = StringName(str(d.get("id", "")))
	if bp.id == &"":
		return null
	bp.display_name = str(d.get("display_name", ""))
	bp.hull_id = StringName(str(d.get("hull_id", "")))
	var parts: Dictionary = {}
	for k: Variant in d.get("parts", {}):
		parts[String(k)] = str(d["parts"][k])
	bp.parts = parts
	bp.tint_hull = bool(d.get("tint_hull", false))
	bp.hull_color = _color(str(d.get("hull_color", "#754e33")), Color(0.46, 0.33, 0.20))
	bp.sail_color = _color(str(d.get("sail_color", "#ede6d1")), Color(0.93, 0.90, 0.82))
	return bp


static func _color(hex: String, fallback: Color) -> Color:
	return Color.html(hex) if Color.html_is_valid(hex) else fallback
