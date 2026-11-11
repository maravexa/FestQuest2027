# S25 native port — first executable slice, 2026-11-10

Status: eight of 197 source cards have native implementations; 189 remain. Original
is still the sole player-facing season. This is conversion progress, not a
completed season. [ADR0169](../architecture/decisions/0169-elements-native-season-authoring.md)
owns the policy/development boundary and supersedes the earlier broad pending
adaptation question. Mara's explicit meaningful active/passive port request is
sufficient direction; no new product answer blocks these direct mappings.

## Delivered native behavior

| Source card | Native effect | Provisional quanta |
| --- | --- | --- |
| Lullaby | Delay one enemy creature three turns; no damage. |3 Air|
| Tangled Silks | Delay one enemy creature two turns. |2 Air|
| Food Coma | Delay one enemy creature two turns. |2 Life|
| Showstopper | Delay all enemy creatures one turn. |4 Air|
| Arrow Volley | Deal three damage to all enemy creatures. |4 Earth|
| Bombard | Deal eight damage to one enemy creature. |4 Earth|
| Assassinate | Deal seven direct damage to one enemy creature; bypass spell prevention. |4 Death|
| Rusted Chains | Deal one damage, then delay the same surviving creature two turns. |3 Earth|

The operative TCG `SpecialResolver` and `SpecialEffectCatalog` were read alongside
authored resources. Arrow Volley's leftover Club Bash attack resource is inactive
when `get_special_ability()` selects its authored Special. Its treatment is explicit;
it does not silently add four damage. Source card text/resources were not changed.

All 197 source identities have stable reserved code pairs. Only eight source cards
are compiled (16 native entries), with explicit affinity, costs, targets, text,
program and treatment of every present source slot. Native content digests bind
the source ledger, mapping/balance data, runtime Rust sources, code generators,
CSV inputs and dependency lock; data equality alone cannot alias changed code. Their paired forms currently
have identical costs/effects; this supplies required engine identity operations,
not an approved upgrade/balance design. Quanta costs are provisional and differ
from source SP; no campaign/progression makes them obtainable yet.

## Authoring and isolation

The strict generator verifies frozen source resource hashes, known IDs, collision
freedom, supported card shape, complete source-slot treatment, bounded operations
and target policy. It emits immutable native arrays. Arbitrary programs, new IDs
or fallback skills cannot enter through engine JSON requests. Native damage,
direct damage and delay resolve through authoritative engine operations, including
the existing observation/AI/clone paths. Area targets are captured in slot order;
a death replacement never receives a later effect intended for its predecessor.

Normal native builds exclude partial definitions and do not read the unfinished
season's data/TCG resource roster. `--s25-development` opts into the separate
`iconic_s25_development_v1` catalogue; sealed playable `iconic_s25_v1` remains
unsupported. The development pool includes Original cards for native test targets;
it is not production season deck legality or generation. Its readiness is always
false and the admission model additionally requires all 197 source cards plus true
native readiness. No placeholder child pack/profile unlock/reward payout is added.

Development binaries are marked per target and rejected by both the export plugin
and release recovery-manifest preparation. Existing tested repository libraries,
APKs and personal saves remain untouched. New libraries are private workspace
artifacts. No commit, push, export or publication is included in this slice.

## Evidence and reproducible conditions

Evidence/workspace root:
`/home/mara/Documents/Codex/2026-11-09/task/s25-port/`.
Linux source checkout; pinned Godot4.7.2, direct installed Rust1.94.1/Cargo with
cached dependencies/offline mode, disposable XDG roots. The system Snap Cargo shim
was unusable; no toolchain installation or infrastructure repair was performed.

```sh
python3 mods/iconic_elements/native/build_native.py --debug --s25-development --test
python3 -m unittest discover -s mods/iconic_elements/native/tests -p test_s25_authoring.py -v
python3 tools/run_tcg_contract_checks.py --godot /path/to/godot-4.7.2 --output /tmp/s25-native-checks --checks elements_s25_native elements_season_contract elements_s25_inventory elements_match_recovery elements_session_recovery iconic_elements_rewards testing_editor
```

Native fixtures cover both code variants, legal/enemy-only versus area targeting,
affordability/payment/consumption, exact HP/delay, repeat-use rejection, precise
three-turn expiry, direct-versus-spell prevention, death replacements, observed/
unobserved state and next RNG, sorted upgrade pools, content hashing/cloning,
Original-only build exclusion and read-only/rejected-operation preservation.
Python authoring checks cover stale source, unsupported/missing programs, ID
reassignment, missing slot treatment, bool/unknown fields and content digests.
Release-manifest tests reject development/malformed tags and retain legacy or
explicitly false production metadata.

The initial feature-builder attempt ran wrapper tests but failed passing an
unscoped feature to the upstream dependency's test command. The corrected builder
runs wrapper tests with the requested feature and upstream default tests separately;
that failed build is retained and not reported as a complete build. An initial
binary-comparison harness passed JSON-decoded floating deck codes to the strict
native integer API; that rejected harness run is retained, fixed and excluded.

## Checked results for this slice

| Evidence | Result and limit |
| --- | --- |
| `native-runtime-accepted.log` |166 native wrapper/upstream tests pass with the development feature, including seven S25 tests.|
| `original-only-native-tests.log` |160 tests pass without the feature, including explicit development-catalogue exclusion. These suites overlap; do not sum them as distinct coverage.|
| `default-without-season-data.log` |Default build succeeds with the unfinished season data file absent; the file is restored unchanged.|
| `authoring-accepted.log`, `release-guards-final.log`, `worker-final.log` |Nine authoring, eight release-manifest and eight worker/catalogue Python tests pass.|
| `source-native-golden/results.json` |69 Godot assertions pass: real native execution, payment/targeting, the full 197-card identity/slot ledger, and source/native HP/delay/target-scope comparisons against the real TCG Special resolver. Bare one-speed controls do not establish equivalence for every TCG subturn, resistance or Native Adrenaline interaction.|
| `sealed-contract-final/results.json` |27 assertions pass for full coverage/readiness, native schema types, unlock and frozen installed-content identity.|
| `accepted-checks/results.json` |Seven scoped selectors pass: native development, earlier 26-assertion model, inventory, two-process match recovery, two-process session admission/recovery, 156 reward assertions and 46 Testing Editor assertions. The later model and native conformance refinements have focused results above.|
| `original-comparison-accepted-default/`, `original-comparison-accepted-development-runtime/` |Each compares 395 complete response digests with the installed library: metadata/catalogue and three seeded scenarios with up to 64 native AI actions. Behavior comparison; not timing, broad parity or cross-binary checkpoint compatibility.|
| `actual-release-guard.log` |The actual development artifact is refused; existing production artifact remains accepted. No export/manifest is written.|
| `final-parse.log` |1,286 scripts parse, zero failures; later small model/fixture edits are also loaded by focused checks.|

The Testing Editor catalogue now lists 193 selectors, with the explicit isolated
native-build prerequisite shown for this development fixture. This is not a
blanket green suite. Existing CI is only wired for the feature's checks; no push
means no fresh remote run. No pinned-engine installation/infrastructure repair is
included. Source-only integration evidence and native artifact preservation are
recorded separately in `integration.json`.

## Recovery and remaining boundaries

Native catalogue/metadata and seeded Original response comparisons check behavior,
not cross-binary save compatibility or performance. Existing recovery still binds
exact library bytes. Fresh same-library writer/restart checks pass in the prototype;
no old-binary checkpoint migration/hash alias is added. The tested installed
library is preserved, so no existing player's checkpoint is invalidated by this
source-only integration. Do not copy the prototype into the live installation.

Remaining: 40 Specials with timed/aura/resource/zone effects; all 104 creatures with
operative attack/defense/passive treatment; 45 Gear with preserved equipment roles;
full balance/upgrade policy; production catalogue/pool and child pack; season
ownership/decks/progression/rewards; frozen native/LAN/recovery identity and export
provenance through stripping; actual carousel navigation and Android acceptance.
The existing level-region fixture is layout preparation, not those features.
No current evidence certifies physical Android, Windows, S25 audiovisual/presentation
coverage or a completed 197-card season. No new APK was built.
