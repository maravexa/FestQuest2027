## WeaponsVendorPanel — the dockside weapons shop UI. Shows a list of randomly-generated single-blade
## weapons (WeaponShopGenerator offers), previews the selected one with WeaponAssembler (the same build
## the player wears), and sells it for Credits: a purchase deducts via CurrencyMgr and grants a persisted,
## equippable weapon via BlacksmithManager.grant(). A self-freeing CanvasLayer overlay (mirrors how
## BlacksmithEditor mounts), opened by OverworldController on the vendor terminal's signal.
class_name WeaponsVendorPanel
extends Control

signal closed

const ORBIT_SENS: float = 0.01
const PITCH_MIN: float = -1.4
const PITCH_MAX: float = 1.4
const ZOOM_STEP: float = 0.9

## How many unique proc-gen weapons the armory stocks (a dev/test tool — see them all; Refresh re-rolls).
const STOCK_COUNT: int = 50

var _offers: Array[Dictionary] = []
var _sold: Dictionary = {}   ## offer index -> true
var _seed: int = 0
var _reroll: int = 0         ## bumped by Refresh so each press shows a different 50

var _list: ItemList = null
var _buy_btn: Button = null
var _credits_lbl: Label = null
var _status: Label = null

# Preview (mirrors BlacksmithEditor's SubViewport setup).
var _viewport: SubViewport = null
var _cam: Camera3D = null
var _world_root: Node3D = null
var _yaw: float = 0.6
var _pitch: float = -0.1
var _distance: float = 3.0
var _focus: Vector3 = Vector3.ZERO


## Mounts the panel as a high CanvasLayer overlay over `host`, stocked from `seed_value` (the panel rolls
## its own WeaponShopGenerator offers in _ready, so Refresh can re-roll).
static func open(host: Node, seed_value: int) -> WeaponsVendorPanel:
	var panel := WeaponsVendorPanel.new()
	panel._seed = seed_value
	var layer := CanvasLayer.new()
	layer.name = "WeaponsVendorLayer"
	layer.layer = 200
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	layer.add_child(panel)
	host.get_viewport().add_child(layer)
	return panel


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_offers = WeaponShopGenerator.generate(_seed, STOCK_COUNT)

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.05, 0.05, 0.08, 0.6)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	var frame := PanelContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.offset_left = 40
	frame.offset_top = 40
	frame.offset_right = -40
	frame.offset_bottom = -40
	MenuStyle.apply_popup_panel(frame)
	add_child(frame)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	frame.add_child(root)

	var bar := HBoxContainer.new()
	var title := Label.new()
	MenuStyle.style_heading(title, "DOCKSIDE ARMORY", 26)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(title)
	_credits_lbl = Label.new()
	bar.add_child(_credits_lbl)
	var close_btn := Button.new()
	close_btn.text = "Close"
	MenuStyle.style_back_button(close_btn)
	close_btn.pressed.connect(_on_close)
	bar.add_child(close_btn)
	root.add_child(bar)
	root.add_child(HSeparator.new())

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body)
	body.add_child(_build_list_panel())
	body.add_child(_build_preview_panel())

	_refresh_credits()
	if _offers.is_empty():
		_set_status("The armory is out of stock today.", false)
		if _buy_btn != null:
			_buy_btn.disabled = true
	else:
		_list.select(0)
		_on_offer_selected(0)


# ── List + buy ───────────────────────────────────────────────────────────────────────────────────

func _build_list_panel() -> Control:
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(320, 0)
	var lbl := Label.new()
	lbl.text = "Wares"
	col.add_child(lbl)
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for i in range(_offers.size()):
		_list.add_item(_offer_label(i))
	_list.item_selected.connect(_on_offer_selected)
	col.add_child(_list)
	var btns := HBoxContainer.new()
	_buy_btn = Button.new()
	_buy_btn.text = "Buy"
	_buy_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	MenuStyle.style_start_button(_buy_btn)
	_buy_btn.pressed.connect(_on_buy)
	btns.add_child(_buy_btn)
	var refresh_btn := Button.new()
	refresh_btn.text = "Refresh"
	MenuStyle.style_back_button(refresh_btn)
	refresh_btn.pressed.connect(_on_refresh)
	btns.add_child(refresh_btn)
	col.add_child(btns)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_status)
	return col


func _offer_label(i: int) -> String:
	var o: Dictionary = _offers[i]
	var suffix: String = "  — SOLD" if _sold.get(i, false) else "  —  %d cr" % int(o.get("price", 0))
	return "%s%s" % [str(o.get("name", "Weapon")), suffix]


func _on_offer_selected(index: int) -> void:
	if index < 0 or index >= _offers.size():
		return
	_build_preview(_offers[index])
	_update_buy_enabled()


func _on_buy() -> void:
	var sel: PackedInt32Array = _list.get_selected_items()
	if sel.is_empty():
		return
	var i: int = sel[0]
	if i < 0 or i >= _offers.size() or _sold.get(i, false):
		return
	var o: Dictionary = _offers[i]
	var price: int = int(o.get("price", 0))
	if CurrencyMgr.get_credits() < price:
		_set_status("Not enough credits (need %d)." % price, false)
		return
	if not CurrencyMgr.spend_credits(price):
		_set_status("Purchase failed.", false)
		return
	var id: String = BlacksmithManager.grant(o.get("weapon_type", &"single_blade"), o.get("components", {}), str(o.get("name", "")))
	if id == "":
		# Refund on the (unexpected) grant failure so credits aren't lost.
		CurrencyMgr.add_credits(price)
		_set_status("Could not forge that weapon.", false)
		return
	_sold[i] = true
	_list.set_item_text(i, _offer_label(i))
	_list.set_item_disabled(i, true)
	_refresh_credits()
	_update_buy_enabled()
	_set_status("Bought %s! Equip it from your inventory." % str(o.get("name", "")), true)


## Re-rolls the whole stock with a fresh seed (dev tool: rapidly cycle through weapon permutations).
func _on_refresh() -> void:
	_reroll += 1
	_offers = WeaponShopGenerator.generate(_seed + _reroll * 7919, STOCK_COUNT)
	_sold.clear()
	_list.clear()
	for i in range(_offers.size()):
		_list.add_item(_offer_label(i))
	if _offers.is_empty():
		_set_status("The armory is out of stock today.", false)
		_update_buy_enabled()
		return
	_list.select(0)
	_on_offer_selected(0)
	_set_status("Re-rolled the wares.", true)


func _update_buy_enabled() -> void:
	if _buy_btn == null:
		return
	var sel: PackedInt32Array = _list.get_selected_items()
	if sel.is_empty():
		_buy_btn.disabled = true
		return
	var i: int = sel[0]
	var price: int = int(_offers[i].get("price", 0))
	_buy_btn.disabled = _sold.get(i, false) or CurrencyMgr.get_credits() < price


func _refresh_credits() -> void:
	if _credits_lbl != null:
		_credits_lbl.text = "Credits: %d" % CurrencyMgr.get_credits()


func _set_status(text: String, ok: bool) -> void:
	if _status == null:
		return
	_status.text = text
	_status.modulate = Color(0.6, 1.0, 0.7) if ok else Color(1.0, 0.7, 0.6)


# ── Preview (mirrors BlacksmithEditor) ─────────────────────────────────────────────────────────────

func _build_preview_panel() -> Control:
	var frame := PanelContainer.new()
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	svc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	svc.gui_input.connect(_on_viewer_input)
	frame.add_child(svc)

	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.transparent_bg = false
	_viewport.msaa_3d = Viewport.MSAA_2X
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	svc.add_child(_viewport)

	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.10, 0.11, 0.14)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.52, 0.58)
	env.ambient_light_energy = 1.0
	we.environment = env
	_viewport.add_child(we)

	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-45.0, 40.0, 0.0)
	key.light_energy = 1.15
	_viewport.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20.0, -130.0, 0.0)
	fill.light_energy = 0.45
	_viewport.add_child(fill)

	_cam = Camera3D.new()
	_cam.fov = 45.0
	_cam.current = true
	_viewport.add_child(_cam)

	_world_root = Node3D.new()
	_world_root.name = "PreviewRoot"
	_viewport.add_child(_world_root)
	return frame


func _build_preview(o: Dictionary) -> void:
	if _world_root == null:
		return
	for child: Node in _world_root.get_children():
		child.queue_free()
	var root: Node3D = WeaponAssembler.assemble(_offer_blueprint(o))
	if root != null:
		_world_root.add_child(root)
	_frame_camera()


func _offer_blueprint(o: Dictionary) -> WeaponBlueprint:
	var bp := WeaponBlueprint.new()
	bp.weapon_type = o.get("weapon_type", &"single_blade")
	var t: Dictionary = BlacksmithDatabase.template(bp.weapon_type)
	bp.slot = int(t.get("slot", 0))
	bp.attach = t.get("attach", &"RightHand")
	bp.model_height = float(t.get("model_height", 0.8))
	bp.components = (o.get("components", {}) as Dictionary).duplicate(true)
	return bp


func _frame_camera() -> void:
	var aabb: AABB = GlbLibrary.merged_aabb(_world_root)
	_focus = aabb.get_center()
	_distance = maxf(0.4, aabb.size.length() * 2.0)
	_update_camera()


func _update_camera() -> void:
	if _cam == null:
		return
	var basis: Basis = Basis.from_euler(Vector3(_pitch, _yaw, 0.0))
	_cam.position = _focus + basis * Vector3(0.0, 0.0, _distance)
	_cam.look_at(_focus, Vector3.UP)
	_cam.near = maxf(0.01, _distance * 0.01)
	_cam.far = _distance * 4.0 + 100.0


func _on_viewer_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_distance = maxf(0.3, _distance * ZOOM_STEP)
			_update_camera()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_distance = _distance / ZOOM_STEP
			_update_camera()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if mm.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_yaw -= mm.relative.x * ORBIT_SENS
			_pitch = clampf(_pitch - mm.relative.y * ORBIT_SENS, PITCH_MIN, PITCH_MAX)
			_update_camera()


# ── Close ──────────────────────────────────────────────────────────────────────────────────────

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_on_close()
		get_viewport().set_input_as_handled()


func _on_close() -> void:
	closed.emit()
	var layer: Node = get_parent()
	if layer is CanvasLayer:
		layer.queue_free()
	else:
		queue_free()
