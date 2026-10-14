extends RefCounted
## Stable card UIDs own focus. Public presentation controls supply geometry, native owners legality.
var key: String = ""
var freeform: bool = false
var active: bool = false
var entries: Array[Dictionary] = []
var _signature: String = ""

func rebuild(view: Control) -> void:
	var signature: String = str([view._refresh_generation, view._pending_hand, view._pending_unit, view._discard_mode, freeform, view.engine.revision, view._blocking_sequence_active, view._coin_flip_presenting])
	if signature == _signature: return
	_signature = signature
	entries.clear()
	var targeting: bool = view._pending_hand >= 0 or view._pending_unit >= 0
	for side: int in view._hands:
		var hand: Control = view._hands[side]
		var visible: Dictionary = view._visible_players.get(side, {}) if view._blocking_sequence_active else view._live_players.get(side, view._visible_players.get(side, {}))
		var cards: Array = visible.get("hand_cards", [])
		var uids: Array = visible.get("hand_uids", [])
		for index: int in mini(cards.size(), hand.card_count()):
			var card: Dictionary = cards[index]
			var uid: int = int(uids[index]) if index < uids.size() else int(card.get("uid", -1))
			var allowed: bool = view._can_target(side, uid) if targeting else side == view.local_side and (view._discard_mode or bool(card.get("can_play", false)))
			if allowed or freeform and not targeting and not view._discard_mode:
				_add("hand", side, uid, index, hand.get_card_control(index), card)
	for uid: int in view._unit_controls:
		var tile: Control = view._unit_controls[uid]
		if not is_instance_valid(tile) or not tile.is_visible_in_tree(): continue
		var side: int = view._unit_side(uid)
		var members: Array = tile.data.get("presentation_group_uids", [uid])
		for member: Variant in members:
			var allowed: bool = view._can_target(side, int(member)) if targeting else side == view.local_side and view._ability_is_ready(int(member))
			if allowed or freeform and not targeting and not view._discard_mode:
				_add("unit", side, int(member), -1, tile, tile.data)
	if not view._discard_mode:
		for side: int in view._identities:
			if not targeting or view._can_target(side, -1):
				_add("identity", side, -1, -1, view._identities[side], {})
		if freeform and not targeting:
			for side: int in view._identities:
				var grave: Control = view._widgets.get("graveyard:%d" % side)
				if grave != null: _add("graveyard", side, -1, -1, grave, {})
				var mark: Control = view._content.get_node_or_null("Mark%d" % side)
				if mark != null: _add("mark", side, -1, -1, mark, view._mark_preview_card(side))
	if selected().is_empty() and not entries.is_empty(): key = str(entries[0].key)

func _add(kind: String, side: int, uid: int, index: int, control: Control, card: Dictionary) -> void:
	if control == null or not control.is_visible_in_tree(): return
	entries.append({"key": "%s:%d:%d:%d" % [kind, side, uid, index if uid < 0 and kind == "hand" else -1], "kind": kind, "side": side, "uid": uid, "index": index, "control": control, "card": card})

func selected() -> Dictionary:
	for entry: Dictionary in entries:
		if entry.key == key: return entry
	return {}

func move(direction: Vector2i) -> void:
	active = true
	var current: Dictionary = selected()
	if current.is_empty(): return
	var origin: Vector2 = current.control.get_global_rect().get_center()
	var best: Dictionary = {}
	var distance: float = INF
	for entry: Dictionary in entries:
		if entry.key == key: continue
		var offset: Vector2 = entry.control.get_global_rect().get_center() - origin
		var along: float = offset.dot(Vector2(direction))
		if along <= 0.01: continue
		var sideways: float = absf(offset.cross(Vector2(direction)))
		var score: float = along + sideways * 2.0
		if score < distance:
			distance = score
			best = entry
	if best.is_empty():
		var index: int = entries.find(current)
		best = entries[posmod(index + (1 if direction.x + direction.y > 0 else -1), entries.size())]
	key = str(best.key)
	var parent: Node = best.control.get_parent()
	while parent != null:
		if parent is ScrollContainer:
			parent.ensure_control_visible(best.control)
			break
		parent = parent.get_parent()
