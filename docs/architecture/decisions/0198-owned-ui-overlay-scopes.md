# ADR 0198: Viewport-owned UI overlay scopes

Status: accepted for phases 1–3; downstream game adapters remain separate.

## Contract

`shared/ui/overlay_host.gd` owns active overlay ordering and focus for each UI viewport.
Registration preserves the original navigation/lifetime owner and defers canvas attachment
until scene-tree notification dispatch completes. Each registered surface receives a unique
canvas layer starting at 300; local z values describe composition within that surface.
Do not allocate competing canvas layers in migrated popup implementations. Existing local
z constants remain compatibility values, not global priority declarations.

Modal scopes block local gameplay input and contain focus. Passive card inspection may
appear above its current scope; a new modal retires pending/visible inspection. Backdrops
are passive registered surfaces paired with their choice viewer. Hiding or freeing the
original owner retires its surfaces. A hidden surface can reopen; a hidden owner does not
silently reactivate an old popup when shown again.

Input uses the same viewport boundary as drawing. Legacy modal discovery remains for
unmigrated controls and filters candidates to the caller's viewport. Loading-gate metadata
is available before `node_added` discovery. Modal roots seal outgoing wheel propagation;
scrolling within their content retains normal behavior. Decorative element pips ignore input.
Android Back dispatches the existing Escape path after notifications, coalescing repeated
requests against the active scope. Application suspension retains the existing game-owned
pause/checkpoint policy.

The host never pauses a SceneTree, controls authoritative simulation, changes persistence,
or adds player controls. TCG local/multiplayer and Elements Original/S25 retain their
existing clock, pause, recovery and reward owners. Arena, Brawl, TD and Empire-specific
input/presentation adoption is a later phase; shared popup fixes apply to their consumers.

## Tradeoffs and verification

Separate canvases isolate descendant z escalation with a small per-active-surface cost.
There is no per-frame tree traversal in the overlay host, no extra render texture, and no
per-card canvas. Focus enumeration occurs only on focus correction or traversal. Original
owner signals preserve cleanup despite reparenting. Scene-tree paths through an overlay's
immediate parent are not a supported navigation interface; use its retained reference.

Run `owned_ui_overlays`, the card-game presentation/lifecycle selectors, and project script
parsing locally with isolated profiles. Assert actual hit delivery, focus containment,
viewport isolation, owner cleanup, nested popup ordering and repeated opening. Render actual
production screens at 1920×1080, 1280×720, 1024×600 and 1024×768 with normal/enlarged text.
Desktop synthetic events do not certify physical Android touch, Back, lifecycle or latency.
Hosted workflows remain disabled under ADR 0197.
