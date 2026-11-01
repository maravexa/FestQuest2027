# 0135 — Menu readiness and operation snapshots

Status: accepted for the UI50 implementation; performance targets remain measured acceptance criteria.

Menu loading distinguishes first feedback, visible card bindings, resolved visible artwork, and input readiness. Browser artwork completion is bound to the current tile generation; missing artwork is a completed resolution, while backpressure remains pending. Non-browser artwork subscribers are included when visibly within the menu and clipping ancestors. Offscreen overscan does not compete with visible startup bindings. Input guards remain until visible work resolves and input releases.

Browser bindings and guild construction use the shared cooperative frame budget also used by asset finalization. The original 4 ms budget is retained outside loading menus; registered loading menus share a 12 ms budget. Atomic callbacks can overshoot; this is not a hard real-time guarantee. Menu owners stage work and check lifetime after awaits. No cross-scene Control pooling is introduced.

Authored deck snapshots validate each path once per operation through the existing content-hash cache. New operations validate again, including same-size/same-second edits and deletion. Campaign preparation loads templates before random draws, retaining traversal and draw order. These are template resources, never mutable player drafts.

Elements menu callers explicitly request read-only validated definitions. Ordinary callers retain independent copies. Template revisions are derived from authored card content and scoped to the active profile; ownership and balance remain live presentation overlays. Editors must not mutate read-only menu resources.

The existing bounded artwork cache remains unchanged: a larger-cache experiment did not show a reliable benefit. A measured, owner-scoped prewarm of the core Deck PackedScene begins after main-menu presentation. It retains one resource, instantiates no Controls and drains its native request exactly once even after owner cancellation. It moves dependency work earlier rather than removing it; startup and route timings must be reported separately. Physical Android acceptance remains separate from desktop diagnostics.
