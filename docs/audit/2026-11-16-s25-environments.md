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
