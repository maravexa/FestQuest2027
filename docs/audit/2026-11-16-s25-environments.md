# S25 environment round: Xena evidence

Date: 2026-11-16. Continuation of the [initial balance audit](2026-11-16-s25-balance-playtest.md).
Mara approved this round after playing the candidate. Work is in Xena's normal
`main` checkout; use `tools/play_s25_balance.sh` for a separate persistent profile.
No personal profile was copied or overwritten. No hosted CI or push was used.

## Implemented contract

[ADR 0202](../architecture/decisions/0202-tcg-side-environments.md) and the
[current playtest guide](../games/icons-tcg/balance-playtest.md#environments-weather-and-barrier)
own precise timing and authoring. Common/Odd Gear defaults to one SP; Rare/Exotic
to two. Positive custom prices remain independent. Forty named encounters have
flavor titles and unchanged IDs, portrait, composition and explicit progression.
Standard/XL profile saves and the editing workflow retain difficulty; legacy
missing/invalid metadata falls back to zero. Existing user deck names/tuning survive.

Barrier protects all thirteen creature positions plus the identity, including
later spawns. Purple glowing borders remain visible when Effects are Off. Attacks,
explicit targeting, HP/shield damage and new pips are blocked through the protected
side's second complete upkeep, then protection expires before PLAY. Hostile weather
cannot replace it. Damage does not accumulate for repayment. Ordinary independent
Shield Wall/stat auras never replace weather. Opposite sides have independent clocks.

Weather totals split ceiling-half then floor-half over the affected side's next
two upkeeps, before ordinary elemental ticks; three/three means two/two then one/one.
Zero pulses consume no random roll. The existing cast-turn elemental surge remains.
Known sourced recurring damage cannot originate behind Barrier; anonymous existing
pips on an unprotected enemy remain that body's statuses because they have no caster
provenance. Duration/decay continues while damage is prevented. This limitation is
explicit, rather than claiming status provenance exists.

Storm consumes one pip into one shield-first, resistance-aware STORM arc to a live
immediate same-row neighbour, or self if isolated. Gaps are not jumped; unique/self
choices consume no choice RNG. Arcs neither add pips nor recurse. Recharge still
uses the pre-consumption pip count. Blight grants its caster one SP immediately and
books one nonstacking next-refresh tax; Barrier blocks the target's poison/tax but
not the caster gain. AI holds overlapping copies and resumes denial after refresh.

TCG overrides its own Special adapter; TD retains instant weather and its leak
Barrier. Griller Apprentice's High Heat was restored from 33 to its authored 50%
Fire resistance, while its separate 33% melee resistance remains. This repairs a
source/text discrepancy exposed by the existing element tests.

## Local verification

Pinned Godot 4.7.2 and disposable XDG profiles were used. Evidence is retained under
`/home/mara/Documents/Codex/2026-11-16/task/tcg-balance-evidence/weather/`.

- Environment logic checks cover odd rounding, both clocks/replacement, all cells,
  incoming/outgoing and identity damage, harmful healing, late spawn, full second
  DRAW protection including exhaustion/DOT, actual Blight admission/payment/AI,
  deterministic Storm neighbours/gaps/self/zero, recharge, zone cleanup, public
  remapping and checkpoint malformed-state rejection.
- Actual Card Editor/core save/reopen preserves three/three weather totals. Existing
  cost/resistance mod disk save/reopen and affected TD consumer checks pass.
  Nonnegative custom weather totals retain the existing integer authoring range.
- Rules, canon, Specials, AoE, parry, undead, S25 economy/editor, two-process match
  checkpoint, tournament checkpoint, recovery compatibility, deck profile safety,
  deck editing/selection, grave transport and action RNG checks passed. Two old
  instant-weather assertions initially failed; fixtures/tutorial guidance were
  updated to the approved two-pulse contract, and elements/lessons/canon passed.
- TD combat, Specials and waves passed. Whole-project parser: 1,390 scripts,
  zero failures. Local LAN snapshot and simulated gameplay-device checks passed.
  Elements retained-runtime, inventory, match and process-restart checks passed;
  its sealed native catalogue remains independent of live TCG authoring.
- Production battle rendering passed 17 checks at 1440×900, 1024×600 and 600×900,
  including actual dealt hand, fourteen cells, Storm tracer, RNG purity, Effects
  Off/High and late spawn. Screens were visually reviewed. Portrait identity text
  and small cards remain crowded in the existing layout; this is not physical
  touch/controller acceptance. The noninteractive Node2D overlay adds no container
  width or GUI hit target.
- The launcher was exercised twice against an owned, already populated synthetic
  profile: tuned deck card order, active choice, wallet/collection/progress bytes
  survived; missing new titles were added once and the second run was byte stable.
  Mara's live and normal profiles were not used for this verification.
- Documentation checks: 28 files, zero issues; Testing Editor catalogue: 237
  selectors. Named/legacy generators remain current (196/197 coverage, historical
  distinct `giant_skeleton` deliberately retained).

Known independent baseline failures from the earlier audit remain: TD roster label,
old TD Particle Editor assertion and TCG session scheduling fixture. They are not
reported as passing. Desktop/simulated checks do not certify Android or physical LAN.

## Named-deck screen

The immutable manifest and compressed results retain their dirty-source fingerprint;
this screen predates the Griller High Heat restoration and final fixture-only fixes.
The eight lists contain no Griller. Do not label it a clean-commit six-faction run.
Tier four, seed 20250, 60 per ordered cell: **3,840 games**, 64 cells, zero timeouts,
mean 25.93 turns, seat-one wins 49.97%. Each nonmirror deck aggregate has 840 games.

| Named deck | Nonmirror wins |
|---|---:|
| EXOTIC - Rio's Dancing Blades | 86.55% |
| EXOTIC - Charlie's Hunters | 62.02% |
| EXOTIC - Squatch's Bone Host | 58.33% |
| EXOTIC - Rachel's Imperial Host | 54.4% |
| EXOTIC - Mik's Cinderstorm | 39.52% |
| EXOTIC - Misha's Healers | 34.76% |
| EXOTIC - Ram's Frostborn | 34.64% |
| EXOTIC - Mara's Stormkeepers | 29.76% |

Eight independent 400-game mirrors completed (3,200 games); seat-one wins range
46.75–53%, all existing mirror gates passed and no retries were hidden. Raw counts
and the measured three-faction subset matrix are in the [results JSON](2026-11-16-s25-environment-results.json).
This cohort contains only Mages, Imperial and Shadow. It cannot certify six-faction
rock-paper-scissors balance. Rio remains too strong and Mara/Ram too weak. Earlier
Guard-stat and Rio-composition nerfs were rejected on measured collateral damage or
lack of improvement; they remain reverted. Further tuning needs attributable
evidence, not a nominally favorable small sample. Full-field validation follows.

## Full field and retained tuning

The clean gameplay source at `5b913cc1` completed the full 26-deck, six-faction
screen: 676 ordered cells × 60 games = **40,560 games**, zero timeouts, mean
26.71 turns and 50.04% seat-one wins. Nonmirror aggregates use 3,000 games/deck.
Rio was 81.57%, Trashfighters Fury 64.03%, Ram 42.70%, Mara 34.93%; equal-opponent
faction rates were Bards 58.72%, Gourmet 36.30%, Imperial 60.54%, Mages 36.18%,
Shadow 48.22%, Trashfighters 60.05%. These fail the proposed balance bands.
This tier-four field is not directly comparable with the earlier tier-two screen.

A disposable stripped source copy reproduced all 64 named control cells exactly
(wins, timeouts and mean turns, 3,840 games), then measured three guarded variants
with the same seed and roster order. Main stayed stable during those trials.

| Paired named trial | Rio | Ram | Mara | Nonmirror spread |
|---|---:|---:|---:|---:|
| Control | 86.55% | 34.64% | 29.76% | 56.79 points |
| Novice bodies | 78.69% | 41.43% | 34.40% | 44.29 points |
| Rio roles (invalid roster; rejected as legal balance evidence) | 80.60% | 35.48% | 30.36% | 50.24 points |
| Both (invalid Rio roster; rejected as legal balance evidence) | 74.88% | 41.31% | 34.29% | 40.59 points |

Each cohort completed 3,840 games without timeouts. The three two-SP Novice Mages
(Flame, Frost, Storm) gained one HP and one base attack: HP 4→5, attack 2→3.
Their prices, ability modifiers, elemental affinities and wards remain. The
16 cells without Mages were bit-identical in that variant. This improves expensive
body value while preserving selective counters instead of adding faction immunity.

The end-to-end package-profile check caught a missed constraint: the direct Rio
trial requested four Odd Imperial Swords (cap three) and two Rare Rally the Banner
(cap one). Its Rio-only and combined rates above are retained as **invalid-roster
experiments**, not evidence for a legal deck. The standalone generator normalized
those requests, removed both excess copies and filled the resulting slots with
two Guards. The actual shipped list is four Icons, **22 Minions** (ten Guards,
six Recruits, two Huntresses, four Sellswords), **eight Gear and six Specials**.
It has three Swords, no Bows and one Rally. Earlier text claiming eight Guards,
nine Gear and seven Specials was incorrect. This was found and corrected before
final balance acceptance.

The spec now omits the illegal extra Sword/Rally; existing fill rules produce
byte-identical resources and report the actual Exotic class distribution. No copy
cap was relaxed. The full-field confirmation uses these actual legal resources;
its measured result, not the invalid trial, determines retention. All forty
shipped named decks pass the engine's real Standard validator and progression
checks. The legal Novice-body-only trial remains valid independently.

The launcher continues to preserve existing named saved decks, including their
card order: it does not overwrite an old Rio copy or user tuning. Campaign uses
the current authored roster. Use the current shipped resource when comparing
this precise Rio list; an older saved copy intentionally retains its composition.

A further checkpoint check proves weather plus random-neighbour arcs continue
identically after restore. The environment suite now passes **102 checks**, also
in a separate private stripped production-template diagnostic. The playable Linux
export uses the normal menu; private validation boot/source/UID files are removed
from staging afterward. Both headless and visible production startup passed.
Seventeen Python source-snapshot/payload tests pass, including failure cases.

TD named-deck restart and season construction pass. The full TD named-deck UI
fixture fails its conflicting-portrait assertion and then accesses a missing
builder `_limit`; both failures reproduce on the pre-weather source with matching
DeckMgr, picker and test hashes. This is an additional known baseline acceptance
gap, alongside the earlier TD roster/battle and TCG scheduler fixtures. It was not
silently reported as passing or repaired by changing unrelated TD content.

## Final legal candidate and testing handoff

Gameplay commit: `0759c56d3e308a500eb63fc0051a11c24b9a073d`, Xena `main`.
The final clean-source field completed **40,560 games**, 676 cells, zero timeouts,
mean 26.62 turns and **50.26%** seat-one wins. Each deck's nonmirror aggregate has
3,000 games. The same seed/tier/26-deck ordering makes this a matched comparison
with the pre-tuning field; all **324 unaffected cells (19,440 games)** were exactly
identical in wins, timeouts and mean turns. This confirms the actual legal generated
list, independently of the rejected invalid-roster experiments.

| Deck | Before | Final |
|---|---:|---:|
| Rio | 81.57% | 75.40% |
| Ram | 42.70% | 48.63% |
| Mara | 34.93% | 40.27% |
| Misha | 35.37% | 40.87% |
| Mik | 42.50% | 47.23% |
| Rachel | 61.00% | 59.17% |
| Charlie | 63.80% | 63.23% |
| Squatch | 51.77% | 48.67% |
| Trashfighters Fury | 64.03% | 63.53% |

Equal-opponent-faction final win percentages (row wins against column):

| | Bards | Gourmet | Imperial | Mages | Shadow | Trashfighters |
|---|---:|---:|---:|---:|---:|---:|
| Bards | — | 71.76 | 52.13 | 53.13 | 71.18 | 38.52 |
| Gourmet | 28.24 | — | 33.38 | 44.17 | 46.67 | 27.22 |
| Imperial | 47.87 | 66.62 | — | 60.50 | 62.92 | 56.76 |
| Mages | 46.87 | 55.83 | 39.50 | — | 33.10 | 35.75 |
| Shadow | 28.82 | 53.33 | 37.08 | 66.90 | — | 45.83 |
| Trashfighters | 61.48 | 72.78 | 43.24 | 64.25 | 54.17 | — |

The faction means are Bards 57.34%, Gourmet 35.94%, Imperial 58.93%, Mages 42.21%,
Shadow 46.39%, Trashfighters 59.18%. The measured improvement supports retaining
this candidate. It does **not** pass the proposed balance bands or intended
Mage-over-Shadow direction. Individual sixty-game ordered cells remain noisy.
Rio/Charlie/Trashfighters Fury, weak Gourmet, Mara/Misha and Nightspark remain
follow-up targets. Investigate legal unit efficiency, sustain/control AI and
counter access before another broad resistance change; validate trial rosters
through the engine before trusting an experiment's rates.

The final candidate also passes default turn-checkpoint policy, save transport,
plain-data sessions and specialized/Restless/grave action admission. The populated
synthetic launcher profile remains byte stable on a second preparation. The final
production Linux wrapper was exercised headlessly and visibly with its own
profile, including all eight new titles and the actual legal Rio composition.
All forty authored named decks pass Standard legality and difficulty checks.
The authoring-spec correction changes none of those resource bytes.

Preferred launch from `/home/mara/git/FestQuest2027`:

```sh
tools/play_s25_balance.sh
```

Standalone Linux candidate:
`/home/mara/Documents/Codex/2026-11-16/task/s25-weather-tuned-linux/play-balance.sh`.
Its binary SHA-256 is
`eb587af574e01586fb66db2ebf51a0b06ade49d70a8c67c2991cb675bed018b4`.
The wrapper seeds an absent exported profile once; existing exported-profile
customization is preserved. Use the source launcher for current main inspection.
Old saved Rio copies retain their old roster; Campaign uses the current resource.
The private diagnostic binary is not the playable build.

Live disk recheck before the last export: **83 GiB available on root**, 7 GiB in
`/tmp`. Capacity did not block work; unrelated files/processes were untouched.
All work remains local, with no push or hosted CI. Linux startup and desktop
simulation are verified; Android APK/device, Windows cross-linking and physical
touch/controller acceptance are not certified. Retained Elements source/payload
integrity continues to pass after ordinary TCG authoring; its noncommercial hobby
packaging conditions and attribution remain those in ADR 0201.
