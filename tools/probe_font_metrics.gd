extends Node

## Does installing the symbol fallbacks change the default font's METRICS?
##
## Font.fallbacks is not a free addition: TextServer resolves ascent/descent across the whole chain,
## so a fallback face with taller vertical metrics silently makes every Label in the game taller —
## which inflates every container's minimum size and can push a layout off the screen. This measures
## the base font before and after, and a representative Label's minimum size with it.

func _ready() -> void:
	var f: Font = ThemeDB.fallback_font
	# UIThemeMgr already installed them at boot, so strip them back off to get a true baseline.
	var installed: Array[Font] = []
	installed.assign(f.fallbacks)
	f.fallbacks = []
	_dump("NO fallbacks  ", f)
	f.fallbacks = installed
	_dump("WITH fallbacks", f)
	for face: Font in installed:
		var one: Array[Font] = [face]
		f.fallbacks = one
		_dump("only %-22s" % face.get_font_name(), f)

	# The check that matters: installing the fallbacks must not move the line box by a single pixel.
	# If it does, every Label in the game grows with it and menus overflow their viewport.
	f.fallbacks = []
	var base: PackedFloat32Array = _metrics(f)
	f.fallbacks = installed
	var withfb: PackedFloat32Array = _metrics(f)
	var same: bool = true
	for i: int in base.size():
		if not is_equal_approx(base[i], withfb[i]):
			same = false
	print("RESULT: %s" % ("PASS — fallbacks are metric-neutral" if same
		else "FAIL — fallbacks change the line box; re-run tools/build_symbol_fonts.py"))
	get_tree().quit(0 if same else 1)


## ascent/descent/height at every size the UI actually uses, flattened for comparison.
func _metrics(f: Font) -> PackedFloat32Array:
	var out: PackedFloat32Array = PackedFloat32Array()
	for s: int in [12, 14, 16, 18, 20, 24, 28, 32, 40, 48, 72, 108]:
		out.append(f.get_ascent(s))
		out.append(f.get_descent(s))
		out.append(f.get_height(s))
	return out

func _dump(label: String, f: Font) -> void:
	var sizes: PackedInt32Array = [14, 18, 24, 32]
	var parts: PackedStringArray = PackedStringArray()
	for s: int in sizes:
		parts.append("%d:asc=%.1f desc=%.1f h=%.1f" % [s, f.get_ascent(s), f.get_descent(s), f.get_height(s)])
	print("%s  fallbacks=%d  %s" % [label, f.fallbacks.size(), " | ".join(parts)])
	var lbl: Label = Label.new()
	lbl.text = "CAMPAIGN"
	lbl.add_theme_font_size_override("font_size", 24)
	add_child(lbl)
	print("    Label(24) min size = %s" % str(lbl.get_combined_minimum_size()))
	lbl.queue_free()
