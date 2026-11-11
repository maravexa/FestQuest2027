# Pinned openEtG engine source

Source: [serprex/openEtG](https://github.com/serprex/openEtG/tree/1a86d6f81e020d781ad7c203cede320cced1ca64), revision `1a86d6f81e020d781ad7c203cede320cced1ca64`. The upstream MIT license and copyright notice are preserved in [license](license). This bundle contains the tracked Rust subtree and both card CSV inputs required by its build script. Original `vanilla/views/Result.jsx`, `vanilla/views/MainMenu.jsx`, and `Card.js` are also pinned as the source of loot selection, reward tables and free-card eligibility. Only `CardSet::Original` is exposed by the native adapter.

`UPSTREAM.json` records SHA-256 hashes of the original upstream files. `local_patches` identifies the following changes, with complete reviewable diffs:

- [native-deckgen.patch](native-deckgen.patch) removes the WebAssembly-only compilation gate from `deckgen_ai4`. Its original implementation is unchanged and can now be called from the desktop adapter.
- [presentation-quanta.patch](presentation-quanta.patch) observes positive resource deltas around the original pillar and pendulum resource branches and emits existing `Fx::Quanta` events. It does not change quanta calculations, caps, RNG, game state, skill selection, or move ordering. Native fixtures compare game hashes and subsequent RNG with effects enabled and disabled.
- [presentation-spending.patch](presentation-spending.patch) emits negative `Fx::Quanta` records for the actual elemental pools consumed by a successful payment, including Chroma distribution. It reads the already-computed before/after pools and does not change affordability, RNG, caps, or state.
- [original-opening-hand.patch](original-opening-hand.patch) fixes the existing Original opening redraw branch to inspect only occupied hand slots and return only real card UIDs to the deck. The upstream eight-slot array contains an empty UID `0`; dereferencing it crashes paid-only openings, and returning it to the deck corrupts later draws. This correction preserves the branch's intended redraw, real-card ordering, and RNG calls. Native fixtures verify deterministic opening state, 30 distinct real cards, and no zero UID in hand or deck.

- [custom-cards-game.patch](custom-cards-game.patch) adds owned immutable card overrides to each game, shared by clones. Card creation, transformation, native lookups and random-card predicates use the match-local copy; the hash includes edited values when present. Empty overrides preserve default behavior.
- [custom-cards-text.patch](custom-cards-text.patch) lets native text borrow an edited card without requiring static storage. It preserves the original wording while rendering actual edited values.
- [presentation-events-game.patch](presentation-events-game.patch) and [presentation-events-skill.patch](presentation-events-skill.patch) observe damage, actual healing, and actual creature deaths with scoped attack/poison/ability source context. They do not infer death from removal and honor predeath vetoes. Observers are absent from AI clones, disabled without effects, and excluded from hashes/RNG; existing effect enums and ordering are unchanged. The native adapter consumes this separate sidecar for public logs and interaction presentation.
- [presentation-attack-targets.patch](presentation-attack-targets.patch) adds presentation-only Original attack attempts with their resolved shield, gravity-pull creature, or player endpoint and post-block amount. It does not alter combat state, targeting, RNG, or trigger order.
- [presentation-groups-game.patch](presentation-groups-game.patch) and [presentation-groups-skill.patch](presentation-groups-skill.patch) bound individual Original attacks and record the actual dodge outcome. Shields intercept only when they prevent damage or dodge. Group markers use the observer sidecar; the dodge flag records the existing roll without adding RNG calls or changing combat decisions.
- [presentation-removals.patch](presentation-removals.patch) reports exact-UID removals from direct destroy and non-creature death paths. It observes only successful removals, keeps stack decrements silent, and does not add death triggers, zones, RNG calls, or game-state mutations.
- [presentation-replacements.patch](presentation-replacements.patch) reports the distinct creature instance installed into a just-vacated death slot, allowing Phoenix/Ash and other death replacements to swap at the death impact without changing their rules or identity.
- [presentation-effective-hp.patch](presentation-effective-hp.patch) reports effective post-effect creature HP, matching live snapshots when dynamic modifiers such as Scarab swarm HP keep a creature alive after its raw HP reaches zero. It changes only the presentation sidecar.

- [original-fidelity-game.patch](original-fidelity-game.patch) applies [wiki Patience bonuses](https://elementsthegame.fandom.com/wiki/Shard_of_Patience): non-Water +1/+0, Water +2/+2, flooded Water +4/+4. It adds an explicit per-player Halfblood low-hand draw setting: draw twice at two or fewer cards **before** the draw step, once otherwise ([Level 4](https://elementsthegame.fandom.com/wiki/Level_4)). Ordinary/False God draw behavior remains unchanged. The setting survives AI clones and participates in hashes when enabled. Burrow halves live effective strength in Original as well as Open, so buffs gained underground remain inside the half-strength rule.
- [original-fidelity-skill.patch](original-fidelity-skill.patch) readies creatures surviving Original Mutation/Improved Mutation for one activation, including freshly summoned creatures ([activation exception](https://elementsthegame.fandom.com/wiki/Rules_of_the_Game)). It preserves mutation probabilities, RNG, random stats/skills and status restrictions. Original Burrow now toggles only its state/cost; strength is derived from that state rather than destructively halved and doubled.
- [original-neurotoxin-game.patch](original-neurotoxin-game.patch) and [original-neurotoxin-skill.patch](original-neurotoxin-skill.patch) introduced counted Neurotoxin and cure/reset handling alongside the legacy flag. The later [original-neurotoxin-idempotence.patch](original-neurotoxin-idempotence.patch) corrects Original application to set that count to one on repeated hits; ordinary poison still accumulates and each affected card play adds one poison. Open's existing counted behavior is unchanged. The earlier skill patch's nested ability observation remains intact. Evidence: Elements 1.327 SWF SHA-256 `ed265382a655c0341d33c4995e31449c5f338e68474150424f1270659946298f`, decompressed DoAction tags `6268825` and `6351383`, relative offsets `8732–8832` and `8582–8682`; card-play penalty at button payload `6282876` offsets `15012–15061` and DoAction tag `6302586` offsets `15684–15733`. Independent fixtures in `../../native/tests/flash1327_poison.rs` also cover both-seat zero-damage blocks/dodges and Purify arithmetic/reset behavior. These bounded static slices do not establish complete engine parity, Adrenaline ordering, or every caller's intermediate timing. Original assets and recovered code remain outside this repository.
- [original-gravity-pull-weapons.patch](original-gravity-pull-weapons.patch) applies the existing Gravity Pull redirection branch to weapon attacks as well as creature attacks. Momentum and psionic attacks retain their earlier bypass branches; ordinary swords now damage and visually target the active guard.
- [original-fidelity-text.patch](original-fidelity-text.patch) describes those approved rules and the **existing** Flooding boundary: six safe native slots (eight initially). The strict zero-based drowning threshold is preserved; its historical five/seven wording remains unresolved. Adapter state exposes flooded slots and actual vulnerability separately for presentation.
- [equipment-readiness-game.patch](equipment-readiness-game.patch) and [equipment-readiness-skill.patch](equipment-readiness-skill.patch) make equipped weapons and shields immune to freeze/delay and give newly equipped items one activation. They also remove Basilisk Blood's indirect weapon delay so every status path respects the same equipment invariant.

Health observations include HP and maximum HP captured immediately after each effect, so the UI can preserve healing/damage order without deriving intermediate values from final state. The text patch also retains live spell Cast descriptions and specifies Fire Shield/Buckler's one damage per attacker. [ADR 0046](../../../../docs/architecture/decisions/0046-elements-fidelity-and-mod-currencies.md) records approval of wiki-supported corrections. Ambiguous Chimera/Aflatoxin, Readiness and Serendipity behavior remains unchanged.

Run `python3 mods/iconic_elements/native/verify_vendor.py` from the repository root to reverse these patches in memory and verify every bundled source hash. The native build runs this check automatically. Generated `src/rs/src/generated.rs` and `src/enum.json` are build outputs and are not upstream inputs.

The Godot-facing wrapper lives in `../../native/`; the Original path has no approximate or substitute ability implementation. The authored Akebono deck references unavailable Original code `3042` twice; the adapter rejects that missing card explicitly.

Exhausted Dissipation Shield and Dissipation Field removals emit exact-UID observations
through [presentation-exhausted-shields-game.patch](presentation-exhausted-shields-game.patch)
and [presentation-exhausted-shields-skill.patch](presentation-exhausted-shields-skill.patch).
These observers preserve the native removal, quanta, hashes and RNG. The adapter attaches
the nested shield removal to its owning attack impact.

The additive 1.327 behavioral batch is documented in [IMPLEMENTATION_1327](../../audit/IMPLEMENTATION_1327.md). [Actions](original-1327-actions.patch), [abilities](original-1327-abilities.patch), [catalogue](original-1327-catalogue.patch) and [rule text](original-1327-rule-text.patch) patches preserve the earlier mixed patches and Neurotoxin correction. Permanent both-seat tests live in `../../native/tests/flash1327_rules.rs`; historical quirks and unresolved behavior are explicitly separated from corrected slices.

The later `original-1327-flood-repair-{cards,game,skill,text}.patch` chain supersedes the historical Flooding wording above: Original now starts with five safe slots after completed placement. Open remains unchanged. The six-Aether Quint activation is an intentional remaster repair of the probable original spelling defect. See [implementation status](../../audit/IMPLEMENTATION_1327.md) for evidence and tests.

[original-1327-event-order-game.patch](original-1327-event-order-game.patch) defers Original Flooding upkeep until after creature traversal and restores actual Voodoo damage from base Nightfall removal. The Nightfall damage traversal uses slot order, seat 1 then seat 2; committed hits complete while retaining the first winner. Open mode, Eclipse removal and other permanent timing are unchanged. See [current sign-off](../../audit/CURRENT_SIGNOFF.md) and `../../native/tests/flash1327_events.rs` for evidence, controls and limits.

[original-1327-aura-deaths-game.patch](original-1327-aura-deaths-game.patch) extends final aura withdrawal to Eclipse, clears all aura casualties before death observers, reserves pending slots, and uses authored depths for explicit dispatch. Original creature death observers traverse interleaved seats by slot; Open rules remain outside those branches. See [implementation/evidence](../../audit/AURA_DEATH_IMPLEMENTATION.md) for the scope, depth inference and regression mapping.

`cast-capacity-game.patch` rejects explicit Original creature placement and summoning casts when their destination has no slot, before payment. Nymph targets use the target owner; Chimera consolidation and in-place transformations remain legal. Passive death/replacement overflow is unchanged.

The opt-in S25 development extension is separately owned local code, not upstream
Original content. `iconic-s25-{Cargo,build,lib,card,game,skill,text,aieval}.patch`
adds an append-only skill variant, explicit immutable development pool, native
program/text/target/AI dispatch and feature-gated generation. `src/rs/src/iconic_s25.rs`
is a recorded local addition; Original tables and source CSVs are unchanged. The
normal feature-free build excludes partial season data. See
[ADR0169](../../../../docs/architecture/decisions/0169-elements-native-season-authoring.md).

`iconic-s25-equipment-{game,skill}.patch` appends development stance/attack moves,
owned equipment lifecycle hooks and explicit either-side Poison-potion targeting.
`iconic_s25_actions.rs` and `iconic_s25_equipment.rs` are recorded local additions.
All earlier first-program, timed-spell and grave patch layers remain separately
reviewable. [ADR0172](../../../../docs/architecture/decisions/0172-elements-s25-equipment-and-actions.md)
records native adaptations and named source discrepancies. The opt-in feature
remains release-ineligible and does not activate a player season.

`iconic-s25-creatures-{game,text}.patch` adds gated source-body placement/cost and
combat dispatch plus complete profile descriptions. `iconic_s25_creatures.rs`
is a recorded local addition with immutable source stance/passive profiles.
The earlier 65 patch applications remain unchanged. [ADR0173](../../../../docs/architecture/decisions/0173-elements-s25-source-creature-profiles.md)
records the native geometry/combat adaptation and inactive legacy-keyword case.


`iconic-s25-paid-healing-target.patch` gives the optional S25 native healing cast
its own-side player/creature target policy. The ordinary card set and retained
published binaries remain unchanged. See [ADR 0187](../../../../docs/architecture/decisions/0187-elements-quanta-and-season-spoils.md)
for current season quanta and activation semantics.
