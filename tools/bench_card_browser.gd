## bench_card_browser.gd — headless responsiveness profile for the Icons TCG card browser
## (the grid behind the SHOP and DECK BUILDER views).
##
## Five phases, in order:
##   LOAD    — build the browser and wait until the first window of tiles is on screen.
##   SETTLE  — how long AFTER the grid appears until frames are cheap again ("ms_until_frames_flatten").
##             This is the "it takes ~30 s before scrolling is smooth" the audit was chasing.
##   SCROLL  — walk the scrollbar top to bottom, measuring per-frame cost. NOTE this is a pathological
##             drag — a jump of 1/40th of the whole list every single frame — not mouse-wheel scrolling.
##   GROUP   — flip the GROUP toggle off, so every owned copy takes its own slot.
##   VERIFY  — correctness, at five scroll positions: every tile on screen shows the card its slot
##             names, sits where that slot is, and the live tile count stays inside the window budget.
##             A recycler is exactly the kind of thing that looks right at the top and drifts by a row
##             further down, so this is the check that matters most.
##
## Usage:
##   godot --headless --script tools/bench_card_browser.gd -- \
##       [--owned=N] [--copies=N] [--cards=N] [--phases=load,settle,scroll,group]
##
##   --cards=N  synthesises an N-card catalogue by repeating the real one, to measure how the
##              grid scales past today's ~500 (the target is thousands).
##
## READ THE ABSOLUTE TIMES AS RATIOS, NOT AS FRAME BUDGETS. Under --headless a card tile costs two
## orders of magnitude more to build than on a real renderer, so "worst_frame_ms" is only meaningful
## against another run of this same tool. What it is good at is catching a structural regression:
## work that grows with the catalogue instead of staying flat.
##
## Optional work counters: add temporary `static var bench_*: int = 0` to card_browser_controller.gd
## and hand_card.gd, or `var bench_*` to 02_card_database.gd (see COUNTERS below for the names) and
## this reports them per phase. Without them the run still works and prints timings only. They are
## deliberately NOT committed — they sit in per-tile hot paths.
##
## The collection is seeded IN MEMORY ONLY. Never seed through CardCollectionMgr.add_card(): it
## persists, and a benchmark that writes to the player's profile is a bug with a blast radius.
##
## Autoload _ready() runs AFTER SceneTree._initialize(), so all work happens from _process().
## See tools/tcg_sim/README.md for the two --script gotchas this follows.
extends SceneTree

const BROWSER_SCENE: String = "res://icons_tcg/ui/card_browser.tscn"

## Grid width to lay the browser out at — the shop catalogue column at 1080p.
const GRID_SIZE: Vector2 = Vector2(760, 820)

## Frames the SETTLE phase will watch before giving up on the grid ever going quiet.
const SETTLE_MAX_FRAMES: int = 1200

## SETTLE ends once this many consecutive frames each cost no more than SETTLE_FACTOR times the
## cheapest frame seen in the phase — i.e. the frame cost has flattened out.
const SETTLE_QUIET_FRAMES: int = 45
const SETTLE_FACTOR: float = 2.5

## Scroll steps the SCROLL phase takes from top to bottom of the grid.
const SCROLL_STEPS: int = 40

## The optional work counters, as `reported name` -> [where, member]. `where` is either a script
## path (a `static var` on that script) or "/root/<Autoload>" (a plain `var` on that node).
const COUNTERS: Dictionary = {
	"grid_refreshes": ["res://icons_tcg/ui/card_browser_controller.gd", "bench_refresh"],
	"move_child_calls": ["res://icons_tcg/ui/card_browser_controller.gd", "bench_move_child"],
	"filter_tests": ["res://icons_tcg/ui/card_browser_controller.gd", "bench_filter_tests"],
	"tiles_instantiated": ["res://icons_tcg/ui/card_browser_controller.gd", "bench_tiles_made"],
	"card_setup_calls": ["res://icons_tcg/ui/hand_card.gd", "bench_setup"],
	"content_scale_rerenders": ["res://icons_tcg/ui/hand_card.gd", "bench_scale_apply"],
	"stance_cell_rebuilds": ["res://icons_tcg/ui/hand_card.gd", "bench_style_cell"],
	"set_selected_calls": ["res://icons_tcg/ui/hand_card.gd", "bench_set_selected"],
	"art_requests": ["/root/CardDatabase", "bench_async_requests"],
	"art_path_lookups": ["/root/CardDatabase", "bench_path_lookups"],
}

var _frames: int = 0
var _phase: String = "boot"
var _browser: Node = null
var _host: Control = null

var _owned: int = 120
var _copies: int = 4
var _synth_cards: int = 0
var _phases: PackedStringArray = PackedStringArray(["load", "settle", "scroll", "group", "verify"])

var _phase_start_ms: int = 0
var _frame_times: Array[float] = []
var _last_frame_us: int = 0
var _idle_frames: int = 0
var _quiet_run: int = 0
var _settle_reached_ms: int = -1
var _scroll_step: int = 0


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--owned="):
			_owned = int(arg.trim_prefix("--owned="))
		elif arg.begins_with("--copies="):
			_copies = int(arg.trim_prefix("--copies="))
		elif arg.begins_with("--cards="):
			_synth_cards = int(arg.trim_prefix("--cards="))
		elif arg.begins_with("--phases="):
			_phases = arg.trim_prefix("--phases=").split(",", false)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < 3:
		return false

	var now_us: int = Time.get_ticks_usec()
	if _last_frame_us > 0 and _phase != "boot":
		_frame_times.append(float(now_us - _last_frame_us) / 1000.0)
	_last_frame_us = now_us

	match _phase:
		"boot":
			_phase = "load"
			_setup()
			return false
		"load":
			return _tick_load()
		"settle":
			return _tick_settle()
		"scroll":
			return _tick_scroll()
		"group":
			return _tick_group()
		"verify":
			return _tick_verify()
		"verify_settle":
			return _tick_verify_settle()
	return true


# ---------------------------------------------------------------------------

func _setup() -> void:
	var card_db: Node = root.get_node_or_null("CardDatabase")
	var collection: Node = root.get_node_or_null("CardCollectionMgr")
	if card_db == null or collection == null:
		printerr("bench: autoloads missing")
		quit(1)
		return

	var all_cards: Array = card_db.get_all_cards()
	print("bench: catalogue = %d cards" % all_cards.size())

	# Seed a collection so the ungrouped (GROUP-off) view has real duplicates to build.
	#
	# The in-memory dictionary is overwritten DIRECTLY, never through add_card(): that setter calls
	# _save_to_disk(), so seeding through it would write this synthetic collection straight into the
	# player's real profile. A benchmark must not be able to touch save data.
	var owned: Dictionary = {}
	var seeded: int = 0
	for card in all_cards:
		if seeded >= _owned:
			break
		owned[card.id] = {"count": _copies, "source": "bench", "date_acquired": "1970-01-01"}
		seeded += 1
	collection.set("owned_cards", owned)
	collection.set("_suspend_autosave", true)
	print("bench: seeded %d distinct cards x%d copies (in memory only)" % [seeded, _copies])

	_host = Control.new()
	_host.size = GRID_SIZE
	root.add_child(_host)

	var before_nodes: int = root.get_tree().get_node_count()

	var scene: PackedScene = load(BROWSER_SCENE)
	_browser = scene.instantiate()
	_browser.set_builtin_filters_enabled(false)
	_browser.set_owns_hover_preview(false)
	_host.add_child(_browser)
	(_browser as Control).size = GRID_SIZE
	_browser.set_target_columns(4)
	_browser.set_count_label_visible(false)
	# The deck builder lifts the filter bar out into its own column, so the browser's own VBox holds
	# only the count label and the grid. Leaving the wide horizontal bar inside would let its own
	# minimum width drive the grid's width across frames, re-sizing every tile for bench reasons
	# that do not exist on the real screen.
	_browser.set_filter_bar_visible(false)

	if _synth_cards > 0:
		# Repeat the real catalogue up to the requested size. Card identity does not matter here —
		# only how many tiles the grid has to build, lay out, and keep alive.
		var synth: Array = []
		while synth.size() < _synth_cards:
			for card in all_cards:
				synth.append(card)
				if synth.size() >= _synth_cards:
					break
		_browser.set_card_source(synth)
		print("bench: synthetic catalogue = %d cards" % synth.size())

	print("bench: node count before browser = %d" % before_nodes)
	_start_phase("load")


func _tick_load() -> bool:
	if _browser.get("_pool_ready") != true:
		if _frames % 120 == 0:
			print("bench: loading (%.1fs)" % [float(Time.get_ticks_msec() - _phase_start_ms) / 1000.0])
		return false
	# A virtualised grid is usable the moment the card list exists, but give the first window a
	# frame to bind so "usable" means "showing cards", not "about to".
	if _browser.get("_window_dirty") == true:
		return false
	_end_phase("LOAD — grid usable (first window bound)")
	print("bench: node count with grid populated = %d" % root.get_tree().get_node_count())
	return _advance("settle")


## Measures how long the grid stays expensive AFTER it is fully built — the tail the user feels as
## "it is not smooth yet". Ends when the frame cost has flattened, or at the frame cap.
func _tick_settle() -> bool:
	var pending: Variant = _art_pending()
	if _frame_times.size() >= 2:
		var cheapest: float = _frame_times[0]
		for t: float in _frame_times:
			cheapest = minf(cheapest, t)
		if _frame_times[-1] <= cheapest * SETTLE_FACTOR:
			_quiet_run += 1
		else:
			_quiet_run = 0
		if _quiet_run >= SETTLE_QUIET_FRAMES and _settle_reached_ms < 0:
			_settle_reached_ms = Time.get_ticks_msec() - _phase_start_ms
	if _frames % 120 == 0:
		print("bench: settling %.1fs  quiet_run=%d  art_pending=%s" % [
			float(Time.get_ticks_msec() - _phase_start_ms) / 1000.0, _quiet_run, str(pending)])
	if _settle_reached_ms < 0 and _frame_times.size() < SETTLE_MAX_FRAMES:
		return false
	var extra: Dictionary = {"ms_until_frames_flatten": _settle_reached_ms}
	if pending != null:
		extra["art_loads_still_in_flight"] = pending
	_end_phase("SETTLE — cost tail after the grid appears", extra)
	return _advance("scroll")


func _tick_scroll() -> bool:
	var scroll: ScrollContainer = _browser.get("_card_grid_scroll")
	if scroll == null:
		_end_phase("SCROLL — skipped (no scroll container)")
		return _advance("group")
	var bar: VScrollBar = scroll.get_v_scroll_bar()
	var span: float = maxf(0.0, bar.max_value - bar.page)
	scroll.scroll_vertical = int(span * float(_scroll_step) / float(SCROLL_STEPS))
	_scroll_step += 1
	if _scroll_step <= SCROLL_STEPS:
		return false
	_end_phase("SCROLL — top to bottom over %d steps" % SCROLL_STEPS)
	return _advance("group")


func _tick_group() -> bool:
	if _idle_frames == 0:
		_browser.call("_toggle_grouped")
	# A synchronous implementation finishes in one frame; a batched one spreads the duplicate
	# build over many, so wait until it reports nothing outstanding before snapshotting.
	var pending: Variant = _browser.get("_window_dirty")
	if pending == true:
		_idle_frames = 1
		return false
	_idle_frames += 1
	if _idle_frames < 8:
		return false
	_end_phase("GROUP TOGGLE OFF")
	return _advance("verify")


## Checks the virtualiser is telling the truth: every tile on screen shows the card its slot says it
## should, sits where that slot is, and no more tiles exist than the window needs. Run at several
## scroll positions, because a recycler is exactly the kind of thing that looks right at the top of
## the list and drifts by one row further down.
func _tick_verify() -> bool:
	var slots: Array = _browser.get("_slots")
	var bound: Dictionary = _browser.get("_bound")
	var tiles: Array = _browser.get("_tiles")
	var columns: int = int(_browser.get("_columns"))
	var failures: Array[String] = []

	if bound.is_empty() and not slots.is_empty():
		failures.append("nothing bound while %d slots exist" % slots.size())
	for slot: Variant in bound:
		var idx: int = int(slot)
		var tile: Node = bound[slot]
		if idx < 0 or idx >= slots.size():
			failures.append("bound slot %d outside 0..%d" % [idx, slots.size()])
			continue
		var want: Resource = slots[idx]
		var got: Resource = tile.call("get_card_def")
		if got == null or got.get("id") != want.get("id"):
			failures.append("slot %d shows %s, expected %s" % [
				idx, str(got.get("id")) if got != null else "<null>", str(want.get("id"))])
		if not (tile as Control).visible:
			failures.append("slot %d bound but hidden" % idx)
		var want_pos: Vector2 = _browser.call("_slot_position", idx)
		if not (tile as Control).position.is_equal_approx(want_pos):
			failures.append("slot %d at %s, expected %s" % [idx, str((tile as Control).position), str(want_pos)])

	# A recycler that leaks tiles is a recycler that is not recycling. Allow generous slack for the
	# buffer rows either side, but not a tile per card.
	var view_rows: int = int(ceil(GRID_SIZE.y / maxf(1.0, float(_browser.get("_row_stride"))))) + 1
	var budget: int = (view_rows + 2 * 2) * maxi(1, columns) + columns
	if tiles.size() > budget:
		failures.append("%d tiles alive, window needs at most %d" % [tiles.size(), budget])

	print("\n=== VERIFY (scroll step %d) ===" % _scroll_step)
	print("  slots                      %d" % slots.size())
	print("  tiles alive                %d  (budget %d)" % [tiles.size(), budget])
	print("  bound                      %d" % bound.size())
	if failures.is_empty():
		print("  result                     PASS")
	else:
		print("  result                     FAIL")
		for f: String in failures:
			print("    - %s" % f)

	# Re-check at a few positions down the list, letting each settle before looking.
	_scroll_step += 1
	if _scroll_step > 4 or slots.is_empty():
		return _finish()
	var scroll: ScrollContainer = _browser.get("_card_grid_scroll")
	var bar: VScrollBar = scroll.get_v_scroll_bar()
	scroll.scroll_vertical = int(maxf(0.0, bar.max_value - bar.page) * float(_scroll_step) / 4.0)
	_idle_frames = 0
	_phase = "verify_settle"
	return false


func _tick_verify_settle() -> bool:
	if _browser.get("_window_dirty") == true:
		return false
	_idle_frames += 1
	if _idle_frames < 3:
		return false
	_phase = "verify"
	return false


# ---------------------------------------------------------------------------

## Moves to `next` if it was requested on the command line, else ends the run.
func _advance(next: String) -> bool:
	while next != "" and not (next in _phases):
		match next:
			"settle": next = "scroll"
			"scroll": next = "group"
			"group": next = "verify"
			_: next = ""
	if next == "":
		return _finish()
	_phase = next
	if next == "verify":
		_scroll_step = 0
	_start_phase(next)
	return false


func _finish() -> bool:
	quit(0)
	return true


func _start_phase(_name: String) -> void:
	_reset_counters()
	_frame_times.clear()
	_quiet_run = 0
	_settle_reached_ms = -1
	_phase_start_ms = Time.get_ticks_msec()


func _end_phase(title: String, extra: Dictionary = {}) -> void:
	var data: Dictionary = _snapshot(Time.get_ticks_msec() - _phase_start_ms)
	for key: Variant in extra:
		data[key] = extra[key]
	print("\n=== %s ===" % title)
	for key: Variant in data:
		print("  %-26s %s" % [key, data[key]])


## Shared queued/in-flight artwork; settle waits until the background work has drained.
func _art_pending() -> Variant:
	var service: Node = root.get_node_or_null("CardArtworkService")
	if service == null:
		return 0
	var stats: Dictionary = service.statistics()
	return int(stats.inflight) + int(stats.queued)


func _counter_holder(where: String) -> Object:
	if where.begins_with("/root/"):
		return root.get_node_or_null(NodePath(where.trim_prefix("/root/")))
	return load(where)


func _reset_counters() -> void:
	for spec: Array in COUNTERS.values():
		var holder: Object = _counter_holder(spec[0])
		if holder != null and holder.get(spec[1]) != null:
			holder.set(spec[1], 0)


func _snapshot(elapsed_ms: int) -> Dictionary:
	var worst: float = 0.0
	var total: float = 0.0
	var over_16: int = 0
	for t: float in _frame_times:
		worst = maxf(worst, t)
		total += t
		if t > 16.6:
			over_16 += 1
	var out: Dictionary = {
		"wall_ms": elapsed_ms,
		"frames": _frame_times.size(),
		"worst_frame_ms": worst,
		"mean_frame_ms": total / maxf(1.0, float(_frame_times.size())),
		"frames_over_16ms": over_16,
	}
	for name: String in COUNTERS:
		var spec: Array = COUNTERS[name]
		var holder: Object = _counter_holder(spec[0])
		var value: Variant = holder.get(spec[1]) if holder != null else null
		if value != null:
			out[name] = value
	return out
