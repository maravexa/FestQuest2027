# Elements S25 preparation — 2026-11-10

Status: safe preparation implemented; full native S25 content is not implemented
or exposed. This phase follows the completed action UI and Testing Editor phases.
Foundation commit: `cac36638642215dac75e5457dea3c604a6d7804f`. Subsequent phases
remain local and uncommitted; no push, APK publication or profile migration is
part of this preparation. [ADR 0168](../architecture/decisions/0168-elements-season-content-boundary.md)
owns the boundary and the [active plan](../plans/mini-game-foundation-refactor.md)
owns sequencing.

Current continuation: [the native-port report](2026-11-10-elements-s25-native-port.md)
records the first executable mappings and supersedes the broad pending-policy
question below. This preparation report retains its original evidence scope.

## Read-only source inventory

The inventory reads authored `CardDefinition` resources through the existing
codec, sorts stable IDs and retains complete definitions, all five ability slots,
source paths and source SHA256 values. Duplicate/empty IDs fail the fixture.
Original source definitions are not rewritten and no player profile is touched.

| Source S25 roster | Count |
| --- | ---: |
| Icons | 67 |
| Minions | 37 |
| Gear | 45 |
| Specials | 48 |
| Total | 197 |
| Factions | 6 |
| Unique ability keywords | 71 |
| Attack / defense / passive resources | 145 / 104 / 104 |
| Gear / special resources | 45 / 48 |

Reproduced source digest:
`74995e5c08442227df6d1cc34caaf0c41c391b2d70b4c91a10e4e71d42170b5d`.
This identifies source inventory, not native gameplay content or balance.

The dormant `converted_catalog.gd` was examined rather than activated. It selects
one primary ability, drops 104 defense and 104 passive resources, uses elemental
fallbacks for 42 primary keywords and utility-to-lightning fallback for 30
Specials, and infers weapon/shield treatment for all 45 Gear. These are overlapping
counts, not additional cards. It also includes S26, which is outside this phase.
Activating it would not fulfill a full S25 port.

The native adapter currently validates every deck code against 478 Original rows.
Its tuning API accepts numeric changes to known cards, not new card identities,
names or skill combinations. The source/engine catalogue requires a reviewed
extension before all 197 native adaptations can run. No partial catalogue or
placeholder child mod has been installed.

## Implemented boundary and layout

`season_content_contract.gd` is a pure model, currently not wired into the mod
loader or a native S25 catalogue. Admission requires one strict supported child
declaration, its enabled owner, its parent provider, matching installed native
catalogue/version/count/source digest/content digest and Original `quest >= 7`.
That is when False Gods unlocks; defeating a False God is not an extra gate.
Unsupported/duplicate/mismatched declarations stay unavailable. Profile checks do
not write progression or use a global unlock cache.

Recovery checks frozen content against installed native support independently of
later child toggles or another profile's unlock. Existing session ownership stays
with its session/profile owners. Missing/changed content fails closed; this model
does not migrate or delete recovery data.

`CampaignSeasonPages` owns only the campaign level-button region. The actual
Original campaign uses it with one Original page. Header/score/action rows stay
outside it. A second page with the six requested labels exists only in a test;
it is not playable season content. Focus, external navigation, rapid selection
and resize settlement are guarded. Rotating pages does not regenerate opponents
or consume their RNG. No S25 navigation is exposed to players yet.

## Reproduction and evidence

Active isolated workspace:
`/home/mara/Documents/Codex/2026-11-09/task/s25-foundation/`.
Godot: pinned 4.7.2 (`ed1daf0bf`), Linux source checkout with prepared imports and
the existing native prerequisite. Every behavioral run uses disposable XDG data
and cache directories; personal profiles, releases and the Original native binary
are unchanged. This is desktop simulation, not physical Android acceptance.

From a prepared source checkout:

```sh
python3 tools/run_tcg_contract_checks.py --godot /path/to/godot-4.7.2 --output /tmp/s25-checks --checks elements_season_contract elements_s25_inventory elements_season_pages elements_session_recovery iconic_elements_rewards testing_editor
python3 tools/ui_test_catalog.py --check
```

The runner creates fresh isolated profiles and rejects missing completion markers,
engine errors and source drift. It does not prepare imports. For rendered checks,
use the region scene with compatibility rendering, Dummy audio, disposable XDG
roots and `-- --capture-dir=/tmp/s25-captures`; headless images are not visual QA.

| Evidence | Checked result |
| --- | --- |
| `final-checks/results.json` | Six selectors pass without errors/source drift: 24 admission/model assertions, complete roster inventory, 25 page/focus assertions, two-stage Elements restart, 156 reward assertions, 45 Testing Editor assertions. |
| `layout-checks/results.json` | Earlier page/model checks plus 373 actual action-UI context and 217 Elements flow assertions pass. Subsequent page changes only strengthen focus/resize handling and captures. |
| `integrated-checks/results.json`, `integration.json` | Four focused selectors pass in the actual repository; all 8,547 baseline source hashes were checked before integrating only 18 reviewed files. No commit or push. |
| `final-ui-render.log`, `final-ui-renders/` | Final delivered component source passes all 373 production-context assertions while retaining 35 whole-screen PNGs across four aspects/text modes and reward screens. Rechecks the earlier UI phase after the Testing Editor text-width refinement. Compatibility renderer/Dummy audio; no physical Android claim. |
| `final-parse.log`, `worker-tests.log` | 1,285 scripts parse with zero new/known failures; eight Python worker/catalogue tests pass. Documentation links/content and the 192-entry catalogue freshness check pass. |
| `render.log`, `renders/` | Final 25 page assertions pass while rendering actual Original campaign at 1280×720, 1920×1080, 1024×600 and 1024×768. Landscape and 4:3 whole screens reviewed; the six-label mock remains test-only. |

The Testing Editor catalogue now contains 192 selectors, including these three;
this does not mean all 192 have been run or passed on this source. CI selection
adds these feature checks to the existing Elements job; installation/retry
infrastructure was not changed. No new remote CI has run because there is no push.

## Next work and unresolved product choice

Mara was asked whether separate TCG attack, defense and passive abilities should
be adapted by their meaning into native active/triggered/passive effects (the
recommended policy), or matched to closest existing templates (faster but changes
more mechanics). No answer is assumed. Independent inventory, content identity
and layout preparation do not select that policy.

After that choice, implement reviewed native catalogue authoring and explicit
per-card mappings before activation. Then add the actual S25 child pack, stable
season/card IDs, progression/ownership/deck/reward boundaries and strict frozen
native/LAN/recovery identity; finally wire carousel navigation. Test Original
compatibility and every S25 card/challenge tier, then fresh exports and Android.
S26 remains future work. No current test establishes these unfinished features.
