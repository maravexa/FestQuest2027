extends Node

## UIThemeMgr — the unified, context-aware UI theme provider.
##
## Generalizes the CyberGIRL-only CyberDeckThemeMgr into one manager that holds an
## active UITheme PER CONTEXT (main title, CyberGIRL, each mini-game's menu / play /
## profile bar). Every themeable UI node reads tokens from here and reapplies them on
## the `theme_changed(context_id)` signal — the same _apply_theme() pattern the CyberGIRL
## menu already uses, generalized so the whole game shares one source of truth.
##
## Theme definitions are `.tres` files under res://shared/data/themes/<context_id>/.
## "Save to Core" writes them back into the project (ResourceSaver.save), mirroring the
## Card/Deck editors, so runtime edits can be git-committed. The player's *active
## selection* per context is stored separately in user:// (so it survives in exported
## builds where res:// is read-only).

signal theme_changed(context_id: StringName)

const THEMES_ROOT := "res://shared/data/themes"
const PREFS_PATH := "user://ui_theme_prefs.cfg"
const PREFS_SECTION := "active"

## Every editable context, in the order the editor's dropdown should list them.
const CONTEXTS: Array[StringName] = [
	&"main_title", &"cybergirl",
	&"tcg_menu", &"tcg_play", &"tcg_profile",
	&"td_menu", &"td_play", &"td_profile",
	&"empire_menu", &"empire_play", &"empire_profile",
	&"arena_menu", &"arena_play", &"arena_profile",
	&"brawl_menu", &"brawl_play", &"brawl_profile",
]

## The subset of CONTEXTS the portable Icons TCG standalone exposes in the Theme Editor. The title
## screen, the CyberGIRL, and the sibling mini-games are not in that build, so their contexts would
## be dead entries pointing at previews whose scenes were never exported. Themes for them still
## load and serialize (see get_context_ids) — they are simply not offered for editing.
const TCG_ONLY_CONTEXTS: Array[StringName] = [
	&"tcg_menu", &"tcg_play", &"tcg_profile",
]

## The subsets the Icons Mini build exposes, by branch: no title-screen or CyberGIRL contexts
## (neither screen ships), and the 2D branch drops the 3D mini-games' contexts with the games.
const ICONS_MINI_CONTEXTS: Array[StringName] = [
	&"tcg_menu", &"tcg_play", &"tcg_profile",
	&"td_menu", &"td_play", &"td_profile",
	&"empire_menu", &"empire_play", &"empire_profile",
	&"arena_menu", &"arena_play", &"arena_profile",
	&"brawl_menu", &"brawl_play", &"brawl_profile",
]
const MINI_2D_CONTEXTS: Array[StringName] = [
	&"tcg_menu", &"tcg_play", &"tcg_profile",
	&"td_menu", &"td_play", &"td_profile",
]

## Display names for the editor dropdown.
const CONTEXT_NAMES: Dictionary = {
	&"main_title": "Main Title",
	&"cybergirl": "CyberGIRL",
	&"tcg_menu": "Icons TCG — Menus",
	&"tcg_play": "Icons TCG — Play",
	&"tcg_profile": "Icons TCG — Profile Bar",
	&"td_menu": "Icons TD — Menus",
	&"td_play": "Icons TD — Play",
	&"td_profile": "Icons TD — Profile Bar",
	&"empire_menu": "Empire Icon — Menus",
	&"empire_play": "Empire Icon — Play",
	&"empire_profile": "Empire Icon — Profile Bar",
	&"arena_menu": "Icon Arena — Menus",
	&"arena_play": "Icon Arena — Play",
	&"arena_profile": "Icon Arena — Profile Bar",
	&"brawl_menu": "Icon Brawl — Menus",
	&"brawl_play": "Icon Brawl — Play",
	&"brawl_profile": "Icon Brawl — Profile Bar",
}

## Per-menu-context TITLE WORDS — the heading glyph-tiles each mini-game menu shows, with the
## fill/outline the menu currently hardcodes. Drives two things: make_default_theme seeds an editable
## UITextStyle per word (mirroring the hardcoded look, so nothing changes until edited), and the
## editor reads this to know how many word fields a context has and what to label them. The style is
## keyed &"title_word_<i>" (i = the word's left-to-right index). Keep in sync with the menu
## controllers' _setup styling (tcg/td/empire _main_controller.gd).
const TITLE_WORDS: Dictionary = {
	&"tcg_menu": [
		{"text": "ICONS", "color": Color("#8E44AD"), "outline": Color("#FFD24A")},
		{"text": "&", "color": Color("#C8C8C8"), "outline": Color(1, 1, 1, 1)},
		{"text": "MINIONS", "color": Color("#CD7F32"), "outline": Color("#C0C0C0")},
	],
	&"td_menu": [
		{"text": "ICONS", "color": Color("#8E44AD"), "outline": Color("#FFD24A")},
		{"text": "TD", "color": Color("#3FE0B0"), "outline": Color(1, 1, 1, 1)},
	],
	&"empire_menu": [
		{"text": "EMPIRE", "color": Color("#E0C341"), "outline": Color("#6B5A12")},
		{"text": "ICON", "color": Color("#3FE0B0"), "outline": Color(1, 1, 1, 1)},
	],
	# ICON in the Icons & Minions purple/gold; ARENA in green.
	&"arena_menu": [
		{"text": "ICON", "color": Color("#8E44AD"), "outline": Color("#FFD24A")},
		{"text": "ARENA", "color": Color("#2ECC71"), "outline": Color(1, 1, 1, 1)},
	],
	# ICON in the Icons & Minions purple/gold; BRAWL in orange.
	&"brawl_menu": [
		{"text": "ICON", "color": Color("#8E44AD"), "outline": Color("#FFD24A")},
		{"text": "BRAWL", "color": Color("#E67E22"), "outline": Color(1, 1, 1, 1)},
	],
}

## Default thickness/size shared by every title word (matches the menus' style_heading_word calls).
const TITLE_WORD_OUTLINE_WIDTH: int = 16
const TITLE_WORD_FONT_SIZE: int = 108

## context_id (StringName) -> { theme_id (StringName) -> UITheme }
var _themes: Dictionary = {}
## context_id (StringName) -> UITheme (the currently active theme for that context)
var _active: Dictionary = {}


func _ready() -> void:
	# Before anything draws: extend the default UI font with the symbol faces that carry this
	# project's arrows, ● pips, ★, ✓ and ✕. Open Sans has none of them, and only DESKTOP quietly
	# borrows them from a system font — a browser tab renders hex boxes instead. See UISymbolFont.
	UISymbolFont.install()
	_load_all_themes()
	_load_active_selection()
	# Bridge: drive the legacy CyberGIRL theme manager from the unified "cybergirl" context so
	# every existing CyberGIRL _apply_theme() handler restyles from edits made in the editor.
	theme_changed.connect(_on_theme_changed)
	_sync_cyberdeck()


# ──────────────────────────────────────────────────────────────────────────
# Loading
# ──────────────────────────────────────────────────────────────────────────

func _load_all_themes() -> void:
	var root := DirAccess.open(THEMES_ROOT)
	if root == null:
		# No committed themes yet — every context falls back to a code default.
		return
	root.list_dir_begin()
	var entry := root.get_next()
	while entry != "":
		if root.current_is_dir() and not entry.begins_with("."):
			_load_context_dir(entry)
		entry = root.get_next()
	root.list_dir_end()


func _load_context_dir(context_dir: String) -> void:
	var dir_path := "%s/%s" % [THEMES_ROOT, context_dir]
	# ResourceLibrary rather than a bare .tres filter: in an exported build these ship as
	# `<name>.tres.remap`, which the filter would miss, leaving every context on its coded default.
	for path: String in ResourceLibrary.list_resource_paths(dir_path):
		var theme: UITheme = load(path) as UITheme
		if theme != null:
			register_theme(theme)


## Adds (or replaces) a theme in the registry, keyed by its context_id + theme_id.
func register_theme(theme: UITheme) -> void:
	if theme == null:
		return
	if theme.context_id == &"":
		push_warning("UIThemeMgr: theme '%s' has no context_id; ignoring" % theme.theme_id)
		return
	if not _themes.has(theme.context_id):
		_themes[theme.context_id] = {}
	(_themes[theme.context_id] as Dictionary)[theme.theme_id] = theme


# ──────────────────────────────────────────────────────────────────────────
# Queries (what UI nodes call)
# ──────────────────────────────────────────────────────────────────────────

## The active theme for a context. Always returns a non-null UITheme (a code default
## is synthesized for any context that has no committed .tres).
func get_theme(context_id: StringName) -> UITheme:
	if not _active.has(context_id):
		_active[context_id] = _resolve_default(context_id)
	return _active[context_id]


## All registered themes for a context (for the editor's preset list). Always includes
## at least the resolved default.
func get_all_themes(context_id: StringName) -> Array[UITheme]:
	var result: Array[UITheme] = []
	var bucket: Dictionary = _themes.get(context_id, {})
	for theme: UITheme in bucket.values():
		result.append(theme)
	if result.is_empty():
		result.append(get_theme(context_id))
	return result


## The contexts the Theme Editor offers for editing, in display order. This is the UI-facing
## subset — CONTEXTS itself stays whole in every build so a save written by the full game still
## round-trips through the standalone (and back) without dropping the themes it can't edit.
func get_context_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	if BuildProfile.is_tcg_only():
		out.assign(TCG_ONLY_CONTEXTS)
	elif BuildProfile.is_icons_mini():
		out.assign(MINI_2D_CONTEXTS if BuildProfile.is_mini_2d() else ICONS_MINI_CONTEXTS)
	else:
		out.assign(CONTEXTS)
	return out


func get_context_display_name(context_id: StringName) -> String:
	if CONTEXT_NAMES.has(context_id):
		return CONTEXT_NAMES[context_id]
	return String(context_id).replace("_", " ").capitalize()


## Named color lookup. Accepts both the new UITheme token names and the legacy CyberDeck
## color names (primary/dim/faint/bg_cell/border_normal/disabled) so existing CyberGIRL
## nodes can migrate to UIThemeMgr with no rename churn.
func get_color(context_id: StringName, color_name: StringName) -> Color:
	var t := get_theme(context_id)
	match color_name:
		# New token names
		&"bg_solid":       return t.bg_solid
		&"bg_panel":       return t.bg_panel
		&"bg_cell":        return t.bg_cell
		&"bg_hover":       return t.bg_hover
		&"bg_pressed":     return t.bg_pressed
		&"text_primary":   return t.text_primary
		&"text_dim":       return t.text_dim
		&"text_faint":     return t.text_faint
		&"text_hover":     return t.text_hover
		&"text_disabled":  return t.text_disabled
		&"danger":         return t.danger
		&"danger_dim":     return t.danger_dim
		&"accent":         return t.accent
		&"border_normal":  return t.border_normal
		&"border_faint":   return t.border_faint
		&"border_accent":  return t.border_accent
		# Legacy CyberDeck names
		&"primary":        return t.text_primary
		&"dim":            return t.text_dim
		&"faint":          return t.text_faint
		&"disabled":       return t.text_disabled
		_:
			push_warning("UIThemeMgr: unknown color '%s'" % color_name)
			return Color.MAGENTA


## Font for a role (&"heading", &"body", &"mono"). Null = use the node's scene default.
func get_font(context_id: StringName, role: StringName) -> Font:
	var t := get_theme(context_id)
	match role:
		&"heading": return t.heading_font
		&"body":    return t.body_font
		&"mono":    return t.mono_font
		_:          return null


## Resolved visible text for a themeable widget. Returns the theme's override for `key`
## if one exists, else `default_text` (the code/scene text).
func get_text(context_id: StringName, key: StringName, default_text: String) -> String:
	var t := get_theme(context_id)
	return String(t.text_overrides.get(key, default_text))


## Resolved rich style for a themeable labelled widget (a title word, a SHOP/DECK button). Returns
## the theme's committed UITextStyle for `key` if present, else the context's code default (which
## mirrors the historical hardcoded look). May return null only for a key that isn't defined for the
## context at all — callers for known keys can treat the result as non-null.
func get_text_style(context_id: StringName, key: StringName) -> UITextStyle:
	var t := get_theme(context_id)
	var style: Variant = t.text_styles.get(key, null)
	if style is UITextStyle:
		return style
	var defaults: Dictionary = default_text_styles(context_id)
	return defaults.get(key, null)


## The title-word definitions for a context (Array of { text, color, outline }), empty for contexts
## with no themeable title row. The editor uses this to build one field group per word.
func get_title_word_defs(context_id: StringName) -> Array:
	return TITLE_WORDS.get(context_id, [])


# ──────────────────────────────────────────────────────────────────────────
# Switching / editing
# ──────────────────────────────────────────────────────────────────────────

## Selects a registered theme as active for its context and persists the choice.
func set_active_theme(context_id: StringName, theme_id: StringName) -> void:
	var bucket: Dictionary = _themes.get(context_id, {})
	if not bucket.has(theme_id):
		push_warning("UIThemeMgr: theme '%s' not registered for context '%s'" % [theme_id, context_id])
		return
	_active[context_id] = bucket[theme_id]
	_save_active_selection()
	theme_changed.emit(context_id)


## Makes an in-memory theme instance active WITHOUT persisting — used by the editor for
## live preview while the user is dragging sliders, before they commit with Save to Core.
func preview_theme(theme: UITheme) -> void:
	if theme == null or theme.context_id == &"":
		return
	_active[theme.context_id] = theme
	theme_changed.emit(theme.context_id)


## Reverts a context's active theme back to its committed/default resource and re-emits,
## discarding any uncommitted preview.
func revert_to_committed(context_id: StringName) -> void:
	_active[context_id] = _resolve_default(context_id)
	theme_changed.emit(context_id)


## Writes a theme into the project as res://shared/data/themes/<context>/<id>.tres,
## registers it, makes it active, and emits. Returns an Error code. In exported builds
## res:// is read-only and this returns a non-OK code (callers show a status message).
func save_theme_to_core(theme: UITheme) -> int:
	if theme == null:
		return ERR_INVALID_PARAMETER
	if theme.context_id == &"":
		push_warning("UIThemeMgr: cannot save a theme with no context_id")
		return ERR_INVALID_PARAMETER
	var dir_path := "%s/%s" % [THEMES_ROOT, theme.context_id]
	DirAccess.make_dir_recursive_absolute(dir_path)
	var path := "%s/%s.tres" % [dir_path, theme.theme_id]
	var err := ResourceSaver.save(theme, path)
	if err != OK:
		push_warning("UIThemeMgr: save to core failed (err %d) for %s" % [err, path])
		return err
	register_theme(theme)
	_active[theme.context_id] = theme
	_save_active_selection()
	theme_changed.emit(theme.context_id)
	return OK


# ──────────────────────────────────────────────────────────────────────────
# Defaults / fallbacks
# ──────────────────────────────────────────────────────────────────────────

func _resolve_default(context_id: StringName) -> UITheme:
	var bucket: Dictionary = _themes.get(context_id, {})
	if bucket.has(&"default"):
		return bucket[&"default"]
	if not bucket.is_empty():
		return bucket.values()[0]
	return make_default_theme(context_id)


## Builds a code-only default theme for a context. CyberGIRL uses the synthwave-cyan
## palette; everything else uses the shared MenuStyle dark-panel look. These values
## mirror the historical hardcoded styling so behavior is unchanged before any edit.
func make_default_theme(context_id: StringName) -> UITheme:
	var t: UITheme = _make_cyber_default(context_id) if context_id == &"cybergirl" else _make_menu_default(context_id)
	# Seed the rich per-widget styles (title words for the menus, SHOP/DECK for the profile bars).
	# Empty for contexts that have neither, so the look is unchanged there.
	t.text_styles = default_text_styles(context_id)
	return t


## The code-default UITextStyle bundle for a context: the menu title words (keyed &"title_word_<i>")
## and the profile bar's branded buttons (&"shop_button" / &"deck_button"). Each mirrors the value
## the screen hardcodes today, so committing or reverting to default reproduces the original look.
## Returns {} for contexts with no rich-styled widgets.
func default_text_styles(context_id: StringName) -> Dictionary:
	var out: Dictionary = {}
	# Every context gets a dropdown style so the shared ThemedDropdown component can theme its button
	# face + popup list from the active theme (and fall back to this code default until committed).
	out[&"dropdown"] = _dropdown_default()
	# NOTE: the eight text-role keys (&"text_title", &"text_body", …) are deliberately NOT seeded
	# here. This manager is a generic theme store and must not depend on UITextStandard: an autoload
	# cannot rely on `class_name` globals being registered when it runs, and reaching for one made
	# every `--script` tool spew "Nonexistent function" at boot (the gotcha in
	# tools/tcg_sim/README.md). The role defaults live with the roles instead —
	# UITextStandard.default_role_styles() — and each consumer applies them:
	# UITextStandard.apply() when get_text_style returns null here, and the Theme Editor when it
	# seeds an editable field group. See docs/TEXT_LEGIBILITY_AUDIT.md.
	if TITLE_WORDS.has(context_id):
		var words: Array = TITLE_WORDS[context_id]
		for i: int in words.size():
			var w: Dictionary = words[i]
			var s := UITextStyle.new()
			s.text_color = w["color"]
			s.outline_color = w["outline"]
			s.outline_width = TITLE_WORD_OUTLINE_WIDTH
			s.font_size = TITLE_WORD_FONT_SIZE
			# Box stays transparent → only the outlined glyphs show, matching style_heading_word.
			out[StringName("title_word_%d" % i)] = s
	if String(context_id).ends_with("_profile"):
		# The SHOP button: gold text + border, brighter gold on hover, black fill (ProfileBar consts).
		out[&"shop_button"] = _branded_default(Color("#FFD24A"), Color("#FFD24A"), Color("#FFE89A"))
		# The DECK button: exotic-rarity purple text + border, brighter amethyst on hover.
		out[&"deck_button"] = _branded_default(Color("#631EA3"), Color("#631EA3"), Color("#8E44AD"))
	return out


## The code-default dropdown style (the shared ThemedDropdown look). Mirrors MenuStyle's dark-panel
## tokens — grey cell fill, faint border, gold hover border — so an unthemed dropdown reads unified.
func _dropdown_default() -> UITextStyle:
	var s := UITextStyle.new()
	s.text_color = Color(1.0, 1.0, 1.0, 1.0)
	s.outline_color = Color(0.0, 0.0, 0.0, 0.8)
	s.outline_width = 0
	s.font_size = 0  # 0 = the component's responsive default
	s.fill_color = Color(0.15, 0.15, 0.2, 0.95)          # MenuStyle bg_cell
	s.border_color = Color(0.4, 0.4, 0.5, 0.8)           # border_normal
	s.border_hover_color = Color(1.0, 0.823, 0.29, 1.0)  # accent gold
	s.border_width = 1
	s.corner_radius = 6
	return s


## Builds a branded-button default UITextStyle (black fill, coloured border that lifts on hover, an
## outlined title). Mirrors ProfileBar._shop_button_style + _make_shop_text so the first apply is
## pixel-identical to the hardcoded buttons.
func _branded_default(text_color: Color, border: Color, border_hover: Color) -> UITextStyle:
	var s := UITextStyle.new()
	s.text_color = text_color
	s.outline_color = Color(0, 0, 0, 1)
	s.outline_width = 12
	s.font_size = 48
	s.fill_color = Color.BLACK
	s.border_color = border
	s.border_hover_color = border_hover
	s.border_width = 3
	s.corner_radius = 10
	return s


func _make_menu_default(context_id: StringName) -> UITheme:
	var t := UITheme.new()
	t.theme_id = &"default"
	t.context_id = context_id
	t.display_name = "%s Default" % get_context_display_name(context_id)
	# Mirrors MenuStyle.style_menu_button / popup_panel_stylebox.
	t.bg_solid = Color(0.0, 0.0, 0.0, 1.0)
	t.bg_panel = Color(0.05, 0.05, 0.07, 0.9)
	t.bg_cell = Color(0.15, 0.15, 0.2, 0.9)
	t.bg_hover = Color(0.2, 0.2, 0.28, 0.95)
	t.bg_pressed = Color(0.1, 0.1, 0.15, 1.0)
	t.text_primary = Color(1.0, 1.0, 1.0, 1.0)
	t.text_dim = Color(0.7, 0.7, 0.8, 1.0)
	t.text_faint = Color(0.5, 0.5, 0.6, 1.0)
	t.text_hover = Color(1.0, 0.95, 0.8, 1.0)
	t.text_disabled = Color(0.55, 0.55, 0.6, 1.0)
	t.danger = Color(0.627, 0.173, 0.125, 1.0)      # #A02C20
	t.danger_dim = Color(0.494, 0.118, 0.086, 1.0)  # #7E1E16
	t.accent = Color(1.0, 0.823, 0.29, 1.0)         # COIN_GOLD #FFD24A
	t.border_normal = Color(0.4, 0.4, 0.5, 0.8)
	t.border_faint = Color(0.4, 0.4, 0.5, 0.3)
	t.border_accent = Color(0.8, 0.6, 0.0, 0.85)    # POPUP_BORDER_GOLD
	t.font_weight = 0.0
	t.heading_size = 36
	t.body_size = 18
	t.outline_size = 3
	t.outline_color = Color(0.0, 0.0, 0.0, 0.8)
	t.border_width = 1
	t.corner_radius = 6
	t.content_margin_h = 20
	t.content_margin_v = 8
	t.separation = 8
	return t


func _make_cyber_default(context_id: StringName) -> UITheme:
	var t := UITheme.new()
	t.theme_id = &"default"
	t.context_id = context_id
	t.display_name = "CyberGIRL Synthwave"
	# Mirrors cyber_girl/theme/schemes/synthwave_cyan.tres.
	t.bg_solid = Color(0.0, 0.0, 0.0, 1.0)
	t.bg_panel = Color(0.0, 0.0, 0.0, 1.0)
	t.bg_cell = Color(0.12, 0.12, 0.14, 0.75)
	t.bg_hover = Color(0.18, 0.18, 0.22, 0.85)
	t.bg_pressed = Color(0.1, 0.1, 0.15, 1.0)
	t.text_primary = Color(0.0, 1.0, 1.0, 1.0)
	t.text_dim = Color(0.0, 0.7, 0.7, 1.0)
	t.text_faint = Color(0.0, 0.4, 0.4, 0.6)
	t.text_hover = Color(0.6, 1.0, 1.0, 1.0)
	t.text_disabled = Color(0.3, 0.3, 0.3, 0.4)
	t.danger = Color(1.0, 0.2, 0.7, 1.0)
	t.danger_dim = Color(0.85, 0.15, 0.55, 1.0)
	t.accent = Color(0.0, 1.0, 1.0, 1.0)
	t.border_normal = Color(0.0, 0.4, 0.4, 0.6)
	t.border_faint = Color(0.0, 0.4, 0.4, 0.3)
	t.border_accent = Color(0.0, 1.0, 1.0, 1.0)
	t.font_weight = 0.0
	t.heading_size = 36
	t.body_size = 18
	t.outline_size = 0
	t.outline_color = Color(0.0, 0.0, 0.0, 0.8)
	t.border_width = 1
	t.corner_radius = 6
	t.content_margin_h = 20
	t.content_margin_v = 8
	t.separation = 8
	return t


# ──────────────────────────────────────────────────────────────────────────
# Bridge to the legacy CyberGIRL theme manager (CyberDeckThemeMgr)
# ──────────────────────────────────────────────────────────────────────────

## When the unified "cybergirl" theme changes (edit, preview, save, revert), push it into
## CyberDeckThemeMgr so all the existing CyberGIRL UI nodes — which read CyberDeckThemeMgr
## .get_color()/.get_font() and listen to its theme_changed — restyle live. There is no
## shipped CyberDeck scheme picker (only F9/F10 debug cycling), so the unified theme is the
## de-facto source for CyberGIRL colors; this reuses every CyberGIRL _apply_theme() handler
## instead of re-wiring each screen.
func _on_theme_changed(context_id: StringName) -> void:
	if context_id == &"cybergirl":
		_sync_cyberdeck()


func _sync_cyberdeck() -> void:
	var t := get_theme(&"cybergirl")

	var scheme := CyberDeckColorScheme.new()
	scheme.scheme_id = &"unified"
	scheme.display_name = t.display_name
	scheme.primary = t.text_primary
	scheme.dim = t.text_dim
	scheme.faint = t.text_faint
	scheme.danger = t.danger
	scheme.danger_dim = t.danger_dim
	scheme.bg_solid = t.bg_solid
	scheme.bg_cell = t.bg_cell
	scheme.bg_hover = t.bg_hover
	scheme.border_normal = t.border_normal
	scheme.border_faint = t.border_faint
	scheme.disabled = t.text_disabled
	CyberDeckThemeMgr.active_colors = scheme

	var fonts := CyberDeckFontSet.new()
	fonts.font_id = &"unified"
	fonts.heading_font = t.heading_font
	fonts.body_font = t.body_font
	fonts.mono_font = t.mono_font
	CyberDeckThemeMgr.active_fonts = fonts

	CyberDeckThemeMgr.theme_changed.emit()


# ──────────────────────────────────────────────────────────────────────────
# Persistence of the player's active selection (global, user://)
# ──────────────────────────────────────────────────────────────────────────

func _save_active_selection() -> void:
	var cfg := ConfigFile.new()
	for ctx: StringName in _active:
		# Skip the empty context — a ThemedDropdown with no bound context resolves get_theme(&"") (which
		# caches an &"" entry here); it isn't a real, selectable context, so keep it out of the prefs.
		if ctx == &"":
			continue
		var theme: UITheme = _active[ctx]
		if theme != null:
			cfg.set_value(PREFS_SECTION, String(ctx), String(theme.theme_id))
	cfg.save(PREFS_PATH)


func _load_active_selection() -> void:
	var cfg := ConfigFile.new()
	var loaded := cfg.load(PREFS_PATH) == OK
	for ctx: StringName in CONTEXTS:
		var bucket: Dictionary = _themes.get(ctx, {})
		var chosen: UITheme = null
		if loaded:
			var saved_id := StringName(cfg.get_value(PREFS_SECTION, String(ctx), "default"))
			if bucket.has(saved_id):
				chosen = bucket[saved_id]
		if chosen == null:
			chosen = _resolve_default(ctx)
		_active[ctx] = chosen
