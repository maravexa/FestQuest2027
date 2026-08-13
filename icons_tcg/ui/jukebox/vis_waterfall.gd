## VisWaterfall — the spectrogram: frequency across, time down, energy as colour.
##
## The only visualisation here with MEMORY. Everything else draws this frame; this one keeps the
## last few seconds of spectrum and scrolls it, so a phrase leaves a visible trail — the structure
## of a track (the bass line, the hats, where the drop is) is readable in a way an instantaneous
## display can never show.
##
## It is drawn as ONE stretched texture rather than a grid of rects. The history is HISTORY rows of
## BAND_COUNT pixels, which as rectangles would be thousands of draw commands a frame; as an image
## it is one upload of a few kilobytes and a single textured quad. The image is kept as a raw
## PackedByteArray and rebuilt by dropping the oldest row and appending the newest, which is the
## cheapest way to scroll — there is no partial-upload path for a texture, so a shifted buffer costs
## the same as an unshifted one.
extends JukeboxVisualizer

## Rows of history. At 60 Hz this is ~2.7 s, enough to show a bar of music at most tempos without
## the rows becoming too thin to see once stretched.
const HISTORY: int = 160

## Bytes per pixel in the RGBA8 image the texture is built from.
const CHANNELS: int = 4

## Gain applied across the spectrum, 1.0 at the bass end rising to this at the treble end. Music is
## pink — energy falls off with frequency — so without a tilt the top two thirds of a spectrogram of
## real music is empty and the bottom third is saturated.
const TREBLE_TILT: float = 2.6

## Contrast curve applied after the tilt. Above 1.0 it pushes the quiet majority down towards black,
## which is what separates the ridges (the notes) from the floor (everything else). A spectrogram
## that is bright everywhere shows nothing: the information is in the CONTRAST, not the level.
const ENERGY_GAMMA: float = 1.8

## Width of the image, learned from the first feed (the panel's BAND_COUNT). 0 until then.
var _width: int = 0
var _pixels: PackedByteArray = PackedByteArray()
var _image: Image = null
var _texture: ImageTexture = null


func push_analysis(new_bands: PackedFloat32Array, new_samples: PackedFloat32Array, new_peak: float) -> void:
	var count: int = new_bands.size()
	if count > 0 and count != _width:
		_resize(count)
	if _width > 0:
		_scroll(new_bands)
	super.push_analysis(new_bands, new_samples, new_peak)


## (Re)allocates the history for a spectrum of `width` bands, starting empty.
func _resize(width: int) -> void:
	_width = width
	_pixels = PackedByteArray()
	_pixels.resize(_width * HISTORY * CHANNELS)
	_pixels.fill(0)
	_image = Image.create_from_data(_width, HISTORY, false, Image.FORMAT_RGBA8, _pixels)
	_texture = ImageTexture.create_from_image(_image)


## Drops the oldest row off the top and writes this frame's spectrum as the new bottom row.
func _scroll(new_bands: PackedFloat32Array) -> void:
	var row_bytes: int = _width * CHANNELS
	var row := PackedByteArray()
	row.resize(row_bytes)
	for i: int in _width:
		var tilt: float = lerpf(1.0, TREBLE_TILT, float(i) / float(maxi(_width - 1, 1)))
		var energy: float = pow(clampf(new_bands[i] * tilt, 0.0, 1.0), ENERGY_GAMMA)
		var colour: Color = palette_at(energy)
		var offset: int = i * CHANNELS
		row[offset] = int(clampf(colour.r, 0.0, 1.0) * 255.0)
		row[offset + 1] = int(clampf(colour.g, 0.0, 1.0) * 255.0)
		row[offset + 2] = int(clampf(colour.b, 0.0, 1.0) * 255.0)
		# Energy drives ALPHA as well as colour, so a quiet row is transparent rather than a band of
		# flat palette-dim — the stage reads through where there is nothing to show.
		row[offset + 3] = int(clampf(energy * colour.a, 0.0, 1.0) * 255.0)

	_pixels = _pixels.slice(row_bytes)
	_pixels.append_array(row)
	# Rebuilt rather than mutated: Image has no "replace my data" call, and create_from_data on a
	# few kilobytes is cheaper than the per-pixel set_pixel loop it replaces.
	_image = Image.create_from_data(_width, HISTORY, false, Image.FORMAT_RGBA8, _pixels)
	_texture.update(_image)


func _draw() -> void:
	if _texture == null or size.x <= 0.0 or size.y <= 0.0:
		return
	draw_texture_rect(_texture, Rect2(Vector2.ZERO, size), false)
	# A hairline under the newest row, so the "now" edge is obvious and the display reads as
	# scrolling away from the present rather than as an arbitrary block of colour.
	draw_line(Vector2(0.0, size.y - 1.0), Vector2(size.x, size.y - 1.0), accent, 1.0, false)
