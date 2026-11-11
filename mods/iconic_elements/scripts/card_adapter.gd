extends RefCounted
## Presentation-only bridge. Never register these definitions in CardDatabase or play them in TCG.
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const FactionTheme = preload("res://mods/iconic_elements/scripts/faction_theme.gd")
const PresentationModel = preload("res://icons_tcg/scripts/presentation/card_presentation_model.gd")
const ArtworkService = preload("res://icons_tcg/scripts/presentation/card_artwork_service.gd")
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

static func presentation(card: Dictionary, include_art := true) -> Variant:
	var model: Variant = PresentationModel.new()
	var data: Dictionary = card.duplicate(true)
	model.hidden = bool(data.get("hidden", false))
	model.stable_id = &"" if model.hidden else StringName(str(data.get("id", "")))
	model.title = "" if model.hidden else str(data.get("name", "Unknown card"))
	model.artwork = detail_art(data) if include_art and not model.hidden else null
	model.artwork_reference = artwork_reference(data) if not model.hidden else {}
	model.art_focus = card_focus(data)
	model.costs = [] if model.hidden or int(data.get("cost", 0)) == 0 else [{
		"value": int(data.get("cost", 0)), "element": int(data.get("cost_element", data.get("element", 0)))
	}]
	if not model.hidden:
		model.stat_rows = status_entries(data)
		model.ability_sections = [{"heading": rules_heading(data), "text": rules_text(data)}]
		model.badges = status_entries(data)
		model.inspection_effects = inspection_effects(data)
	model.accessibility_text = model.title
	model.capabilities = {"native_rules": true, "upgraded": bool(data.get("upgraded", false))}
	# Adapter-owned payload is also a presentation boundary. Never retain secret native fields.
	model.payload = {"hidden": true} if model.hidden else data
	return model

static func element_color(element: int) -> Color:
	var index := clampi(element, 0, 12)
	if index > 0 and FactionTheme.enabled(index):
		return Color.from_string(str(FactionTheme.settings(index).get("primary", COLORS[index].to_html(false))), COLORS[index])
	return COLORS[index]

static func element_text_color(element: int) -> Color:
	var index := clampi(element, 0, 12)
	if index == 11 and not FactionTheme.enabled(index):
		return Color("c4c4c4")
	var primary := element_color(index)
	var secondary := SECOND_COLORS[index]
	if index > 0 and FactionTheme.enabled(index):
		secondary = Color.from_string(str(FactionTheme.settings(index).get("alt", secondary.to_html(false))), secondary)
	return ColorUtil.readable_on_dark(primary.lerp(secondary, 0.45), 0.55, 0.4)

static func card_surface(element: int, opacity: float = 0.92) -> Color:
	# Card cells preserve their element identity beneath the shared neutral overlay.
	var surface := element_color(element).lerp(Color("6b6b72"), 0.56)
	surface.a = opacity
	return surface

static func text_surface(opacity: float = 0.78) -> Color:
	# Text cells are a neutral translucent veil, allowing the element surface below
	# to remain visible while restoring contrast over busy illustrations.
	return Color(0.055, 0.06, 0.075, opacity * 0.78)

static func title_surface(element: int) -> Color:
	var surface:=card_surface(element,1.0)
	return surface

static func contrast_ratio(a: Color,b: Color) -> float:
	var first:=a.srgb_to_linear().get_luminance();var second:=b.srgb_to_linear().get_luminance()
	return (maxf(first,second)+.05)/(minf(first,second)+.05)

static func title_color(background: Color,preferred:=Color.WHITE) -> Color:
	if contrast_ratio(background,preferred)>=4.5:return preferred
	var dark:=Color("111218")
	return Color.WHITE if contrast_ratio(background,Color.WHITE)>contrast_ratio(background,dark) else dark

static func pip_path(element: int) -> String:
	var index := clampi(element, 0, 12)
	if index == 0:
		return ""
	return "res://mods/iconic_elements/assets/marks/%s.png" % MARK_ASSET_NAMES[index]

static func pip_texture(element: int) -> Texture2D:
	if element == 0:
		return null
	var fallback := load(pip_path(element)) as Texture2D
	return FactionTheme.texture(element, false, fallback)

static func state_pip_element(state: String) -> int:
	return {
		"immaterial": 10, "airborne": 9, "dive": 9, "nocturnal": 11,
		"aquatic": 7, "poisonous": 2, "momentum": 3, "gravity_pull": 3,
		"reflective": 8, "cloak": 11, "psionic": 12,
		"patience": 4, "tunnel": 4, "sanctuary": 8, "mutant": 1,
	}.get(state, -1)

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

## Selection must not decode every candidate merely to find one portrait.
static func has_card_art(card: Dictionary) -> bool:
	if bool(card.get("hidden", false)): return false
	var path := str(card.get("bundled_art_path", ""))
	return (not path.is_empty() and ResourceLoader.exists(path)) or card.get("art") is Texture2D \
		or str(card.get("kind", "")) == "pillar" or "pillar" in card.get("flags", [])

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

static func card_focus(card: Dictionary) -> ArtFocus:
	var raw: Variant = card.get("art_focus", {})
	if not raw is Dictionary or raw.is_empty():
		return null
	var point: Variant = raw.get("focal_point", [0.5, 0.5])
	if not point is Array or point.size() != 2:
		return null
	var focus := ArtFocus.new()
	focus.focal_point = Vector2(float(point[0]), float(point[1]))
	focus.zoom = clampf(float(raw.get("zoom", 1.0)), 1.0, 3.0)
	return focus

static func focused_card_art(card: Dictionary, target_aspect: float = 1.0) -> Texture2D:
	var texture := card_art(card)
	return ArtFocus.make_atlas(texture, card_focus(card), target_aspect) if texture != null else null

static func mark_art(element: int) -> Texture2D:
	element = clampi(element, 0, 12)
	if element == 0:
		return null
	if _mark_art.has(element):
		return FactionTheme.texture(element, true, _mark_art[element])
	const SIZE := 256
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	image.fill(Color.TRANSPARENT)
	# Build the shipped Mark fallback from the raw supplied sigil. Calling
	# element_icon() here would feed a themed circular orb back into the themed
	# rectangular Mark renderer and produce a nested circle.
	var symbol := load(pip_path(element)) as Texture2D
	if symbol != null:
		var glyph := symbol.get_image()
		# Marks and quanta share the supplied CC0 artwork. Smooth enlargement keeps
		# its shaded 128px edges intact on the larger card-art surface.
		glyph.resize(224, 224, Image.INTERPOLATE_LANCZOS)
		var origin := Vector2i((SIZE - glyph.get_width()) / 2, (SIZE - glyph.get_height()) / 2)
		image.blend_rect(glyph, Rect2i(Vector2i.ZERO, glyph.get_size()), origin)
	var texture := ImageTexture.create_from_image(image)
	_mark_art[element] = texture
	return FactionTheme.texture(element, true, texture)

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

static func artwork_reference(card: Dictionary) -> Dictionary:
	if bool(card.get("hidden", false)):
		return {}
	var path := str(card.get("bundled_art_path", ""))
	if not path.is_empty():
		return {"path": path}
	if str(card.get("name", "")).begins_with("Mark of "):
		return {"texture": mark_art(int(card.get("element", 0)))}
	var texture := card.get("art") as Texture2D
	return {"texture": texture} if texture != null else {}

static func _load_bundled_art(path: String) -> Texture2D:
	if path.is_empty():
		return null
	# Exports retain Godot's imported texture resource, not the source PNG. Loading
	# through the resource system therefore works in PCK/APK products as well as
	# a source checkout, unlike Image.load() on the source path.
	return ArtworkService.shared().load_now({"path": path}) as Texture2D

static func ability_name(ability: String) -> String:
	return ability.replace("_", " ").capitalize()

static func state_color(state: String) -> Color:
	if state.begins_with("s25_"):
		var element: String = ("SANGUINE" if state=="s25_bleed" else state.trim_prefix("s25_").to_upper())
		var effects = preload("res://mods/iconic_elements/scripts/seasons/s25_effects.gd")
		if effects.ELEMENTS.has(element): return effects.color(element)
	return {
		"burrowed": Color("8b5a2b"), "frozen": Color("2589d8"),
		"delayed": Color("dc8c2d"), "immaterial": Color("bd7cff"),
		"lives": Color("f4d35e"), "adrenaline": Color("62d26f"),
		"dive": Color("38bdf8"), "poison": Color("8e44ad"),
		"gravity_pull": element_color(3), "momentum": Color("ff7b00"), "airborne": Color("8bd3dd"),
		"aquatic": Color("2878c8"), "nocturnal": Color("5b4b8a"),
		"reflective": Color("d8e2ff"), "cloak": Color("555b6e"),
		"psionic": Color("e056fd"), "patience": Color("70a37f"),
		"ready": Color("62d26f"), "sosa": Color("ff5d8f"),
		"neuro": Color("f2cc4d"),
	}.get(state, Color("8fa3b8"))

static func gained_pip_effects(before: Dictionary, after: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if after.get("s25") is Dictionary:
		var old_pips: Dictionary = before.get("s25", {}).get("pips", {})
		for element: String in after.s25.get("pips", {}):
			if int(after.s25.pips[element]) > int(old_pips.get(element, 0)):
				result.append({"particle": &"common_debuff_fall", "color": state_color("s25_"+element.to_lower()), "status_key": "s25_"+element.to_lower()})
		return result
	var old_status: Dictionary = before.get("status", {})
	var new_status: Dictionary = after.get("status", {})
	for key: String in ["poison", "frozen", "delayed", "neuro", "sosa", "adrenaline", "dive", "lives", "steam", "storedpower", "swarmhp"]:
		var old_value := int(before.get(key, old_status.get(key, 0)))
		var value := int(after.get(key, new_status.get(key, 0)))
		if value == 0 or (signi(value) == signi(old_value) and absi(value) <= absi(old_value)):
			continue
		var debuff := key in ["poison", "frozen", "delayed", "neuro", "sosa"] and value > 0
		result.append({"particle": &"common_debuff_fall" if debuff else &"common_buff_rise",
			"color": element_color(2 if value > 0 else 7) if key == "poison" else state_color(key), "status_key": key})
	return result

static func state_overlay_shape(state: String) -> String:
	return "triangle" if state in ["frozen", "delayed"] else "circle"

static func state_overlay_glyph(state: String) -> String:
	return {"burrowed": "O", "frozen": "F", "delayed": "D"}.get(state, state.left(1).to_upper())

static func state_pip_glyph(state: String) -> String:
	if state.begins_with("s25_"):
		return {"fire":"F","storm":"↯","frost":"❄","poison":"P","hex":"H","shred":"S","sanguine":"B","bleed":"B","life":"L","armor":"A","speed":"↑","stance":"D","actions":"A","sleep":"Z","freeze":"❄","overheal":"+","overshield":"O","kill_attack":"K"}.get(state.trim_prefix("s25_"),"•")
	return {"immaterial": "I", "lives": "L", "adrenaline": "A", "dive": "D",
		"momentum": "M", "airborne": "↑", "aquatic": "W", "nocturnal": "N",
		"poisonous": "P", "ranged": "R", "voodoo": "V", "reflective": "↔",
		"cloak": "C", "aflatoxin": "F", "neuro": "N", "psionic": "Ψ",
		"patience": "P", "ready": "R", "sosa": "S"}.get(state, state.left(1).to_upper())

static func state_label(state: String, amount: int = 1) -> String:
	if state == "poison":
		return "Healing +%d per turn" % -amount if amount < 0 else "Poison %d" % amount
	if state == "lives":
		return "Immortal · %d extra life%s" % [amount, "" if amount == 1 else "s"]
	if state == "neuro":
		return "Neurotoxin %d" % amount
	if state == "gravity_pull": return "Gravity Pull · intercepts physical creature attacks"
	var label := state.replace("_", " ").capitalize()
	return "%s %d" % [label, amount] if absi(amount) > 1 or state in ["frozen", "delayed", "adrenaline", "dive"] else label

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
	var trait_names := ["airborne", "aquatic", "burrowed", "immaterial", "momentum", "nocturnal", "poisonous", "ranged", "voodoo", "reflective", "cloak", "aflatoxin", "neuro", "psionic", "patience", "token", "mutant"]
	var diagnostic_token := RegEx.new()
	diagnostic_token.compile("^-?[0-9]+ casts$")
	var stat_line := RegEx.new()
	stat_line.compile("^-?[0-9]+\\|-?[0-9]+(?:/-?[0-9]+)?$")
	var kept_lines: Array[String] = []
	for source_line: String in text.split("\n"):
		var line := source_line.strip_edges()
		var normalized := line.to_lower().trim_suffix(".").trim_prefix("traits:").strip_edges()
		if "voodoo" in card.get("flags", []) and normalized.begins_with("whenever this creature takes non-lethal damage"): continue
		if line.is_empty() or diagnostic_token.search(normalized) != null or stat_line.search(line) != null:
			continue
		# Live shield text starts with the block value, already shown in its stats.
		if kept_lines.is_empty() and str(card.get("kind", "")) == "shield" and line.is_valid_int():
			continue
		var keyword_list := RegEx.new()
		keyword_list.compile("[,;/\\s]+")
		var diagnostic_list := RegEx.new()
		diagnostic_list.compile("(?:^|,\\s*)-?[0-9]+ casts(?=,|$)")
		var parts := keyword_list.sub(diagnostic_list.sub(normalized, "", true), ",", true).split(",", false)
		var traits_only := not parts.is_empty()
		for part: String in parts:
			if part.strip_edges() not in trait_names and diagnostic_token.search(part.strip_edges()) == null:
				traits_only = false
				break
		if not traits_only:
			kept_lines.append(line)
	text = "\n".join(kept_lines)
	var abilities: Variant = card.get("abilities", [])
	var named_abilities: Array[Dictionary] = []
	var described_skill_count := 0
	if abilities is Array:
		for ability: Dictionary in abilities:
			var names: Array[String] = []
			var line_count := 0
			for name: Variant in ability.get("names", []):
				if not str(name).is_empty():
					line_count += 1
					if str(name) not in names:
						names.append(str(name))
			if names.is_empty():
				continue
			described_skill_count += line_count
			named_abilities.append({
				"event": str(ability.get("event", "")), "classification": ability_classification(ability), "names": names, "line_count": line_count})
	# Native prose lists persistent rules first and one description per named skill
	# afterward. Keep that prose, but pair each ability name with the lines it owns.
	var formatted_lines: Array[String] = []
	var rule_line := maxi(0, kept_lines.size() - described_skill_count)
	for index in rule_line:
		formatted_lines.append(kept_lines[index])
	for ability: Dictionary in named_abilities:
		var names: Array[String] = []
		names.assign(ability.names)
		var heading := escaped(str(card.get("name", "Spell"))) if str(card.get("kind", "")) == "spell" else escaped(" / ".join(names))
		var event := str(ability.event).to_lower()
		if str(card.get("kind", "")) == "spell":
			heading = "%s : %s" % [cost_bbcode(card), heading]
		elif event in ["cast", "active"]:
			heading = "%s : %s" % [cost_bbcode(card, true), heading]
		if str(ability.classification) == "passive":
			heading += " · Passive"
		formatted_lines.append("[b]%s[/b]" % heading)
		for _line in int(ability.line_count):
			if rule_line < kept_lines.size():
				var prose := kept_lines[rule_line]
				if event in ["cast", "active"]:
					var native_cost := "%d:%d " % [int(card.get("cast_cost", 0)), cost_element(card, true)]
					prose = prose.trim_prefix(native_cost)
				formatted_lines.append(prose)
				rule_line += 1
	while rule_line < kept_lines.size():
		formatted_lines.append(kept_lines[rule_line])
		rule_line += 1
	if named_abilities.is_empty() and str(card.get("kind", "")) == "spell":
		formatted_lines.push_front("[b]%s : %s[/b]" % [cost_bbcode(card), escaped(str(card.get("name", "Spell")))])
	if "voodoo" in card.get("flags", []):
		formatted_lines.append("[b]Voodoo · Passive[/b]\nNonlethal damage and poison are relayed to the opponent. Freeze and delay affect their weapon. Lobotomize does not remove Voodoo.")
	text = "\n".join(formatted_lines)
	# Express buffs with the same compact, color-coded ATK|HP notation used by cards.
	var gain_stats := RegEx.new()
	gain_stats.compile("(?i)\\bgain ([0-9]+)\\|([0-9]+)")
	var gain_matches := gain_stats.search_all(text)
	gain_matches.reverse()
	for item: RegExMatch in gain_matches:
		var replacement := "[color=#ff7777]+%s[/color][color=white]|[/color][color=#77dd83]+%s[/color]" % [item.get_string(1), item.get_string(2)]
		text = text.substr(0, item.get_start()) + replacement + text.substr(item.get_end())
	# Probability prose uses percentages instead of mixed ASCII or Unicode fractions.
	var vulgar_fractions := {"⅛": "12.5%", "¼": "25%", "⅓": "33%", "⅜": "37.5%", "½": "50%", "⅝": "62.5%", "⅔": "67%", "¾": "75%", "⅞": "87.5%"}
	for fraction: String in vulgar_fractions:
		text = text.replace(fraction + " chance", str(vulgar_fractions[fraction]) + " chance")
	var ascii_fraction := RegEx.new()
	ascii_fraction.compile("(?<![0-9])([0-9]+)/([0-9]+) chance")
	var fraction_matches := ascii_fraction.search_all(text)
	fraction_matches.reverse()
	for item: RegExMatch in fraction_matches:
		var denominator := int(item.get_string(2))
		if denominator == 0:
			continue
		var percent := snappedf(100.0 * int(item.get_string(1)) / denominator, 0.01)
		var percent_text := str(int(percent)) if is_equal_approx(percent, roundf(percent)) else str(percent).trim_suffix("0")
		var replacement := percent_text + "% chance"
		text = text.substr(0, item.get_start()) + replacement + text.substr(item.get_end())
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
			if group is Dictionary and str(group.get("event", "")).to_lower() in ["cast", "active"] and not group.get("skills", []).is_empty():
				return true
	elif skills is Dictionary:
		for event: Variant in skills:
			if str(event).to_lower() in ["cast", "active"] and not str(skills[event]).strip_edges().is_empty():
				return true
	return false

static func cost_element(card: Dictionary, casting: bool = false) -> int:
	return clampi(int(card.get("cast_element" if casting else "cost_element", card.get("element", 0))), 0, 12)

static func cost_text(card: Dictionary, casting: bool = false, _short: bool = false) -> String:
	var amount := int(card.get("cast_cost" if casting else "cost", 0))
	return "%d ●" % amount

static func quanta_bbcode(amount: int, element: int) -> String:
	if element == 0:
		return str(amount)
	return "[color=#%s]%d[/color] [img=14x14]%s[/img]" % [element_text_color(element).to_html(false), amount, pip_path(element)]

static func quanta_circles_bbcode(amount: int, element: int) -> String:
	if element == 0:
		return "%d Chroma" % amount
	if amount >= 6:
		return quanta_bbcode(amount, element)
	var pip := "[img=14x14]%s[/img]" % pip_path(element)
	return pip.repeat(maxi(amount, 0))

static func cost_bbcode(card: Dictionary, casting: bool = false) -> String:
	return quanta_bbcode(int(card.get("cast_cost" if casting else "cost", 0)), cost_element(card, casting))

static func stats_bbcode(card: Dictionary) -> String:
	match str(card.get("kind", "")):
		"creature": return "[color=#ff7777]%d[/color][color=white]|[/color][color=#77dd83]%d[/color]" % [int(card.get("attack", 0)), int(card.get("hp", 0))]
		"weapon": return "[color=#ff7777]%d[/color]" % int(card.get("attack", 0))
		"shield":
			if bool(card.get("presentation_equipment", false)):
				var count := maxi(0, int(card.get("charges", 1)))
				var value := "∞" if _has_skill(card, "blockwithcharge") or _has_skill(card, "evade100") else str(int(card.get("block", 0)))
				return ("[color=white]%dx | [/color]" % count if count > 1 or _has_skill(card, "losecharge") or _has_skill(card, "blockwithcharge") else "") + "[color=#82cfff]%s[/color]" % value
			var block := "[color=#82cfff]%d[/color]" % int(card.get("block", 0))
			return block + " [color=#77dd83]-1[/color]" if _has_skill(card, "firewall") else block
	return ""

static func _has_skill(card: Dictionary, needle: String) -> bool:
	var skills: Variant = card.get("skills", [])
	if skills is Dictionary:
		for event: Variant in skills:
			if needle in str(skills[event]).trim_prefix("v_"):
				return true
	elif skills is Array:
		for group: Variant in skills:
			if group is not Dictionary:
				continue
			for skill: Variant in group.get("skills", []):
				if skill is Dictionary and needle in str(skill.get("raw", skill.get("id", ""))).trim_prefix("v_"):
					return true
	return false

static func status_badge_bbcode(state: String, edge: int = 14) -> String:
	var element := state_pip_element(state)
	if element >= 0:
		return "[img=%dx%d]%s[/img] " % [edge, edge, pip_path(element)]
	return "[color=#%s]%s[/color] " % [state_color(state).to_html(false), escaped(state_pip_glyph(state))]

static func status_lines_bbcode(card: Dictionary, edge: int = 14) -> Array[String]:
	var result: Array[String] = []
	for entry: Dictionary in status_entries(card):
		result.append(status_badge_bbcode(str(entry.key), edge) + escaped(str(entry.label)))
	return result

static func ability_caption(card: Dictionary) -> String:
	if str(card.get("season", "")) == "s25" and not card.get("elements_adaptation",false) and not bool(card.get("hidden", false)):
		var runtime: Dictionary = card.get("s25", {})
		if runtime.has("stance") and not card.get("elements_adaptation",false):
			return "%s · %s · %d left" % ["DEF" if int(runtime.stance) == 1 else "ATK", str(runtime.get("damage_element", "")), int(runtime.get("actions_remaining", 0))]
		return str(card.get("source_class", card.get("kind", ""))).capitalize()
	if bool(card.get("hidden", false)):
		return ""
	var abilities: Variant = card.get("abilities", [])
	if abilities is Array:
		var preferred: Array[Dictionary] = []
		for ability: Dictionary in abilities:
			if str(ability.get("event", "")).to_lower() in ["cast", "active"]:
				preferred.append(ability)
		if preferred.is_empty() and not abilities.is_empty():
			preferred.append(abilities[0])
		if not preferred.is_empty():
			var labels: Array[String] = []
			for name: Variant in preferred[0].get("names", []):
				if not str(name).is_empty() and str(name) not in labels:
					labels.append(str(name))
			if not labels.is_empty():
				var show_named_cost := has_cast(card) and int(card.get("cast_cost", 0)) > 0
				return (cost_bbcode(card, true) + " " if show_named_cost else "") + escaped(" / ".join(labels))
	var skills: Variant = card.get("skills", [])
	var names: Array[String] = []
	if skills is Dictionary:
		for event: Variant in skills:
			if str(skills[event]).strip_edges().is_empty():
				continue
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
		return "Voodoo · Passive" if "voodoo" in card.get("flags", []) else ""
	var skill_id := names[0].get_slice(" ", 0).trim_prefix("v_")
	var caption := str({"poisonfoe": "Poison", "quanta": "Generate", "cold": "Freeze", "firewall": "Burn", "ownplay": "On play"}.get(skill_id, skill_id.replace("_", " ").capitalize()))
	if caption.begins_with("Pillar") or caption.begins_with("Pend"):
		caption = "Generate" if caption.begins_with("Pillar") else "Pendulum"
	var show_cost := has_cast(card) and int(card.get("cast_cost", 0)) > 0
	return (cost_bbcode(card, true) + " " if show_cost else "") + escaped(caption)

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
		var statuses := status_lines_bbcode(card, 28)
		if not statuses.is_empty():
			label.text += "\n[color=#ddcc99]%s[/color]" % "\n".join(statuses)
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
	for entry: Dictionary in status_entries(card):
		result.append(str(entry.label))
	return result

static func status_entries(card: Dictionary) -> Array[Dictionary]:
	if str(card.get("season", "")) == "s25" and not bool(card.get("hidden", false)):
		return _s25_status_entries(card)
	if bool(card.get("hidden", false)):
		return []
	var entries: Array[Dictionary] = []
	if bool(card.get("flooded", false)):
		entries.append({"key": "aquatic", "label": "Flood danger: this creature will drown after attacking unless protected" if bool(card.get("flooding_danger", false)) else "Flooded position: this creature is protected from drowning"})
	var status: Dictionary = card.get("status", {}) if card.get("status", {}) is Dictionary else {}
	for key: String in ["poison", "frozen", "delayed", "adrenaline", "dive", "lives", "neuro",
		"sosa", "steam", "storedpower", "nova", "nova2", "gpull", "mode", "shardgolem"]:
		var value := int(card.get(key, status.get(key, 0)))
		if value != 0:
			entries.append({"key": key, "label": state_label(key, value)})
	var flags: Variant = card.get("flags", [])
	for flag: String in ["burrowed", "immaterial", "momentum", "airborne", "aquatic", "nocturnal",
		"poisonous", "ranged", "gravity_pull", "reflective", "cloak", "aflatoxin", "neuro", "psionic",
		"patience", "appeased", "drawlock", "golem", "mutant", "precognition",
		"protectdeck", "ready", "sabbath", "sanctuary", "tunnel", "vindicated", "bug"]:
		if bool(card.get(flag, status.get(flag, false))) or flags is Array and flag in flags:
			if flag == "neuro" and int(card.get("neuro", status.get("neuro", 0))) != 0:
				continue
			entries.append({"key": flag, "label": flag.capitalize()})
	return entries

## Classification is native rule metadata, not an inference from trigger timing.
## Older payloads can still distinguish activated and automatic skills without
## claiming that every automatic trigger survives Lobotomize.
static func ability_classification(ability: Dictionary) -> String:
	var category := str(ability.get("classification", ""))
	if category in ["active", "passive", "triggered"]: return category
	return "active" if str(ability.get("event", "")).to_lower() in ["cast", "active"] else "triggered"

static func inspection_status_label(key: String) -> String:
	return str({"casts": "Casts", "charges": "Charges", "storedpower": "Stored power", "swarmhp": "Swarm HP", "nova2": "Supernova count", "gpull": "Gravity Pull", "castele": "Activation element", "sosa": "Soul Catcher reversal", "neuro": "Neurotoxin"}.get(key, key.replace("_", " ").capitalize()))

static func inspection_effects(card: Dictionary) -> Array[Dictionary]:
	if str(card.get("season", "")) == "s25" and not bool(card.get("hidden", false)):
		return _s25_inspection_effects(card)
	var rows: Array[Dictionary] = []
	if bool(card.get("hidden", false)): return rows
	var live := int(card.get("uid", 0)) > 0 and not bool(card.get("presentation_in_hand", false))
	var kind := str(card.get("kind", ""))
	if kind in ["creature", "weapon"]:
		rows.append({"category":"STAT","label":"ATK","detail":str(int(card.get("attack",0))),"value":str(int(card.get("attack",0)))})
		rows.append({"category":"STAT","label":"Max ATK","detail":str(int(card.full_attack)) if card.has("full_attack") else "—","value":str(int(card.full_attack)) if card.has("full_attack") else "—"})
	if kind == "creature":
		rows.append({"category":"STAT","label":"HP","detail":str(int(card.get("hp",0))),"value":str(int(card.get("hp",0)))})
		rows.append({"category":"STAT","label":"Max HP","detail":str(int(card.get("max_hp",card.get("hp",0)))),"value":str(int(card.get("max_hp",card.get("hp",0))))})
	if kind == "shield": rows.append({"category": "DEFENSE", "label": "Block", "detail": str(card.get("block", 0))})
	var represented: Dictionary = {}
	for entry: Dictionary in status_entries(card):
		var key := str(entry.key)
		represented[key] = true
		var effect := {"category": "STATUS", "label": inspection_status_label(key), "detail": str(entry.label)}
		if key in ["frozen", "delayed"]:
			effect.turns = int(card.get(key, card.get("status", {}).get(key, 0)))
		rows.append(effect)
	# Native status/flag vocabularies can grow without silently dropping inspection
	# data. Structural/cost fields already displayed on the portrait are excluded.
	var status: Dictionary = card.get("status", {}) if card.get("status", {}) is Dictionary else {}
	var structural := ["card", "cost", "costele", "cast", "castele", "atk", "hp", "maxhp"]
	var keys := status.keys(); keys.sort()
	for raw: Variant in keys:
		var key := str(raw)
		if key in structural or represented.has(key) or int(status[key]) == 0: continue
		rows.append({"category": "STATUS", "label": inspection_status_label(key), "detail": str(status[key])})
	for raw: Variant in card.get("flags", []):
		var key := str(raw)
		if key == "voodoo" or represented.has(key): continue
		rows.append({"category": "TYPE", "label": inspection_status_label(key), "detail": "Trait"})
	for ability: Dictionary in card.get("abilities", []):
		var names: Array[String] = []
		for name: Variant in ability.get("names", []): names.append(str(name))
		if names.is_empty(): continue
		var category := ability_classification(ability)
		var detail := str(ability.get("text", ""))
		if category == "passive": detail += "\nLobotomize does not remove this passive."
		rows.append({"category": category.to_upper(), "label": " / ".join(names), "detail": escaped(detail)})
	if "voodoo" in card.get("flags", []):
		rows.append({"category": "PASSIVE", "label": "Voodoo", "detail": "Relays nonlethal damage, poison, freeze and delay. Lobotomize does not remove Voodoo."})
	if live:
		rows.append({"category": "ABILITY", "label": "Ready", "value": "Yes" if bool(card.get("can_activate", false)) else "No", "detail": "Yes" if bool(card.get("can_activate", false)) else "No"})
	for row: Dictionary in rows:
		var category := str(row.get("category",""))
		if category in ["ACTIVE","PASSIVE","TRIGGERED"]:
			row.compact_label = "Passive" if category == "PASSIVE" else str(row.label)
			row.value = str(row.label) if category == "PASSIVE" else "On"
		elif category == "TYPE": row.value = "On"
		elif category == "STATUS":
			row.value = str(row.detail).trim_prefix(str(row.label)).strip_edges()
			if row.value.is_empty(): row.value = "On"
		elif not row.has("value"): row.value = str(row.detail).replace("Current ","").replace("maximum ","max ").replace("printed ","print ")

	return rows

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

static func make_definition(card: Dictionary, include_art := true) -> CardDefinition:
	# Compatibility for shared APIs that still key catalogues or effect pickers by CardDefinition.
	# This is presentation metadata only; callers must not register or play it in a TCG match.
	var definition := CardDefinition.new()
	definition.id = StringName(str(card.get("id", ""))) if not bool(card.get("hidden", false)) else &""
	definition.card_name = "" if bool(card.get("hidden", false)) else str(card.get("name", "Unknown card"))
	var kind := str(card.get("kind", "creature"))
	definition.card_class = {
		"creature": Constants.CardClass.MINION,
		"weapon": Constants.CardClass.GEAR,
		"shield": Constants.CardClass.GEAR,
		"spell": Constants.CardClass.SPECIAL,
		"permanent": Constants.CardClass.SPECIAL,
		"pillar": Constants.CardClass.SPECIAL,
	}.get(kind, Constants.CardClass.SPECIAL)
	if str(card.get("season", "")) == "s25":
		definition.card_class = {"ICON": Constants.CardClass.ICON, "MINION": Constants.CardClass.MINION, "GEAR": Constants.CardClass.GEAR, "SPECIAL": Constants.CardClass.SPECIAL}.get(str(card.get("source_class", "")), definition.card_class)
	definition.subclass = kind.capitalize()
	definition.hp = int(card.get("max_hp", card.get("hp", 1)))
	definition.attack = int(card.get("attack", 0))
	definition.defense = 0
	definition.speed = 0
	definition.art_battle = card_art(card) if include_art else null
	definition.art_thumbnail = definition.art_battle
	definition.art_focus = card_focus(card)
	var ability := CardAbility.new()
	ability.ability_name = rules_heading(card)
	ability.description = rules_text(card)
	ability.use_proc_standard = false
	definition.attack_ability = ability
	if str(card.get("season", "")) == "s25":
		_apply_s25_definition(definition, card)
	definition.set_meta("iconic_elements", card.duplicate())
	return definition

static func make_instance(card: Dictionary) -> TCGCardInstance:
	# Legacy bridge for shared widgets whose public contract still requires a runtime instance.
	var definition := make_definition(card)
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

## Target colors describe the active Cast effect, independent of the target's owner.
## Neutral selection/activation keeps the same gold as the core board.
static func targeting_color(source: Dictionary, target: Dictionary = {}) -> Color:
	var damage := ["lightning", "snipe", "swave", "v_firebolt", "v_icebolt",
		"v_drainlife", "v_storm", "dryspell", "poison", "poisonfoe", "aflatoxin", "virusinfect", "rage"]
	var buffs := ["bless", "growth", "adrenaline", "platearmor", "wisdom", "momentum",
		"enchant", "quint", "purify", "mend", "v_heal", "v_endow", "v_readiness",
		"v_improve", "v_bblood", "v_dshield", "v_divinity", "v_stoneform", "mitosisspell", "gpullspell"]
	var skills: Array[String] = []
	# Catalogue skills are structured arrays. Live native cards instead provide a
	# dictionary of event prose; their current Cast identities come from abilities.
	var authored_skills: Variant = source.get("skills", [])
	if authored_skills is Array:
		for group: Dictionary in authored_skills:
			if str(group.get("event", "")).to_lower() in ["cast", "active"] and not group.get("skills", []).is_empty():
				for skill: Dictionary in group.get("skills", []):
					skills.append(str(skill.get("id", "")))
	# Runtime instances can gain a different activation (mutation, copied abilities).
	for ability: Dictionary in source.get("abilities", []):
		if str(ability.get("event", "")).to_lower() == "cast":
			skills.clear()
			for name: String in ability.get("names", []):
				var normalized := name.to_lower().replace(" ", "")
				for candidate: String in damage + buffs + ["v_holylight"]:
					var aliases := {"swave": "shockwave", "gpullspell": "gravitypull", "v_bblood": "basiliskblood"}
					if str(aliases.get(candidate, candidate.trim_prefix("v_"))) == normalized:
						skills.append(candidate)
	for skill: String in skills:
		if skill in damage:
			return Color("ff7777")
		if skill == "v_holylight":
			return Color("ff7777") if "nocturnal" in target.get("flags", []) else Color("77dd83")
	for skill: String in skills:
		if skill in buffs:
			return Color("77dd83")
	return PLAYABLE_GOLD

static func _s25_status_entries(card: Dictionary) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for key:String in ["poison","frozen","delayed"]:
		var count:int=int(card.get(key,0))
		if count!=0:entries.append({"key":key,"label":state_label(key,count)})
	var runtime: Dictionary = card.get("s25", {})
	var body: Dictionary = card.get("body_profile", {})
	if str(card.get("kind", "")) == "creature":
		entries.append({"key":"s25_life","label":"Life: " + str(runtime.get("life", card.get("life", "Living")))})
		entries.append({"key":"s25_armor","label":"Armor: %d" % int(runtime.get("armor", body.get("armor", 0)))})
		entries.append({"key":"s25_speed","label":"Speed: %d" % int(runtime.get("speed", body.get("speed", 0)))})
		if runtime.has("stance"):
			entries.append({"key":"s25_stance","label":"Stance: " + ("Defense" if int(runtime.stance) == 1 else "Attack")})
			entries.append({"key":"s25_actions","label":"Actions: %d remaining / %d spent" % [int(runtime.get("actions_remaining", 0)), int(runtime.get("actions_spent", 0))]})
		if bool(runtime.get("sleeping", false)): entries.append({"key":"s25_sleep","label":"Sleeping until next owner start"})
		if bool(runtime.get("frost_freeze", false)): entries.append({"key":"s25_freeze","label":"Frozen by Frost"})
	for key: String in ["overheal", "overshield", "kill_attack"]:
		if int(runtime.get(key, 0)) > 0: entries.append({"key":"s25_" + key,"label":"%s: %d" % [key.capitalize(), int(runtime[key])]})
	for element: String in ["Fire", "Frost", "Storm", "Poison", "Hex", "Shred", "Bleed"]:
		var amount: int = int(runtime.get("pips", {}).get(element, 0))
		if amount > 0: entries.append({"key":"s25_" + element.to_lower(),"label":"%s: %d" % [element, amount]})
	return entries

static func _s25_inspection_effects(card: Dictionary) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for entry: Dictionary in _s25_status_entries(card): rows.append({"category":"STATUS","label":str(entry.label).get_slice(":", 0),"detail":str(entry.label),"value":str(entry.label).get_slice(":", 1).strip_edges()})
	var body: Dictionary = card.get("body_profile", {})
	for role: String in ["attack_ability", "defense_ability", "passive_ability"]:
		var ability: Variant = body.get(role)
		if not ability is Dictionary: continue
		var label: String = {"attack_ability":"Ability" if card.get("elements_adaptation",false) else "Attack stance","defense_ability":"Defense stance","passive_ability":"Passive"}[role]
		var value: String = "%s · %s · %s" % [str(ability.get("element", "")), str(ability.get("attack_type", "")), str(ability.get("keyword", ""))]
		rows.append({"category":"PASSIVE" if role == "passive_ability" else "ACTIVE","label":label,"value":value,"detail":value})
	var gear: Dictionary = card.get("gear_profile", {})
	if not gear.is_empty():
		rows.append({"category":"TYPE","label":"Gear slot","value":str(gear.get("slot", "")),"detail":str(gear.get("slot", ""))})
		for key: String in ["attack", "hp", "armor", "speed"]:
			rows.append({"category":"STAT","label":key.capitalize(),"value":str(gear.get(key, 0)),"detail":str(gear.get(key, 0))})
	return rows

static func _s25_ability(raw: Variant, label: String, text: String) -> CardAbility:
	if not raw is Dictionary: return null
	var ability := CardAbility.new()
	ability.ability_name = label
	ability.description = text
	ability.keyword = StringName(str(raw.get("keyword", "")))
	ability.attack_type = {"MELEE":Constants.AttackType.MELEE,"RANGED":Constants.AttackType.RANGED,"SPELL":Constants.AttackType.SPELL}.get(str(raw.get("attack_type", "MELEE")), Constants.AttackType.MELEE)
	var elements = preload("res://mods/iconic_elements/scripts/seasons/s25_effects.gd").ELEMENTS
	ability.element = int(elements.get(str(raw.get("element", raw.get("damage_element", "NONE"))), Constants.ElementType.NONE))
	for key: String in ["damage_modifier","shield_modifier","speed_modifier","health_modifier","keyword_value","elemental_chance","elemental_chance_bonus","stack_count","damage_pattern","area_radius","fan_width","sweep_distance","sweep_decay"]:
		if raw.has(key): ability.set(key, int(raw[key]))
	for key: String in ["overheals","use_proc_standard","elemental_stack_immunity"]:
		if raw.has(key): ability.set(key, bool(raw[key]))
	for element: String in raw.get("elemental_resistances", []):
		ability.elemental_resistances.append(int(elements.get(element, Constants.ElementType.NONE)))
	return ability

static func _apply_s25_definition(definition: CardDefinition, card: Dictionary) -> void:
	var body: Dictionary = card.get("body_profile", {})
	var runtime: Dictionary = card.get("s25", {})
	definition.season = Constants.Season.S25
	definition.rarity = clampi(int(card.get("source_rarity", 0)), 0, 3)
	definition.living_type = {"LIVING":Constants.LivingType.LIVING,"UNDEAD":Constants.LivingType.UNDEAD,"MECH":Constants.LivingType.MECH}.get(str(runtime.get("life", card.get("life", "LIVING"))).to_upper(), Constants.LivingType.LIVING)
	var factions: Dictionary = {1:Constants.GuildFaction.BARDS_COLLEGE,2:Constants.GuildFaction.SHADOW_LEGION,3:Constants.GuildFaction.TRASHFIGHTERS,4:Constants.GuildFaction.IMPERIAL_LEGION,5:Constants.GuildFaction.GOURMET_GUILD,6:Constants.GuildFaction.MAGES_GUILD}
	definition.faction = int(factions.get(int(card.get("source_faction", 0)), Constants.GuildFaction.IMPERIAL_LEGION))
	definition.defense = int(runtime.get("armor", body.get("armor", 0)))
	definition.speed = int(runtime.get("speed", body.get("speed", 0)))
	definition.subclass = str(body.get("subclass", card.get("source_class", ""))).capitalize()
	var text := rules_text(card)
	if not body.is_empty():
		definition.attack_ability = _s25_ability(body.get("attack_ability"), "Attack stance", text)
		definition.defense_ability = _s25_ability(body.get("defense_ability"), "Defense stance", text)
		definition.passive_ability = _s25_ability(body.get("passive_ability"), "Passive", text)
		for keyword: String in body.get("bare_keywords", []): definition.keywords.append(StringName(keyword))
	elif card.get("gear_profile") is Dictionary:
		definition.gear_ability = _s25_ability(card.gear_profile, "Gear", text)
		definition.attack_ability = definition.gear_ability
	elif card.get("special_profile") is Dictionary:
		definition.special_ability = _s25_ability(card.special_profile, "Special", text)
		definition.attack_ability = definition.special_ability
