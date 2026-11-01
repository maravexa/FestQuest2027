extends RefCounted
## Reused native vector icon: avoids system-font fallback for hundreds of catalogue controls.
static var _texture:Texture2D
static func texture()->Texture2D:
	if _texture==null:
		var image:=Image.new()
		if image.load_svg_from_string(SVG)==OK:_texture=ImageTexture.create_from_image(image)
	return _texture
const SVG := '<svg xmlns="http://www.w3.org/2000/svg" width="32" height="32" viewBox="0 0 64 64"><path fill="white" fill-rule="evenodd" d="M 53.000 32.000 L 58.481 37.267 L 56.945 42.332 L 49.461 43.667 L 46.849 46.849 L 47.000 54.450 L 42.332 56.945 L 36.097 52.596 L 32.000 53.000 L 26.733 58.481 L 21.668 56.945 L 20.333 49.461 L 17.151 46.849 L 9.550 47.000 L 7.055 42.332 L 11.404 36.097 L 11.000 32.000 L 5.519 26.733 L 7.055 21.668 L 14.539 20.333 L 17.151 17.151 L 17.000 9.550 L 21.668 7.055 L 27.903 11.404 L 32.000 11.000 L 37.267 5.519 L 42.332 7.055 L 43.667 14.539 L 46.849 17.151 L 54.450 17.000 L 56.945 21.668 L 52.596 27.903 Z M 42 32 A 10 10 0 1 0 22 32 A 10 10 0 1 0 42 32 Z"/></svg>'
