extends RefCounted
## Density is an explicit host input, never inferred from raw physical DPI.
var platform_density := 1.0
var density_source := "desktop reference (not verified Android dp)"
var ui_scale := 1.0
var text_scale := 1.0
var insets_px := Vector4.ZERO # left, top, right, bottom; host supplies safe/keyboard union
func pixels_per_unit() -> float: return maxf(0.25, platform_density * ui_scale)
func to_units(pixels: Vector2) -> Vector2: return pixels / pixels_per_unit()
func to_pixels(units: Vector2) -> Vector2: return units * pixels_per_unit()
func report(window: Window) -> Dictionary:
	return {"token_version":1, "window_px":str(window.size), "viewport_units":str(window.get_visible_rect().size), "density":platform_density, "density_source":density_source, "ui_scale":ui_scale, "text_scale":text_scale, "pixels_per_unit":pixels_per_unit(), "reported_dpi_informational":DisplayServer.screen_get_dpi(), "insets_px":str(insets_px)}
