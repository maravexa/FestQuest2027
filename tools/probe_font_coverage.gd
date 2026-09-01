extends Node

## Which glyphs the engine's default UI font actually has.
##
## On desktop a missing glyph is quietly borrowed from a system font (TextServer's system fallback).
## A browser tab has no system fonts, so the same glyph renders as a hex box instead — which is why
## this only shows up on the web build. This lists what the default font is missing, so the symbol
## fallback font can be subset to exactly that set and nothing more.

func _ready() -> void:
	UISymbolFont.install()
	var f: Font = ThemeDB.fallback_font
	print("default font: %s" % (f.get_font_name() if f else "<none>"))
	# Codepoint list produced by the scan in the shell alongside this probe — one decimal per line.
	var glyphs: PackedInt32Array = PackedInt32Array()
	var f2: FileAccess = FileAccess.open("user://glyphs.txt", FileAccess.READ)
	if f2 == null:
		print("no user://glyphs.txt"); get_tree().quit(); return
	for line: String in f2.get_as_text().split("\n", false):
		glyphs.append(int(line.strip_edges()))
	var missing: Array[String] = []
	var have: Array[String] = []
	for cp: int in glyphs:
		var s: String = char(cp)
		# Ask through the fallback chain, not just the base face — that is what the UI actually
		# resolves against once UISymbolFont.install() has run.
		if UISymbolFont.can_render(cp):
			have.append("U+%04X %s" % [cp, s])
		else:
			missing.append("U+%04X %s" % [cp, s])
	print("HAVE (%d): %s" % [have.size(), ", ".join(have)])
	print("MISSING (%d): %s" % [missing.size(), ", ".join(missing)])
	get_tree().quit()
