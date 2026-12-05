## OverworldController — orchestrates the FF27 3D overworld.
## Handles I-key CyberGIRL open/close flow, wires ZoneHUD to ZoneManager,
## and connects auto-save triggers to FF27SaveManager.
extends Node

@export var auto_load_on_start: bool = false

## Seconds before a killed practice dummy respawns at its spot.
const DUMMY_RESPAWN_DELAY: float = 30.0

@onready var player: CharacterBody3D = $"../Player"
@onready var zone_manager: ZoneManager = $"../ZoneManager"
@onready var hud: OverworldHUD = $"../OverworldHUD"
@onready var build_mode: BuildModeController = $"../BuildModeController"

var _cyber_girl_open: bool = false

# --- Loading veil ---
# The full-screen "fade to black + spinning portal + LOADING" screen shown while a map is swapped
# and its world streams in (so a multi-second load reads as loading, not a crash). On its own top
# CanvasLayer (PROCESS_MODE_ALWAYS) so it covers the HUD and pause menu and keeps animating during
# the load. Created once here on the persistent shell; driven by MapRouter.transition_to() (portals,
# the menu boot, the Map Maker) and the Continue / auto-load flow below.
var _loading_screen: LoadingScreen = null

# --- Pause / quit screen ---
# The pause menu (OverworldPauseMenu) offers Resume / Controls / Quit, reusing the shared MenuStyle
# popup chrome so it reads like the Icons & Minions menus. "Quit to Desktop" raises the gold-framed
# StyledConfirmDialog as a final confirmation before exiting.
var _pause_layer: CanvasLayer = null
var _pause_menu: OverworldPauseMenu = null
var _pack_return_map: StringName = &""
var _pack_return_pose := Transform3D.IDENTITY
var _quit_dialog: StyledConfirmDialog = null
var _paused: bool = false
var _vr_transitioning: bool = false
var _booting: bool = true
var _mouse_mode_before_pause: Input.MouseMode = Input.MOUSE_MODE_CAPTURED

# --- Crafting / Cooking station menu ---
# The shared StationMenu (StationMenu) opens over the paused overworld when the player
# interacts with a Crafting Bench / Cooking Station, or from the Dev Menu. Reuses the same
# PROCESS_MODE_ALWAYS host pattern as the pause screen.
var _station_layer: CanvasLayer = null
var _station_menu: StationMenu = null
var _station_open: bool = false
var _mouse_mode_before_station: Input.MouseMode = Input.MOUSE_MODE_CAPTURED

# --- Script Forge menu ---
# The ScriptForgeMenu (compile/decompile Scripts from code snippets) opens over the paused
# overworld from the Dev Menu (and, later, a Script Forge terminal). Shares the station
# CanvasLayer host — only one of these menus is ever open at a time.
var _script_forge_menu: ScriptForgeMenu = null
var _script_forge_open: bool = false
var _mouse_mode_before_forge: Input.MouseMode = Input.MOUSE_MODE_CAPTURED

# Blacksmith forge — the player-facing weapon assembler (BlacksmithEditor in crafting mode), opened
# from the Blacksmith station terminal / Dev Menu. Creates its own overlay layer; the controller only
# pauses the tree + frees the cursor and restores both on close.
var _blacksmith_open: bool = false
var _mouse_mode_before_blacksmith: Input.MouseMode = Input.MOUSE_MODE_CAPTURED

# --- Character Level menu ---
# The CharacterLevelMenu (level + XP bar + per-context skill-tree tabs) opens over the paused overworld
# when the player presses P. Shares the station CanvasLayer host and the same pause pattern.
var _character_menu: CharacterLevelMenu = null
var _character_open: bool = false
var _mouse_mode_before_character: Input.MouseMode = Input.MOUSE_MODE_CAPTURED

# --- Death screen ---
# The "You Died" overlay (DeathScreen) raised when PlayerVitals.died fires. Built once, then reused.
# Retry restores health + repositions the persistent player at the map spawn — no map reload.
var _death_screen: DeathScreen = null
var _player_dead: bool = false
var _mouse_mode_before_death: Input.MouseMode = Input.MOUSE_MODE_CAPTURED

func _ready() -> void:
	add_to_group("overworld_controller")
	# The overworld's input actions (interact, open_inventory, toggle_camera_mode, movement, sprint,
	# fly, camera-rotate, …) are seeded and made remappable by the KeybindManager autoload, which
	# runs before this scene's _ready — so they already exist in the InputMap here. The pause menu's
	# Controls panel rebinds them through that manager.

	# Register overworld root as the base layer for GameLayerMgr.
	GameLayerMgr.register_base_layer(get_parent())

	GameLayerMgr.cyber_girl_closed.connect(_on_cyber_girl_closed)

	# Player death → the "You Died" screen (the player controller separately freezes + plays the death clip).
	PlayerVitals.died.connect(_on_player_died)

	# Build the loading veil first, so it exists before _apply_boot_params() (below) can request a
	# veiled transition into a starting map, and before any portal fires.
	_loading_screen = LoadingScreen.for_overworld(self)

	# If the menu asked us to boot into a map or restore a save, raise the veil to FULLY OPAQUE right
	# now — before the first frame draws — so the scene's shipped map never flashes on screen behind a
	# fading-in veil. The matching reveal (fade_out) happens once the target map is ready, via the
	# auto-load / boot-params paths below (which now also handle the "already on the requested map"
	# case so the veil can never be left stuck up).
	if OverworldBootParams.has_request() or (auto_load_on_start and not FF27SaveManager.preferred_continue_slot().is_empty()):
		_loading_screen.show_opaque()

	# The map owns the spawn point now; place the persistent player there on start. Runs
	# in _ready (before the first physics frame), so the player is positioned before it
	# moves. The map registers itself with MapContext as it enters the tree.
	_spawn_player_at_map_start()
	if _loading_screen.is_active():
		player.set_input_enabled(false)

	# Host CanvasLayer for the pause screen. PROCESS_MODE_ALWAYS so the dialog keeps
	# receiving input while the rest of the tree is paused; a high layer index keeps it
	# above the HUD/compass/loot CanvasLayers.
	_pause_layer = CanvasLayer.new()
	_pause_layer.name = "PauseLayer"
	_pause_layer.layer = 100
	_pause_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_pause_layer)

	InventoryManager.open_trade_requested.connect(_on_trade_requested)

	# Host CanvasLayer for the crafting/cooking station menu. Just below the pause layer so
	# the pause screen can still come up over it; PROCESS_MODE_ALWAYS so its progress bar
	# keeps advancing while the world tree is paused.
	_station_layer = CanvasLayer.new()
	_station_layer.name = "StationLayer"
	_station_layer.layer = 99
	_station_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_station_layer)

	SignalBus.open_crafting_requested.connect(_open_station.bind("craft"))
	SignalBus.open_cooking_requested.connect(_open_station.bind("cook"))
	SignalBus.open_script_forge_requested.connect(_open_script_forge)
	SignalBus.open_blacksmith_requested.connect(_open_blacksmith)

	# Connect the zone HUD to the zone manager so it receives zone-change signals.
	hud.bind_zone_manager(zone_manager)

	# Connect auto-save triggers to FF27SaveManager.
	zone_manager.cell_changed.connect(func(_old: int, _new: int) -> void: FF27SaveManager.auto_save())

	# Auto-load last save if available and enabled.
	if auto_load_on_start and not FF27SaveManager.preferred_continue_slot().is_empty():
		await _load_save_veiled(FF27SaveManager.preferred_continue_slot())

	# Apply any start mode the main menu requested (Continue / specific map / procedural seed).
	await _apply_boot_params()
	_booting = false
	# Practice dummies belong to the legacy RPG testing route, not the real-world street.
	if MapContext.instance != null and MapContext.instance.active_map != null and FestQuestMapLayer.is_vr(MapContext.instance.active_map.map_id):
		_spawn_test_dummies()


## Applies main-menu boot requests (OverworldBootParams): restore the autosave ("Continue") or
## swap to a requested starting map. Reads the mailbox once per overworld boot, then clears it.
func _apply_boot_params() -> void:
	if not OverworldBootParams.has_request():
		# No request — but if the veil was pre-raised, don't leave it stuck up.
		await _lower_boot_veil()
		return
	# One frame so every shipped node (the default map and its WorldBuilder / ChunkManager) has
	# finished _ready and joined its group before we inspect map readiness below. The opaque veil
	# raised in _ready hides this frame.
	await get_tree().process_frame
	var requested_map: StringName = OverworldBootParams.initial_map_id
	var load_requested: bool = OverworldBootParams.auto_load_save
	OverworldBootParams.clear()

	if load_requested and not FF27SaveManager.preferred_continue_slot().is_empty():
		# The save records which map the player was on; load_game re-routes to it itself.
		await _load_save_veiled(FF27SaveManager.preferred_continue_slot())
		return

	if requested_map != &"":
		var router: MapRouter = get_node_or_null("../MapRouter") as MapRouter
		if router == null:
			push_warning("OverworldController: boot params set but MapRouter not found.")
			await _lower_boot_veil()
			return
		if router.current_map_id != requested_map:
			# Veiled swap: the load runs behind the opaque veil while the destination's world streams
			# in off the main thread, so entering a large map (e.g. the infinite map) from the menu
			# reads as LOADING with a live spinner, not a frozen frame.
			await router.transition_to(requested_map)
			await _lower_boot_veil() # An invalid id may return without its own reveal.
		else:
			# Already on the requested map: no swap, but its world may still be building, so hold
			# the veil until it's ready and then reveal.
			await _lower_boot_veil()
		return
	# has_request() was true but nothing actionable resolved — don't leave the veil stuck up.
	await _lower_boot_veil()


## Reveals (fade_out) the boot veil that _ready raised, but holds it until the active map's world is
## ready first, so we never flash a half-built world. No-op when the veil isn't up (the veiled
## transition / save-load paths fade themselves out). Covers the "booted straight onto the shipped
## map" and error / fall-through cases.
func _lower_boot_veil() -> void:
	if _loading_screen == null or not _loading_screen.is_active():
		return
	# Freeze the player while the world finishes building behind the veil: a streamed map (infinite /
	# island) streams its spawn chunk in off the main thread, and a finite map's TerrainGenerator now
	# cooks its ground mesh + collision off the main thread too, so without this the un-frozen player
	# could fall before the ground lands. Mirrors transition_to / _load_save_veiled.
	var p: CharacterBody3D = MapContext.instance.player if MapContext.instance else null
	var froze: bool = p != null and p.has_method("set_input_enabled")
	if froze:
		p.set_input_enabled(false)
	var router: MapRouter = get_node_or_null("../MapRouter") as MapRouter
	if router != null:
		await router.await_map_ready()
	await _loading_screen.fade_out()
	if froze and is_instance_valid(p):
		p.set_input_enabled(true)


## Loads a save behind the loading veil (fade to black -> restore the world -> fade back in), so a
## Continue / auto-load into a large saved map reads as loading rather than a multi-second freeze.
## Falls back to a plain load if the veil isn't available. load_game re-routes to the saved map and
## awaits its world build itself, so this only has to bracket it with the veil + a settle beat.
func _load_save_veiled(slot: String) -> bool:
	var veil: LoadingScreen = LoadingScreen.instance
	if veil == null:
		var started := FF27SaveManager.load_game(slot)
		if started:
			await FF27SaveManager.scene_state_applied
		return started
	# Freeze the player so they can't walk/act behind the veil during the blind restore.
	var p: CharacterBody3D = MapContext.instance.player if MapContext.instance else null
	var froze: bool = p != null and p.has_method("set_input_enabled")
	if froze:
		p.set_input_enabled(false)
	await veil.fade_in("Reading your saved game")
	# load_game parses the file synchronously and returns success, then DEFERS the real map swap +
	# state restore to _apply_scene_state, which emits scene_state_applied once fully done. Hold the
	# veil until then (only when the load actually started, so a failed load can't strand it).
	var ok: bool = FF27SaveManager.load_game(slot)
	if ok:
		await FF27SaveManager.scene_state_applied
		veil.report_activity("Preparing the restored world")
		# A beat so the restored map's first frame renders before the reveal.
		await get_tree().process_frame
		await get_tree().process_frame
	else:
		veil.report_activity("Returning to the current world")
	await veil.fade_out()
	if froze and is_instance_valid(p):
		p.set_input_enabled(true)
	return ok

## Positions the persistent player at the active map's default spawn. The player node lives
## in the shell (it is reused across maps), while the spawn point travels with the map, so a
## map swap (later) repositions the player through this same path.
func _spawn_player_at_map_start() -> void:
	var active_map: OverworldMap = MapContext.instance.active_map if MapContext.instance else null
	if active_map:
		player.global_transform = active_map.get_default_spawn()
		if active_map.has_method("get_default_camera_yaw"):
			player.camera_gimbal.rotation.y = active_map.call("get_default_camera_yaw")
	elif not OverworldBootParams.has_request():
		push_warning("OverworldController: no active map found; player keeps its scene spawn.")


## Spawns a small cluster of TargetDummy practice targets near the player so the new overworld melee
## combat can be exercised on sight. Awaits the active map's world being ready first (the player body
## never rotates, so the dummies are placed at fixed world offsets around the spawn). Parented to the
## persistent overworld shell so they outlive chunk streaming; they despawn themselves when killed.
func _spawn_test_dummies() -> void:
	var start_map := MapContext.instance.active_map if MapContext.instance else null
	var router: MapRouter = get_node_or_null("../MapRouter") as MapRouter
	if router != null:
		await router.await_map_ready()
	else:
		await get_tree().process_frame
	if not is_inside_tree() or not is_instance_valid(player) or not player.is_inside_tree() \
			or not MapContext.instance or MapContext.instance.active_map!=start_map:
		return
	var base: Vector3 = player.global_transform.origin
	# A little above the player's feet (its origin sits PLAYER_FOOT_OFFSET above the ground), then a
	# touch higher so each dummy drops cleanly onto the terrain under gravity.
	base.y -= 0.9
	var offsets: Array[Vector3] = [
		Vector3(4.0, 1.0, -1.0),
		Vector3(-4.0, 1.0, 1.0),
		Vector3(0.0, 1.0, -6.0),
	]
	for off: Vector3 in offsets:
		_spawn_dummy_at(base + off)


## Spawns one practice dummy at `pos` and arms its respawn: when it dies, a fresh one appears at the
## same spot after DUMMY_RESPAWN_DELAY (the timer pauses with the tree, so menus don't burn it down).
func _spawn_dummy_at(pos: Vector3) -> void:
	var dummy: TargetDummy = TargetDummy.new()
	get_parent().add_child(dummy)
	dummy.global_position = pos
	dummy.died.connect(_on_dummy_died.bind(pos))


## A dummy died: respawn at its spot after the delay. Connecting the timeout to the (non-async)
## spawner means a scene teardown that frees this controller auto-drops the pending callback.
func _on_dummy_died(pos: Vector3) -> void:
	var timer: SceneTreeTimer = get_tree().create_timer(DUMMY_RESPAWN_DELAY)
	timer.timeout.connect(_spawn_dummy_at.bind(pos))


## Player health hit 0 (PlayerVitals.died): raise the "You Died" screen and free the cursor for its Retry
## button. The player controller has already frozen input + started the death animation. The world keeps
## running behind the screen; a downed player takes no further damage (health can't drop below 0).
func _on_player_died() -> void:
	if _player_dead:
		return
	_player_dead = true
	if _death_screen == null:
		_death_screen = DeathScreen.new()
		_death_screen.retry_requested.connect(_on_death_retry)
		add_child(_death_screen)
	_mouse_mode_before_death = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_death_screen.show_death()


## Retry pressed on the death screen: restore full health, put the persistent player back at the active
## map's spawn (no map reload — the same body just teleports), revive it, and recapture the cursor.
func _on_death_retry() -> void:
	if not _player_dead:
		return
	_player_dead = false
	if _death_screen != null:
		_death_screen.hide_death()
	PlayerVitals.revive_full()
	_spawn_player_at_map_start()
	if is_instance_valid(player) and player.has_method("revive"):
		player.revive()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _open_cyber_girl() -> void:
	_cyber_girl_open = true

	player.set_input_enabled(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	# GameLayerMgr handles pausing the base layer and showing the overlay.
	GameLayerMgr.open_cyber_girl()

func _on_cyber_girl_closed() -> void:
	if not _cyber_girl_open:
		return

	_cyber_girl_open = false

	# GameLayerMgr already restored our process_mode. Re-enable player input.
	player.set_input_enabled(true)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	# Auto-save when returning to gameplay.
	FF27SaveManager.auto_save()

func _on_trade_requested(shop_id: String, shop_name: String, shop_items: Array) -> void:
	if not _cyber_girl_open:
		_open_cyber_girl()
	await get_tree().process_frame
	await get_tree().process_frame
	GameLayerMgr.push_layer(
		"res://cyber_girl/scenes/inventory_panel.tscn",
		{
			"mode": "trade",
			"shop_id": shop_id,
			"shop_name": shop_name,
			"shop_items": shop_items
		}
	)


func _process(_delta: float) -> void:
	if _cyber_girl_open:
		return

	# The "You Died" screen owns the moment — no hotkeys (CyberGIRL / Character) while down.
	if _player_dead:
		return

	# Don't act on hotkeys (I → CyberGIRL) while a loading veil is up.
	if _loading_screen != null and _loading_screen.is_active():
		return

	# Build mode owns mouse + input while engaged — let B exit it before I works.
	if build_mode and build_mode.active:
		return

	var map: OverworldMap = MapContext.instance.active_map if MapContext.instance else null
	if map != null and ((map.has_method("is_driving") and map.is_driving()) or
			(map.has_method("viewing_rochester_cameras") and map.viewing_rochester_cameras())):
		return

	# P key opens the Character Level menu (level + skill trees) from anywhere in the overworld.
	if Input.is_action_just_pressed("open_character"):
		_open_character()
		return

	# I key opens CyberGIRL from anywhere in the overworld.
	if Input.is_action_just_pressed("open_inventory"):
		_open_cyber_girl()
		return


## Escape opens the pause / quit screen. Handled in _input (not _unhandled_input) and
## marked handled so the PlayerController's Esc → mouse-capture toggle never also fires on
## the same press — in the overworld, Escape means "pause".
func _input(event: InputEvent) -> void:
	var observing_map:OverworldMap=MapContext.instance.active_map if MapContext.instance else null
	if observing_map!=null and observing_map.has_method("viewing_rochester_cameras") and observing_map.viewing_rochester_cameras():
		return # The active camera overlay owns Escape and M.
	if event.is_action_pressed("toggle_map"):
		var map: OverworldMap = MapContext.instance.active_map if MapContext.instance else null
		if map != null and map.has_method("open_rochester_map"):
			# Only active modals and editable text own this shortcut. The
			# shared dialog can restore a Button's focus after a map closes.
			var focused:=get_viewport().gui_get_focus_owner()
			var editing:=is_instance_valid(focused) and focused.is_visible_in_tree() \
				and (focused is LineEdit or focused is TextEdit)
			if editing or preload("res://shared/ui/overlay_host.gd").blocked(self) \
					or _booting or _paused or _player_dead \
					or _vr_transitioning or _cyber_girl_open or _character_open or _station_open \
					or _script_forge_open or _blacksmith_open \
					or (build_mode and build_mode.active and not map.call("can_dev_fast_travel")) \
					or (_loading_screen != null and _loading_screen.is_active()):
				return
			if map.open_rochester_map():
				get_viewport().set_input_as_handled()
		return
	if not event.is_action_pressed("ui_cancel"):
		return
	# CyberGIRL drives its own Esc handling; while it's open the base layer (and this
	# controller) are disabled, so this is belt-and-suspenders. Build mode owns input
	# while engaged. When already paused, the dialog handles its own Esc (Resume).
	if _cyber_girl_open or _paused or _character_open:
		return
	# While dead, Esc does nothing (the only way forward is Retry on the "You Died" screen).
	if _player_dead:
		get_viewport().set_input_as_handled()
		return
	# A loading transition is in progress — swallow Esc so the pause menu can't open behind the veil.
	if _loading_screen != null and _loading_screen.is_active():
		get_viewport().set_input_as_handled()
		return
	# While a station menu is open it owns Esc (to close itself); don't also pause.
	if _station_open:
		return
	if build_mode and build_mode.active:
		return
	get_viewport().set_input_as_handled()
	_open_pause()


## Opens the crafting/cooking station menu over the paused overworld. Triggered by the
## station terminals and the Dev Menu via SignalBus. Built once, then reused per mode.
func _open_station(mode: String) -> void:
	if _station_open or _script_forge_open or _paused or _cyber_girl_open or _character_open:
		return
	_station_open = true

	if _station_menu == null:
		_station_menu = StationMenu.new()
		_station_menu.process_mode = Node.PROCESS_MODE_ALWAYS
		_station_menu.closed.connect(_on_station_closed)
		_station_layer.add_child(_station_menu)

	# Free the cursor so the menu is clickable, then pause the tree.
	_mouse_mode_before_station = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true
	_station_menu.open(mode)


## Station menu closed (Close button or Escape): unpause and restore the prior cursor mode.
func _on_station_closed() -> void:
	if not _station_open:
		return
	_station_open = false
	get_tree().paused = false
	Input.mouse_mode = _mouse_mode_before_station


## Opens the Script Forge over the paused overworld. Triggered by the Dev Menu via SignalBus.
## Built once, then reused. Shares the station CanvasLayer host.
func _open_script_forge() -> void:
	if _script_forge_open or _station_open or _paused or _cyber_girl_open or _character_open:
		return
	_script_forge_open = true

	if _script_forge_menu == null:
		_script_forge_menu = ScriptForgeMenu.new()
		_script_forge_menu.process_mode = Node.PROCESS_MODE_ALWAYS
		_script_forge_menu.closed.connect(_on_script_forge_closed)
		_station_layer.add_child(_script_forge_menu)

	_mouse_mode_before_forge = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true
	_script_forge_menu.open()


## Script Forge closed (Close button or Escape): unpause and restore the prior cursor mode.
func _on_script_forge_closed() -> void:
	if not _script_forge_open:
		return
	_script_forge_open = false
	get_tree().paused = false
	Input.mouse_mode = _mouse_mode_before_forge


## Opens the Blacksmith forge over the paused overworld. Triggered by the Blacksmith station + Dev Menu
## via SignalBus. The BlacksmithEditor (crafting mode) creates its own overlay layer; we just pause the
## tree + free the cursor and restore on its `closed`.
func _open_blacksmith() -> void:
	if _blacksmith_open or _script_forge_open or _station_open or _paused or _cyber_girl_open or _character_open:
		return
	_blacksmith_open = true
	_mouse_mode_before_blacksmith = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true
	var editor: BlacksmithEditor = BlacksmithEditor.open_crafting(self)
	editor.closed.connect(_on_blacksmith_closed)


## Blacksmith forge closed (Close button or Escape): unpause and restore the prior cursor mode.
func _on_blacksmith_closed() -> void:
	if not _blacksmith_open:
		return
	_blacksmith_open = false
	get_tree().paused = false
	Input.mouse_mode = _mouse_mode_before_blacksmith


## Opens the Character Level menu (level + XP + per-context skill-tree tabs) over the paused overworld.
## Triggered by the P hotkey. Built once, then reused; hosted on the shared station CanvasLayer.
func _open_character() -> void:
	if _character_open or _paused or _station_open or _script_forge_open or _blacksmith_open or _cyber_girl_open:
		return
	_character_open = true

	if _character_menu == null:
		_character_menu = CharacterLevelMenu.new()
		_character_menu.process_mode = Node.PROCESS_MODE_ALWAYS
		_character_menu.closed.connect(_on_character_closed)
		_station_layer.add_child(_character_menu)

	_mouse_mode_before_character = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true
	_character_menu.open()


## Character Level menu closed (Close button or Escape): unpause and restore the prior cursor mode.
func _on_character_closed() -> void:
	if not _character_open:
		return
	_character_open = false
	get_tree().paused = false
	Input.mouse_mode = _mouse_mode_before_character


## Freezes the world and shows the pause menu (Resume / Controls / Quit). Built once, then reused.
## The menu and its host CanvasLayer are PROCESS_MODE_ALWAYS, so they keep running while paused.
func _open_pause() -> void:
	if _booting or _paused or _vr_transitioning:
		return
	_paused = true

	if _pause_menu == null:
		_pause_menu = OverworldPauseMenu.new()
		_pause_menu.process_mode = Node.PROCESS_MODE_ALWAYS
		_pause_menu.resume_requested.connect(_on_pause_resume)
		_pause_menu.main_menu_requested.connect(_on_pause_main_menu)
		_pause_menu.quit_requested.connect(_on_pause_quit_requested)
		_pause_menu.vr_requested.connect(_on_launch_vr)
		_pause_menu.leave_vr_requested.connect(_on_leave_vr)
		_pause_menu.world_pack_requested.connect(_on_world_pack)
		_pause_layer.add_child(_pause_menu)

	# Free the cursor so the menu is clickable, then pause the tree.
	_mouse_mode_before_pause = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true
	var ctx := MapContext.instance
	var in_overworld := ctx != null and ctx.active_map != null and FestQuestMapLayer.for_map(ctx.active_map.map_id) == FestQuestMapLayer.Kind.OVERWORLD
	var pack_mode:=0
	if in_overworld:
		if ctx.active_map.map_id==MapRouter.ROAD_LAB_ID:
			pack_mode=2
		elif MapRouter.world_pack_available() and (not ctx.active_map.has_method("is_driving") or not ctx.active_map.call("is_driving")):
			pack_mode=1
	_pause_menu.popup(in_overworld, FF27SaveManager.is_hosted_vr(),pack_mode)


func _on_world_pack() -> void:
	var router:=get_node_or_null("../MapRouter") as MapRouter
	var ctx:=MapContext.instance
	if _vr_transitioning or router==null or ctx==null or not is_instance_valid(ctx.player):
		return
	_vr_transitioning=true
	if router.current_map_id==MapRouter.ROAD_LAB_ID:
		var target:=_pack_return_map if _pack_return_map!=&"" else FestQuestMapLayer.ROCHESTER
		var restore_pose:=_pack_return_map!=&""
		_on_pause_resume()
		await router.transition_to(target)
		if router.current_map_id==target:
			if restore_pose:
				ctx.player.global_transform=_pack_return_pose
				ctx.player.velocity=Vector3.ZERO
				ctx.player.reset_physics_interpolation()
			_pack_return_map=&""
	else:
		_pack_return_map=router.current_map_id
		_pack_return_pose=ctx.player.global_transform
		_on_pause_resume()
		await router.transition_to(MapRouter.ROAD_LAB_ID)
		if router.current_map_id!=MapRouter.ROAD_LAB_ID:
			_pack_return_map=&""
			_vr_transitioning=false
			_open_pause()
			_pause_menu.report_world_pack_problem(router.last_world_pack_error if not router.last_world_pack_error.is_empty()
				else "No readable World Pack is enabled for Road Lab.")
			return
	_vr_transitioning=false


## Ignore zone-triggered writes from the temporary startup map.
func is_map_booting() -> bool:
	return _booting


func _on_launch_vr(map_id: StringName) -> void:
	var router := get_node_or_null("../MapRouter") as MapRouter
	if _vr_transitioning or router == null or not FestQuestMapLayer.is_vr(map_id):
		return
	if not FF27SaveManager.begin_hosted_vr():
		push_warning("OverworldController: cannot launch VR without an Overworld checkpoint.")
		return
	_vr_transitioning = true
	_on_pause_resume()
	await router.transition_to(map_id)
	if router.current_map_id != map_id:
		FF27SaveManager.end_hosted_vr()
	_vr_transitioning = false


func _on_leave_vr() -> void:
	if _vr_transitioning or not FF27SaveManager.is_hosted_vr():
		return
	_vr_transitioning = true
	_on_pause_resume()
	if await _load_save_veiled(FF27SaveManager.OVERWORLD_AUTO_SAVE_SLOT):
		FF27SaveManager.end_hosted_vr()
	_vr_transitioning = false


func _exit_tree() -> void:
	# A quit from VR resumes from the checkpoint on the next Continue.
	FF27SaveManager.end_hosted_vr()


## Resume (button or Escape on the menu): hide the menu, unpause, and restore the prior cursor mode.
func _on_pause_resume() -> void:
	if not _paused:
		return
	_paused = false
	get_tree().paused = false
	if _pause_menu != null:
		_pause_menu.visible = false
	Input.mouse_mode = _mouse_mode_before_pause


## Quit to Main Menu: persist progress, unpause, and return to the title screen. The overworld
## scene (and everything in it) is freed by the scene change; the menu re-frees the cursor itself.
func _on_pause_main_menu() -> void:
	_paused = false
	get_tree().paused = false
	FF27SaveManager.auto_save()
	get_tree().change_scene_to_file("res://ff27/scenes/main_menu.tscn")


## Quit to Desktop: raise the gold-framed confirmation over the pause menu before exiting. The pause
## menu is told to ignore Esc while the dialog is up, so the key dismisses only the dialog.
func _on_pause_quit_requested() -> void:
	if _quit_dialog == null:
		_quit_dialog = StyledConfirmDialog.new()
		_quit_dialog.process_mode = Node.PROCESS_MODE_ALWAYS
		_quit_dialog.setup(
			"Quit FestQuest 2027",
			"Quit and return to the desktop?\nYour progress is auto-saved.",
			"Quit to Desktop",
			"Resume"
		)
		_quit_dialog.confirmed.connect(_on_quit_confirmed)
		_quit_dialog.canceled.connect(_on_quit_canceled)
		_pause_layer.add_child(_quit_dialog)

	if _pause_menu != null:
		_pause_menu.input_blocked = true
	_quit_dialog.popup()


## Cancel on the quit confirmation: hand Esc/input back to the pause menu, which stays open behind.
func _on_quit_canceled() -> void:
	if _pause_menu != null:
		_pause_menu.input_blocked = false


## Confirm quit: the overworld is the game's root scene, so "exit" quits the application. Persist
## progress first, matching the overworld's auto-save-on-leave behaviour.
func _on_quit_confirmed() -> void:
	_paused = false
	get_tree().paused = false
	FF27SaveManager.auto_save()
	AudioMgr.request_quit()
