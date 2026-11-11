# ADR 0169: Native S25 authoring and development boundary

Status: accepted for the authoring/development boundary; full S25 remains unfinished

Date: 2026-11-10

## Context and policy

Mara explicitly requested every S25 IconsTCG card adapted to meaningful Elements
mechanics, including active and passive abilities. That resolves the earlier broad
adaptation-policy question in ADR0168: follow the operative source mechanics and
write accurate native descriptions. Use reasonable native adaptations, preserving
card identities, targeting, effect order and roles. Do not replace utility effects
with damage or silently discard operative defense/passive abilities. A broad
nearest-template conversion is not the selected policy. No additional product
answer is needed for the direct mappings delivered here.

This decision supersedes ADR0168's statement that the adaptation policy is pending.
Its faithful Original base, child ownership, False Gods unlock and frozen content
identity rules remain. The sealed S25 contract now requires all 197 source cards
and explicit native readiness; a partial matching count is insufficient.

## Decision

- Original remains the default native catalogue and rules path. Partial S25
  support is compiled only with `--s25-development` / Cargo feature
  `iconic-s25-development`. Ordinary native builds do not read the unfinished
  season data or require its TCG source roster.
- Reserve stable source IDs/codes for all 197 cards. Base codes 2500–2696 and paired
  codes 4500–4696 do not collide with Original. The ledger is explicit, sorted and
  never reassigned by runtime iteration. Upgraded pairs are not an extra source
  card or an approved upgrade/balance design.
- Reviewed source-owned JSON compiles to immutable native definitions, target
  policy and bounded effect programs. JSON engine requests may select only known
  compiled catalogues; they cannot upload code/programs or create card identities.
  Unknown effects, unsupported card shapes, missing slot treatment, changed source
  hashes and collisions fail at build time. No elemental or damage fallback.
- The development catalogue has a distinct ID from sealed playable S25 and always
  reports `ready_for_play:false`. Its mixed Original/S25 pool supplies native test
  targets, not production S25 deck legality or campaign generation. No child pack,
  profile unlock, progression, loot, LAN or player menu activates this preview.
- The chosen pool/content digest binds mapping/balance data, source identity,
  runtime Rust/code-generation/CSV inputs and the dependency lock, and participates
  in native hashes and clones. The
  default Original hash path and existing Skill discriminants are preserved.
  Local source additions and patches retain pinned upstream provenance.
- Development artifacts carry explicit per-target metadata and are rejected by
  the exporter and release recovery-manifest preparation. Default builds record
  the development flag as false; legacy metadata without the flag remains valid.

Only eight straightforward Specials are implemented in the first slice. Native
delay preserves source stun duration; direct damage and ordinary spell damage
remain distinct; area targets are captured in slot order and later effects never
retarget a death replacement. Quanta affinities/costs and paired variants are
explicit provisional authoring data, pending season balance validation.

Arrow Volley retains a legacy attack resource which its current Special resolver
does not execute. Record that inactive source slot explicitly, rather than adding
its damage to the operative three-damage area spell. This is not permission to
drop an operative creature defense or passive slot.

## Recovery and delivery

Keep the tested installed native artifacts and releases intact during partial
work. New development libraries live only in disposable workspaces. Original
catalogue/seeded-response equivalence and same-library restart tests are separate
claims from cross-binary recovery compatibility. Existing recovery correctly
binds exact native bytes; this decision adds no migration or native-hash alias.
A later release must resolve that boundary before replacing an installed library.
Missing/changed identities preserve saved data and fail closed.

Full card conversion, creature/equipment/timed-effect support, season-specific
ownership/decks/rewards, recovery/LAN integration, content identity through stripped
exports and physical Android acceptance remain required before activation.

See [ADR0168](0168-elements-season-content-boundary.md),
[the native-port report](../../audit/2026-11-10-elements-s25-native-port.md) and
[the active plan](../../plans/mini-game-foundation-refactor.md).
