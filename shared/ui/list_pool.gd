## ListPool — reuses a container's child rows across refreshes instead of freeing and
## rebuilding them.
##
## The naive list pattern (clear_children + build a node subtree per item, all in one frame)
## collapses once lists reach ~100 items: hundreds of Control allocations plus a full layout
## pass block the frame. A ListPool keeps every row it ever built as a pooled child of the
## container; populate() only RE-BINDS them (cheap property sets via the caller's update_row),
## hides the surplus, and builds a genuine shortfall in batches with a frame yield in between —
## so a filter/sort click costs label updates, not node churn, and a big first fill never
## freezes a frame. Ports the card browser's pool + batched reveal + generation-token pattern
## (icons_tcg/ui/card_browser_controller.gd) into a reusable helper.
##
## Contract: rows are homogeneous. make_row() builds ONE blank row — nodes created and
## signals connected exactly once, with handlers reading per-row state from row metadata set
## by update_row. update_row(row, index) re-binds a row to the caller's current data; it must
## fully overwrite everything a previous binding set (text, colors, metadata, styleboxes).
class_name ListPool
extends RefCounted

## Rows built per frame while filling a shortfall — the first batch appears immediately, the
## tail streams in over the following frames.
const BUILD_BATCH: int = 16

var _container: Container
var _make_row: Callable
var _rows: Array[Control] = []
## Bumped by every populate(); an in-flight batched build sees the bump and stops dead.
var _generation: int = 0


func _init(container: Container, make_row: Callable) -> void:
	_container = container
	_make_row = make_row


## Syncs the container to `count` bound rows: existing pooled rows are re-bound in index
## order via update_row(row, index), surplus rows are hidden (kept pooled), and missing rows
## are created in BUILD_BATCH chunks with a frame yield between chunks. Coroutine — callers
## fire-and-forget it; a newer populate() cancels an older one's remaining batches, and the
## build bails if the container leaves the tree (e.g. the owning panel closed mid-fill).
func populate(count: int, update_row: Callable) -> void:
	_generation += 1
	var generation: int = _generation
	var have: int = _rows.size()
	for i in range(mini(count, have)):
		var row: Control = _rows[i]
		row.visible = true
		update_row.call(row, i)
	for i in range(count, have):
		_rows[i].visible = false
	var built: int = have
	while built < count:
		var upto: int = mini(built + BUILD_BATCH, count)
		for i in range(built, upto):
			var row: Control = _make_row.call()
			_rows.append(row)
			_container.add_child(row)
			update_row.call(row, i)
		built = upto
		if built >= count:
			return
		await _container.get_tree().process_frame
		if generation != _generation or not is_instance_valid(_container) or not _container.is_inside_tree():
			return


## The pooled row currently at `index`, or null when the index is outside the pool. Only
## meaningful for indices below the count of the latest populate() (higher rows are hidden).
func row_at(index: int) -> Control:
	if index < 0 or index >= _rows.size():
		return null
	return _rows[index]
