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
var _activity: Label
var _count: Label
var _progress: ProgressBar
var _column: VBoxContainer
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
	screen.show_opaque("Preparing the game")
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
	var paths: Array[String] = []
	if request_shell:
		paths.append(scene_path)
	if request_avatar:
		paths.append(glb_path)
	if request_rochester:
		paths.append(MapRouter.ROCHESTER_SCENE)
	var assets := await _collect_boot_assets(tree,paths)
	var scene := assets.get(scene_path) as PackedScene
	# Hold dependencies through attachment so consumers reuse the native resource cache.
	var avatar_resource := assets.get(glb_path) as Resource
	_boot_prefetched_scene = assets.get(MapRouter.ROCHESTER_SCENE) as PackedScene
	assets.clear()
	_boot_stage = "instantiate_shell"
	report_activity("Opening the game world")
	await tree.process_frame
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
	report_activity("Returning to the menu")
	OverworldBootParams.clear()
	if is_instance_valid(outgoing):
		outgoing.show()
	await fade_out()
	queue_free()


## Count successful dependency requests, never time or guessed overall progress.
## Poll all paths so a faster dependency counts while the first path is still busy.
func _collect_boot_assets(tree: SceneTree, paths: Array[String]) -> Dictionary:
	var assets: Dictionary = {}
	var pending: Array[String] = paths.duplicate()
	var failed := false
	while not pending.is_empty():
		for i in range(pending.size() - 1, -1, -1):
			var path: String = pending[i]
			if not ThreadedLoads.is_ready(path):
				continue
			var resource := ThreadedLoads.take_result(path)
			if resource == null:
				failed = true
			else:
				assets[path] = resource
			pending.remove_at(i)
		if failed:
			report_activity("Preparing available game assets")
		else:
			report_activity("Loading game assets", assets.size(), paths.size(), "assets ready")
		await tree.process_frame
	return assets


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

	_column = VBoxContainer.new()
	_column.name = "LoadingStack"
	_column.alignment = BoxContainer.ALIGNMENT_CENTER
	_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_theme_constant_override("separation", 16)
	_content.add_child(_column)
	get_viewport().size_changed.connect(_fit_column)
	_fit_column()

	_spinner = _PortalSpinner.new()
	_spinner.custom_minimum_size = Vector2(130, 130)
	_spinner.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	# Idle until a transition shows the veil.
	_spinner.process_mode = Node.PROCESS_MODE_DISABLED
	(_spinner as _PortalSpinner).color = PORTAL_COLOR
	_column.add_child(_spinner)

	var title := Label.new()
	title.name = "Heading"
	title.text = "LOADING"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_column.add_child(title)
	UITextStandard.attach(title, UITextStandard.Role.DISPLAY, {"base_size": 40, "color": PORTAL_COLOR})

	# Reserve fixed space so the spinner doesn't bounce as counting starts or ends.
	_activity = _add_status_label("Activity", UITextStandard.Role.SUBTITLE)
	_activity.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_activity.max_lines_visible = 2
	_activity.custom_minimum_size.y = 64.0

	_progress = ProgressBar.new()
	_progress.name = "MeasuredProgress"
	_progress.custom_minimum_size.y = 5.0
	_progress.max_value = 1.0
	_progress.step = 1.0
	_progress.show_percentage = false
	_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_progress.add_theme_stylebox_override("background", _bar_style(PORTAL_COLOR.darkened(0.74)))
	_progress.add_theme_stylebox_override("fill", _bar_style(PORTAL_COLOR))
	_column.add_child(_progress)

	_count = _add_status_label("WorkCount", UITextStandard.Role.BODY)
	_count.custom_minimum_size.y = 30.0
	report_activity("Preparing the game")


func _fit_column() -> void:
	_column.custom_minimum_size.x = clampf(get_viewport().get_visible_rect().size.x - 48.0, 132.0, 420.0)


func _add_status_label(node_name: String, role: UITextStandard.Role) -> Label:
	var label := Label.new()
	label.name = node_name
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_column.add_child(label)
	UITextStandard.attach(label, role)
	return label


func _bar_style(tint: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = tint
	box.set_corner_radius_all(2)
	return box


## Determinate bars are scoped and labeled with the underlying measured unit.
func report_activity(activity: String, completed: int = -1, total: int = -1, units: String = "") -> void:
	if _activity.text != activity:
		_activity.text = activity
	var measured := total > 0 and completed >= 0 and completed <= total and not units.is_empty()
	_progress.modulate.a = 1.0 if measured else 0.0
	if measured:
		_progress.max_value = total
		_progress.value = completed
	var count := "%d / %d %s" % [completed, total, units] if measured else ""
	if _count.text != count:
		_count.text = count


## Fades the veil to opaque black. Call BEFORE the heavy synchronous load so the spike is hidden.
## Yields several frames (the spinner animates) and returns once fully black.
func fade_in(activity: String = "Preparing the destination") -> void:
	report_activity(activity)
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
func show_opaque(activity: String = "") -> void:
	if not activity.is_empty():
		report_activity(activity)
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
