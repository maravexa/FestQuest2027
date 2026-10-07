# ADR 0043: Original native snapshots and observable combat events

Status: accepted

## Decision

The native adapter keeps its existing complete snapshot API by default. Godot
opts into `compact: true`, which retains all live unit state and replaces deck
unit presentations with their UID/code identities. Rules, RNG, target ordering,
hashes and complete-API fields are unchanged. Legal-target candidates are built
once from live zones, sorted by UID, and passed through native targeting.

Read-only `state`, `metadata`, `catalog` and `generate_deck` requests skip the
rollback clone: they read immutable game state or create independent local games.
All mutating requests retain clone-and-restore error/panic behavior.

Reviewed vendor patches add presentation-only observations at native damage and
actual creature-death resolution after the predeath veto. Scoped source context
around attack and skill execution identifies attacks and abilities; poison is
identified at native poison damage. Delayed lethal poison preserves its damage
context until native death resolution. Removal, returning a creature to a deck,
cloning and transformation are never inferred to be deaths. Unknown causes are
reported as game effects without inventing an attacker.

Observations exist only when effects are requested. AI clones omit the observer,
and observation state is excluded from game hashes. The adapter returns the
observations as a sidecar without changing existing effect IDs or ordering.

Explicit field-creature activations targeting a creature produce an
`ability_target` event with source/target UIDs and sides, creature kinds,
source element, activation cost/element, resolved presentation element and
actual positive damage total. The presentation element is the activation element
for a paid ability, otherwise the creature element. Presentation decides which
of these events to draw; the event never grants legality or applies damage.

The Godot adapter formats death logs and illustrated references from authoritative
events. A cloaked identity at either boundary of the atomic move contributes no
public name/reference. Tracer events with hidden source/target identities are
visible only to viewers entitled to both identities; other views receive only
the event sequence/type/side and a hidden marker. LAN validation bounds event
fields and never accepts private visibility metadata from a snapshot.

## Verification

Native tests compare compact/full live state, immutable reads after rejected
read-only requests, native damage and poison causes, and non-death removals.
Effects-enabled/disabled fixtures compare hashes and subsequent RNG. Godot
privacy tests activate actual Original Devour, verify source-attributed death
logs and ability color selection, and reject malformed/private LAN payloads.
The snapshot benchmark compares complete and compact requests on the same
seeded AI4 game after 35 actions; it reports encoded sizes and local timing,
not a cross-platform performance guarantee.

## Related

- [Native engine contract](../../../mods/iconic_elements/native/README.md)
- [Source provenance](../../../mods/iconic_elements/third_party/openetg/README.md)
- [Alternate engine boundary](0025-iconic-elements-mod-engine.md)
