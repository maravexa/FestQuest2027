extends Control
## A scene-owned loading veil with cancellation and readiness milestones.
signal canceled
func _init() -> void:
	set_meta("blocks_gameplay_input", true)

var _touches:Dictionary={}
var _last_input:=0
var _finishing:=false
var _owner_ref:WeakRef
var _started:int
var _close:Button
var _spinner_angle:=0.0

static func begin(owner:Control, cancel:Callable=Callable())->Control:
	var gate=load("res://shared/ui/menu_readiness.gd").new()
	gate._owner_ref=weakref(owner);gate._started=Time.get_ticks_usec()
	owner.set_meta("menu_ready",false);owner.set_meta("menu_started_us",gate._started)
	FrameWorkBudget.begin_menu(owner)
	owner.add_child(gate)
	if cancel.is_valid():gate.canceled.connect(cancel)
	return gate

func _ready()->void:
	preload("res://shared/ui/overlay_host.gd").own(self)
	set_meta("blocks_gameplay_input",true)
	process_mode=Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);z_index=4095
	mouse_filter=Control.MOUSE_FILTER_STOP
	_close=Button.new();_close.text="×";_close.tooltip_text="Cancel loading"
	var edge:=UITouch.min_target(56)
	_close.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT);_close.position=Vector2(-edge-16,16);_close.size=Vector2(edge,edge)
	MenuStyle.style_exit_button(_close);_close.pressed.connect(_cancel);add_child(_close)
	ProfileMgr.profile_switched.connect(_profile_changed)
	ProfileMgr.profile_created.connect(func(_username:String)->void:_cancel())
	ProfileMgr.profile_deleted.connect(_cancel)
	var label:=Label.new();label.text="LOADING…";label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	label.set_anchors_and_offsets_preset(Control.PRESET_CENTER);label.offset_left=-180;label.offset_right=180;label.offset_top=44;label.offset_bottom=96
	label.mouse_filter=Control.MOUSE_FILTER_IGNORE;UITextStandard.attach(label,UITextStandard.Role.BODY);add_child(label)
	_feedback.call_deferred()

func _process(delta:float)->void:
	_spinner_angle=fmod(_spinner_angle+delta*4.5,TAU)
	queue_redraw()

func _draw()->void:
	draw_rect(Rect2(Vector2.ZERO,size),Color(0.02,0.03,0.05,0.78))
	var center:=size*0.5
	draw_arc(center,26,_spinner_angle,_spinner_angle+TAU*0.72,32,Color("e8c45d"),5,true)

func _feedback()->void:
	await painted()
	var owner:Control=_owner_ref.get_ref()
	if owner!=null:owner.set_meta("menu_feedback_us",Time.get_ticks_usec())

func painted()->void:
	if not is_inside_tree():return
	if DisplayServer.get_name()=="headless":await get_tree().process_frame
	else:await RenderingServer.frame_post_draw

func finish()->void:
	if _finishing:return
	_finishing=true
	# Construction has completed; wait for its next draw, not an extra empty process frame.
	if DisplayServer.get_name()=="headless":await get_tree().process_frame
	else:await RenderingServer.frame_post_draw
	while is_inside_tree() and not is_queued_for_deletion():
		var owner:Control=_owner_ref.get_ref()
		if owner==null:return
		var bindings_ready := _visible_content_ready(owner)
		if bindings_ready and not owner.has_meta("menu_bindings_us"):
			owner.set_meta("menu_bindings_us", Time.get_ticks_usec())
		var art_ready: bool = bindings_ready and _visible_art_ready(owner) and preload("res://shared/ui/artwork_service.gd").shared().visible_work_complete(owner)
		if art_ready and not owner.has_meta("menu_visible_art_us"):
			owner.set_meta("menu_visible_art_us", Time.get_ticks_usec())
		if art_ready and _touches.is_empty() and not Input.is_anything_pressed() and Time.get_ticks_msec()-_last_input>=50:
			if owner!=null:
				owner.set_meta("menu_ready",true);owner.set_meta("menu_interactive_us",Time.get_ticks_usec())
				FrameWorkBudget.end_menu(owner)
			if DisplayServer.get_name() != "headless":
				var owner_ref: WeakRef = _owner_ref
				RenderingServer.frame_post_draw.connect(func() -> void:
					var live_owner: Control = owner_ref.get_ref()
					if live_owner != null: live_owner.set_meta("menu_presented_us", Time.get_ticks_usec()), CONNECT_ONE_SHOT)
			queue_free();return
		await get_tree().process_frame

func _cancel()->void:
	var owner:Control=_owner_ref.get_ref()
	if owner==null or owner.is_queued_for_deletion():return
	owner.set_meta("menu_canceled",true)
	FrameWorkBudget.end_menu(owner)
	canceled.emit()
	if is_instance_valid(owner):owner.queue_free()

func _input(event:InputEvent)->void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled();_cancel();return
	if (event is InputEventMouseButton or event is InputEventScreenTouch) and _close.get_global_rect().has_point(event.position):return
	if event is InputEventScreenTouch:
		if event.pressed and not event.canceled:_touches[event.index]=true
		else:_touches.erase(event.index)
	if event is InputEventMouseButton or event is InputEventScreenTouch or event is InputEventKey or event is InputEventJoypadButton:
		_last_input=Time.get_ticks_msec();get_viewport().set_input_as_handled()

func _notification(what:int)->void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT,NOTIFICATION_APPLICATION_PAUSED]:_touches.clear()

func _profile_changed(_id:String,_username:String)->void:
	# A staged destination cannot continue with models from a different owner.
	_cancel()

func _visible_content_ready(node: Node) -> bool:
	if node is Control and not node.is_visible_in_tree(): return true
	if node.has_method("menu_content_ready") and not node.menu_content_ready(): return false
	for child in node.get_children():
		if not _visible_content_ready(child): return false
	return true

func _visible_art_ready(node: Node) -> bool:
	if node is Control and not node.is_visible_in_tree(): return true
	if node.has_method("menu_visible_art_ready") and not node.menu_visible_art_ready(): return false
	for child in node.get_children():
		if not _visible_art_ready(child): return false
	return true
