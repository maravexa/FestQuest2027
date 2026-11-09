# ADR 0155: Public attack paths through Cloak

Status: accepted

Date: 2026-11-08

## Decision

Cloak conceals card identities and intermediate unit state, while physical attack paths remain visible outside the concealed zones. The owner retains its own source information. Other viewers receive redacted attack events: hidden endpoints have no card identity or instance UID, no native slot, and no hidden status/HP/charge snapshot. A hidden attacker uses a neutral tracer color. Player HP remains public. Spell/ability, contributor and hidden death privacy retain their existing policies.

Generic concealed creature launches resolve inside the fog region and emerge at its boundary. A hidden shield or weapon uses its public equipment footprint without revealing artwork or native identity. Fog renders above damage tracers; the public Cloak permanent remains legible. LAN validation accepts only the explicit masked endpoint shape and rejects leaked internal Cloak markers, native state, card identity or malformed UIDs. The LAN ruleset suffix advances from `presentation6` to `presentation7`, preventing older clients from accepting masked endpoints they cannot validate. Native damage, target selection, RNG and card rules remain unchanged.

Gravity Pull's badge derives from the owning player's currently selected native creature UID. An unactivated Gravity Pull ability alone does not imply an active badge. Retargeting and removal follow native state. Voodoo is presented as a named passive, without a duplicate trait badge. The pinned Original engine and the [community Voodoo reference](https://elementscommunity.org/wiki/Voodoo) agree that Lobotomize does not remove it; that rule is preserved. No exact original badge artwork or pixel layout is claimed.

Silence's hand marker follows native `casts == 0`, including expiry. Upgraded reel stars are visual metadata and never affect reward selection. The Buy, Sell and Upgrade surfaces keep existing inventory and transaction policies; Upgrade previews the upgraded identity while purchasing the selected owned base copy. Already-upgraded selections remain inspectable with a disabled action.

## Verification

`elements_polish` exercises native Gravity Pull/Silence actions, visible badges and expiry, real Cloak volleys in both directions, redacted view validation, generic endpoint geometry, fog order, upgrade conversion/currency behavior and reel stars. `original_voodoo_survives_lobotomy_and_relays_nonlethal_damage` and `original_gravity_pull_retargets_and_clears_with_its_selected_creature` verify native behavior for both owners. Existing privacy, presentation, editing, reward and recovery checks remain regression coverage. Rendered desktop checks and physical Android acceptance are separate.
