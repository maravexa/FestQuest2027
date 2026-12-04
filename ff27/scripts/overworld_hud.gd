## OverworldHUD — the reusable heads-up display for overworld-style scenes.
## Bundles the zone HUD, compass strip, loot toasts, and the persistent key-prompt
## labels into one component, so any overworld map can drop in a single node and get
## the full HUD. This is the persistent shell's UI: it is intended to survive map
## swaps unchanged while the map content underneath it is replaced.
##
## Self-wiring sub-HUDs (compass, loot) find their data via groups and autoloads and
## need no binding. The zone HUD is bound explicitly through bind_zone_manager() once
## the owning controller has the active ZoneManager.
class_name OverworldHUD
extends Node

@onready var zone_hud: ZoneHUD = $ZoneHUD
@onready var compass_bar: CanvasLayer = $CompassBar
@onready var loot_popup: LootPopup = $LootPopup
@onready var _interaction_prompt: Label = $PromptLayer/InteractionPrompt
@onready var _build_prompt: Label = $PromptLayer/BuildPrompt

# Player vitals readout (Skyrim-style health / stamina / magic bars + active food/herb effects),
# built in code in the top-left. Fed by the PlayerVitals autoload.
const HEALTH_COLOR: Color = Color(0.85, 0.15, 0.15)   # red
const STAMINA_COLOR: Color = Color(0.2, 0.75, 0.25)   # green
const MAGIC_COLOR: Color = Color(0.2, 0.45, 0.95)     # blue
const BAR_SIZE: Vector2 = Vector2(240, 16)

# Magic cast-cost flash: while a spell charges, the slice of the magic bar that WILL be drained pulses
# over the fill (white when affordable, red when the pool can't cover it). The slice widens as the
# charge — and so the cost — grows. Driven by polling the player's magic_cast_preview() each frame.
const MAGIC_FLASH_SPEED: float = 9.0                  # pulse rate (rad/sec)
const MAGIC_FLASH_MIN_A: float = 0.15
const MAGIC_FLASH_MAX_A: float = 0.7
const MAGIC_PREVIEW_OK: Color = Color(1.0, 1.0, 1.0)        # affordable cost slice
const MAGIC_PREVIEW_LOW: Color = Color(1.0, 0.25, 0.25)     # can't afford → spell will fizzle

# Underwater screen tint — a full-screen translucent overlay whose alpha tracks how deep the
# player's head sits below the water surface (faint at the surface, stronger as you dive). The
# colour follows the biome's water tint so the swamp reads green and the open sea reads blue.
const UNDERWATER_FULL_DEPTH: float = 4.0       # head-depth (m) at which the tint hits max alpha
const UNDERWATER_MAX_ALPHA: float = 0.55       # strongest tint
const UNDERWATER_FADE_SPEED: float = 2.5       # alpha units/sec the overlay eases toward its target
const UNDERWATER_FALLBACK_COLOR: Color = Color(0.1, 0.3, 0.55)  # used if the biome has no water tint

var _vitals_stack: VBoxContainer
var _health_bar: ProgressBar = null
var _health_label: Label = null
var _stamina_bar: ProgressBar = null
var _stamina_label: Label = null
var _magic_bar: ProgressBar = null
var _magic_label: Label = null
var _magic_preview: ColorRect = null      # pulsing cost slice over the magic bar while a spell charges
var _magic_flash_t: float = 0.0           # pulse phase accumulator
var _effects_label: Label = null

var _crosshair: AimCrosshair = null       # centre-screen aiming reticle (circle = magic, triangle = combat)

# Bottom-left equipped-weapon / ammo bar (replaces the old cell-number indicator). A black translucent
# strip showing the equipped weapon name(s); for a ranged weapon it also reads the ammo counter
# (loaded / capacity + reserve stack). Fed each frame from the player's weapon_hud_status().
var _weapon_bar_bg: ColorRect = null
var _weapon_label: Label = null

var _favorites_popup: FavoritesPopup = null   # left-side Q quick-equip popup
var _fav_open_prev: bool = false              # tracks the player's favorites_open() edge for show/hide
var _fav_tab_prev: int = -1                   # tracks the player's favorites_tab() so TAB cycles re-list

var _underwater_rect: ColorRect = null
var _underwater_alpha: float = 0.0
var _player_ref: CharacterBody3D = null


func _ready() -> void:
	add_to_group("overworld_hud")
	# The key prompts render over the live 3D world with no backing plate — SUBTITLE role gives
	# them the standard outline and a responsive size (docs/systems/ui/text.md).
	UITextStandard.attach(_interaction_prompt, UITextStandard.Role.SUBTITLE)
	UITextStandard.attach(_build_prompt, UITextStandard.Role.SUBTITLE)
	_build_vitals_hud()
	_build_underwater_tint()
	_build_crosshair()
	_build_weapon_bar()
	_build_favorites_popup()
	_build_cheat_console()
	if MapContext.instance != null:
		MapContext.instance.map_changed.connect(_refresh_map_territory_hud)
		_refresh_map_territory_hud()
	# Refresh the favorites popup live as items are starred / unstarred (only matters while it's open).
	InventoryManager.favorites_changed.connect(_on_favorites_changed)
	PlayerVitals.health_changed.connect(_on_health_changed)
	PlayerVitals.stamina_changed.connect(_on_stamina_changed)
	PlayerVitals.magic_changed.connect(_on_magic_changed)
	PlayerVitals.effects_changed.connect(_on_effects_changed)
	_on_health_changed(PlayerVitals.current_health, PlayerVitals.max_health)
	_on_stamina_changed(PlayerVitals.current_stamina, PlayerVitals.max_stamina)
	_on_magic_changed(PlayerVitals.current_magic, PlayerVitals.max_magic)
	_on_effects_changed()


func _build_vitals_hud() -> void:
	var layer := CanvasLayer.new()
	layer.name = "VitalsLayer"
	add_child(layer)

	var box := VBoxContainer.new()
	_vitals_stack = box
	box.add_theme_constant_override("separation", 2)
	box.position = Vector2(24, 20)
	box.custom_minimum_size = Vector2(BAR_SIZE.x, 0)
	layer.add_child(box)

	# Health (red), stamina (green), magic (blue) — each a small label over a colour-styled bar.
	_health_label = _add_vital_label(box, HEALTH_COLOR)
	_health_bar = _add_vital_bar(box, HEALTH_COLOR)
	_stamina_label = _add_vital_label(box, STAMINA_COLOR)
	_stamina_bar = _add_vital_bar(box, STAMINA_COLOR)
	_magic_label = _add_vital_label(box, MAGIC_COLOR)
	_magic_bar = _add_vital_bar(box, MAGIC_COLOR)
	# A flash overlay drawn over the magic bar's fill, sized/positioned each frame to the cost slice.
	_magic_preview = ColorRect.new()
	_magic_preview.name = "MagicCastPreview"
	_magic_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_magic_preview.visible = false
	_magic_bar.add_child(_magic_preview)

	_effects_label = Label.new()
	UITextStandard.attach(_effects_label, UITextStandard.Role.BODY,
		{"color": Color(0.6, 0.85, 0.6), "outlined": true})
	box.add_child(_effects_label)


## Top-left map UI reserves the complete vitals stack, including active effects.
func vitals_bottom() -> float:
	if _vitals_stack == null:
		return 146.0
	var rect := _vitals_stack.get_global_rect()
	return maxf(rect.end.y,rect.position.y+_vitals_stack.get_combined_minimum_size().y)


func _refresh_map_territory_hud() -> void:
	var map: OverworldMap = MapContext.instance.active_map if MapContext.instance else null
	zone_hud.set_territory_bar_visible(map == null or not map.has_method("open_rochester_map"))


## A small caption label tinted toward its bar's colour.
func _add_vital_label(box: VBoxContainer, color: Color) -> Label:
	var label := Label.new()
	# Outlined: the vitals stack sits top-left over whatever terrain the player is standing on.
	UITextStandard.attach(label, UITextStandard.Role.BODY,
		{"color": color.lerp(Color.WHITE, 0.5), "outlined": true})
	box.add_child(label)
	return label


## A ProgressBar styled with a coloured fill over a dark, semi-transparent track (so the three
## pools read at a glance like Skyrim's bars).
func _add_vital_bar(box: VBoxContainer, fill: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = BAR_SIZE

	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.05, 0.05, 0.07, 0.7)
	bg.set_corner_radius_all(3)
	bg.set_border_width_all(1)
	bg.border_color = Color(0, 0, 0, 0.6)
	bar.add_theme_stylebox_override("background", bg)

	var fg := StyleBoxFlat.new()
	fg.bg_color = fill
	fg.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("fill", fg)

	box.add_child(bar)
	return bar


func _on_health_changed(current_health: int, max_health: int) -> void:
	if _health_bar == null:
		return
	_health_bar.max_value = max_health
	_health_bar.value = current_health
	_health_label.text = "HP  %d / %d" % [current_health, max_health]


func _on_stamina_changed(current_stamina: int, max_stamina: int) -> void:
	if _stamina_bar == null:
		return
	_stamina_bar.max_value = max_stamina
	_stamina_bar.value = current_stamina
	_stamina_label.text = "STA  %d / %d" % [current_stamina, max_stamina]


func _on_magic_changed(current_magic: int, max_magic: int) -> void:
	if _magic_bar == null:
		return
	_magic_bar.max_value = max_magic
	_magic_bar.value = current_magic
	_magic_label.text = "MAG  %d / %d" % [current_magic, max_magic]


func _on_effects_changed() -> void:
	if _effects_label == null:
		return
	var labels: Array[String] = []
	for effect: Dictionary in PlayerVitals.get_active_effects():
		labels.append(String(effect.get("label", "")))
	_effects_label.text = "  ".join(labels)
	_effects_label.visible = not labels.is_empty()


## Wire the zone HUD to a ZoneManager. Called by the overworld controller once both
## the HUD and the zone manager are in the tree; re-callable after a map swap to
## re-point the zone HUD at the new map's zone manager.
func bind_zone_manager(zone_mgr: ZoneManager) -> void:
	zone_hud.connect_to_zone_manager(zone_mgr)


## Persistent bottom-center "Press I — CyberGIRL" style hint. Pass "" to hide.
func set_interaction_prompt(text: String) -> void:
	_interaction_prompt.text = text
	_interaction_prompt.visible = text != ""


## Persistent bottom-center "Press B — Build Mode" style hint. Pass "" to hide.
func set_build_prompt(text: String) -> void:
	_build_prompt.text = text
	_build_prompt.visible = text != ""


## Full-screen underwater tint overlay, built in code on its own CanvasLayer BELOW the vitals /
## prompt layers (so HUD text stays readable) and the pause menu, but over the 3D world.
func _build_underwater_tint() -> void:
	var layer := CanvasLayer.new()
	layer.name = "UnderwaterTint"
	layer.layer = 0
	add_child(layer)
	_underwater_rect = ColorRect.new()
	_underwater_rect.name = "Tint"
	_underwater_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_underwater_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_underwater_rect.color = Color(UNDERWATER_FALLBACK_COLOR.r, UNDERWATER_FALLBACK_COLOR.g, UNDERWATER_FALLBACK_COLOR.b, 0.0)
	_underwater_rect.visible = false
	layer.add_child(_underwater_rect)


func _process(delta: float) -> void:
	_update_underwater_tint(delta)
	_update_combat_overlays(delta)


## Builds the centre-screen aiming reticle on its own CanvasLayer above the rest of the HUD. The shape
## (circle = magic, triangle = combat, hidden otherwise) is set each frame from the player's mode.
func _build_crosshair() -> void:
	var layer := CanvasLayer.new()
	layer.name = "CrosshairLayer"
	layer.layer = 4
	add_child(layer)
	_crosshair = AimCrosshair.new()
	_crosshair.name = "AimCrosshair"
	layer.add_child(_crosshair)


## Builds the bottom-left equipped-weapon / ammo bar on its own CanvasLayer. A black translucent strip
## (like the zone HUD's other bars) anchored to the bottom-left corner — where the cell number used to
## sit — holding a single label. Content is refreshed each frame from the player's weapon_hud_status().
func _build_weapon_bar() -> void:
	var layer := CanvasLayer.new()
	layer.name = "WeaponBarLayer"
	layer.layer = 2
	add_child(layer)

	_weapon_bar_bg = ColorRect.new()
	_weapon_bar_bg.name = "WeaponBarBG"
	_weapon_bar_bg.color = Color(0.0, 0.0, 0.0, 0.5)
	_weapon_bar_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Bottom-left corner, matching the old cell indicator's placement.
	_weapon_bar_bg.anchor_left = 0.0
	_weapon_bar_bg.anchor_right = 0.0
	_weapon_bar_bg.anchor_top = 1.0
	_weapon_bar_bg.anchor_bottom = 1.0
	_weapon_bar_bg.offset_left = 10.0
	_weapon_bar_bg.offset_right = 380.0
	_weapon_bar_bg.offset_top = -46.0
	_weapon_bar_bg.offset_bottom = -10.0
	_weapon_bar_bg.visible = false
	layer.add_child(_weapon_bar_bg)

	_weapon_label = Label.new()
	_weapon_label.text = ""
	_weapon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_weapon_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_weapon_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_weapon_label.add_theme_font_size_override("font_size", 15)
	_weapon_label.add_theme_color_override("font_color", Color(0.92, 0.92, 0.92))
	_weapon_label.add_theme_constant_override("outline_size", 2)
	_weapon_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.8))
	_weapon_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_weapon_label.offset_left = 8.0
	_weapon_bar_bg.add_child(_weapon_label)


## Refreshes the bottom-left weapon bar from the player's equipped weapon + ammo state. Hides the bar
## when there's no player (e.g. between map swaps). A ranged weapon appends its ammo readout; while
## reloading it shows "Reloading…" in place of the loaded/reserve count.
func _update_weapon_bar(p: CharacterBody3D) -> void:
	if _weapon_bar_bg == null:
		return
	if p == null or not p.has_method("weapon_hud_status"):
		_weapon_bar_bg.visible = false
		return
	var s: Dictionary = p.weapon_hud_status()
	var text: String = String(s.get("name", ""))
	var offhand: String = String(s.get("offhand", ""))
	if offhand != "":
		text += " + " + offhand
	if bool(s.get("is_ranged", false)):
		if bool(s.get("reloading", false)):
			text += "   ↻ Reloading…"
		else:
			var ammo_name: String = String(s.get("ammo_name", ""))
			var suffix: String = "  " + ammo_name if ammo_name != "" else ""
			# "loaded/capacity" chambered, then the reserve stack that feeds the next reload.
			text += "   ◉ %d/%d  (%d%s)" % [
				int(s.get("loaded", 0)), int(s.get("capacity", 0)), int(s.get("reserve", 0)), suffix]
	_weapon_label.text = text
	_weapon_bar_bg.visible = text != ""


## Builds the left-side favorites quick-equip popup on its own CanvasLayer (hidden until Q opens it).
func _build_favorites_popup() -> void:
	var layer := CanvasLayer.new()
	layer.name = "FavoritesLayer"
	layer.layer = 6
	add_child(layer)
	_favorites_popup = FavoritesPopup.new()
	_favorites_popup.name = "FavoritesPopup"
	_favorites_popup.position = Vector2(16, 150)   # left edge, below the vitals readout
	_favorites_popup.visible = false
	_favorites_popup.item_activated.connect(_on_favorite_activated)
	layer.add_child(_favorites_popup)


## Builds the Quake-style drop-down cheat console (its own high CanvasLayer; toggled with the ` key).
func _build_cheat_console() -> void:
	var console: CheatConsole = CheatConsole.new()
	console.name = "CheatConsole"
	add_child(console)


## A quick-access row was clicked: equip it if it's a weapon/gear, or eat it if it's food/herb, then close
## the popup (returns the player to captured-mouse play). Resolves the player to flip favorites_open off.
func _on_favorite_activated(item_id: String) -> void:
	if EquipmentData.is_equipment(item_id):
		EquipmentMgr.equip(item_id)
	else:
		var cat: int = ItemDatabase.category_of(item_id)
		if cat == ItemDatabase.Category.FOOD or cat == ItemDatabase.Category.HERB:
			PlayerVitals.eat(item_id)
	var p: CharacterBody3D = _resolve_player()
	if p != null and p.has_method("set_favorites_open"):
		p.set_favorites_open(false)


## Favorites list changed (starred / unstarred elsewhere): rebuild the popup if it's currently open.
func _on_favorites_changed() -> void:
	if _favorites_popup != null and _favorites_popup.visible:
		_favorites_popup.refresh()


## Polls the active player each frame (resolved via MapContext, so it survives map swaps) for the aim
## reticle mode and the in-progress spell cost, updating the crosshair shape and the magic-bar flash.
func _update_combat_overlays(delta: float) -> void:
	var p: CharacterBody3D = _resolve_player()
	if _crosshair != null:
		var mode: int = AimCrosshair.MODE_NONE
		var secondary: int = AimCrosshair.MODE_NONE
		if p != null and p.has_method("aim_crosshair_mode"):
			mode = p.aim_crosshair_mode()
			if p.has_method("aim_crosshair_secondary"):
				secondary = p.aim_crosshair_secondary()
		_crosshair.set_modes(mode, secondary)
		# Reload donut + dry-fire X for the equipped firearm.
		if p != null and p.has_method("aim_reload_progress"):
			_crosshair.set_reload(p.aim_reload_progress(), p.aim_is_reloading())
			if p.consume_aim_dry_fire():
				_crosshair.flash_dry_fire()
		# Widowmaker fuse: the red reversed countdown donut.
		if p != null and p.has_method("aim_fuse_progress"):
			_crosshair.set_fuse(p.aim_fuse_progress(), p.aim_fuse_active())

	_update_weapon_bar(p)

	# Favorites popup: mirror the player's favorites_open() state (show on the rising edge) and its active
	# tab (TAB cycles Favorites → Weapons → Gear → Consumables), re-listing whenever either changes.
	if _favorites_popup != null:
		var fav_open: bool = p != null and p.has_method("favorites_open") and p.favorites_open()
		var fav_tab: int = 0
		if p != null and p.has_method("favorites_tab"):
			fav_tab = p.favorites_tab()
		if fav_open != _fav_open_prev:
			_fav_open_prev = fav_open
			if fav_open:
				_fav_tab_prev = fav_tab
				_favorites_popup.set_tab(fav_tab)   # sets tab + refreshes the list
			_favorites_popup.visible = fav_open
		elif fav_open and fav_tab != _fav_tab_prev:
			_fav_tab_prev = fav_tab
			_favorites_popup.set_tab(fav_tab)

	if _magic_preview == null or _magic_bar == null:
		return
	var cost: int = -1
	if p != null and p.has_method("magic_cast_preview"):
		cost = p.magic_cast_preview()
	if cost <= 0:
		_magic_preview.visible = false
		return
	_magic_flash_t += delta * MAGIC_FLASH_SPEED
	_show_magic_preview(cost, sin(_magic_flash_t) * 0.5 + 0.5)


## Positions + pulses the magic-bar cost slice. The slice is the rightmost `cost` units of the current
## fill (the part that will drain) when affordable; when the pool can't cover it, the whole remaining
## fill flashes red (the spell will fizzle). `pulse` in [0,1] drives the alpha.
func _show_magic_preview(cost: int, pulse: float) -> void:
	var maxv: float = _magic_bar.max_value
	if maxv <= 0.0:
		return
	var val: float = _magic_bar.value
	var w: float = _magic_bar.size.x
	var h: float = _magic_bar.size.y
	var affordable: bool = float(cost) <= val
	var left_units: float = maxf(0.0, val - float(cost)) if affordable else 0.0
	var x: float = (left_units / maxv) * w
	var slice_w: float = ((val - left_units) / maxv) * w
	_magic_preview.position = Vector2(x, 0.0)
	_magic_preview.size = Vector2(maxf(slice_w, 0.0), h)
	var base: Color = MAGIC_PREVIEW_OK if affordable else MAGIC_PREVIEW_LOW
	_magic_preview.color = Color(base.r, base.g, base.b, lerpf(MAGIC_FLASH_MIN_A, MAGIC_FLASH_MAX_A, pulse))
	_magic_preview.visible = true


## Eases the underwater overlay toward the player's current dive depth each frame (player resolved
## through MapContext, so it survives map swaps). Tint colour follows the biome's water.
func _update_underwater_tint(delta: float) -> void:
	if _underwater_rect == null:
		return
	var target_alpha: float = 0.0
	var tint: Color = UNDERWATER_FALLBACK_COLOR
	var p: CharacterBody3D = _resolve_player()
	if p != null and p.has_method("underwater_depth"):
		var depth: float = p.underwater_depth()
		if depth > 0.0:
			target_alpha = clampf(depth / UNDERWATER_FULL_DEPTH, 0.0, 1.0) * UNDERWATER_MAX_ALPHA
			tint = _water_tint_at(p.global_position)
	_underwater_alpha = move_toward(_underwater_alpha, target_alpha, UNDERWATER_FADE_SPEED * delta)
	_underwater_rect.visible = _underwater_alpha > 0.001
	if _underwater_rect.visible:
		_underwater_rect.color = Color(tint.r, tint.g, tint.b, _underwater_alpha)


## The biome water colour (rgb) at a world position, or the fallback blue when it has none.
func _water_tint_at(pos: Vector3) -> Color:
	var biome: int = ZoneData.territory_at(pos)
	if biome >= 0 and BiomeData.has_water(biome):
		var c: Color = BiomeData.water_color(biome)
		return Color(c.r, c.g, c.b)
	return UNDERWATER_FALLBACK_COLOR


## Resolves (and caches) the active player via MapContext; re-resolves if it was freed.
func _resolve_player() -> CharacterBody3D:
	if _player_ref != null and is_instance_valid(_player_ref):
		return _player_ref
	if MapContext.instance != null:
		_player_ref = MapContext.instance.player
	return _player_ref
