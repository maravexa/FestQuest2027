# Asset catalogue presentation and loading

Generic catalogue presentation is owned by `shared/ui/`. Game engines own catalogue rules,
selection policy, prices and commit actions. The legacy TCG artwork, icon-grid, panel-expander and
deck/shop-shell paths remain inheritance adapters; they preserve global class identities, public
properties and static methods. The TCG shell adapter sets profile-header clearance; new consumers
of `catalogue_shell.gd` set their own `header_clearance` (default zero). CardBrowserController and
ProfileBar retain their game-specific adapters and ownership.

## General asset pickers

`ImagePickerGrid` and `AssetPickerGrid` use `VirtualAssetGrid`. Logical rows remain `AssetEntry`
metadata. Width determines column count; the intersection of the viewport and ancestor scroll
containers determines visible rows, with one row of overscan on each side. Buttons are recycled,
parked textures are released, and shrinking a viewport also trims the unused pool. `pin_filters`
retains its fixed-header/internal-scroll behavior; unpinned pickers use the host's scrolling.

Selection remains a path owned by the consumer and survives empty filter results. Directional
`ui_*` actions navigate logical item identities, scroll a requested item into view and restore
focus after recycling. Buttons never acquire focus merely because artwork arrives. Thumbnail
subscriptions and worker callbacks carry binding tokens, so a late result cannot paint a new row.
Closing, hiding and rebuilding release subscriptions and cancel queued model requests. Existing
`_cells` adapters contain visible cells only; subclasses can continue styling them in `_highlight`.

Imported images and card references use the shared artwork service asynchronously. Editor/raw
image decodes use detached worker inputs and resize sources to a maximum 256-pixel edge. Unsupported
resource types remain selectable named rows without attempting to decode `.tres` as images. Models
use path-loaded optional 3D helpers; stripped 2D builds never parse their 3D implementations.

## Bounded work

`LazyLoader.enqueue(produce, apply, valid = Callable())` returns admission success. A loader queues
at most 128 jobs and has at most four submitted jobs. `valid` runs only on the main thread and drops
work whose cell has left the window. `reset()` advances the owner's generation, clears queued work
and ignores stale results while accounting for already-started work until delivery. Pickers retry
rejected visible work instead of silently leaving permanent empty thumbnails.

`JobSystem.try_submit_streaming()` adds optional aggregate backpressure: queued jobs, active jobs and
results awaiting delivery share a 128-job admission threshold. Existing guaranteed world-streaming
submission remains available and unchanged. Explicit lane cancellation notifies bounded submissions
with null results so loader accounting is released; callbacks must tolerate null. Worker startup
caps the automatic provisional pool at 16 before adopting the saved worker setting.

`FrameWorkBudget.remaining_us()` and `FrameWorkBudget.charge(start_us)` share a cooperative 4 ms
main-thread budget per process frame across artwork completion, lazy fallback and both JobSystem
finalize lanes. Check remaining work before starting a unit and charge its elapsed time afterward.
An atomic callback cannot be preempted; overshoot prevents further work in that frame. This budget
is for presentation/loading, not authority clocks or simulation time. Worker count does not enlarge
this shared main-thread budget.

`ModelThumbnailer.request()` / `request_built()` return a cancellation token, zero for immediate
results, or minus one for backpressure. `cancel(token)` removes queued work and suppresses active
delivery. Each helper queues at most 64 requests; at most two helpers render simultaneously; the
shared 128-pixel image cache retains at most 96 entries. Already-started resource requests drain
safely; detached model instances are discarded when their owner leaves the tree.

## Verification and limits

`tools/verify_asset_picker_virtualization.tscn` checks 10,000 rows against viewport-dependent bounds,
scroll recycling, controller navigation across the window, stale model delivery, logical selection,
close/reset, queue admission/cancellation and compatibility service/shell ownership. Existing
`verify_asset_picker_filters.tscn` and `verify_card_browser_artwork.tscn` remain consumer checks.
Run profile-writing scenes with an isolated user directory through the contract runner.

Headless bounds do not establish rendered frame percentiles, GPU readback cost, Android worker
capacity or controller hardware ergonomics. Atomic image decode/texture upload and model
instantiation can exceed a cooperative budget and need device measurements.

See [ADR 0109](../../architecture/decisions/0109-cross-mini-game-runtime-contracts.md) and
[the shared mini-game UI contracts](../shared-mini-game-ui.md).
