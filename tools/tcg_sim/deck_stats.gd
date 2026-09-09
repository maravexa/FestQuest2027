## deck_stats.gd — static balance metrics for a folder of DeckDefinition .tres decks.
##
## Resolves every deck through the real CardDatabase autoload (never by re-parsing .tres text),
## computes copy-weighted metrics per deck, then adds cross-deck ranks and z-scores so outliers
## surface by themselves. Writes one JSON blob for the report generator to consume.
##
## The per-deck metric formulas live in the shared in-game engine
## (icons_tcg/scripts/stats/tcg_deck_metrics.gd — TCGDeckMetrics), which this tool delegates to.
## That class is ALSO what the deck builder's pillar strip, the Deck Stats tab, and the card
## summary compute from, so the audit report and the live UI can never disagree. Edit formulas
## there, not here.
##
## Usage:
##   godot --headless --script tools/tcg_sim/deck_stats.gd -- \
##       [--decks=res://shared/data/decks/exotic/] [--out=tools/tcg_sim/out/deck_stats.json]
##
## Autoload _ready() runs AFTER SceneTree._initialize(), so all work happens on a later frame
## from _process(). See tools/tcg_sim/README.md.
extends SceneTree

## Autoload names (Constants, CardDatabase, …) are NOT registered as global identifiers yet when a
## `--script` main-loop script is compiled — the script is what creates the main loop, so it is
## compiled before the autoload list is applied. The metrics engine is therefore preloaded directly
## (it preloads its own constants scripts and takes the database as a parameter), and CardDatabase
## is fetched from the tree at run time (_card_db).
const Metrics := preload("res://icons_tcg/scripts/stats/tcg_deck_metrics.gd")
const CoreEnums := preload("res://autoloads/constants/core_enums.gd")

const DEFAULT_DECK_DIR: String = "res://shared/data/decks/exotic/"
const DEFAULT_OUT: String = "res://tools/tcg_sim/out/deck_stats.json"

var _frames: int = 0
var _deck_dir: String = DEFAULT_DECK_DIR
var _out_path: String = DEFAULT_OUT
var _card_db: Node = null


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--decks="):
			_deck_dir = arg.trim_prefix("--decks=")
		elif arg.begins_with("--out="):
			_out_path = arg.trim_prefix("--out=")
	var normalized: PackedStringArray = []
	for raw_dir: String in _deck_dir.split(",", false):
		var dir_path: String = raw_dir.strip_edges()
		if not dir_path.ends_with("/"):
			dir_path += "/"
		normalized.append(dir_path)
	_deck_dir = ",".join(normalized)


func _process(_delta: float) -> bool:
	# Frame 0 is too early: the autoloads' _ready() has not run yet, so CardDatabase is empty.
	_frames += 1
	if _frames < 2:
		return false
	_run()
	return true


func _run() -> void:
	_card_db = root.get_node_or_null("CardDatabase")
	if _card_db == null:
		printerr("deck_stats: CardDatabase autoload not found")
		quit(1)
		return

	var decks: Array[Dictionary] = _load_decks(_deck_dir)
	if decks.is_empty():
		printerr("deck_stats: no decks found in %s" % _deck_dir)
		quit(1)
		return

	var rows: Array[Dictionary] = []
	for entry: Dictionary in decks:
		rows.append(Metrics.analyze_deck(entry["file"], entry["deck"], _card_db))

	var payload: Dictionary = {
		"deck_dir": _deck_dir,
		"deck_count": rows.size(),
		"card_db_size": _card_db.get_all_cards().size(),
		"decks": rows,
		"cross_deck": _cross_deck(rows),
		"faction_rollup": _faction_rollup(rows),
	}
	_write_json(_out_path, payload)
	print("deck_stats: analyzed %d decks from %s -> %s" % [rows.size(), _deck_dir, _out_path])
	quit(0)


# ---------------------------------------------------------------------------
# Loading
# ---------------------------------------------------------------------------

## Returns [{file: String, deck: DeckDefinition}], sorted by filename for stable output.
func _load_decks(dir_path: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var source_dirs: PackedStringArray = dir_path.split(",", false)
	var is_union: bool = source_dirs.size() > 1
	for source_dir: String in source_dirs:
		if DirAccess.open(source_dir) == null:
			printerr("deck_stats: cannot open %s" % source_dir)
			continue
		var family: String = source_dir.trim_suffix("/").get_file()
		for entry: String in Metrics.list_deck_files(source_dir):
			var res: Resource = load(source_dir + entry)
			if res is DeckDefinition:
				out.append({"file": family + "/" + entry if is_union else entry, "deck": res})
			else:
				push_warning("deck_stats: %s is not a DeckDefinition" % (source_dir + entry))
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["file"] < b["file"])
	return out


# ---------------------------------------------------------------------------
# Cross-deck aggregation
# ---------------------------------------------------------------------------

## Scalar metrics compared across all decks: rank table + z-score so outliers self-identify.
const CROSS_METRICS: Array[Dictionary] = [
	{"key": "stats_all.hp_total", "label": "Total creature HP"},
	{"key": "stats_all.eff_damage_total", "label": "Total attack-stance damage"},
	{"key": "stats_all.eff_shield_total", "label": "Total defense-stance shield"},
	{"key": "stats_all.eff_speed_total", "label": "Total effective speed"},
	{"key": "stats_all.damage_per_phase", "label": "Damage per full combat phase"},
	{"key": "stats_all.hp_mean", "label": "Mean creature HP"},
	{"key": "stats_all.eff_damage_mean", "label": "Mean attack-stance damage"},
	{"key": "hit_size.median", "label": "Median hit size"},
	{"key": "hit_size.two_resist_retention", "label": "Damage retained behind two stacked 50% resists"},
	{"key": "tempo.total_spawn_cost", "label": "Total spawn cost"},
	{"key": "tempo.mean_spawn_cost", "label": "Mean spawn cost"},
	{"key": "tempo.support_spawn_cost", "label": "Total gear/special spawn cost"},
	{"key": "tempo.support_cost_share", "label": "Share of spawn cost spent on gear/specials"},
	{"key": "tempo.deck_spawn_cost", "label": "Total deck spawn cost"},
	{"key": "tempo.deck_turns_to_deploy", "label": "Turns to deploy whole deck"},
	{"key": "elements.total_stack_pressure", "label": "Expected element stacks per hit"},
	{"key": "attack_types.melee_share", "label": "Melee share"},
	{"key": "attack_types.physical_share", "label": "Physical-element share"},
	{"key": "living_vector.undead_share", "label": "Undead share"},
	{"key": "keyword_tech_totals.defensive", "label": "Defensive keyword count"},
	{"key": "keyword_tech_totals.offensive", "label": "Offensive keyword count"},
	{"key": "keyword_tech_totals.hp_scalers", "label": "HP-scaler keyword count"},
	{"key": "keyword_tech_totals.sustain", "label": "Sustain keyword count"},
	{"key": "keyword_tech_totals.auras", "label": "Aura keyword count"},
	{"key": "gear_package.stat_totals.hp", "label": "Gear HP granted"},
	{"key": "gear_package.stat_totals.attack", "label": "Gear attack granted"},
	{"key": "gear_package.stat_totals.defense", "label": "Gear shield granted"},
]


func _cross_deck(rows: Array[Dictionary]) -> Dictionary:
	var out: Dictionary = {}
	for metric: Dictionary in CROSS_METRICS:
		var key: String = metric["key"]
		var values: Array[float] = []
		for row: Dictionary in rows:
			values.append(Metrics.dig(row, key))
		var mean: float = _mean(values)
		var sd: float = _stddev(values, mean)
		var entries: Array[Dictionary] = []
		for i: int in range(rows.size()):
			entries.append({
				"deck": rows[i]["deck_name"],
				"file": rows[i]["file"],
				"value": values[i],
				"z": (0.0 if sd == 0.0 else (values[i] - mean) / sd),
			})
		entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["value"] > b["value"])
		out[key] = {"label": metric["label"], "mean": mean, "stddev": sd, "ranked": entries}
	return out


func _faction_rollup(rows: Array[Dictionary]) -> Dictionary:
	var groups: Dictionary = {}  # faction int -> Array[Dictionary]
	for row: Dictionary in rows:
		var f: int = row["faction"]
		if not groups.has(f):
			groups[f] = []
		groups[f].append(row)
	var out: Dictionary = {}
	for f: int in groups:
		var members: Array = groups[f]
		var metrics: Dictionary = {}
		for metric: Dictionary in CROSS_METRICS:
			var key: String = metric["key"]
			var values: Array[float] = []
			for row: Dictionary in members:
				values.append(Metrics.dig(row, key))
			metrics[key] = _mean(values)
		out[str(f)] = {
			"faction_name": CoreEnums.GUILD_DISPLAY_NAMES.get(f, "?"),
			"deck_count": members.size(),
			"decks": members.map(func(r: Dictionary) -> String: return r["deck_name"]),
			"means": metrics,
		}
	return out


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _mean(values: Array[float]) -> float:
	if values.is_empty():
		return 0.0
	var total: float = 0.0
	for v: float in values:
		total += v
	return total / float(values.size())


func _stddev(values: Array[float], mean: float) -> float:
	if values.size() < 2:
		return 0.0
	var acc: float = 0.0
	for v: float in values:
		acc += (v - mean) * (v - mean)
	return sqrt(acc / float(values.size()))


func _write_json(path: String, payload: Dictionary) -> void:
	var abs_dir: String = path.get_base_dir()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(abs_dir))
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		printerr("deck_stats: cannot write %s" % path)
		quit(1)
		return
	f.store_string(JSON.stringify(payload, "  "))
	f.close()
