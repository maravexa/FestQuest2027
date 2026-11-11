# ADR 0180: Separate sealed S25 runtime and retained Original identity

Status: Accepted. Date: 2026-11-11.

## Decision

Build the completed S25 programs as a separate explicit-load GDExtension class,
`IconicElementsS25Native`. Keep `IconicElementsNative`, the installed Original
libraries/descriptor/build information and all existing Original recovery inputs
byte-identical. Both adapters must coexist and answer independent requests in
one process. A sealed S25 adapter never falls back to Original or development.

The production catalogue `iconic_s25_v1` admits exactly the 197 source base cards.
The provisional paired forms and all Original cards are excluded from player
admission. The production default mark income is three faction quanta, matching the source
three-SP refresh budget without admitting Original pillar cards. This keeps a
one-point standing tax from accidentally suppressing all income. Its native END
payout remains the documented boundary adaptation. The development catalogue
retains its original one-income fixture default and mixed pool, separately
gated. No upgrade curve is invented for source cards that have no authored
upgraded versions. Numeric runtime overrides and sandbox mutation are rejected
by the sealed adapter. Source IDs, source class/rarity, all slots and compiled
content identity remain available as presentation metadata.

Use a dedicated build entry point and artifact directory, never the Original
build destination. Each native artifact gets an immutable checksum-named path
and its own descriptor/manifest. Retain previous artifact paths. An atomic index
selects the current artifact only after successful compilation/validation. Bind
native content/protocol and originating artifact checksum to S25 recovery. On the
same platform prefer those exact retained bytes; portable restoration may use a
verified local artifact with identical content/protocol/rules revision. Always
validate that local artifact against its own checksum, never against a foreign
binary hash. Match admission
also checks the installed platform. A loaded adapter with different content
cannot silently satisfy another frozen run. New match gate uses Original quest
>=7 and enabled child content; recovery uses the frozen installed content and is
independent of later mod/profile unlock toggles.

This decision defines the runtime boundary. Production season UI, progression,
receipts, portable recovery and transport require their own executable checks
before the season is exposed. Physical Android acceptance remains separate.


## Checked boundary

The [runtime evidence](../../audit/2026-11-11-elements-s25-separate-runtime.md)
distinguishes five sealed native checks, development/Original regressions, actual
same-process coexistence in both load orders, compatible loaded-artifact identity
and incompatible-current/frozen-old admission. Compiled role/life/equipment
metadata supports a restored UI without deriving rules from mutable source card
resources. Equipped-card metadata is bounded and nonrecursive. S25 exposes a
hexadecimal native hash so JSON consumers retain every hash bit.

Original export/recovery preparation explicitly rejects a sealed S25 artifact in
the Original slot, even though it is not a development artifact. The S25 exporter
and production season integration remain subsequent work; this source boundary
alone does not activate a player season.
