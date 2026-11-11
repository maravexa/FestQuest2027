# S25 stateful native spell slice

Date: 2026-11-10. Local source batch after `cac36638`; no commit, push or release.
This extends the [eight-spell slice](2026-11-10-elements-s25-native-port.md),
not a completed S25 port. [ADR0170](../architecture/decisions/0170-elements-s25-stateful-spells.md)
owns its durable state and adaptation contracts.

## Delivered boundary

42 of 197 source cards have explicit gated development spell programs: the prior
eight plus healing/cleanse/Recall, timed attack/HP/armor/resistance/dodge/speed,
spell-attack buffs, Fire/Poison pips, elemental surges, banded damage, owner-resource
schedules, Eclipse and Blood Ritual. Identity remains allocated for all 197 cards;
identity inventory is not conversion. All 104 creatures, 45 Gear and six Specials
remain unconverted. The six are Mass Dispel, Forest Stampede, Steal, Grave Robbing,
Necromancy and Regrowth; they depend on stance, attachment and ordered grave state.

The schema-2 ledger adds source traits for all 197 cards. Actual CardDatabase
names/classes/slots, printed stats, life/faction, companions, attack type and
canonical keywords are checked through Godot. All original source resource hashes
and stable numeric allocations remain. Programs compile to immutable Rust data;
unsupported shapes/parameters and runtime-authored skills remain rejected.

Native authoritative state owns pips, clocks, temporary modifiers, overheal,
healing-suppression budgets, Frost readiness, recurring effects and temporary
resource grants. Copy-on-write clones and hashes include it. Tests distinguish
current-turn surge expiry, full-round buffs and owner-only recurring schedules;
repeated Feast pulses use strongest/longest renewal, while resource casts stack.
Blood Ritual tracks capped actual grant pools, spends temporary quanta first and
expires only their unspent balance. Recall retains UID and resets printed state;
a full hand rejects a field activation without mutation.

The actual native pool is still `iconic_s25_development_v1`, always unready. No S25
child pack, player unlock, owned cards, campaign, rewards or menu is activated.
Default Original builds do not require the partial mapping data. Developer builds
remain excluded from product exports and release recovery manifests.

## Fidelity findings and explicit adaptations

The initial native candidate incorrectly raised maximum HP for Mending, treated
Undead direct Poison as immunity, and reused a native full-turn delay for source
stun. Real source comparisons exposed these issues. Final overheal preserves the
printed maximum, direct Poison retains innate Undead resistance with pip immunity,
and stun subtracts action steps. A separate successful Frost roll locks readiness
for the incoming owner's turn; stale comments alone did not establish that rule.
Fire suppression is armed after decay and spent once across ordinary healing.

One source discrepancy remains explicit: `resolve_feast_heal()` restores HP to
Mechs through `can_heal()`, contrary to its own comment and the documented Heal
matrix. The native implementation follows that matrix. The golden checks both
actual outcomes (source 13 HP, native 10 HP from a 10-HP Mech) as a named exception.
No TCG production rule or replay behavior was changed to force agreement.

Native quanta replace source spawn points and native spell payment precedes
resolution. Shield-stat buffs currently become per-hit armor, not the TCG's
depleted shield buffer. Spatial spells use the production Elements drawn row and
preserve center/near/far order and UIDs; the source's other-rank collateral has no
identical three-row mapping. Native costs/affinities and paired variants remain
provisional. Surge proc bonuses are stored for the remaining source-creature
on-hit implementation; current spell fixtures do not establish that interaction.
These are development adaptations/remaining conformance, not full source parity.

## Reproduction and evidence

Workspace/evidence: `/home/mara/Documents/Codex/2026-11-09/task/s25-effects/`.
The `project` symlink reuses the preserved isolated S25 source/import/Cargo
workspace. Godot is pinned 4.7.2; every engine run uses disposable absolute XDG
roots. Native runs use installed Rust 1.94.1 directly with offline Cargo, avoiding
the unavailable snap shim. No dependency or infrastructure installation occurred.

| Check | Final result and boundary |
| --- | --- |
| `build_native.py --s25-development --debug --test --jobs 2` | 159 wrapper tests plus 31 upstream tests pass (`native-complete.log`). Includes 24 new healing/global/timing cases; overlapping ordinary tests are not additional independent coverage. |
| Ordinary `cargo test` | 129 wrapper tests pass with S25 disabled (`original-tests.log`). The 31 upstream cases above run separately without the development feature. |
| `elements_s25_native` | 194 Godot assertions pass (`source-goldens-final/results.json`): prior ABI/payment/target tests, full 197-trait ledger and actual source-resolver immediate comparisons for 41 programs across Living/Undead/Mech, with the named Feast exception. Recall is checked separately because the synthetic source template differs from the native Frog template. Outer pip RNG outcomes are not compared across generators. |
| `elements_season_contract` | 27 assertions pass; partial native readiness cannot admit the sealed season. |
| Original response comparison | Both ordinary and development private libraries match all 395 checked response digests from the installed tested library. Includes catalogue/metadata and three seeded decks with up to 64 AI actions each. Behavior comparison, not a timing budget or cross-binary checkpoint migration. |
| Data-absent ordinary build | Passes with `s25_native.json` parked; source restored byte-identically and ordinary build metadata remains false. |
| Original integration/recovery | `iconic_elements` passes 5,385 assertions over 478 core cards; separate match and session restart selectors pass; rewards pass 156 assertions. `elements_s25_inventory` passes. See `original-recovery/results.json`. Same-library restart does not certify replacing an older saved library. |
| Authoring/release guards | Ten authoring tests and eight release-manifest tests pass. Source hash drift, unsupported programs/parameters, strict types, duplicate fields, omitted treatments and content-kernel binding remain checked. |
| Vendor provenance | 37 pinned files and 59 reviewed patches verify; the three new effects patches append to the earlier patch chain. |

Exploratory compile/test logs and failed golden attempts remain alongside accepted
evidence. The trait failure was a fixture String/StringName array comparison;
normalizing companion IDs fixed it without altering source cards. No failure log
was overwritten as successful evidence. The final accepted runs bind their source
manifests. Assertion totals describe fixture scope, not whole-game acceptance.

## Preserved data and remaining work

Review/integration excludes `native/bin/` even though installed libraries and
build metadata are tracked. The 21 previously recorded Original recovery,
profile/catalogue/version and artifact inputs remain byte-identical. Existing
UI, Testing Editor, performance and foundation work is retained. No profile,
recovery journal, release artifact or LAN page is modified.

Continue with ordered grave/attachment/stance state and the six dependent Specials,
then complete all operative creature and gear mechanics and their fidelity tests.
Finish source-creature procs, ownership, native presentation and interaction
conformance before claiming all 197 conversions. Add independent S25 profile/deck/
progression/reward namespaces, the actual child mod, Original `quest >= 7` unlock,
and the six challenge tiers/level-only carousel. Frozen content/native identity
must then flow through recovery and LAN. Current exact-byte recovery is preserved;
there is no hash alias or automatic cross-binary save migration.

No new APK/export, physical Android or controller/audio/render acceptance is
claimed for this native slice. Existing Android smoke evidence belongs to code35,
not this partial build. There is no newly pushed remote CI run for local edits.
