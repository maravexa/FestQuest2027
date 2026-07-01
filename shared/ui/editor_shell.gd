class_name EditorShell
extends Control

## Reusable full-screen editor scaffold: a dimmed backdrop, an inset gold-framed
## panel, and a vertical column of [top bar] / separator / [scrollable body] /
## separator / [bottom action bar]. This is the shape hand-rolled by the in-game
## editors (theme_editor, cutscene_editor, …); this base class hosts it once so
## future editors don't re-copy the frame/backdrop boilerplate.
##
## STATUS: scaffold only. No existing editor inherits it yet — migrating a live
## editor onto this base is a larger, higher-risk change (they build their bodies
## in bespoke ways, some with side preview panels). This class exists so new
## editors can adopt it immediately and old ones can migrate later.
##
## ── How to adopt ──────────────────────────────────────────────────────────────
##   extends EditorShell
##
##   func _ready() -> void:
##       build_shell()          # builds backdrop + frame + top/body/bottom
##
##   func _build_top_bar_content(bar: HBoxContainer) -> void:
##       # add your title, spacer, context dropdown, Close button, …
##
##   func _build_body_content(parent: VBoxContainer) -> void:
##       # `parent` is the scrollable body column — add your field list, etc.
##
##   func _build_bottom_bar_content(bar: HBoxContainer) -> void:
##       # add your Save / Reset / Revert buttons, status label, …
##
## Override any of the three hooks you need; leaving one un-overridden yields an
## empty (but present) bar. Widgets should be styled with the shared MenuStyle /
## FormBuilder helpers so the result matches the existing editors.

## The scrollable body column that hosts editor content, populated by
## [method _build_body_content]. Available after [method build_shell].
var body_column: VBoxContainer


## Builds the full editor chrome and invokes the three content hooks. Call this
## once from the subclass's `_ready()`.
func build_shell() -> void:
	# Dimmed backdrop that swallows clicks behind the editor.
	var backdrop := ColorRect.new()
	backdrop.color = Color(0, 0, 0, 0.6)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	# Inset framed panel.
	var frame := PanelContainer.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.offset_left = 40
	frame.offset_top = 40
	frame.offset_right = -40
	frame.offset_bottom = -40
	var frame_style := StyleBoxFlat.new()
	frame_style.bg_color = Color(0.06, 0.06, 0.08, 0.98)
	frame_style.border_color = Color(0.8, 0.6, 0.0, 0.85)
	frame_style.set_border_width_all(2)
	frame_style.set_corner_radius_all(10)
	frame_style.content_margin_left = 18
	frame_style.content_margin_right = 18
	frame_style.content_margin_top = 14
	frame_style.content_margin_bottom = 14
	frame.add_theme_stylebox_override("panel", frame_style)
	add_child(frame)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	frame.add_child(col)

	var top_bar := HBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 12)
	col.add_child(top_bar)
	_build_top_bar_content(top_bar)

	col.add_child(HSeparator.new())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(scroll)
	body_column = VBoxContainer.new()
	body_column.add_theme_constant_override("separation", 6)
	body_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body_column)
	_build_body_content(body_column)

	col.add_child(HSeparator.new())

	var bottom_bar := HBoxContainer.new()
	bottom_bar.add_theme_constant_override("separation", 12)
	col.add_child(bottom_bar)
	_build_bottom_bar_content(bottom_bar)


# ── Virtual hooks — override in subclasses ────────────────────────────────────

## Populate the top bar (title, context dropdown, Close button, …).
func _build_top_bar_content(_bar: HBoxContainer) -> void:
	pass


## Populate the scrollable body column with editor content.
func _build_body_content(_parent: VBoxContainer) -> void:
	pass


## Populate the bottom action bar (Save / Reset / Revert / status, …).
func _build_bottom_bar_content(_bar: HBoxContainer) -> void:
	pass
