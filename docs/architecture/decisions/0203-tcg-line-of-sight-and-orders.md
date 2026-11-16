# ADR 0203: Column line of sight and coordinated forward attacks

Status: Accepted for Mara's 2026-11-16 gameplay pass. Momentum contact interpretation
is explicit here and remains reviewable during the playtest.

Supersedes the Momentum geometry/rule in ADR 0128; its unrelated Elements/menu and
area-footprint decisions remain. IconsTCG owns these rules. TD and sealed Elements
retain their existing adapters/programs.

The board uses columns 0–8, with back Icons at 2, 3, 5, 6. Ordinary attacks can
select a back Icon when the ray from the attacker's cell crosses clear opposing
front cover. Logical rank depths are own back/front 0/1 and opposing front/back
2/3. Rational grid intersections avoid screen-size and floating-point dependence.
At an exact cell boundary, either open adjacent cell supplies a clear lane; both
occupied cells block. Only living enemy-targetable front bodies provide cover,
matching the previous spawn/hiding screen policy. Friendly bodies do not obstruct
outgoing attacks. DIRECT bypasses cover, while visible TAUNT and valid fixation
retain priority. Player-face screening remains its separate existing contract.

Momentum continues a landed damaging hit to one back Icon in the same physical
column, even when an ordinary front defender survives. It carries the primary's
post-resistance damage, then applies the rear recipient's own dodge, immunity,
resistance and shield/HP pools. No diagonal center fallback or selection RNG exists.
No player HP, third rank, recursive follow-through, extra pips, Lifesteal or secondary
counterattack is generated. A defender with MOMENTUM_CANCEL and enough adjacent
friendlies (default two) stops it when it survives; a lethal hit proceeds. The
formation and attack identity are sampled before the primary hit. Independent
Splash still applies, and deaths earlier in a later attack change that later
formation. An attacker killed by primary retaliation cannot follow through.
Recruit retains its existing Formation shield aura and gains the new keyword.
The keyword uses the existing count authoring/JSON surface and is not added to
random keyword grants.

Forest Stampede retains a flat three Physical/MELEE wave against enemy creatures,
then orders ready friendly Beast-subclass creatures. It does not flip enemy stance.
Rachel retains her ATTACK VALOR aura and gains a self-confirmed Command action:
select her again in ATTACK to order all ready friendlies, including herself.
Rachel spends one normal action; each ordered creature gets one bonus strike,
regardless of ordinary remaining allowance or multi-attack speed. Bonuses do not
reset or consume allies' ordinary allowance. Recoil and ordinary attack reactions
still apply. Multiple paid casts/orders each grant one new wave.

Orders snapshot actors in front-left-to-right then back-left-to-right order, then
revalidate live ownership/readiness and recompute targets after each earlier hit.
They resolve synchronously as one committed action. Sleeping, frozen, fully stunned,
hard-hidden and Barrier-protected bodies cannot strike. A fixed-column strike picks
the nearest legal targetable enemy creature; empty columns do nothing. No side-step,
player-face fallback or recursive Command is allowed. Taunt/fixation can prevent a
strike but cannot redirect it. Ordinary active-stance damage/element, including
healing an opposing Living creature with HEAL, is retained. AI accounts for that
possible cost and holds a non-positive order without ordinary self-target fallback. Previews show current-board lanes, not promises about future deaths
or dodge/proc rolls.

Command uses the existing authenticated attack verb with the commander as target;
no new network action or persistent pending queue is introduced. Public views add
host-computed bonus readiness (spent normal allowance does not imply unready), with
an absent-field default for old presentation replays. LAN snapshot version is five.
Normal checkpoints preserve the additive runtime view field and match fingerprints;
restore/continuation must agree on actor order, RNG and resulting state. Canonical
Rachel's bespoke action uses her ID, as other authored creature actions do; a new
custom ID does not implicitly acquire Command. Momentum Cancel is generic/authorable.
