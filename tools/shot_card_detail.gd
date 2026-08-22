## shot_card_detail.gd — renders a card's DETAIL VIEW (the real CardDetailCreaturePanel, not just
## its art) and writes a PNG.
##
##     godot tools/shot_card_detail.tscn -- --card=sl_assassin --out=/abs/path/shot.png
##
## NEEDS A DISPLAY. Godot's headless driver has no renderer, so a --headless run yields a blank
## image rather than failing loudly; the guard in _capture catches that.
##
## A SCENE, not a `--script` tool, for the reason documented in tools/tcg_sim/README.md: a --script
## tool compiles BEFORE the autoload list is applied, so naming CardDetailCreaturePanel or
## TCGCardInstance — both of which reach CardDatabase — fails with "Identifier not found".
## A scene loads after the autoloads exist and can name them normally.
##
## Why this exists: a card being RETIRED still has design value, and what is worth preserving is the
## whole face — stats, abilities, guild framing, subclass footer — not the raw art PNG, which is
## already on disk. This renders the card as a player last saw it.
extends Node

## 5:7 portrait, the aspect CardPreviewController holds cards at, at print-ish scale. Large enough
## that ability text survives the concept-art downscale to 768px wide (CLAUDE.md → Concept Art).
const CARD_SIZE: Vector2i = Vector2i(1000, 1400)

## Frames waited before the grab. The panel scales its fonts from its own resolved rect, so a
## same-frame capture catches it mid-layout with every label at the wrong size.
const SETTLE_FRAMES: int = 16

var _card_id: String = ""
var _out_path: String = ""
var _frames: int = 0
var _vp: SubViewport = null

func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--card="):
			_card_id = arg.trim_prefix("--card=")
		elif arg.begins_with("--out="):
			_out_path = arg.trim_prefix("--out=")
	if _card_id.is_empty() or _out_path.is_empty():
		push_error("shot_card_detail: need --card=<id> and --out=<abs path>")
		get_tree().quit(2)
		return
	if DisplayServer.get_name() == "headless":
		push_error("shot_card_detail: headless has no renderer — run WITHOUT --headless.")
		get_tree().quit(3)
		return
	var def: CardDefinition = CardDatabase.get_card(StringName(_card_id))
	if def == null:
		push_error("shot_card_detail: no card '%s'" % _card_id)
		get_tree().quit(5)
		return

	# Rendered into a SubViewport rather than the window. Setting the WINDOW size is subject to the
	# window manager (it may clamp or simply not have applied by the capture frame), which produced
	# a 939x485 landscape grab of a 5:7 portrait card. A SubViewport is exactly the size asked for,
	# whatever the OS does with the window.
	_vp = SubViewport.new()
	_vp.size = CARD_SIZE
	_vp.transparent_bg = false
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_vp)

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.05, 0.07, 1.0)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vp.add_child(bg)

	var panel := CardDetailCreaturePanel.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vp.add_child(panel)
	panel.apply_guild_style(def.faction)
	panel.update_card(TCGCardInstance.create_from_definition(def, true), false, null, true)

func _process(_delta: float) -> void:
	_frames += 1
	if _frames < SETTLE_FRAMES:
		return
	var image: Image = _vp.get_texture().get_image()
	if image == null:
		push_error("shot_card_detail: no viewport image")
		get_tree().quit(6)
		return
	# A uniform image means the renderer drew nothing — the failure mode a headless run has.
	if image.get_pixel(image.get_width() / 2, image.get_height() / 2) == image.get_pixel(1, 1):
		push_warning("shot_card_detail: capture looks blank — is a display attached?")
	var err: int = image.save_png(_out_path)
	if err != OK:
		push_error("shot_card_detail: save failed (%d) -> %s" % [err, _out_path])
		get_tree().quit(7)
		return
	print("shot_card_detail: wrote %s (%dx%d)" % [_out_path, image.get_width(), image.get_height()])
	get_tree().quit(0)
