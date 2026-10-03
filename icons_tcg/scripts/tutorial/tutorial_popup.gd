## TutorialPopup — the full-screen explainer shown by TutorialDirector when a tutorial hint
## fires: a dimmed full-rect catcher (the match behind it is frozen — the director holds the
## AI's action gate while one of these is up) under a centred framed panel carrying the hint's
## title, its rules text, and the looping TutorialDemoBoard demonstration.
##
## Built to the same modal grammar as the battle's other popups (BattleInfoPopups /
## GraveyardMenusController): full-rect click catcher, centred MenuStyle panel, dismissed by its
## CONTINUE button, a click on the backdrop, or Escape (routed in by CardBattleController).
##
## Text treatment: body copy runs through CardTextMarkup.colorize at render time, so element
## words (FIRE, Poison, Sanguine, …) and stat tokens (+1 DMG, -1 SPD, 3 HP) are painted in the
## game's own palette; the {MELEE} / {RANGED} / {SPELL} tokens expand to the matching
## attack-type icon + word. Fonts are sized through UITouch.font_px with generous bases so the
## copy stays readable on a phone-sized screen.
class_name TutorialPopup
extends Control

signal dismissed

## Above the hand panel (10), the attack arrows (5), the combat text (6) and the hover preview
## (100); below the post-game screen (200), which must still bury an open hint if the match
## somehow concludes behind it.
const POPUP_Z_INDEX: int = 150

## Panel width: nearly the whole window, on a phone and on a desktop alike. The cap used to be
## 1040px "so desktop text lines stay readable", which in practice folded almost every authored
## sentence onto a second line half-way through a clause — a hint reads far worse broken mid-phrase
## than it does long. The authored copy is one idea per line; the panel is sized to let it stay that
## way. The cap is only a backstop for an ultra-wide monitor.
const PANEL_WIDTH_RATIO: float = 0.94
const PANEL_MAX_WIDTH: float = 1760.0

const TITLE_FONT: int = 40
const BODY_FONT: int = 25
const BUTTON_FONT: int = 26
## Body-inline attack-type icon side, and the word colour that follows each icon.
const DMG_ICON_PX: int = 30

var _hint: Dictionary = {}
var _panel: PanelContainer = null
var _demo: TutorialDemoBoard = null
var _scroll: ScrollContainer = null
var _dismissed: bool = false

func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	z_index = POPUP_Z_INDEX
	# Keep explaining even if a parent layer pauses the tree (CyberGIRL discipline).
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE

## Builds and shows the popup for one TutorialLevels hint dictionary.
func setup(hint: Dictionary) -> void:
	_hint = hint
	_build_ui()

func _build_ui() -> void:
	# Dimmed backdrop. Clicking it dismisses — the hint is read-only, so any tap moves on.
	var catcher: ColorRect = ColorRect.new()
	catcher.color = Color(0, 0, 0, 0.8)
	catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	catcher.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			dismiss())
	add_child(catcher)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	MenuStyle.apply_popup_panel(_panel)
	center.add_child(_panel)

	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 26)
	margin.add_theme_constant_override("margin_right", 26)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_bottom", 18)
	_panel.add_child(margin)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	margin.add_child(column)

	var title: Label = Label.new()
	title.text = str(_hint.get("title", ""))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITextStandard.attach(title, UITextStandard.Role.TITLE,
		{"base_size": UITouch.font_px(TITLE_FONT), "color": MenuStyle.POPUP_BORDER_GOLD})
	column.add_child(title)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_scroll)
	var reader := VBoxContainer.new()
	reader.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reader.add_theme_constant_override("separation", 14)
	_scroll.add_child(reader)

	var body: RichTextLabel = RichTextLabel.new()
	body.bbcode_enabled = true
	body.fit_content = true
	body.scroll_active = false
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_font_size_override("normal_font_size", UITouch.font_px(BODY_FONT))
	body.add_theme_font_size_override("bold_font_size", UITouch.font_px(BODY_FONT))
	body.text = render_body(str(_hint.get("body", "")))
	reader.add_child(body)

	# The looping mechanic demonstration, when this hint carries one. Parented BEFORE setup so
	# its CardSlots are in the tree (and so built) when the scenario populates them.
	var demo_config: Dictionary = TutorialLevels.demo_for_hint(_hint)
	if not demo_config.is_empty():
		_demo = TutorialDemoBoard.new()
		_demo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		reader.add_child(_demo)
		_demo.setup(demo_config)

	var button: Button = Button.new()
	button.text = "CONTINUE"
	MenuStyle.style_menu_button(button, UITouch.font_px(BUTTON_FONT), 260, 60)
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	button.pressed.connect(dismiss)
	column.add_child(button)
	button.grab_focus.call_deferred()

	# Width: track the viewport rather than the content, so long copy wraps instead of
	# stretching the panel off a narrow screen.
	_fit_panel_width()
	get_viewport().size_changed.connect(_fit_panel_width)

func _fit_panel_width() -> void:
	if _panel == null:
		return
	var vw: float = get_viewport_rect().size.x
	_panel.custom_minimum_size.x = minf(vw * PANEL_WIDTH_RATIO, PANEL_MAX_WIDTH)
	_panel.custom_minimum_size.y = get_viewport_rect().size.y * 0.92

## Body text → BBCode: expand the damage-type tokens into icon + coloured word, then hand the
## whole string to CardTextMarkup for the element / stat-token colouring pass. Order matters —
## the icon tags must go in before colorize so its element pass never sees the placeholder
## words, and colorize leaves existing tags alone.
##
## STATIC and public: HelpMenu renders the same authored hint bodies into its own reader, and a
## second copy of this pass would drift the moment a token is added.
static func render_body(text: String) -> String:
	var out: String = text
	out = out.replace("{MELEE}", _damage_type_token(Constants.AttackType.MELEE, "Melee"))
	out = out.replace("{RANGED}", _damage_type_token(Constants.AttackType.RANGED, "Ranged"))
	out = out.replace("{SPELL}", _damage_type_token(Constants.AttackType.SPELL, "Spell"))
	return CardTextMarkup.colorize(out)

## One inline damage-type token: the attack-type glyph the cards themselves wear, at text size.
## The glyphs are dark ink authored for the card's light badge (see the Card Editor's
## _make_badge_thumbnail), so each rides a light [bgcolor] chip here — bare on this dark panel
## they would vanish. The word itself is authored beside the token in the hint copy, so this
## emits the icon alone; a missing asset falls back to the bare word.
static func _damage_type_token(attack_type: int, word: String) -> String:
	var path: String = str(Constants.ATTACK_TYPE_ICON.get(attack_type, ""))
	if path.is_empty() or not ResourceLoader.exists(path):
		return word.to_upper()
	return "[bgcolor=#D8D8D8][img=%dx%d]%s[/img][/bgcolor]" % [DMG_ICON_PX, DMG_ICON_PX, path]

func dismiss() -> void:
	if _dismissed:
		return
	_dismissed = true
	dismissed.emit()
	queue_free()
