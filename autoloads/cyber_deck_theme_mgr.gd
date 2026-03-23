extends Node

## Manages the active CyberGIRL visual theme.
## Stores preference globally (not per save slot).
## Emits theme_changed when the active theme updates — all CyberGIRL UI
## nodes should connect to this and call their _apply_theme() method.

signal theme_changed

## The currently active color scheme
var active_colors: CyberDeckColorScheme
## The currently active font set
var active_fonts: CyberDeckFontSet
## The currently active screen effect ID
var active_screen_effect: StringName = &"clean_digital"

## Registry of all available (loaded) schemes and fonts
var _color_schemes: Dictionary = {}  # StringName -> CyberDeckColorScheme
var _font_sets: Dictionary = {}      # StringName -> CyberDeckFontSet
var _screen_effects: Array[StringName] = [&"clean_digital", &"crt_scanline", &"e_ink"]

## Unlock state — which IDs the player has acquired
var _unlocked_colors: Array[StringName] = [&"synthwave_cyan"]
var _unlocked_fonts: Array[StringName] = [&"default_mono"]
var _unlocked_screens: Array[StringName] = [&"clean_digital"]

## Persistent config file path
const CONFIG_PATH := "user://cyberdeck_prefs.cfg"
const CONFIG_SECTION := "theme"


func _ready() -> void:
	_load_built_in_schemes()
	_load_built_in_fonts()
	_load_preferences()
	_apply_active_theme()


# ── Registry ──

func _load_built_in_schemes() -> void:
	## Load all .tres color scheme resources from the schemes directory.
	var dir := DirAccess.open("res://cyber_girl/theme/schemes")
	if not dir:
		push_warning("CyberDeckThemeMgr: Could not open schemes directory")
		return
	dir.list_dir_begin()
	var filename := dir.get_next()
	while filename != "":
		if filename.ends_with(".tres"):
			var path := "res://cyber_girl/theme/schemes/%s" % filename
			var scheme: CyberDeckColorScheme = load(path)
			if scheme:
				_color_schemes[scheme.scheme_id] = scheme
		filename = dir.get_next()
	dir.list_dir_end()

	if not _color_schemes.has(&"synthwave_cyan"):
		push_error("CyberDeckThemeMgr: Default scheme 'synthwave_cyan' not found!")


func _load_built_in_fonts() -> void:
	## Load all .tres font set resources from the fonts directory.
	## For now, create a default in code — no font files are bundled yet.
	var default_fonts := CyberDeckFontSet.new()
	default_fonts.font_id = &"default_mono"
	default_fonts.display_name = "System Mono"
	# Leave font references null — nodes fall back to their scene-defined fonts.
	_font_sets[&"default_mono"] = default_fonts

	# Also scan the fonts directory for any .tres font sets that may be added later.
	var dir := DirAccess.open("res://cyber_girl/theme/fonts")
	if not dir:
		return
	dir.list_dir_begin()
	var filename := dir.get_next()
	while filename != "":
		if filename.ends_with(".tres"):
			var path := "res://cyber_girl/theme/fonts/%s" % filename
			var font_set: CyberDeckFontSet = load(path)
			if font_set:
				_font_sets[font_set.font_id] = font_set
		filename = dir.get_next()
	dir.list_dir_end()


# ── Getters (what UI nodes call) ──

func get_color(color_name: StringName) -> Color:
	## Get a named color from the active scheme.
	if not active_colors:
		# Hardcoded synthwave_cyan fallback — prevents white-on-white when schemes fail to load.
		match color_name:
			&"primary":       return Color(0.0, 1.0, 1.0, 1.0)
			&"dim":           return Color(0.0, 0.7, 0.7, 1.0)
			&"faint":         return Color(0.0, 0.4, 0.4, 0.6)
			&"danger":        return Color(1.0, 0.2, 0.7, 1.0)
			&"danger_dim":    return Color(0.85, 0.15, 0.55, 1.0)
			&"bg_solid":      return Color(0.0, 0.0, 0.0, 1.0)
			&"bg_cell":       return Color(0.12, 0.12, 0.14, 0.75)
			&"bg_hover":      return Color(0.18, 0.18, 0.22, 0.85)
			&"border_normal": return Color(0.0, 0.4, 0.4, 0.6)
			&"border_faint":  return Color(0.0, 0.4, 0.4, 0.3)
			&"disabled":      return Color(0.3, 0.3, 0.3, 0.4)
			_:                return Color.MAGENTA
	match color_name:
		&"primary":       return active_colors.primary
		&"dim":           return active_colors.dim
		&"faint":         return active_colors.faint
		&"danger":        return active_colors.danger
		&"danger_dim":    return active_colors.danger_dim
		&"bg_solid":      return active_colors.bg_solid
		&"bg_cell":       return active_colors.bg_cell
		&"bg_hover":      return active_colors.bg_hover
		&"border_normal": return active_colors.border_normal
		&"border_faint":  return active_colors.border_faint
		&"disabled":      return active_colors.disabled
		_:
			push_warning("CyberDeckThemeMgr: Unknown color name '%s'" % color_name)
			return Color.MAGENTA  # Obvious error color


func get_font(font_role: StringName) -> Font:
	## Get a font for the given role. Returns null if using scene default.
	if not active_fonts:
		return null
	match font_role:
		&"heading": return active_fonts.heading_font
		&"body":    return active_fonts.body_font
		&"mono":    return active_fonts.mono_font
		_:          return null


func get_screen_effect() -> StringName:
	return active_screen_effect


# ── Theme switching ──

func set_color_scheme(scheme_id: StringName) -> void:
	if not _color_schemes.has(scheme_id):
		push_warning("CyberDeckThemeMgr: Scheme '%s' not found" % scheme_id)
		return
	if not _unlocked_colors.has(scheme_id):
		push_warning("CyberDeckThemeMgr: Scheme '%s' not unlocked" % scheme_id)
		return
	active_colors = _color_schemes[scheme_id]
	_save_preferences()
	theme_changed.emit()


func set_font_set(font_id: StringName) -> void:
	if not _font_sets.has(font_id):
		push_warning("CyberDeckThemeMgr: Font set '%s' not found" % font_id)
		return
	if not _unlocked_fonts.has(font_id):
		push_warning("CyberDeckThemeMgr: Font set '%s' not unlocked" % font_id)
		return
	active_fonts = _font_sets[font_id]
	_save_preferences()
	theme_changed.emit()


func set_screen_effect(effect_id: StringName) -> void:
	if not _unlocked_screens.has(effect_id):
		push_warning("CyberDeckThemeMgr: Screen effect '%s' not unlocked" % effect_id)
		return
	active_screen_effect = effect_id
	_save_preferences()
	theme_changed.emit()


# ── Unlocks ──

func unlock_color_scheme(scheme_id: StringName) -> void:
	if not _unlocked_colors.has(scheme_id):
		_unlocked_colors.append(scheme_id)
		_save_preferences()


func unlock_font_set(font_id: StringName) -> void:
	if not _unlocked_fonts.has(font_id):
		_unlocked_fonts.append(font_id)
		_save_preferences()


func unlock_screen_effect(effect_id: StringName) -> void:
	if not _unlocked_screens.has(effect_id):
		_unlocked_screens.append(effect_id)
		_save_preferences()


func is_color_unlocked(scheme_id: StringName) -> bool:
	return _unlocked_colors.has(scheme_id)


func is_font_unlocked(font_id: StringName) -> bool:
	return _unlocked_fonts.has(font_id)


func is_screen_unlocked(effect_id: StringName) -> bool:
	return _unlocked_screens.has(effect_id)


func get_all_color_schemes() -> Array[CyberDeckColorScheme]:
	## Returns all registered schemes (locked and unlocked) for the picker UI.
	var result: Array[CyberDeckColorScheme] = []
	for scheme in _color_schemes.values():
		result.append(scheme)
	return result


# ── Persistence (global, not per-save) ──

func _save_preferences() -> void:
	var config := ConfigFile.new()
	config.set_value(CONFIG_SECTION, "active_color_scheme",
		active_colors.scheme_id if active_colors else &"synthwave_cyan")
	config.set_value(CONFIG_SECTION, "active_font_set",
		active_fonts.font_id if active_fonts else &"default_mono")
	config.set_value(CONFIG_SECTION, "active_screen_effect", active_screen_effect)

	config.set_value(CONFIG_SECTION, "unlocked_colors",
		_unlocked_colors.map(func(s: StringName) -> String: return String(s)))
	config.set_value(CONFIG_SECTION, "unlocked_fonts",
		_unlocked_fonts.map(func(s: StringName) -> String: return String(s)))
	config.set_value(CONFIG_SECTION, "unlocked_screens",
		_unlocked_screens.map(func(s: StringName) -> String: return String(s)))

	config.save(CONFIG_PATH)


func _load_preferences() -> void:
	var config := ConfigFile.new()
	if config.load(CONFIG_PATH) != OK:
		# First run — use defaults.
		active_colors = _color_schemes.get(&"synthwave_cyan")
		if not active_colors:
			push_warning("CyberDeckThemeMgr: synthwave_cyan failed to load — using code fallback")
			active_colors = _make_fallback_scheme()
		active_fonts = _font_sets.get(&"default_mono")
		active_screen_effect = &"clean_digital"
		return

	var scheme_id: StringName = StringName(
		config.get_value(CONFIG_SECTION, "active_color_scheme", "synthwave_cyan"))
	var font_id: StringName = StringName(
		config.get_value(CONFIG_SECTION, "active_font_set", "default_mono"))
	active_screen_effect = StringName(
		config.get_value(CONFIG_SECTION, "active_screen_effect", "clean_digital"))

	var color_arr: Array = config.get_value(CONFIG_SECTION, "unlocked_colors", ["synthwave_cyan"])
	_unlocked_colors.clear()
	for s in color_arr:
		_unlocked_colors.append(StringName(s))

	var font_arr: Array = config.get_value(CONFIG_SECTION, "unlocked_fonts", ["default_mono"])
	_unlocked_fonts.clear()
	for s in font_arr:
		_unlocked_fonts.append(StringName(s))

	var screen_arr: Array = config.get_value(CONFIG_SECTION, "unlocked_screens", ["clean_digital"])
	_unlocked_screens.clear()
	for s in screen_arr:
		_unlocked_screens.append(StringName(s))

	active_colors = _color_schemes.get(scheme_id, _color_schemes.get(&"synthwave_cyan"))
	if not active_colors:
		push_warning("CyberDeckThemeMgr: All .tres schemes failed to load — using code fallback")
		active_colors = _make_fallback_scheme()
	active_fonts = _font_sets.get(font_id, _font_sets.get(&"default_mono"))


func _make_fallback_scheme() -> CyberDeckColorScheme:
	## Constructs a synthwave_cyan-equivalent scheme entirely in code.
	## Used when .tres files cannot be loaded from disk.
	var s := CyberDeckColorScheme.new()
	s.scheme_id     = &"synthwave_cyan"
	s.display_name  = "Synthwave Cyan"
	s.primary       = Color(0.0, 1.0, 1.0, 1.0)
	s.dim           = Color(0.0, 0.7, 0.7, 1.0)
	s.faint         = Color(0.0, 0.4, 0.4, 0.6)
	s.danger        = Color(1.0, 0.2, 0.7, 1.0)
	s.danger_dim    = Color(0.85, 0.15, 0.55, 1.0)
	s.bg_solid      = Color(0.0, 0.0, 0.0, 1.0)
	s.bg_cell       = Color(0.12, 0.12, 0.14, 0.75)
	s.bg_hover      = Color(0.18, 0.18, 0.22, 0.85)
	s.border_normal = Color(0.0, 0.4, 0.4, 0.6)
	s.border_faint  = Color(0.0, 0.4, 0.4, 0.3)
	s.disabled      = Color(0.3, 0.3, 0.3, 0.4)
	return s


func _apply_active_theme() -> void:
	## Called on startup to ensure all connected nodes get the initial theme.
	## Deferred so all nodes have time to connect in _ready().
	theme_changed.emit.call_deferred()


# ── Debug: F9 cycles schemes, F10 cycles screen effects (debug builds only) ──

func _unhandled_input(event: InputEvent) -> void:
	if not OS.is_debug_build():
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return

	match event.keycode:
		KEY_F9:
			var schemes := get_all_color_schemes()
			if schemes.is_empty():
				return
			var idx := 0
			for i: int in schemes.size():
				if active_colors != null and schemes[i].scheme_id == active_colors.scheme_id:
					idx = (i + 1) % schemes.size()
					break
			unlock_color_scheme(schemes[idx].scheme_id)
			set_color_scheme(schemes[idx].scheme_id)
			push_warning("CyberDeckThemeMgr [debug]: color scheme '%s'" % schemes[idx].display_name)

		KEY_F10:
			if _screen_effects.is_empty():
				return
			var idx := _screen_effects.find(active_screen_effect)
			idx = (idx + 1) % _screen_effects.size()
			unlock_screen_effect(_screen_effects[idx])
			set_screen_effect(_screen_effects[idx])
			push_warning("CyberDeckThemeMgr [debug]: screen effect '%s'" % _screen_effects[idx])
