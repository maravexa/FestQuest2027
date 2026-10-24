# Static continuation: scheduling, targeting, copying and feedback

This continues [the gap audit](ENGINE_GAP_AUDIT.md). Evidence uses the original SWF SHA-256 `ed265382a655c0341d33c4995e31449c5f338e68474150424f1270659946298f` and the `A`/`B` offset convention in [ENGINE_EVIDENCE](../ENGINE_EVIDENCE.md). No original execution occurred. Original arithmetic and path selection below were checked against decoded instructions, with selected raw stack operations inspected independently of the convenience expression renderer. Native probes compare the present implementation; they do not execute or validate the original scheduler.

## Coverage changes

| Prior gap | Static work completed here | What remains |
| --- | --- | --- |
| Neutral shared tail / refunds | Both helper tails, positive/negative/zero adjustments, elemental versus element-zero storage, cancellation caller | Reachability of every positive-neutral caller; exact original effect-zero object behavior |
| Human target admission | All ten categories in the common selector, hand-spell category groups, creature activation guards, cancel/commit cleanup | Permanent activation variants, every AI/PvP admission path, visibility/placement interactions |
| Copy persistence | Both creature initialization branches and both original sides; own/opposing Aflatoxin distinction; source read timing | All transformed/passive/readiness combinations, permanent copies, source changes during queued initialization |
| Dynamic recomputation | Nightfall/Eclipse installation and withdrawal, Flooding rescan, Freedom sum, monitor owner/frame | Full placement cadence, Hope/swarm and every copied buff interaction |
| Nested death / terminal | Literal helper callers, reset/death-frame ordering, absence of a helper-local winner latch, separate terminal monitor, sound separation | Actual cross-clip callback interleaving, competing terminal transitions, effect interruption |
| Presentation order | Quanta state/feedback order; death logic before later death sound; poison/cure frame entry; selector cleanup frames | Wall-clock timing, multiple requests to one clip, event cancellation and complete audiovisual caller coverage |

These close named local questions; the remaining entries are not all runtime blockers. The final section distinguishes further static work from scenarios that need original runtime evidence.

## Neutral resources: complete helper-local transition

`qadjust` at A(39737):12525–13301 and `qadjuste` at 13868–14626 admit only nonzero adjustments and the side/context Sanctuary gate. A negative value is payment; a positive value is gain/refund. For element zero:

1. Clear twelve per-element feedback counters.
2. For a negative adjustment, repeatedly choose an element uniformly, debit it if positive, and stop when paid or after 200 attempts. Positive adjustments enter this structure but skip the debit loop because its requested debt is negative.
3. Dispatch each nonzero debit counter to that element's effect clip.
4. **Fall through** to the shared tail: call the numeric add helper with the original element and signed amount, then dispatch an effect for that element. The player helper additionally sets `lastcost = -adjustment`; the opponent helper does not.

The tail has no jump that bypasses element zero. Raw A(39737):13158–13187 and 14502–14531 confirm the call arguments. The numeric add helper constructs the named storage cell for the specified element; it does not distribute element-zero gains. Resource availability for element zero is independently computed by summing elements 1–12 (`retq`, 12367–12524; mirrored 13670–13867). Thus the shared tail does not debit the twelve pools a second time, and a positive neutral adjustment does not restore them. The exact value of an uninitialized element-zero cell and visibility of `qeffect0` are unnecessary to that numeric conclusion and remain unasserted.

Worked example, helper-local: starting with three Fire quanta and no others, an admitted `qadjust(0,+3)` leaves all twelve pools unchanged. Native `Game::spend(side,0,-3)` instead distributes three gains among random elements. The isolated diagnostic reproduces this difference for both native seats. This is a helper comparison, not proof that a particular legal card cancellation reaches it.

The cancel action A(6410436):164–546 calls `qadjust(costelement,cost)` only when selected `card > 0`, conditionally subtracts the Neurotoxin play increment, restores the first empty hand slot, then clears the card. Colored refunds restore their own pool subject to its cap; a reachable positive-neutral refund would not. The original underpayment cap and non-restoring neutral refund are probable implementation quirks, not approved remaster requirements.

## Human target controller and admission

A(6407028):333–3137 is the common selection entry, sprite 2719 frame 2. It locks skill activation, marks selection working, changes the end-turn button and exposes target frames. The following list is exhaustive for the literal categories in this action. Both sides' field scans are inspected; `mycreature` is intentionally human-side only.

| Category | Admission in this controller |
| --- | --- |
| `all` | Enable both player targets, then fall through as `creature` |
| `creature` | Occupied creature positions on either side, excluding `statu=invulnerable`; Mitosis also excludes weapon-type creatures |
| `immortals` | Occupied creature positions on either side, excluding `burrow=1`; does not use the ordinary invulnerability exclusion |
| `mycreature` | Occupied human-side creature positions, excluding invulnerable |
| `creaturehighatk` | Ordinary creature filter plus current attack > current health |
| `creaturelowatk` | Ordinary creature filter plus current attack < 3 |
| `permanent` | Occupied permanent/equipment positions on either side, excluding invulnerable |
| `creaturesmaller` | Ordinary creature filter plus selected source's saved health > target current health |
| `pillars` | Occupied pillar-type permanent positions on either side, excluding invulnerable |
| `weapon` | Occupied weapon-type objects in both permanent/equipment and creature arrays, excluding invulnerable |

Controller offsets: `all` 404–468; creature 482–776; immortals 790–1014; own creature 1028–1163; high attack 1177–1463; low attack 1477–1747; permanent 1761–1979; smaller 1993–2259; pillars 2273–2537; weapon 2551–3075. Steal toggles the shared stealing context at 3089–3136.

Hand button B(2631,2,6282876) assigns these categories:

- `all` (3972–4072): Lightning, Purify, Ice Bolt, Fire Bolt, Holy Light, Drain Life and Shockwave.
- `creature` (4424–4524): Freeze/Congeal, Parallel Universe, Momentum, Blessing, Chaos/Chaos Power, Armor/Heavy Armor, Reverse Time, Mutation/Improve, Gravity Pull, Adrenaline, Aflatoxin, Liquid Shadow, Rage/Berserk, Antimatter, Immortality, Petrify, Fractal, Readiness, Nightmare, Mitosis, Acceleration and Overdrive.
- `mycreature` (4551–4651): Immolate/Cremation; `creaturelowatk` (4665–4765): Butterfly.
- `permanent` (9139–9239): Destroy, Steal, Enchant; `pillars` (9279–9379): Earthquake, Tsunami, Nymph; `immortals` (9393–9493): Wisdom.

Creature activation B(2610,2,6237002):1665–2014 first checks locks, affordability and `skflag=1`, pays, clears readiness-to-cast, applies the special Readiness transition and sets selected card identity to zero. Its category assignments include Infect/Infection/Web and the targeted creature ability group; Paradox uses high attack, Devour saves source current health for the smaller filter, Tsunami/Nymph use pillars, Destroy/Steal/Accretion use permanents, Endow uses weapon. This is a distinct transaction from playing a hand card.

The selector alone is not full legality. Invisible/cloaked objects may have target frames but remain inaccessible through the UI; opponent creature button B(2673,2,6330898):1833–1980 also applies Freedom evasion to Air-element airborne targets. Successful evasion sets the selected skill to none and advances completion before later effect branches. Native `Tgt::full_check` explicitly applies occupancy/cloak checks and then skill filters. Do not label cloak equivalent from the selector alone.

### Activation cancellation and a correction to the earlier summary

Cancel button B(2718,0,6406919):0–43 sets the target lock and enters selector `cancel`. Because creature activation set selected card to zero, the card-refund branch is skipped; it does not restore paid quanta or the spent activation. The later A(6411619):141–581 clears locks, restores occupied objects to idle and hides player target buttons. Normal success A(6411150):83–361 first marks working zero and compacts a selected hand card; cleanup follows at frame 33. UI re-enabling is therefore a later timeline action, not the same instruction as effect application.

Human Infect at B(2610,2,6237002):2810–2955 starts targeting and immediately clears source card/occupancy and requests death. Human Accretion at 5820–6262 starts targeting and immediately adds 15 health; if above 45 it removes the source and awards Black Hole before the target effect. Cancellation has no rollback for these mutations. The earlier statement that Infect source removal follows successful targeting was overgeneralized: **the AI helper** A(96403):7013–7159 calls `autotarget` first and removes only if it returns success. Human and AI paths differ.

Current native `virusinfect` removes the source within committed effect resolution; `accretion` destroys its target before growing/removing the source. The adapter gathers a target before submitting either action. These are confirmed transaction-order differences; whether to preserve original cancellation losses is an explicit product/rules decision. No native “cancel” move exists to assert this historical UI sequence directly.

## Creature copy: fields and delayed reads

Human Parallel Universe target branches B(2617,2,6247382):6671–6991 and B(2673,2,6330898):6423–6743 choose the first `ctrl=0` friendly slot, store target card identity and source position, set `copy` or `copye`, and start destination frame 2. They do not snapshot the entire source state there.

Destination initialization passes through frame 3, which clears passive labels and loads definition data, then frame 4. A(6261394):1392–2079 and mirrored A(6344110):1385–2073 read the source's current fields at that later point. Common copied fields include occupancy, base/current health and attack, poison, frozen, delay, momentum, Adrenaline, immortality, status, skill, upkeep and activation cost/element. Printed/passive definition loading and subsequent initialization still matter; this is not a full object clone.

The own-owner branch copies `mythosis` (Aflatoxin). The opposing-owner branch omits it in **both** destination timelines. For an already reset vacant slot, A(6259671):842 and the mirrored reset leave it zero. This closes the earlier uncertainty about whether the omission was merely a physical-side accident. Native `cloneinst` copies the complete property object; the new both-seat legal Parallel Universe probes preserve Aflatoxin in both cases. Same-owner preservation passes; opposing-owner omission fails. Treat the original asymmetry as a fidelity decision, not automatically intended behavior.

A source that changes, dies or moves between selection and destination frame 4 could produce a different copy from an immediate snapshot. The static delayed-read dependency is verified; its reachable interleaving and exact result require scheduling evidence. Permanent copies and every mutated/Chimera/Readiness combination are not covered by this field analysis.

## Nightfall, Eclipse and monitor cadence

Installation A(6178626):1473–2945 and its counterpart A(6209685):1170–2665 update shared Nightfall state and existing Death/Darkness creatures. New creature initialization separately adds the shared bonus except on copy paths. Withdrawal happens in **sprite 2812 frame 3**, A(6472071), not in a root-frame callback. Sprite 2812 frame 2, A(6470006), owns HP display/clamping and terminal checks. Their frame identity is now established; actual placement/lifetime interleaving still needs tracing.

For withdrawal, the monitor scans both sides' nineteen positions. Eclipse survives only when the previous shared level was two and an Eclipse remains. A downgrade from two to one removes one attack, leaving health unchanged. Removal of all sources subtracts one current/base health and the old attack bonus from occupied Death/Darkness creatures, calls Voodoo where applicable, and sends nonpositive-health objects through cleared occupancy/card and creature frame 1. That frame can start the ordinary death-effect route; this is not a silent pure-stat recomputation.

There is a confirmed original installation asymmetry. When human-side Eclipse replaces an existing Nightfall level one, A(6178626):2383–2415 adds one health unconditionally to human-side creatures. Its opposing-creature branch at 2727–2772 adds `1 - old level`, hence zero. The opponent Eclipse initializer uses `1 - old level` on both sides (A(6209685):2090–2135 and 2447–2492). Example: a qualifying creature already at base health +1 gets base health +2 only in the first branch. Later withdrawal removes only one. This is a probable original bug and potential residual-health artifact; no current fix or parity assertion adopts it.

The same monitor rescans Flooding only while the shared flag is positive, dispatches one pending Pandemonium operation, advances hand fade state, then recomputes each side's Freedom as the sum of `0.25 × stack count`. The common attack and opponent-target handlers consume that shared value. Native `v_freedom`/`v_freeevade` instead evaluate callbacks per source; a single stacked source follows the same quarter-step threshold, while multiple distinct sources and RNG-call counts still require comparison. Hope/swarm and every passive recomputation remain unfinished static work.

## Death, terminal and audiovisual sequence

Literal `deathtrigger` references in the raw action inventory resolve to five caller sites: death effect A(6149751):750; ordinary/mirrored Unholy Shield conversion A(6268825):7029 and A(6351383):6953; AI fake death A(96403):7199; human fake death B(2610,2,6237002):2999. Dynamic-name calls remain a separate caveat. Only the death-effect caller supplies previous identity; the others omit the argument. Thus the helper's skeleton exclusion must not be generalized into a universal “Skeleton never triggers anything” rule.

Ordinary death has this local chain:

1. A cause clears card/occupancy and routes to creature frame 1.
2. Reset A(6259671):317–952 clears combat state, selects Phoenix/Aflatoxin replacement, and starts the death effect only if prior existence is one and that effect is idle.
3. Death effect sprite 2521 frame 514, A(6149751):366–750, clears existence, decloaks, assigns replacement/starts its initialization, clears replacement mode and calls death observers.
4. The same action then clears Gravity Pull linkage and processes eligible Salvage; it does not check a global winner latch before those instructions.
5. The death sound is a later StartSound at frame 518, tag 6151805, sound ID 2475. The effect returns to frame 1 at frame 527, A(6151983).

This establishes that death observer logic is not waiting for the death sound. It does not settle whether replacement initialization runs before a nested observer inspects that slot. Unholy Shield takes a separate route: it calls the helper directly, starts the later `die2` visual, transforms to Skeleton and enters initialization; it does not use the same ordinary death entry sequence.

HP helpers A(39737):5086–6027 modify the authoritative stored HP, copy a display value, request lose/win when nonpositive, and set the display HP to zero. They do not clamp the authoritative negative HP in that branch, return a terminal result or latch a winner. The independent monitor A(6470006):1902–2023 checks player loss then opponent loss and can issue both requests. Native player death instead retains its first winner. **Source-order requests are verified; final original tie precedence is not.** Loss/win entry actions A(6497727):403 and A(6505647):244 stop the PvP reader, not a demonstrated global cancellation of every active clip.

Quanta helpers update numeric pools before assigning effect values and starting the corresponding clips. Poison/cure similarly assign state and request a named avatar effect. Avatar sprites 2708/2724 associate poison with frame 2 sound 38, cure with frame 21 sound 200, and heal with frame 71 sound 2699. Creature poison uses sprite 2521 frame 534 sound 38. Repeated requests target shared clips, so a list of calls is not proof that every sound finishes or even starts before another request replaces it. No audio playback or visual runtime was used.

## Native diagnostics and remaining trace scenarios

The separate [continuation diagnostics](../tests/audit_1327/continuation_audit.rs) compiled offline: **one pass, two expected assertion failures**, with both seats checked. Same-owner Aflatoxin copy passes. Opposing copy retains the flag rather than the inspected original omission; positive neutral adjustment credits three elemental quanta rather than zero. These supplement the original eleven probes, which are preserved unchanged.

Run `python3 mods/iconic_elements/tests/audit_1327/run_continuation.py` with the existing Rust toolchain on PATH. It uses a private copy and `--locked --offline`, retains its log and intentionally returns 101 on the audited baseline. Compilation/dependency errors are infrastructure failures, separate from the named parity assertions.

Further **static work**, without runtime approval: finish permanent activation admission and cancellation, exhaustive AI/PvP target dispatch, placement/lifetime of sprite 2812 and visibility clips, all copy variants, Hope/swarm recalculation, every audiovisual caller and dynamic dispatch alias. These are unfinished analysis, not inaccessible files.

The smallest original-runtime trace set, if separately approved, is:

| Scenario | Required trace observations | Question static evidence does not settle |
| --- | --- | --- |
| Both HP cross zero in one resolution (reflection/sacrifice), followed by a queued heal | HP writes, root transition requests, result entry, remaining callbacks | First/last request priority and whether pending work survives result entry |
| Phoenix plus Aflatoxin death with Scavenger/Boneyard on both sides | Source reset, replacement initialization, helper entry, occupancy and observer order | Which state nested observers see; whether replacement is eligible in the same traversal |
| Parallel Universe followed by source mutation/removal before destination initialization | Selection, source field changes, destination frame 4 reads | Reachability and outcome of the delayed-source-read window |
| Infect/Accretion activation then cancel with no valid target | Payment, source mutation, selector cancel/cleanup, later death effects | Actual UI availability and scheduling around irreversible pre-target effects |
| Nightfall → Eclipse → remove both, one-health affected creature | Installation deltas, monitor frames, Voodoo/HP writes, death callback | Residual-health behavior and callback ordering during withdrawal |
| Two poison requests followed by cure within one update | State deltas, effect frame entries, StartSound events | Coalescing/interruption and semantic event-to-audio mapping |

No such execution is authorized by this session. If requested later, use one verified existing compatible player in isolated offline state, with no account/network interaction or publication. First identify whether that player supports the required frame/action trace; only then request a specific missing instrumentation tool if necessary. No broad installation is currently justified.
