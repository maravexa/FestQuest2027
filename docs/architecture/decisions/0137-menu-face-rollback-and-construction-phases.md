# 0137 — Retain prior menu faces and phase construction ownership

Status: accepted

The face-layout reuse and pre-bind geometry changes from0136 are rolled back together. Isolated differential tests reproduced a native dummy-renderer null-texture error with either partial rollback; the combined prior face/binding path passed six fresh production editing runs. This is a conservative mitigation, not a proven engine root cause. The phased browser initialization contract and lazy Shop construction from0136 remain.

Campaign construction checkpoints the shared work budget between header, active season, navigation and profile-bar stages. Its caller awaits completion before connecting callbacks or releasing readiness. Deck section construction opts into checkpoints only during initial owner construction; existing immediate tab-switch construction retains its synchronous path. Partial nodes are attached to their owner before suspension, so cancellation cannot orphan them. Each continuation validates owner lifetime. Suspended wall time is not charged as CPU work, and content/art/input readiness is not weakened.

Validation must retain strict native-error scanning, cancellation and final rendered checks. Passing repeated tests does not establish that the native texture failure can never recur. No engine patch or cross-scene pooling is introduced.

Campaign resize listeners are connected before its first suspended construction phase. Initial focus follows container layout settlement; otherwise follow-focus can retain an incorrect scroll offset after the poster resizes. The rendered verify_campaign_initial_layout check asserts visible poster tops and zero initial scroll at desktop and short-landscape sizes.

The initial Campaign page mounts empty before its normal/tutorial posters are added under the shared budget. Initial population opts into this path; later season creation and stats refresh retain synchronous defaults. Responsive columns and poster heights are recomputed as the mounted collection grows. Layout verification includes both ordinary and tutorial pages plus cancellation before readiness.
