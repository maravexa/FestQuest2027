## LoadingScreen — the full-screen "fade to black + spinning portal + LOADING" veil shown while a
## map is swapped and its world streams in, so a multi-second load reads as "the game is loading"
## rather than a frozen frame that looks like a crash.
##
## Lives on the persistent overworld shell on a TOP CanvasLayer (above the HUD and the pause menu)
## with PROCESS_MODE_ALWAYS, so the veil covers everything even while the tree is paused.
## Boot starts it in the old scene, before the shell resource is requested; the shell
## adopts the same visible instance rather than resetting the spinner at the scene swap.
##
## Driven by MapRouter.transition_to() (portals, the menu boot, the Map Maker) and by the
## Continue / auto-load save flow. Access it from anywhere via LoadingScreen.instance.
class_name LoadingScreen
extends CanvasLayer

## The single live LoadingScreen for the current overworld shell. Null outside the overworld.
static var instance: LoadingScreen = null

## Above the pause menu (layer 100) and station menus (99), so the veil covers them too.
const VEIL_LAYER: int = 128
const BootVisuals := preload("res://ff27/scripts/rochester/rochester_boot_visuals.gd")
const FADE_IN_TIME: float = 0.35       # seconds to fade the black veil up before the load runs
const FADE_OUT_TIME: float = 0.5       # seconds to fade it back out once the map is ready
## Matches the 3D Portal ring's cyan glow, so the spinner reads as a portal.
const PORTAL_COLOR: Color = Color(0.15, 0.85, 1.0)

var _veil: ColorRect = null            # the black backdrop (alpha animated 0 -> 1 -> 0)
var _content: CenterContainer = null   # spinner + label (modulate alpha tracks the veil)
var _spinner: Control = null           # custom-drawn spinning portal ring
var _alpha: float = 0.0
var _boot_stage := ""
var _boot_prefetched_scene: PackedScene
var _active: bool = false               # true from fade_in start until fade_out end


## Own the veil outside either scene while the shell is loaded on ResourceLoader's
## background thread. The old scene stays alive and drawable until the packed swap.
static func boot_overworld(tree: SceneTree, scene_path: String) -> void:
	if is_instance_valid(instance) and instance.is_active():
		return
	var screen := LoadingScreen.new()
	tree.root.add_child(screen)
	screen.show_opaque()
	await screen._load_overworld(scene_path)


static func for_overworld(controller: Node) -> LoadingScreen:
	if is_instance_valid(instance) and instance.get_parent() == controller.get_tree().root:
		var screen := instance
		# SceneTree is still attaching the shell while its children run _ready.
		# Reparent after that operation, without interrupting this instance's animation.
		screen.reparent.call_deferred(controller)
		return screen
	var screen := LoadingScreen.new()
	controller.add_child(screen)
	return screen


## Allows paired reference/production measurements with the same build and
## renderer. A real game profile cannot accidentally opt into the old path.
static func reference_boot_fixture() -> bool:
	return _fixture_flag("FQ_LOADING_REFERENCE_PIPELINE")


static func reference_signal_fixture() -> bool:
	return reference_boot_fixture() or _fixture_flag("FQ_LOADING_REFERENCE_SIGNALS")


static func _fixture_flag(key:String) -> bool:
	var root := OS.get_environment("FQ_CONTRACT_USER_ROOT")
	return (not root.is_empty() and OS.get_user_data_dir().begins_with(root+"/")
		and OS.get_environment(key)=="1")


func _load_overworld(scene_path: String) -> void:
	var tree := get_tree()
	# The old title/creator can contain active 3D preview viewports. There is
	# nothing to reveal beneath an opaque veil, so stop drawing those previews
	# while the shell loads; if the load fails the old UI can still recover.
	var outgoing := tree.current_scene as Control
	if outgoing != null:
		outgoing.hide()
	# Let the black veil draw before creating any shell nodes on the scene thread.
	await tree.process_frame
	# PlayerAvatar builds a live rig on the main thread; prime its selected
	# imported model using the same resource cache while the veil spins.
	_boot_stage = "shell_resources"
	var glb_path := str(PlayerCharacter.get_selected().get("glb",""))
	var request_shell := ThreadedLoads.request(scene_path,"PackedScene")
	var request_avatar := ResourceLoader.exists(glb_path) and ThreadedLoads.request(glb_path,"PackedScene")
	# Dispatch independent dependencies together. Continue and custom entries
	# still resolve their target normally. Keep the prefetched scene alive so
	# MapRouter uses Godot's resource cache rather than re-reading the pack.
	var request_rochester := (not reference_boot_fixture()
		and OverworldBootParams.initial_map_id==FestQuestMapLayer.ROCHESTER
		and not OverworldBootParams.auto_load_save
		and ThreadedLoads.request(MapRouter.ROCHESTER_SCENE,"PackedScene"))
	var scene := await ThreadedLoads.await_result(tree,scene_path) as PackedScene if request_shell else null
	var avatar_resource: Resource = null
	if request_avatar:
		avatar_resource = await ThreadedLoads.await_result(tree,glb_path)
	if request_rochester:
		_boot_prefetched_scene=await ThreadedLoads.await_result(tree,MapRouter.ROCHESTER_SCENE) as PackedScene
	_boot_stage = "instantiate_shell"
	var t0 := Time.get_ticks_usec()
	var shell := scene.instantiate() if scene != null else null
	var staged_visuals: Array[Node3D] = []
	if shell != null:
		_skip_unused_festival(shell)
		if DisplayServer.get_name()!="headless" and RenderingServer.get_current_rendering_method()=="gl_compatibility":
			# Actual scene nodes, not placeholder materials. Avoid asking GL to
			# compile the avatar, atmosphere and weather together on attach.
			for path: NodePath in [^"Player/PlayerModel",^"Environment/SkyClouds",^"Environment/WeatherSystem"]:
				var visual := shell.get_node_or_null(path) as Node3D
				if visual and visual.visible:
					visual.hide()
					staged_visuals.append(visual)
	if OS.get_environment("FQ_LOADING_TRACE")=="1":
		print("FQ_LOADING shell instantiate_ms=",(Time.get_ticks_usec()-t0)*0.001)
	await tree.process_frame
	_boot_stage = "attach_shell"
	t0 = Time.get_ticks_usec()
	if shell != null and tree.change_scene_to_node(shell) == OK:
		await tree.scene_changed
		if OS.get_environment("FQ_LOADING_TRACE")=="1":
			print("FQ_LOADING shell attach_ms=",(Time.get_ticks_usec()-t0)*0.001)
		avatar_resource = null # Main-thread avatar now owns its referenced assets.
		for visual: Node3D in staged_visuals:
			await tree.process_frame
			if not is_instance_valid(visual):
				break
			_boot_stage = "shell_visual_"+str(visual.name)
			if visual.name==&"PlayerModel" and not reference_boot_fixture():
				# Do not submit the skin, hair, and every equipped material
				# variant together for the first Compatibility draw.
				var warmer:=BootVisuals.new()
				var groups:=warmer.collect(visual)
				visual.show()
				await warmer.present(groups,tree,visual)
			else:
				visual.show()
		# The overworld owns the ongoing veil. Non-overworld fixtures or an early
		# quit must not leave a permanent loading screen parented to the viewport.
		await tree.process_frame
		if get_parent() != tree.root:
			return
	elif is_instance_valid(shell) and not shell.is_inside_tree():
		shell.free()
	OverworldBootParams.clear()
	if is_instance_valid(outgoing):
		outgoing.show()
	await fade_out()
	queue_free()


## Rochester starts don't build two worlds. Keep Festival as shipped for
## other map launches and Continue (whose saved target is resolved later).
func _skip_unused_festival(shell: Node) -> void:
	var target := OverworldBootParams.initial_map_id
	if target != &"fq_rochester" or OverworldBootParams.auto_load_save:
		return
	var router := shell.get_node_or_null("MapRouter") as MapRouter
	if router == null:
		return
	var target_path := router._scene_path_for(target)
	if target_path.is_empty() or not ResourceLoader.exists(target_path,"PackedScene"):
		return
	var container := shell.get_node_or_null("MapContainer")
	var festival := container.get_node_or_null("Map_Festival") if container else null
	if festival:
		festival.free()


func _enter_tree() -> void:
	# Claim the singleton before any consumer (MapRouter / controller) looks it up.
	instance = self


func _exit_tree() -> void:
	if instance == self:
		instance = null


func _ready() -> void:
	layer = VEIL_LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_build_ui()


## True while a veiled transition is running (fade-in started, fade-out not finished). Used by the
## overworld controller to swallow Esc / pause while the screen is loading.
func is_active() -> bool:
	return _active


func _input(_event: InputEvent) -> void:
	# A visible GUI veil handles mouse clicks, but not focused buttons, map
	# hotkeys and controller actions. Block those too until the reveal ends.
	if _active:
		get_viewport().set_input_as_handled()


func _build_ui() -> void:
	# Black backdrop. MOUSE_FILTER_STOP so clicks can't reach the world/UI behind the veil.
	_veil = ColorRect.new()
	_veil.name = "Veil"
	_veil.color = Color(0.0, 0.0, 0.0, 0.0)
	_veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	_veil.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_veil)

	# Spinner + label, centred. A sibling of (drawn over) the veil so its alpha can be animated
	# independently of the backdrop's.
	_content = CenterContainer.new()
	_content.name = "Content"
	_content.set_anchors_preset(Control.PRESET_FULL_RECT)
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.modulate = Color(1.0, 1.0, 1.0, 0.0)
	add_child(_content)

	var column: VBoxContainer = VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 28)
	_content.add_child(column)

	_spinner = _PortalSpinner.new()
	_spinner.custom_minimum_size = Vector2(130, 130)
	_spinner.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	# Idle until a transition shows the veil: a Control under a hidden CanvasLayer still reports
	# visible_in_tree, so without this it would redraw every frame while the veil is down.
	_spinner.process_mode = Node.PROCESS_MODE_DISABLED
	(_spinner as _PortalSpinner).color = PORTAL_COLOR
	column.add_child(_spinner)

	var label: Label = Label.new()
	label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	MenuStyle.style_heading(label, "LOADING", 40)
	label.add_theme_color_override("font_color", PORTAL_COLOR)
	column.add_child(label)


## Fades the veil to opaque black. Call BEFORE the heavy synchronous load so the spike is hidden.
## Yields several frames (the spinner animates) and returns once fully black.
func fade_in() -> void:
	_active = true
	visible = true
	# Spin while paused (a load may pause the tree); enabled only while the veil is up.
	if _spinner:
		_spinner.process_mode = Node.PROCESS_MODE_ALWAYS
	# Already fully opaque (raised instantly via show_opaque() for a boot-into-map) — skip the fade
	# and just guarantee the opaque frame below; otherwise fade up from the current alpha.
	if _alpha < 1.0:
		await _tween_alpha(1.0, FADE_IN_TIME)
	# Guarantee one FULLY opaque frame is rendered before the caller runs its heavy synchronous
	# load (which blocks rendering): _tween_alpha sets the final alpha but returns before it draws,
	# so without this the last on-screen frame is the slightly-translucent second-to-last step and
	# the world would show faintly through during the freeze.
	await get_tree().process_frame


## Fades the veil back out to reveal the loaded map, then hides the layer. Call once the new map's
## world is ready.
func fade_out() -> void:
	_boot_prefetched_scene=null
	await _tween_alpha(0.0, FADE_OUT_TIME)
	visible = false
	_active = false
	# Stop the spinner redrawing while the veil is down.
	if _spinner:
		_spinner.process_mode = Node.PROCESS_MODE_DISABLED


## Raises the veil to FULLY OPAQUE instantly (no fade), with the spinner already spinning. Used on a
## boot-into-map / save-restore: called in OverworldController._ready BEFORE the first frame draws so
## the very first on-screen frame is the black veil, never a flash of the scene's shipped map fading
## away behind a translucent veil. A later fade_out() reveals the loaded map; a fade_in() that finds
## the veil already opaque skips its tween.
func show_opaque() -> void:
	_active = true
	visible = true
	if _spinner:
		_spinner.process_mode = Node.PROCESS_MODE_ALWAYS
	_set_alpha(1.0)


## Eases the veil + content alpha toward `target` over `duration` seconds on a wall-clock timer (so
## it advances at the right rate regardless of frame deltas or a paused tree). Yields each frame.
func _tween_alpha(target: float, duration: float) -> void:
	if duration <= 0.0:
		_set_alpha(target)
		return
	var start_alpha: float = _alpha
	var start_ms: int = Time.get_ticks_msec()
	while true:
		var t: float = float(Time.get_ticks_msec() - start_ms) / (duration * 1000.0)
		if t >= 1.0:
			break
		_set_alpha(lerpf(start_alpha, target, t))
		await get_tree().process_frame
	_set_alpha(target)


func _set_alpha(a: float) -> void:
	_alpha = clampf(a, 0.0, 1.0)
	if _veil:
		_veil.color = Color(0.0, 0.0, 0.0, _alpha)
	if _content:
		_content.modulate = Color(1.0, 1.0, 1.0, _alpha)


## A portal-style spinner drawn in code (no texture asset): a dim full ring (the portal rim), a
## bright arc sweeping around it (the spin), a fainter counter-rotating inner swirl (the membrane)
## and a bright bead at the head of the sweep. Tinted to match the 3D Portal's cyan glow.
class _PortalSpinner extends Control:
	var color: Color = Color(0.15, 0.85, 1.0)
	var _angle: float = 0.0
	const SPIN_SPEED: float = 3.0   # radians/sec

	func _process(delta: float) -> void:
		if not is_visible_in_tree():
			return
		_angle = fmod(_angle + SPIN_SPEED * delta, TAU)
		queue_redraw()

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		var r: float = minf(size.x, size.y) * 0.42
		var w: float = maxf(4.0, r * 0.16)
		# Dim full ring — the portal rim.
		draw_arc(c, r, 0.0, TAU, 48, Color(color.r, color.g, color.b, 0.18), w, true)
		# Bright leading arc — the spin.
		var sweep_end: float = _angle + TAU * 0.33
		draw_arc(c, r, _angle, sweep_end, 24, color, w, true)
		# Inner counter-rotating swirl — the membrane.
		var ir: float = r * 0.58
		draw_arc(c, ir, -_angle * 1.3, -_angle * 1.3 + TAU * 0.22, 20,
			Color(color.r, color.g, color.b, 0.55), maxf(3.0, w * 0.6), true)
		# A bright bead at the head of the sweep.
		var head: Vector2 = c + Vector2(cos(sweep_end), sin(sweep_end)) * r
		draw_circle(head, w * 0.55, color)
