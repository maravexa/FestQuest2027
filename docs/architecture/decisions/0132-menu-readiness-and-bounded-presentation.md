# Menu readiness and bounded presentation

Status: Accepted

Menu responsiveness has separate milestones: immediate feedback, first rendered shell, visible content ready for interaction, and completion of background artwork. A painted loading shell must not be reported as interactive content.

Navigation owns cancellation and consumes input accumulated during construction until the initiating press has been released. Deferred work belongs to its scene and profile revision; closing or replacing the scene invalidates it. Presentation scheduling must not change gameplay RNG, rewards, saved deck identity, or collection balances.

Catalogue presentation allocates widgets for visible and overscan rows, not every entry. The complete filtered model remains available for search, keyboard traversal and selection by stable key. Artwork uses the existing shared bounded service, with cancellation and stale-binding checks. Shared models may cache immutable authored data by revision; ownership and currency remain live and profile-scoped.

Performance acceptance records cold application startup separately from first menu use and warm repetition. Readiness, longest frames and retained objects are measured on actual routes. Desktop simulations do not establish Android acceptance.

Faction orb composition uses one worker and private Image data; resource reads and texture upload remain on the main thread. A small immediate composition is replaced in the same texture object by the full 256-pixel image. Profile/revision caches own texture lifetimes; queued jobs hold weak targets and discarded profiles cannot overwrite new textures. Hidden statistics retain only their latest inputs and render when shown.

The readiness gate also queries visible browsers: all currently visible card widgets must be bound before input opens. Offscreen overscan and artwork remain background work. Detail popups are created on the first inspection request and reused, not constructed while hidden on menu entry.

Campaign and Quickplay retain at most 512 read-only authored deck resources in a shared LRU cache. Content hashes invalidate same-size rapid saves; directory scans remain live and preserve original order. Player drafts, profile ownership, pool selection and RNG are not cached.
