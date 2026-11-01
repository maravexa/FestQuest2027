# 0139 — Quit drains owned resource loads

Status: Accepted

## Context

Quitting while a menu scene is loading can tear down resource dependencies before its worker finishes. Audio shutdown alone does not protect scene loading. Native requests cannot be canceled safely.

## Decision

ThreadedLoads tracks each path and shares its native request between consumers, collecting each native task once, including failures. Application quit rejects new requests and cancels the presentation owners in the menu_quit_owners group. The quit coordinator waits up to ten seconds for tracked requests, then retains existing save/audio shutdown handling. A timeout aborts quit, keeps collectors/tree alive and displays a retry notice; it never treats a pending request as drained. New navigation can resume after the abort, but canceled destinations stay canceled.

MiniMain launches use the same helper. ProfileBar validates its canceled loading overlay before presenting a result. Normal scene/menu cancellation remains asynchronous. This covers application-owned requests through the helper, not every engine/plugin-internal background task.

## Validation and limits

`tools/verify_threaded_quit.tscn` checks duplicate consumers, exactly-once collection, timeout/recovery and an intentionally missing resource. Its EXPECTED_LOAD_FAILURE markers delimit the expected native errors; errors elsewhere remain failures. Pending/normal exit and repeated navigation require rendered integration checks. Keep native texture and count-zero RefCounted loader warnings separate: this coordination does not claim their root causes are fixed.
