extends RefCounted
## Presentation-only bridge. Never register these definitions in CardDatabase or play them in TCG.
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const COLORS: Array[Color] = [Color("e7edff"), Color("d32fbe"), Color("48206e"), Color("f08a36"), Color("684025"), Color("176b37"), Color("ff3426"), Color("092b91"), Color("ffffff"), Color("b9f4ff"), Color("f2cc4d"), Color("000000"), Color("008b9f")]
const SECOND_COLORS: Array[Color] = [Color("8b9bb5"), Color("f6a3e4"), Color("c899f0"), Color("ffd1a8"), Color("bd8d5b"), Color("b4ee43"), Color("ffad24"), Color("55b8ff"), Color("d3d7df"), Color("289eea"), Color("d2b48c"), Color("747474"), Color("71f5ff")]
const PLAYABLE_GOLD := Color("ffda49")
const SHORT_NAMES = ["CH", "EN", "DE", "GR", "EA", "LI", "FI", "WA", "LU", "AI", "TI", "DA", "AE"]
const MARK_ASSET_NAMES = ["", "Entropy", "Death", "Gravity", "Earth", "Life", "Fire", "Water", "Light", "Air", "Time", "Darkness", "Aether"]
static var _icon_shader: Shader
static var _icons: Dictionary = {}
static var _pillar_art: Dictionary = {}
static var _mark_art: Dictionary = {}
static var _uploaded_art: Dictionary = {}
static var _bundled_art: Dictionary = {}

static func element_color(element: int) -> Color:
	return COLORS[clampi(element, 0, 12)]

static func element_text_color(element: int) -> Color:
	var index := clampi(element, 0, 12)
	return Color("c4c4c4") if index == 11 else ColorUtil.readable_on_dark(COLORS[index].lerp(SECOND_COLORS[index], 0.45), 0.55, 0.4)

static func card_surface(element: int, opacity: float = 0.92) -> Color:
	# Card cells preserve their element identity beneath the shared neutral overlay.
	var surface := element_color(element).lerp(Color("6b6b72"), 0.56)
	surface.a = opacity
	return surface

static func text_surface(opacity: float = 0.78) -> Color:
	# Text cells are a neutral translucent veil, allowing the element surface below
	# to remain visible while restoring contrast over busy illustrations.
	return Color(0.055, 0.06, 0.075, opacity * 0.78)

static func pip_path(element: int) -> String:
	var index := clampi(element, 0, 12)
	if index == 0:
		return "res://mods/iconic_elements/assets/original_quanta/e0.png"
	return "res://mods/iconic_elements/assets/marks/%s.png" % MARK_ASSET_NAMES[index]

static func pip_texture(element: int) -> Texture2D:
	return load(pip_path(element)) as Texture2D

static func element_icon(element: int) -> Texture2D:
	return pip_texture(element)

static func shared_icon(key: String) -> Texture2D:
	if _icons.has(key):
		return _icons[key]
	var texture := load("res://assets/icons/%s.png" % key) as Texture2D
	var bitmap := texture.get_image()
	if bitmap.is_compressed():
		bitmap.decompress()
	bitmap.convert(Image.FORMAT_RGBA8)
	bitmap.resize(96, 96, Image.INTERPOLATE_LANCZOS)
	for y in bitmap.get_height():
		for x in bitmap.get_width():
			bitmap.set_pixel(x, y, Color(1, 1, 1, bitmap.get_pixel(x, y).a))
	var icon := ImageTexture.create_from_image(bitmap)
	_icons[key] = icon
	return icon

static func icon_material() -> ShaderMaterial:
	if _icon_shader == null:
		_icon_shader = Shader.new()
		_icon_shader.code = "shader_type canvas_item; void fragment() { vec4 tex = texture(TEXTURE, UV); COLOR = vec4(COLOR.rgb, tex.a * COLOR.a); }"
	var material := ShaderMaterial.new()
	material.shader = _icon_shader
	return material

static func card_art(card: Dictionary) -> Texture2D:
	if bool(card.get("hidden", false)):
		return null
	if str(card.get("name", "")).begins_with("Mark of "):
		return mark_art(int(card.get("element", 0)))
	var bundled := _load_bundled_art(str(card.get("bundled_art_path", "")))
	if bundled != null:
		return bundled
	if str(card.get("kind", "")) == "pillar" or "pillar" in card.get("flags", []):
		var element := clampi(int(card.get("element", 0)), 0, 12)
		if not _pillar_art.has(element):
			var surface := Image.create(8, 8, false, Image.FORMAT_RGBA8)
			surface.fill(element_color(element))
			_pillar_art[element] = ImageTexture.create_from_image(surface)
		return _pillar_art[element]
	return card.get("art") as Texture2D

static func mark_art(element: int) -> Texture2D:
	element = clampi(element, 0, 12)
	if _mark_art.has(element):
		return _mark_art[element]
	const SIZE := 256
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	image.fill(Color.TRANSPARENT)
	var symbol := element_icon(element)
	if symbol != null:
		var glyph := symbol.get_image()
		# Marks and quanta share the supplied CC0 artwork. Smooth enlargement keeps
		# its shaded 128px edges intact on the larger card-art surface.
		glyph.resize(224, 224, Image.INTERPOLATE_LANCZOS)
		var origin := Vector2i((SIZE - glyph.get_width()) / 2, (SIZE - glyph.get_height()) / 2)
		image.blend_rect(glyph, Rect2i(Vector2i.ZERO, glyph.get_size()), origin)
	var texture := ImageTexture.create_from_image(image)
	_mark_art[element] = texture
	return texture

static func detail_art(card: Dictionary) -> Texture2D:
	# Full illustrations belong to reading views; board squares keep their focal crop.
	if bool(card.get("hidden", false)):
		return null
	var bundled := _load_bundled_art(str(card.get("bundled_art_path", "")))
	if bundled != null:
		return bundled
	if str(card.get("kind", "")) == "pillar" or "pillar" in card.get("flags", []):
		return card_art(card)
	var texture := card.get("art") as Texture2D
	return texture.atlas if texture is AtlasTexture else texture

static func _load_uploaded_art(path: String) -> Texture2D:
	if path.is_empty() or not FileAccess.file_exists(path):
		return null
	var modified := FileAccess.get_modified_time(path)
	var cached: Dictionary = _uploaded_art.get(path, {})
	if int(cached.get("modified", -1)) == modified and cached.get("texture") is Texture2D:
		return cached.texture
	var image := Image.new()
	if image.load(path) != OK:
		return null
	var texture := ImageTexture.create_from_image(image)
	_uploaded_art[path] = {"modified": modified, "texture": texture}
	return texture

static func _load_bundled_art(path: String) -> Texture2D:
	if path.is_empty():
		return null
	var cached := _bundled_art.get(path) as Texture2D
	if cached != null:
		return cached
	# Exports retain Godot's imported texture resource, not the source PNG. Loading
	# through the resource system therefore works in PCK/APK products as well as
	# a source checkout, unlike Image.load() on the source path.
	var texture := load(path) as Texture2D
	if texture == null:
		return null
	_bundled_art[path] = texture
	return texture

static func ability_name(ability: String) -> String:
	return ability.replace("_", " ").capitalize()

static func ability_text(ability: String) -> String:
	return ability

static func rules_text(card: Dictionary) -> String:
	if bool(card.get("hidden", false)):
		return ""
	var description := str(card.get("description", "")).strip_edges()
	return description if not description.is_empty() else str(card.get("skill_text", "")).strip_edges()

static func rules_heading(card: Dictionary) -> String:
	if bool(card.get("hidden", false)):
		return ""
	return "Upgraded · Card rules" if bool(card.get("upgraded", false)) else "Card rules"

static func formatted_rules(card: Dictionary) -> String:
	# Upstream's N:E tokens become colored quanta circles in every rich-text surface.
	var text := escaped(rules_text(card))
	# Native permanent metadata is useful to the engine but not player-facing prose.
	text = text.replace("Additive.", "").replace("additive.", "")
	# Traits are rendered once, consistently, by status_lines().  Their native prose
	# duplicates that footer (and can leave a leading empty line on permanents).
	var trait_names := ["airborne", "aquatic", "burrowed", "immaterial", "momentum", "nocturnal", "poisonous", "ranged", "voodoo", "reflective", "cloak", "aflatoxin", "neuro", "psionic", "patience", "token"]
	var kept_lines: Array[String] = []
	for source_line: String in text.split("\n"):
		var line := source_line.strip_edges()
		var normalized := line.to_lower().trim_suffix(".")
		if line.is_empty() or normalized.begins_with("traits:"):
			continue
		var parts := normalized.split(",", false)
		var traits_only := not parts.is_empty()
		for part: String in parts:
			if part.strip_edges() not in trait_names:
				traits_only = false
				break
		if not traits_only:
			kept_lines.append(line)
	text = "\n".join(kept_lines)
	# The shared stat bar already presents the leading native attack|health summary.
	var stat_line := RegEx.new()
	stat_line.compile("^-?[0-9]+\\|-?[0-9]+\\n?")
	text = stat_line.sub(text, "")
	var token := RegEx.new()
	token.compile("(?<![0-9])([0-9]+):([0-9]{1,2})(?![0-9])")
	var matches := token.search_all(text)
	matches.reverse()
	for item: RegExMatch in matches:
		var element := int(item.get_string(2))
		if element > 12:
			continue
		# Rule prose represents each unit paid as its own physical quanta circle.
		# Compact cost fields retain their numeric label so they fit in small cards.
		var replacement := quanta_circles_bbcode(int(item.get_string(1)), element)
		text = text.substr(0, item.get_start()) + replacement + text.substr(item.get_end())
	return text

static func has_cast(card: Dictionary) -> bool:
	# A spell's Cast trigger is its play effect, not a second field activation.
	if str(card.get("kind", "")) == "spell":
		return false
	if bool(card.get("can_activate", false)) and not bool(card.get("presentation_in_hand", false)):
		return true
	var skills: Variant = card.get("skills", [])
	if skills is Array:
		for group: Variant in skills:
			if group is Dictionary and str(group.get("event", "")).to_lower() in ["cast", "active"]:
				return true
	elif skills is Dictionary:
		for event: Variant in skills:
			if str(event).to_lower() in ["cast", "active"]:
				return true
	return false

static func cost_element(card: Dictionary, casting: bool = false) -> int:
	return clampi(int(card.get("cast_element" if casting else "cost_element", card.get("element", 0))), 0, 12)

static func cost_text(card: Dictionary, casting: bool = false, _short: bool = false) -> String:
	var amount := int(card.get("cast_cost" if casting else "cost", 0))
	return "%d ●" % amount

static func quanta_bbcode(amount: int, element: int) -> String:
	return "[color=#%s]%d[/color] [img=14x14]%s[/img]" % [element_text_color(element).to_html(false), amount, pip_path(element)]

static func quanta_circles_bbcode(amount: int, element: int) -> String:
	var pip := "[img=14x14]%s[/img]" % pip_path(element)
	return pip.repeat(maxi(amount, 0))

static func cost_bbcode(card: Dictionary, casting: bool = false) -> String:
	return quanta_bbcode(int(card.get("cast_cost" if casting else "cost", 0)), cost_element(card, casting))

static func stats_bbcode(card: Dictionary) -> String:
	match str(card.get("kind", "")):
		"creature": return "[color=#ff7777]%d[/color][color=white] | [/color][color=#77dd83]%d[/color]" % [int(card.get("attack", 0)), int(card.get("hp", 0))]
		"weapon": return "[color=#ff7777]%d[/color]" % int(card.get("attack", 0))
		"shield": return "[color=#82cfff]%d[/color]" % int(card.get("block", 0))
	return ""

static func ability_caption(card: Dictionary) -> String:
	if bool(card.get("hidden", false)):
		return ""
	var skills: Variant = card.get("skills", [])
	var names: Array[String] = []
	if skills is Dictionary:
		for event: Variant in skills:
			if str(event).to_lower() == "cast":
				names.push_front(str(skills[event]))
			else:
				names.append(str(skills[event]))
	elif skills is Array:
		for group: Dictionary in skills:
			for skill: Dictionary in group.get("skills", []):
				var value := str(skill.get("raw", skill.get("id", "")))
				if not value.is_empty():
					names.append(value)
	if names.is_empty():
		return ""
	var skill_id := names[0].get_slice(" ", 0).trim_prefix("v_")
	var caption := str({"poisonfoe": "Poison", "quanta": "Generate", "cold": "Freeze", "firewall": "Burn", "ownplay": "On play"}.get(skill_id, skill_id.replace("_", " ").capitalize()))
	if caption.begins_with("Pillar") or caption.begins_with("Pend"):
		caption = "Generate" if caption.begins_with("Pillar") else "Pendulum"
	return (cost_bbcode(card, true) + " " if has_cast(card) else "") + escaped(caption)

static func card_tooltip(card: Dictionary) -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", panel_style(Color(0.07, 0.07, 0.07, 0.98), element_color(int(card.get("element", 0))), 5))
	var label := RichTextLabel.new()
	label.bbcode_enabled = true
	label.fit_content = false
	label.scroll_active = true
	label.custom_minimum_size = Vector2(560, 360)
	label.mouse_filter = Control.MOUSE_FILTER_STOP
	label.add_theme_font_size_override("normal_font_size", 32)
	label.add_theme_font_size_override("bold_font_size", 32)
	if bool(card.get("hidden", false)):
		label.text = ""
	else:
		label.text = "[b]%s[/b]  %s\n%s\n%s" % [escaped(str(card.get("name", ""))), cost_bbcode(card), stats_bbcode(card), formatted_rules(card)]
		var statuses := status_lines(card)
		if not statuses.is_empty():
			label.text += "\n[color=#ddcc99]%s[/color]" % escaped(" · ".join(statuses))
		label.text = label.text.replace("14x14", "28x28")
	panel.add_child(label)
	return panel

static func deck_portrait_id(definitions: Dictionary, deck_ids: Array) -> StringName:
	for id: String in deck_ids:
		if card_art(definitions.get(id, {})) != null:
			return StringName(id)
	return &""

static func status_lines(card: Dictionary) -> Array[String]:
	var result: Array[String] = []
	if bool(card.get("hidden", false)):
		return result
	if bool(card.get("flooded", false)):
		result.append("Flood danger: this creature will drown after attacking unless protected" if bool(card.get("flooding_danger", false)) else "Flooded position: this creature is protected from drowning")
	var status: Dictionary = card.get("status", {}) if card.get("status", {}) is Dictionary else {}
	for key: String in ["charges", "poison", "frozen", "delayed", "adrenaline", "dive"]:
		var value := int(card.get(key, status.get(key, 0)))
		if value != 0:
			result.append("%s %d" % [key.capitalize(), value])
	var flags: Variant = card.get("flags", [])
	for flag: String in ["burrowed", "immaterial", "momentum", "airborne", "aquatic", "nocturnal", "poisonous", "ranged", "voodoo", "reflective", "cloak", "aflatoxin", "neuro", "psionic", "patience"]:
		if bool(card.get(flag, status.get(flag, false))) or flags is Array and flag in flags:
			result.append(flag.capitalize())
	return result

static func short_rules(card: Dictionary) -> String:
	if bool(card.get("hidden", false)):
		return ""
	if has_cast(card):
		return "Activate · " + cost_text(card, true, true)
	var count := 0
	var skills: Variant = card.get("skills", [])
	if skills is Array or skills is Dictionary:
		count = skills.size()
	return "%d trigger%s" % [count, "s" if count != 1 else ""] if count > 0 else str(card.get("kind", "")).capitalize()

static func escaped(value: String) -> String:
	return value.replace("[", "[lb]")

static func make_instance(card: Dictionary) -> TCGCardInstance:
	var definition := CardDefinition.new()
	definition.id = StringName(str(card.get("id", ""))) if not bool(card.get("hidden", false)) else &""
	definition.card_name = "" if bool(card.get("hidden", false)) else str(card.get("name", "Unknown card"))
	definition.card_class = Constants.CardClass.MINION
	definition.hp = int(card.get("max_hp", card.get("hp", 1)))
	definition.attack = int(card.get("attack", 0))
	definition.defense = 0
	definition.speed = 0
	definition.art_battle = card_art(card)
	definition.art_thumbnail = definition.art_battle
	var ability := CardAbility.new()
	ability.ability_name = rules_heading(card)
	ability.description = rules_text(card)
	ability.use_proc_standard = false
	definition.attack_ability = ability
	definition.set_meta("iconic_elements", card.duplicate())
	var instance := TCGCardInstance.create_from_definition(definition, true)
	instance.current_hp = int(card.get("hp", 1))
	instance.creature_state = Constants.CreatureState.AWAKE
	instance.turns_until_active = 0
	instance.stance = Constants.Stance.ATTACK
	return instance

static func panel_style(fill: Color, border: Color, radius: int = 8, width: int = 1) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(width)
	style.set_corner_radius_all(radius)
	style.set_content_margin_all(8)
	return style
