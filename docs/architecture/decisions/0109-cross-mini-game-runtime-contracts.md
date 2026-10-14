# ADR 0109: Cross mini-game runtime contracts

Status: accepted

Date: 2026-10-14

## Decision

The cross mini-game audit is implemented through additive adapters around existing game owners.
Rules, RNG streams, target ordering and terminal outcomes remain authoritative in their games.
Shared presentation components do not become a shared rules engine.

Gameplay input uses namespaced actions and explicit movement/aim/command adapters. Keyboard,
controller and touch invoke the same game actions. Modal suspension and focus loss clear held
input; local suspension does not stop authoritative LAN clocks. Shared touch controls own each
finger independently and release their actions when hidden or removed.

Per-game rendering adapters consume only supported settings. Decorative 3D effects adopt the
existing Off/Low/Medium/High quality values without changing simulation or fog knowledge. Optional
3D implementations remain path-loaded outside stripped 2D products.

Profile progression for Empire, Arena and Brawl is stored in separate profile documents. Legacy
plugin payloads remain recoverable migration input; they cannot overwrite an existing profile
document or settle a run into a different profile. Terminal receipts freeze the initiating profile,
qualification and outcome and are committed once. Roster policies validate both saved input and
launch and retain unsupported identities as reserves. Existing public IDs and slot keys remain.

Reviewed executable ruleset providers and effect/mode adapters register explicitly with versioned
capabilities. Ordinary data packs cannot register UI providers. Mod hooks dispatch only named,
documented payload contracts and their returned values are validated by the owning service.
Content conversion and editor persistence use the same domain validators before registration.

Generic catalogue presentation and artwork loading belong to shared infrastructure. Existing TCG
paths remain compatibility adapters. Visible cells, outstanding loads and finalize work are bounded;
selection belongs to stable item identities rather than recycled nodes. Worker jobs use detached
inputs and generation guards, never mutable live match graphs.

## Compatibility and verification

Preserve save IDs, resource paths through adapters, enums, wire fields, RNG draws and event order.
Changes in progression ownership migrate conservatively without inventing past qualification.
Focused isolated checks exercise real owners, restart/failure paths, action routing, geometry and
bounded work. Rendered Android/controller/thermal acceptance remains separately recorded device
evidence; headless checks do not certify it.

Supersedes ADR 0108's physical TCG ownership for generic artwork/catalogue infrastructure;
its public compatibility paths, identity and lifecycle contracts remain in force.

Extends [ADR 0072](0072-particle-runtime-quality.md),
[ADR 0078](0078-tcg-ruleset-host-providers.md),
[ADR 0103](0103-mini-game-ui-descriptors.md) and
[ADR 0108](0108-shared-card-browser-artwork-lifecycle.md).
