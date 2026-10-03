# TD rewards and content eligibility

Status: accepted

Date: 2026-10-03

This supersedes ADR 0019's global card/map-pack exclusion. TD's authored Campaign only uses S25 cards and built-in maps. ModLoader imports extra cards into the MOD season and refuses replacement of shipped IDs, so merely installing those cards or unused maps cannot invalidate a Campaign result. A selected custom map or an enabled user hook targeting TD still makes that run practice. Tests must cover an unrestricted, card-only user pack as well as shipped packs.

Qualified finite Campaign wins offer the existing TCG Spoils of War machine, with its tier spin counts, win chances, outcome tables and S25 reward scope. TD supplies its frozen opponent's pillar cards and commander. It does not duplicate the reward tables or award a separate clear-currency payout. Endless has no victory and therefore no victory spins. Progress commits before the reward UI. A run's spin entitlement is claimed once before spinning; rewards cannot cross initiating profiles or be rerolled by rebuilding the result screen. Unfinished animations are not resumed after closing the application, matching the current TCG presentation lifecycle.

Quick Play uses the same S25 commander catalogue for built-in maps and displays the opponent it will actually launch. Custom maps keep their authored pools. Quick Play remains practice. Buying a locked Special requires a deployed permanent Icon, enforced in the engine for both mouse and keyboard actions.
