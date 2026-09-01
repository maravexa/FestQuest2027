## EIWidgets — Empire Icon's shared UI widget kit: pure, stateless factory + cost-markup helpers used
## by the match HUD, the building/ship action popups (EIBuildingPanel), and the build-button details.
## Extracted from EIMatchController so every EI surface builds its controls the same way (Phase 0 of the
## match-controller split). Everything here is `static` — nothing touches match / world state, so any EI
## screen (or a future modded one) can reuse it without an instance.
class_name EIWidgets
extends RefCounted

## Theme context these widgets take their text roles from, so the Unified Theme Editor's
## "Empire Icon — In-Match" page drives the HUD, the build bar and the action popups.
## See docs/TEXT_LEGIBILITY_AUDIT.md and docs/UNIFIED_THEME_EDITOR.md.
const TEXT_CONTEXT: StringName = &"empire_play"


## A plain body label that ignores the mouse (captions, headers). Sized/coloured by the shared
## text standard (HEADER role: 16px at the 1080p reference, floor-clamped and short-window
## compensated), so every EI surface tracks docs/TEXT_LEGIBILITY_AUDIT.md automatically.
static func make_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(l, UITextStandard.Role.HEADER, {"context": TEXT_CONTEXT})
	return l


static func make_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(150, UITouch.button_height(30))
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	return b


## A regular-sized button that paints a translucent progress bar over itself while a timed task runs
## (research / level-up / production). progress_getter returns 0..1 and should self-guard any captured
## node with is_instance_valid; source (optional) is an extra validity guard polled by the button.
static func make_progress_button(text: String, progress_getter: Callable, source: Object = null) -> EIProgressButton:
	var b := EIProgressButton.new()
	b.text = text
	b.custom_minimum_size = Vector2(150, UITouch.button_height(30))
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	b.progress_source = progress_getter
	b.source_node = source
	return b


## A big square button (icon only) used for the build bar, ship-summon menu, and ability bar. When a
## progress getter is supplied it is an EIProgressButton (a translucent task bar fills across it). The
## getter is the last parameter so an inline lambda closes cleanly (it must self-guard captured nodes).
static func make_square_button(progress_getter: Callable = Callable()) -> Button:
	var b: Button = EIProgressButton.new() if progress_getter.is_valid() else Button.new()
	b.custom_minimum_size = Vector2(76, 76)
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	b.expand_icon = true
	if progress_getter.is_valid():
		(b as EIProgressButton).progress_source = progress_getter
	return b


## A small centered caption (building/ship name) under a square button. CAPTION role: the old
## fixed 11px was the flagged mid-match small-text factory for the whole build bar.
static func make_small_center_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	UITextStandard.attach(l, UITextStandard.Role.CAPTION,
		{"color": Color(0.9, 0.9, 0.94), "context": TEXT_CONTEXT})
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.custom_minimum_size = Vector2(78, 0)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Small cost caption shown under a button ("60 Food, 20 Metal"). A RichTextLabel so each resource
## component can be tinted independently — green when affordable, red when not (see set_cost_label).
static func make_cost_label() -> RichTextLabel:
	var l := RichTextLabel.new()
	l.bbcode_enabled = true
	l.fit_content = true
	l.scroll_active = false
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(l, UITextStandard.Role.CAPTION,
		{"keep_color": true, "outlined": true, "context": TEXT_CONTEXT})
	return l


## Per-resource cost markup: each "N Name" component is green when the economy can afford that resource,
## red when not. Empty cost → "Free". Stable FOOD→WOOD→STONE→METAL order.
static func cost_markup(cost: Dictionary, eco: EIEconomy) -> String:
	if cost == null or cost.is_empty():
		return "Free"
	var parts: PackedStringArray = PackedStringArray()
	for res: int in EILibrary.ALL_RESOURCES:
		if cost.has(res):
			var have: int = eco.get_amount(res) if eco != null else 0
			var col: String = "6BE06B" if have >= int(cost[res]) else "FF6257"  # green / red
			parts.append("[color=#%s]%d %s[/color]" % [col, int(cost[res]), EILibrary.RESOURCE_NAMES.get(res, "?")])
	return ", ".join(parts)


## Fill a cost RichTextLabel with centered, per-resource-colored markup for `cost` against `eco`.
static func set_cost_label(label: RichTextLabel, cost: Dictionary, eco: EIEconomy) -> void:
	if label == null or not is_instance_valid(label):
		return
	label.text = "[center]%s[/center]" % cost_markup(cost, eco)


## Per-resource cost markup with each resource on its OWN line, right-aligned — for the cost that floats
## at the TOP-RIGHT of a build button. Same green/red affordability coloring as cost_markup.
static func cost_markup_lines(cost: Dictionary, eco: EIEconomy) -> String:
	if cost == null or cost.is_empty():
		return "[right]Free[/right]"
	var parts: PackedStringArray = PackedStringArray()
	for res: int in EILibrary.ALL_RESOURCES:
		if cost.has(res):
			var have: int = eco.get_amount(res) if eco != null else 0
			var col: String = "6BE06B" if have >= int(cost[res]) else "FF6257"  # green / red
			parts.append("[right][color=#%s]%d %s[/color][/right]" % [col, int(cost[res]), EILibrary.RESOURCE_NAMES.get(res, "?")])
	return "\n".join(parts)


## Fill a top-right build-button cost label with per-line, right-aligned, per-resource-colored markup.
static func set_cost_label_lines(label: RichTextLabel, cost: Dictionary, eco: EIEconomy) -> void:
	if label == null or not is_instance_valid(label):
		return
	label.text = cost_markup_lines(cost, eco)


## A fixed-size square portrait (popup / detail headers). Falls back to a `fallback_color` swatch when
## `tex` is null. Shrink-anchored so it stays a square in a header row. Shared by the action popups
## (EIBuildingPanel) and the build-button details popup (EIMatchController).
static func portrait_rect(tex: Texture2D, px: float, fallback_color: Color) -> Control:
	if tex != null:
		var tr := TextureRect.new()
		tr.texture = tex
		tr.custom_minimum_size = Vector2(px, px)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		tr.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return tr
	var cr := ColorRect.new()
	cr.color = fallback_color
	cr.custom_minimum_size = Vector2(px, px)
	cr.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	cr.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return cr
