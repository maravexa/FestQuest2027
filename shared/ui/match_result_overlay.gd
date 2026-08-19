## MatchResultOverlay — the shared end-of-match screen for every mini-game.
##
## A dimmed full-screen catcher behind a centred VICTORY / DEFEAT headline, an optional star line
## and subtitle, and one or two buttons. The host parks it over the finished match and reacts to
## `retry_requested` / `continue_requested`; it owns what those mean.
##
## Replaces three hand-rolled end screens that had drifted apart in every respect a player can see:
## the headline was 32 px (Empire Icon), 40 px (Icon Brawl) or 96 px (Icons TD); the win/lose
## colours were two different greens and two different reds; Brawl framed itself with a bespoke
## stylebox instead of MenuStyle's popup frame; and only Icons TD dimmed the match behind it.
## `td_result_overlay.gd` had carried a note proposing exactly this promotion.
##
## Usage:
##     var over := MatchResultOverlay.new()
##     add_child(over)
##     over.setup(won, {"stars_text": TDFormat.stars_text(2)})   # Icons TD: stars + Retry/Continue
##     over.setup(won, {"continue_label": "Return to Menu", "show_retry": false})
##     over.continue_requested.connect(...)
class_name MatchResultOverlay
extends Control

signal retry_requested
signal continue_requested

## One canonical win/lose pair for every mini-game. Both clear the text contrast floor
## (docs/TEXT_LEGIBILITY_AUDIT.md) on the dimmed backdrop this draws them against.
const WIN_COLOR: Color = Color("#5CE65C")
const LOSE_COLOR: Color = Color("#FF6B6B")
const STAR_COLOR: Color = MenuStyle.COIN_GOLD
## Headline size at the 1080p reference. Sized through the DISPLAY role, so it holds its physical
## size on short windows without inflating (see UITextStandard).
const TITLE_BASE_PX: int = 72

var _title_label: Label = null
var _subtitle_label: Label = null
var _stars_label: Label = null
var _retry_btn: Button = null
var _continue_btn: Button = null


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	# Swallow input so a decided match cannot be clicked through.
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS


## Builds the overlay for a finished match. opts (all optional):
##   stars_text: String     — a star line to show on a win (Icons TD passes TDFormat.stars_text).
##                            Kept as a plain String, not a star COUNT, so shared/ does not have to
##                            reach into a mini-game for its formatter.
##   subtitle: String       — a line under the headline.
##   show_retry: bool       — include a Retry button (default true).
##   retry_label: String    — default "RETRY".
##   continue_label: String — default "CONTINUE".
func setup(won: bool, opts: Dictionary = {}) -> void:
	for child: Node in get_children():
		child.queue_free()

	var dim: ColorRect = ColorRect.new()
	dim.color = Color(0, 0, 0, 0.75)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 24)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(box)

	_title_label = Label.new()
	_title_label.text = "VICTORY" if won else "DEFEAT"
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITextStandard.attach(_title_label, UITextStandard.Role.DISPLAY,
		{"base_size": TITLE_BASE_PX, "color": WIN_COLOR if won else LOSE_COLOR})
	box.add_child(_title_label)

	var subtitle: String = str(opts.get("subtitle", ""))
	if subtitle != "":
		_subtitle_label = Label.new()
		_subtitle_label.text = subtitle
		_subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		UITextStandard.attach(_subtitle_label, UITextStandard.Role.SUBTITLE)
		box.add_child(_subtitle_label)

	var stars_text: String = str(opts.get("stars_text", ""))
	if won and stars_text != "":
		_stars_label = Label.new()
		_stars_label.text = stars_text
		_stars_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		UITextStandard.attach(_stars_label, UITextStandard.Role.DISPLAY,
			{"base_size": 64, "color": STAR_COLOR})
		box.add_child(_stars_label)

	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 24)
	box.add_child(row)

	if bool(opts.get("show_retry", true)):
		_retry_btn = Button.new()
		_retry_btn.text = str(opts.get("retry_label", "RETRY"))
		MenuStyle.style_menu_button(_retry_btn, 28, 220, 64)
		_retry_btn.pressed.connect(func() -> void: retry_requested.emit())
		row.add_child(_retry_btn)

	_continue_btn = Button.new()
	_continue_btn.text = str(opts.get("continue_label", "CONTINUE"))
	MenuStyle.style_menu_button(_continue_btn, 28, 220, 64)
	MenuStyle.style_start_button(_continue_btn)
	_continue_btn.pressed.connect(func() -> void: continue_requested.emit())
	row.add_child(_continue_btn)
