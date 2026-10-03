# ADR 0016: TD runtime, roster and profile contracts

Status: accepted

Date: 2026-10-02

IconsTD adapts shared cards to a real-time, spatial game. Shared card descriptions remain authoritative inputs; TD-specific targeting, durations, costs and useful recipients are explicit adaptations. TD uses shared typed resistance, healing and element helpers, but does not fabricate a TCG board to execute turn-based Special resolution.

TD loadouts contain at most four distinct owned S25 Icons and four distinct supported S25 Specials. A playable loadout needs an Icon. A shared roster editor accepts optional per-class limits, seasons and an eligibility callback; its default remains an Icon roster. TCG deck rules and other games' class limits stay with their existing owners. The TD engine independently validates its registered loadout and action limits. Legacy selections displaced by the smaller Icon cap are retained as reserve data.

The engine owns time, spatial targets, cast validation and terminal state. Preview and commit use the same targeting contract. Simulation steps retain elapsed time, and rendering resize preserves path progress. No further combat or reward mutation occurs after a terminal result. Healing towers heal an injured base in range or use typed healing damage against Undead; they do not deal ordinary damage to Living or Mech creeps.

Specials use local circles, one charge per wave and Essence costs. Authored SP bonuses increase kill/wave Essence with fractional carry; spending and sale refunds are excluded. TD owns real-time effects and any base protection, corpse consumption and temporary support. Concrete conversions live with the TD Special implementation and its gameplay documentation.

TD progression belongs to the initiating profile. Each attempt carries profile, mode, content eligibility and a unique run ID. Qualified Campaign results settle once before the result screen claims progress is saved; navigation and Retry are separate actions. A failed save does not claim committed progress or unlock achievements. Retry creates a fresh attempt. Quick Play, custom/modded and developer-assisted runs do not grant Campaign progress or the new Campaign achievements.

Profile storage is authoritative over plugin-slot snapshots. Migration preserves unqualified old clears without presenting them as proven Campaign results, and rejects cross-profile restoration. Existing achievement unlocks remain intact. Shared UI and audio consume outcomes rather than implementing reward or combat rules.
