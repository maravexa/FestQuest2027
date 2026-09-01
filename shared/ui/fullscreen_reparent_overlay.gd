## FullscreenReparentOverlay — a dim-backed fullscreen panel that hosts ANY existing Control by
## reparenting it in (and back out), so the control keeps all its wiring while enlarged.
##
## The card editor uses it to blow up its 2D crop-framing box / 3D turntable box to near-full-screen
## for detailed work, then drop them back into their column with every signal / viewport intact. The
## host calls enlarge(node) / restore(); the built-in Exit button (and the host's own ESC handling)
## drive close_requested. Any suppression / chrome the host needs around open/close stays in the host.
class_name FullscreenReparentOverlay
extends Control

## Emitted when the built-in Exit button is pressed. The host decides what closing means (it usually
## calls restore() plus its own cleanup).
signal close_requested

var _host: VBoxContainer = null      # where the enlarged node is reparented
var _node: Control = null            # the node currently enlarged, or null
var _home_parent: Node = null        # its home parent, to restore on exit
var _home_index: int = -1
var _home_hflags: int = 0
var _home_vflags: int = 0


func _ready() -> void:
	# set_anchors_AND_OFFSETS_preset, never set_anchors_preset: in Godot 4 the latter defaults to
	# `keep_offsets = true`, so calling it from _ready() — by which point the node is already in the
	# tree — PINS the offsets to whatever preserves the node's current rect. That rect is 0x0 (it has
	# never been laid out), so full-rect anchors were paired with offsets of -viewport_width /
	# -viewport_height and the overlay stayed 0x0 forever, collapsing the "enlarged" panel to its
	# minimum size in the top-left corner — on top of the host's profile bar. Guarded by
	# tools/probe_editor_fullscreen.tscn.
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build()


func _build() -> void:
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.0, 0.0, 0.0, 0.72)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for m: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(m, 24)
	add_child(margin)

	var panel := PanelContainer.new()
	MenuStyle.apply_popup_panel(panel)
	margin.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var header := HBoxContainer.new()
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	var exit_btn := Button.new()
	exit_btn.text = "Exit Fullscreen"
	MenuStyle.style_menu_button(exit_btn, 15, 0, 36)
	exit_btn.pressed.connect(func() -> void: close_requested.emit())
	header.add_child(exit_btn)
	vbox.add_child(header)

	_host = VBoxContainer.new()
	_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_host)


## True while a node is currently enlarged into the overlay.
func is_enlarged() -> bool:
	return _node != null


## Reparents `node` into the overlay (recording its home slot + size flags) and shows the overlay.
## No-op if something is already enlarged or the overlay isn't built yet.
func enlarge(node: Control) -> void:
	if _node != null or node == null or _host == null:
		return
	_node = node
	_home_parent = node.get_parent()
	_home_index = node.get_index()
	_home_hflags = node.size_flags_horizontal
	_home_vflags = node.size_flags_vertical
	# keep_global_transform = false: the destination container owns the node's layout.
	node.reparent(_host, false)
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	node.size_flags_vertical = Control.SIZE_EXPAND_FILL
	visible = true


## Returns the enlarged node to its home slot / size flags and hides the overlay. No-op if idle.
func restore() -> void:
	if _node == null:
		return
	var node: Control = _node
	_node = null
	if _home_parent != null and is_instance_valid(_home_parent):
		node.reparent(_home_parent, false)
		var parent: Node = _home_parent
		parent.move_child(node, clampi(_home_index, 0, parent.get_child_count() - 1))
		node.size_flags_horizontal = _home_hflags
		node.size_flags_vertical = _home_vflags
	visible = false
