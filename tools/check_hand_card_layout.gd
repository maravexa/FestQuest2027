## check_hand_card_layout.gd — asserts a HandCard tile draws inside its own frame.
##
## Guards the two regressions this was written for: stat numbers overflowing the stats bar into the
## card art (the bar stopped reporting a minimum height), and the stance-modifier pills carrying a
## stat-letter prefix. Both are layout facts no headless timing benchmark would ever notice.
##
## Usage: godot --headless --script tools/check_hand_card_layout.gd
## Exits non-zero on failure.
##
## Autoload names are NOT global identifiers while a `--script` tool is being compiled (the tool IS
## the main loop, so it compiles before the autoload list is applied). The enum tables are therefore
## preloaded straight from the script the Constants facade re-exports, and CardDatabase is fetched
## from the tree at run time. See tools/tcg_sim/README.md.
extends SceneTree

const TCGConst := preload("res://autoloads/constants/tcg_constants.gd")

const TILE_SIZE: Vector2 = Vector2(180, 255)   # the deck builder's 4-across tile at 1080p

var _frames: int = 0
var _host: Control = null
var _tiles: Array = []
var _failures: Array[String] = []


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < 3:
		return false
	if _tiles.is_empty():
		_build()
		return false
	# Give the containers a frame to lay out before measuring anything.
	if _frames < 8:
		return false
	_check()
	if _failures.is_empty():
		print("\ncheck_hand_card_layout: PASS")
		quit(0)
	else:
		print("\ncheck_hand_card_layout: FAIL")
		for f: String in _failures:
			print("  - %s" % f)
		quit(1)
	return true


func _build() -> void:
	var db: Node = root.get_node_or_null("CardDatabase")
	if db == null:
		printerr("CardDatabase autoload not found")
		quit(1)
		return
	_host = Control.new()
	_host.size = Vector2(TILE_SIZE.x * 4.0, TILE_SIZE.y * 2.0)
	root.add_child(_host)

	# Three shapes that exercise the stats bar differently: a card with every stat filled, one with
	# a zero stat (which draws the dot instead of a number), and one carrying stance modifiers.
	var picks: Array = []
	var with_zero: Resource = null
	var with_mods: Resource = null
	var all_filled: Resource = null
	for card in db.get_all_cards():
		if card.card_class == TCGConst.CardClass.GEAR or card.card_class == TCGConst.CardClass.SPECIAL:
			continue
		if all_filled == null and card.hp > 0 and card.attack > 0 and card.defense > 0 and card.speed > 0:
			all_filled = card
		if with_zero == null and (card.defense == 0 or card.speed == 0):
			with_zero = card
		if with_mods == null and card.attack_ability != null \
				and (card.attack_ability.damage_modifier != 0 or card.attack_ability.shield_modifier != 0):
			with_mods = card
	for c: Resource in [all_filled, with_zero, with_mods]:
		if c != null:
			picks.append(c)

	var scene: PackedScene = load("res://icons_tcg/ui/hand_card.tscn")
	var inst_script: GDScript = load("res://icons_tcg/scripts/tcg_card_instance.gd")
	for i: int in range(picks.size()):
		var tile: Control = scene.instantiate()
		tile.show_base_stats = true
		_host.add_child(tile)
		tile.custom_minimum_size = TILE_SIZE
		tile.size = TILE_SIZE
		tile.position = Vector2(TILE_SIZE.x * float(i), 0.0)
		tile.setup(inst_script.create_from_definition(picks[i], true), -1)
		_tiles.append({"tile": tile, "card": picks[i]})


func _check() -> void:
	for entry: Dictionary in _tiles:
		var tile: Control = entry["tile"]
		var card: Resource = entry["card"]
		var stats_panel: Control = tile.get("_stats_panel")
		var art_panel: Control = tile.get("_art_panel")
		if stats_panel == null or art_panel == null:
			_failures.append("%s: stats/art panel missing" % card.card_name)
			continue

		var bar: Rect2 = stats_panel.get_global_rect()
		var art: Rect2 = art_panel.get_global_rect()
		if bar.size.y <= 1.0:
			_failures.append("%s: stats bar collapsed to %.1f px tall" % [card.card_name, bar.size.y])

		# Every stat glyph must render inside the bar — overflowing it means drawing over the art.
		var nums: Array = tile.get("_stat_num")
		var dots: Array = tile.get("_stat_dot")
		for set_name: String in ["number", "dot"]:
			var labels: Array = nums if set_name == "number" else dots
			for i: int in range(labels.size()):
				var lbl: Label = labels[i]
				if lbl.text == "":
					continue
				var r: Rect2 = lbl.get_global_rect()
				if r.end.y > bar.end.y + 0.5:
					_failures.append("%s: %s label %d overflows the stats bar by %.1f px (art starts at y=%.1f)" % [
						card.card_name, set_name, i, r.end.y - bar.end.y, art.position.y])
				if r.position.y < bar.position.y - 0.5:
					_failures.append("%s: %s label %d overflows the stats bar upward by %.1f px" % [
						card.card_name, set_name, i, bar.position.y - r.position.y])

		# Exactly one of the two labels in each stat cell carries text.
		for i: int in range(nums.size()):
			var num_on: bool = (nums[i] as Label).text != ""
			var dot_on: bool = (dots[i] as Label).text != ""
			if num_on == dot_on:
				_failures.append("%s: stat %d shows %s" % [
					card.card_name, i, "both a number and a dot" if num_on else "neither a number nor a dot"])

		# Stance-modifier pills read "+N" — no stat-letter prefix.
		for lbl: Label in _find_labels(tile):
			var t: String = lbl.text
			if t.length() >= 2 and t[0] in ["H", "D", "S", "P"] and (t[1] == "+" or t[1] == "-"):
				_failures.append("%s: modifier pill still reads '%s'" % [card.card_name, t])

		print("%-34s bar=%.1fpx  stats=[%s]" % [
			card.card_name, bar.size.y, _stat_summary(nums, dots)])


func _stat_summary(nums: Array, dots: Array) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for i: int in range(nums.size()):
		var n: String = (nums[i] as Label).text
		parts.append(n if n != "" else (dots[i] as Label).text)
	return " ".join(parts)


func _find_labels(node: Node) -> Array[Label]:
	var out: Array[Label] = []
	if node is Label:
		out.append(node as Label)
	for child: Node in node.get_children():
		out.append_array(_find_labels(child))
	return out
