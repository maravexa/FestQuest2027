# ADR 0108: Shared card browser artwork lifecycle

Status: accepted

Date: 2026-10-14

## Decision

Icons TCG owns the virtualized browser and its asynchronous artwork lifecycle. Core and
detached mod catalogues supply metadata and artwork references without decoding a catalogue.
The browser binds metadata immediately, subscribes only for visible/buffer tiles, and cancels
subscriptions when a tile is parked, rebound, hidden or closed. Binding generations prevent
late results from repainting recycled tiles. Hidden presentations never request artwork.

A shared artwork service deduplicates source paths, prioritizes visible work, bounds in-flight
loads and retained texture bytes/count, and drains started loads even after subscribers leave.
Imported resources use ThreadedLoads; user images decode on the streaming worker when available
and create textures on the main thread. Synchronous compatibility getters share that cache.
Mod discovery indexes artwork paths; it does not decode all images.

Browser renderers expose artwork application and complete binding release. A supplied compact
renderer need not paint the inherited hand-card composition. Built-in filters can be omitted;
configuration updates can be batched and hidden grids suspend binding work.

## Compatibility

Card IDs, rules, ownership, save formats, skin selection and wire/privacy boundaries are unchanged.
Detached Original cards remain outside CardDatabase. Existing synchronous texture getters and
instance-based tiles remain supported. Browser optimizations do not impose card-game economy or
formatting rules on mods. Visible widgets may retain textures in addition to the bounded cache.

## Verification

Shared checks cover queue deduplication and limits, priority, cancellation, stale tile delivery,
cache eviction, metadata-only catalogue preparation and parked renderer cleanup. Existing core
and Elements catalogue/layout/presentation checks remain the consumer compatibility checks.
Headless benchmarks establish structural and CPU changes; rendered/device acceptance is separate.

Extends [ADR 0071](0071-public-card-presentation.md) and
[ADR 0075](0075-display-only-card-model-migration.md).
