## ColorUtil — small, dependency-free colour helpers shared by the card-tooling UIs.
## All methods are static so this can be used without instantiation (mirrors MenuStyle).
##
## Several editor screens carried private copies of these, each tuned with its own threshold /
## lighten amount; centralising the maths while keeping that tuning explicit via parameters means
## every call site keeps its exact prior behaviour.
class_name ColorUtil


## Perceptual luminance (0..1) using the classic 0.299/0.587/0.114 weighting — used to pick a
## contrasting border or decide when a colour is "dark". (Distinct from Color.get_luminance()'s
## Rec.709 weights, which a couple of other screens use directly.)
static func luminance(c: Color) -> float:
	return c.r * 0.299 + c.g * 0.587 + c.b * 0.114


## Lifts a dark colour toward white so coloured TEXT stays legible on a dark face / popup, while
## leaving already-bright colours as their true hue. `threshold` is the luminance below which the
## colour is lifted; `lighten` is how far toward white it is pushed. Defaults match the card editor's
## dropdown text (the original private copy used 0.45 / 0.45).
static func readable_on_dark(c: Color, threshold: float = 0.45, lighten: float = 0.45) -> Color:
	return c.lightened(lighten) if luminance(c) < threshold else c


## Converts an sRGB colour to OKLab (L, a, b). OKLab is perceptually uniform, so a plain Euclidean
## distance in it tracks "how different do these look" far better than RGB distance does — which is
## what makes automatic "are these two series colours too alike?" checks trustworthy.
static func to_oklab(c: Color) -> Vector3:
	# sRGB -> linear.
	var r: float = _srgb_to_linear(c.r)
	var g: float = _srgb_to_linear(c.g)
	var b: float = _srgb_to_linear(c.b)
	# Linear sRGB -> LMS, cube-rooted.
	var l: float = pow(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b, 1.0 / 3.0)
	var m: float = pow(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b, 1.0 / 3.0)
	var s: float = pow(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b, 1.0 / 3.0)
	return Vector3(
		0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
		1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
		0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)


static func _srgb_to_linear(v: float) -> float:
	return v / 12.92 if v <= 0.04045 else pow((v + 0.055) / 1.055, 2.4)


## Perceptual distance between two colours: Euclidean distance in OKLab, ×100 (the ΔE scale used by
## the project's chart-palette checks). Rough guide: below ~15 two series colours are hard to tell
## apart at a glance; ~18+ reads as comfortably distinct.
static func perceptual_distance(a: Color, b: Color) -> float:
	return (to_oklab(a) - to_oklab(b)).length() * 100.0
