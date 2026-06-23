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
