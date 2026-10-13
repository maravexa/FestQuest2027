extends RefCounted
## Gradient and transparent-sigil compositor shared by core factions and Original elements.

const COLOR_KEYS := ["primary", "alt", "highlight", "lowlight"]

static func make_texture(config: Dictionary, mark_crop: bool, fallback: Texture2D) -> Texture2D:
	const EDGE := 256
	var image := Image.create(EDGE, EDGE, false, Image.FORMAT_RGBA8)
	image.fill(Color.TRANSPARENT)
	var colors: Array[Color] = []
	var selected: Array = config.get("gradient_stops", ["primary", "alt"])
	for key: String in selected:
		if key not in COLOR_KEYS:
			continue
		colors.append(Color.from_string(str(config.get(key, "ffffff")), Color.WHITE))
	if colors.is_empty():
		colors.append(Color.from_string(str(config.get("primary", "ffffff")), Color.WHITE))
	var direction := str(config.get("gradient", "diagonal"))
	for y in EDGE:
		for x in EDGE:
			var uv := Vector2((x + 0.5) / EDGE, (y + 0.5) / EDGE)
			var centered := uv - Vector2(0.5, 0.5)
			if not mark_crop and centered.length_squared() > 0.25:
				continue
			var t := _gradient_amount(uv, direction)
			image.set_pixel(x, y, _sample_gradient(colors, t))
	var custom_path := str(config.get("sigil_path", ""))
	var custom_sigil := not custom_path.is_empty() and (FileAccess.file_exists(custom_path) or ResourceLoader.exists(custom_path))
	var sigil := _sigil_image(custom_path, fallback)
	if sigil != null and not sigil.is_empty():
		var scale := clampf(float(config.get("mark_scale" if mark_crop else "orb_scale", 0.75)), 0.2, 1.5)
		var target := maxi(1, roundi(EDGE * scale))
		sigil.resize(target, target, Image.INTERPOLATE_LANCZOS)
		# Complete fallback orbs retain their color; explicit PNG/SVG sigils
		# (bundled templates or uploads) take the selected tint.
		if custom_sigil:
			var tint := _sigil_color(config)
			for y in sigil.get_height():
				for x in sigil.get_width():
					var source := sigil.get_pixel(x, y)
					sigil.set_pixel(x, y, Color(tint.r, tint.g, tint.b, source.a * tint.a))
		var origin := Vector2i((EDGE - sigil.get_width()) / 2, (EDGE - sigil.get_height()) / 2)
		image.blend_rect(sigil, Rect2i(Vector2i.ZERO, sigil.get_size()), origin)
	return ImageTexture.create_from_image(image)


static func _gradient_amount(uv: Vector2, direction: String) -> float:
	var centered := uv - Vector2(0.5, 0.5)
	match direction:
		"diagonal_reverse": return clampf((uv.x + 1.0 - uv.y) * 0.5, 0.0, 1.0)
		"horizontal": return uv.x
		"vertical": return uv.y
		"radial": return clampf(centered.length() * 1.41421356, 0.0, 1.0)
		"square": return clampf(maxf(absf(centered.x), absf(centered.y)) * 2.0, 0.0, 1.0)
		"diamond": return clampf(absf(centered.x) + absf(centered.y), 0.0, 1.0)
		_: return clampf((uv.x + uv.y) * 0.5, 0.0, 1.0)


static func _sample_gradient(colors: Array[Color], amount: float) -> Color:
	if colors.size() == 1:
		return colors[0]
	var scaled := clampf(amount, 0.0, 1.0) * float(colors.size() - 1)
	var index := mini(colors.size() - 2, int(floorf(scaled)))
	return colors[index].lerp(colors[index + 1], scaled - index)


static func _sigil_image(custom_path: String, fallback: Texture2D) -> Image:
	if custom_path.begins_with("res://") and ResourceLoader.exists(custom_path):
		var texture := load(custom_path) as Texture2D
		if texture != null:
			return texture.get_image()
	var result := Image.new()
	if not custom_path.is_empty() and FileAccess.file_exists(custom_path) and result.load(custom_path) == OK:
		return result
	if fallback == null:
		return null
	return fallback.get_image()


static func _sigil_color(config: Dictionary) -> Color:
	var choice := str(config.get("sigil_color", "highlight"))
	if choice in COLOR_KEYS:
		return Color.from_string(str(config.get(choice, "ffffff")), Color.WHITE)
	if choice == "black":
		return Color.BLACK
	if choice == "white":
		return Color.WHITE
	return Color.from_string(str(config.get("custom_sigil_color", "ffffff")), Color.WHITE)


