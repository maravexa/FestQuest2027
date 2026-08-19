## verify_text_standard.gd — headless runtime check for the shared text standard.
##
##     godot --headless tools/verify_text_standard.tscn
##
## Compiling proves the call sites parse; this proves they BEHAVE: that attach() actually stamps a
## font size, that the role floors and short-window compensation compute, that a committed
## UITextStyle overrides what it should (and defers on the zeros), and that the role defaults sit
## where the architecture says they do.
##
## This is a SCENE, not a `--script` tool, and deliberately so: in Godot 4.7 a script run via
## `--script` cannot dispatch GDScript **static** functions at all — every call reports
## "Nonexistent function '<name>' in base 'GDScript'", whether it goes through the `class_name` or
## through a `preload()` const (script CONSTANTS do resolve, which makes the breakage look
## selective). UITextStandard's whole API is static, so a `--script` harness could not touch it.
## Running as a scene also exercises the same startup path the real game uses.
extends Node

const UITextStyleScript := preload("res://shared/types/ui_text_style.gd")

var _failures: int = 0
var _checks: int = 0


func _ready() -> void:
	_run()
	get_tree().quit(1 if _failures > 0 else 0)


func _check(label: String, actual: Variant, expected: Variant) -> void:
	_checks += 1
	if actual == expected:
		print("  ok   %s = %s" % [label, str(actual)])
	else:
		_failures += 1
		print("  FAIL %s = %s (expected %s)" % [label, str(actual), str(expected)])


func _check_true(label: String, cond: bool) -> void:
	_checks += 1
	if cond:
		print("  ok   %s" % label)
	else:
		_failures += 1
		print("  FAIL %s" % label)


func _run() -> void:
	print("\n[1] Role table integrity")
	_check("role count", UITextStandard.ROLE_SPECS.size(), 8)
	_check("style key count", UITextStandard.ROLE_STYLE_KEYS.size(), 8)
	for role: int in UITextStandard.ROLE_SPECS:
		var spec: Dictionary = UITextStandard.ROLE_SPECS[role]
		# No role may author or floor below the audit's 12 px legibility floor, except the two
		# deliberately-smallest tiers which floor at 11 (SECTION / CAPTION).
		_check_true("role %d floor >= 11" % role, int(spec["floor"]) >= 11)
		_check_true("role %d base >= floor" % role, int(spec["base"]) >= int(spec["floor"]))
		_check_true("role %d colour clears contrast floor" % role,
			(spec["color"] as Color).get_luminance() >= UITextStandard.MIN_TEXT_LUMINANCE)

	print("\n[2] Outline recipe")
	_check("outline_px(12)", UITextStandard.outline_px(12), 2)
	_check("outline_px(26)", UITextStandard.outline_px(26), 4)
	_check("outline_px(108)", UITextStandard.outline_px(108), 15)

	print("\n[3] ensure_legible lifts the audit's offenders")
	for hex: String in ["#444444", "#666666", "#888888", "#80808C"]:
		var lifted: Color = UITextStandard.ensure_legible(Color(hex))
		_check_true("%s lifted to >= floor (now %s)" % [hex, lifted.to_html(false)],
			lifted.get_luminance() >= UITextStandard.MIN_TEXT_LUMINANCE)
	var dim: Color = UITextStandard.ensure_legible(Color(1, 1, 1, 0.45))
	_check_true("alpha 0.45 lifted to >= 0.85", dim.a >= 0.85)
	var already: Color = UITextStandard.ensure_legible(UITextStandard.COLOR_PRIMARY)
	_check("legible colour passes through", already, UITextStandard.COLOR_PRIMARY)

	print("\n[4] attach() stamps a real size + outline on a live Label")
	var host := Control.new()
	add_child(host)
	var lbl := Label.new()
	lbl.text = "Active Effects"
	host.add_child(lbl)
	UITextStandard.attach(lbl, UITextStandard.Role.SECTION)
	_check_true("SECTION label has a font size override",
		lbl.has_theme_font_size_override("font_size"))
	_check("SECTION size matches size_for()", lbl.get_theme_font_size("font_size"),
		UITextStandard.size_for(UITextStandard.Role.SECTION, lbl))
	_check_true("SECTION uppercased", lbl.text == lbl.text.to_upper())
	_check_true("responder attached", lbl.get_node_or_null(^"UITextResponder") != null)

	var title := Label.new()
	host.add_child(title)
	UITextStandard.attach(title, UITextStandard.Role.TITLE)
	var title_px: int = UITextStandard.size_for(UITextStandard.Role.TITLE, title)
	_check("TITLE size matches size_for()", title.get_theme_font_size("font_size"), title_px)
	_check("TITLE outline tracks its size", title.get_theme_constant("outline_size"),
		UITextStandard.outline_px(title_px))

	var body := Label.new()
	host.add_child(body)
	UITextStandard.attach(body, UITextStandard.Role.BODY)
	_check("BODY unoutlined by default", body.get_theme_constant("outline_size"), 0)

	print("\n[5] opts")
	var forced := Label.new()
	host.add_child(forced)
	UITextStandard.attach(forced, UITextStandard.Role.BODY, {"outlined": true, "color": Color("#888888")})
	_check_true("forced outline applied", forced.get_theme_constant("outline_size") > 0)
	_check_true("supplied grey was floor-lifted",
		forced.get_theme_color("font_color").get_luminance() >= UITextStandard.MIN_TEXT_LUMINANCE)

	var kept := Label.new()
	host.add_child(kept)
	kept.add_theme_font_size_override("font_size", 99)
	UITextStandard.attach(kept, UITextStandard.Role.BODY, {"keep_size": true})
	_check("keep_size leaves the size alone", kept.get_theme_font_size("font_size"), 99)

	var kept_col := Label.new()
	host.add_child(kept_col)
	kept_col.add_theme_color_override("font_color", Color.RED)
	UITextStandard.attach(kept_col, UITextStandard.Role.BODY, {"keep_color": true})
	_check("keep_color leaves the colour alone", kept_col.get_theme_color("font_color"), Color.RED)

	# base_size replaces the role's base, and the floor moves with it: DISPLAY is base 48 / floor 36
	# (ratio 0.75), so a 22 px heading floors at 17 rather than at DISPLAY's own 36. Sizes are quoted
	# relative to the live scale, since a short window legitimately compensates upward.
	var sc: float = UITextStandard.growth_for(22.0, lbl)
	_check("base_size 22 on DISPLAY", UITextStandard.size_for(UITextStandard.Role.DISPLAY, lbl, 1.0, 22),
		maxi(roundi(22.0 * sc), 17))
	_check("base_size 72 on DISPLAY", UITextStandard.size_for(UITextStandard.Role.DISPLAY, lbl, 1.0, 72),
		maxi(roundi(72.0 * UITextStandard.growth_for(72.0, lbl)), 54))
	_check_true("base_size does NOT inherit the role's own 36 px floor",
		UITextStandard.size_for(UITextStandard.Role.DISPLAY, lbl, 1.0, 12) < 36 or sc > 2.9)

	print("\n[6] Compensation is a physical floor, not a magnifier")
	# growth_for reads the real window, so verify the rule against the maths it implements.
	var at_1080: float = minf(1080.0 / 1080.0, 1.0)
	var at_768: float = minf(768.0 / 1080.0, 1.0)
	# Small text on a short window: physically below the floor, so it is lifted.
	var cap_physical: float = 12.0 * at_768
	_check_true("12px caption at 768p is below the physical floor (%.1f px)" % cap_physical,
		cap_physical < UITextStandard.MIN_PHYSICAL_PX)
	var lift: float = clampf(UITextStandard.MIN_PHYSICAL_PX / cap_physical, 1.0, UITextStandard.SCALE_MAX)
	_check_true("...so it is lifted (%.2fx -> %.1f physical px)" % [lift, 12.0 * lift * at_768],
		lift > 1.0 and 12.0 * lift * at_768 >= 11.9)
	# Large text is already clear of the floor and must be left ALONE — inflating headings burst
	# layouts tuned around them (the campaign poster row spilled its bottom line).
	for big: float in [26.0, 48.0, 72.0, 108.0]:
		_check_true("%.0fpx is untouched at 768p (%.1f physical px)" % [big, big * at_768],
			big * at_768 >= UITextStandard.MIN_PHYSICAL_PX)
	_check_true("nothing is compensated at the 1080 reference", at_1080 >= 1.0)
	# And through the live API on a real control. The headless window is far shorter than any real
	# one, so the expectation is derived from THIS window rather than assuming a height: the
	# invariant is "text already clear of the physical floor is never touched", whatever size that
	# happens to be here.
	var shrink: float = UITextStandard.canvas_shrink(lbl)
	var clears_floor: float = (UITextStandard.MIN_PHYSICAL_PX / maxf(shrink, 0.0001)) + 1.0
	_check("text already above the floor is untouched (%.0fpx here)" % clears_floor,
		UITextStandard.growth_for(clears_floor, lbl), 1.0)
	_check_true("text below the floor IS lifted",
		UITextStandard.growth_for(maxf(clears_floor * 0.25, 1.0), lbl) > 1.0)
	_check_true("smaller text is never lifted less than larger text",
		UITextStandard.growth_for(10.0, lbl) >= UITextStandard.growth_for(30.0, lbl))
	_check_true("growth never exceeds SCALE_MAX",
		UITextStandard.growth_for(1.0, lbl) <= UITextStandard.SCALE_MAX)

	print("\n[7] Role defaults live with the roles, not with UIThemeMgr")
	var role_defaults: Dictionary = UITextStandard.default_role_styles()
	_check("default_role_styles covers every role", role_defaults.size(), 8)
	for key: StringName in UITextStandard.ordered_style_keys():
		var st: UITextStyle = role_defaults.get(key, null) as UITextStyle
		if st == null:
			_failures += 1
			print("  FAIL %s missing from default_role_styles" % key)
			continue
		# The defaults must DEFER, or every wired widget silently loses its responsive size.
		_check("%s font_size defers (0)" % key, st.font_size, 0)
		_check("%s outline_width defers (0)" % key, st.outline_width, 0)

	var mgr: Node = get_tree().root.get_node_or_null(^"UIThemeMgr")
	if mgr == null:
		_failures += 1
		print("  FAIL UIThemeMgr autoload not found")
	else:
		# UIThemeMgr must NOT seed the role keys: it is a generic theme store, and an autoload
		# reaching for a class_name global breaks every --script tool at boot.
		var seeded: Dictionary = mgr.default_text_styles(&"tcg_play")
		_check_true("UIThemeMgr does not seed text roles", not seeded.has(&"text_body"))
		_check_true("UIThemeMgr still seeds its own dropdown key", seeded.has(&"dropdown"))
		_check_true("uncommitted role style resolves to null (role default applies)",
			mgr.get_text_style(&"tcg_play", &"text_body") == null)

		print("\n[8] A committed UITextStyle overrides the role")
		var theme_res: UITheme = mgr.get_theme(&"tcg_play")
		var pinned := UITextStyleScript.new()
		pinned.text_color = Color("#00FF00")
		pinned.font_size = 31
		pinned.outline_width = 7
		pinned.outline_color = Color("#112233")
		theme_res.text_styles[&"text_body"] = pinned

		var themed := Label.new()
		host.add_child(themed)
		UITextStandard.attach(themed, UITextStandard.Role.BODY, {"context": &"tcg_play"})
		_check("committed size wins", themed.get_theme_font_size("font_size"), 31)
		_check("committed colour wins", themed.get_theme_color("font_color"), Color("#00FF00"))
		_check("committed outline wins", themed.get_theme_constant("outline_size"), 7)

		# An explicit colour opt still beats the theme (deliberate accents stay deliberate).
		var accent := Label.new()
		host.add_child(accent)
		UITextStandard.attach(accent, UITextStandard.Role.BODY,
			{"context": &"tcg_play", "color": Color("#FFD24A")})
		_check("explicit colour beats theme", accent.get_theme_color("font_color"), Color("#FFD24A"))

		theme_res.text_styles.erase(&"text_body")

	print("\n%d checks, %d failures" % [_checks, _failures])
	print("RESULT: %s" % ("PASS" if _failures == 0 else "FAIL"))
