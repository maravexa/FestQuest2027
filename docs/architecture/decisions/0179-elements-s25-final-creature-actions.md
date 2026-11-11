# ADR 0179: Final S25 creature actions and source-program coverage

Status: Accepted. Date: 2026-11-11.

## Decision

Complete explicit source-owned programs for all 197 cards: 48 Specials, 45 Gear,
67 Icons and 37 Minions. This is native program coverage, not player season
admission. The development catalogue remains gated and its paired forms remain
provisional until sealed production runtime, progression, ownership, recovery,
transport and presentation are verified.

Append exact typed wire actions 12 Raise Dead, 13 choose launch payload, 14 launch
and 15 choose Disable Gear. Original 0–6 and S25 7–11 remain exact. A selection
binds the actual UID (and a payload incarnation), consumes no combat action or
resource, and is hashed/COW state. The final launch revalidates actor, target,
payload ownership/liveness/incarnation and legality before sacrifice or action
spend. Stale choices reject; they never substitute another card. Owner start and
actor death/recall clear choices. Disable selection may be explicitly cleared.
Queries expose actual legal quotes/choices without revision, observations or RNG.

Raise Dead spends one available shared action and the corpse's printed spawn
price minus one, floored at zero, as the actor's faction quanta. Either grave and
both creature classes qualify, subject to exact class-row space. It homes the
same UID, printed body and a fresh incarnation as Sleeping Undead. Reject before
payment/spend; no omitted-target fallback. Source uses pooled SP: faction quanta
is the explicit native currency adaptation.

Launcher adds the chosen ally's current HP to one legal attack, destroys an
ordinary payload through real death, and charges two total stun including any
Recoil already paid. Recoil applies even to a miss or immunity. Repair restores
only a defending Mech, capped at printed HP. The source Lucy Furr description
mentions launch survival but has no operative LAUNCHABLE keyword; the port follows
that actual source rule rather than inventing a grant. Trebuchet's prose mentions
DIRECT but its actual keyword/target pipeline does not grant it; normal screening
remains. These source discrepancies are recorded, not concealed by text edits.

Dispel destroys all four permanent gear slots plus potion, clears temporary buffs,
stun/freeze and accrued attack/shield/growth, resets printed stats and clamps HP
down without healing. It preserves element stacks, stance, sleep, ownership,
life override and spent action identity. Cleanse instead strips its authored
number of tokens in stable insertion order and never heals/damages any life type.
Automatic Cleanse chooses a friendly body with tokens, otherwise holds.

Pickpocket is an outgoing DEF hit rider, not a defensive reaction. Roll its
source chance then choose one actual permanent gear piece, home to hand or
owner's grave on full hand. Potions are excluded. Disable Gear destroys its exact
selected piece; absent a choice, use a fixed converted-stat score and slot-order
tie break. Other gear remains, and destruction precedes theft. Both are on-hit
rather than HP-loss riders. Stale explicit choices reject before an attack.

Momentum carries primary post-defense overkill to one captured, still-eligible
back-rank body at the same native column. When both native back ranks have a
recipient, choose one at commit. No identity hit, unlimited chain, extra pips or
Leech. Recheck incarnation/hiding; recipient dodge, fixed Parry reduction two,
then its own resistance/armor apply. Native three-row geometry is an explicit
adaptation of the source front/back board.

Spellweave rolls once before owner upkeep and doubles only the source attack or
defense modifier and landed token/Cleanse count; it does not double printed stats,
gear or proc percentage. Standing SP Drain subtracts only from freshly generated
native mark income at its END payout, never from banked quanta or unrelated
grants. This differs in boundary from source start-turn SP refresh. Soul Trap
pays a defeated body's printed spawn price immediately as actor-faction quanta,
once per confirmed primary kill to a surviving actor. Sliders add half current
HP to attack in ATK; their DEF growth remains stance scoped.

## Verification

See [evidence](../../audit/2026-11-11-elements-s25-program-completion.md).
Twenty-two new native cases include normal draw/fund/spawn/sleep/raise and launch
selection/final-action command traces, replayed without sandbox or hidden-state
injection. Exact choices, stale incarnations, funds/space/hand rejection, all life
types, permanent/transient reset, income/bank distinction, COW and observation/RNG
parity are checked. Actual source handlers compare matched Raise Dead, Launcher,
Momentum and bounded Cleanse behavior, plus every source body profile. Original
installed artifacts/recovery inputs stay unchanged. No portable S25 recovery,
production UI, export or physical Android acceptance is inferred.
