# 0136 — Opt-in phased browser initialization

Status: accepted. Extends0133 and0135 without changing synchronous popup consumers.

CardBrowserController exposes `phased_initialization`, selected before mounting, and `wait_initialized()`. The latter resolves true only after filter and grid widgets exist, or false when construction is canceled. A default browser still constructs its widgets synchronously. Initialization is not visible-content readiness: binding, guild work and exact artwork completion remain separate gates.

The TCG Shop/Deck owner opts its inventory browser into phases and awaits initialization before applying host filters or relocating filter containers. Deck startup does not build the hidden Shop detail panel; the existing tab switch constructs it on first use and reuses it within that menu. Shop-start routes still construct it before readiness. Other battle, sandbox and picker consumers retain their existing immediate-widget behavior. Elements inventories already supply external staged filters and disable built-in browser filters, so do not pay for a second filter tree.

Filter sections charge the existing aggregate work budget. Hosts include shell and header work in their budget charges, phase deck/shop sections, and do not charge suspended coroutine wall time or impose unconditional frame waits between those phases. Interactive binding retains its local cap: borrowing the entire shared remainder regressed the measured Shop path and was rejected. Atomic widget creation cannot be preempted; measured long frames remain a separate acceptance requirement.

Menu cards receive final geometry before binding. Their face layout is performed once per bound content/size/stacked mode (and Elements compact mode); release resets that cache. Artwork delivery only updates artwork and never marks a pending binding ready. No instantiated Controls are pooled across scenes.

Validation must cover default immediate widgets, phased completion, cancellation resolution, source/filter configuration, reused tile contents, resize and stacked/compact face parity, host relocation, input/art readiness, and production menu timing. Physical Android acceptance is separate.
