# Final targeted Ruffle observation: competing sources, observers and lethal damage

Subsequent accepted decision: the user chose **retain current first-winner behavior**; see [ADR 0111](../../../docs/architecture/decisions/0111-iconic-elements-first-winner.md). This supersedes the historical unselected-policy wording below. The observations and alternative tradeoffs remain evidence/history. No full-chain draw semantics, double settlement or gameplay change is introduced.

This report extends [the validated duel and 22-probe report](RUFFLE_COMBAT_OBSERVATION.md). It is a bounded observation of the pinned Ruffle implementation, not proof of Adobe scheduling or full original parity. No IconicElements gameplay, permanent tests or terminal policy was changed.

## Inputs, fixture and confinement

The original Elements 1.327 SWF remains identified by SHA-256 `ed265382a655c0341d33c4995e31449c5f338e68474150424f1270659946298f`. The Ruffle executable remains `0.8.0-nightly.2026.10.23-nightly`, commit `029c6633bc0f6cece6be18b9c56f7dad20ad3c95`, SHA-256 `c9bc4025200a683adf1974aee36dcbe68fc9398741cd0cbd6f8beb0529cf40d2`. Offsets below address this original SWF using [the existing evidence convention](../ENGINE_EVIDENCE.md).

The previously documented archived-deck/synthetic-profile fixture, original login-response/AI2/duel initialization, player starting-seat selection and two-monitor-visit settling interval were reused. Scenario cards initialize through their original card timelines. This does not reconstruct the absent historical account server. Enemy phase probes still enter the mirrored phase directly from the prepared ready state; they do not claim full UI legality or AI-turn coverage.

Existing Bubblewrap 0.13.1, Xvfb package 21.1.25-2 and timeout 9.12 provided the same isolation: private network namespace with loopback only and no IPv4 routes, no normal home/session/display/credentials, read-only runtime/system dependencies, disposable storage/display, denied runtime socket/URL/filesystem access, 14-second player bounds and 25-second outer bounds. No installation, host security change, network access or gameplay edit occurred. OpenH264/font/audio/display warnings were retained; offline restrictions were not relaxed. Normal FestQuest profiles were not mounted or inspected; protection is established by confinement, not a new profile-hash comparison.

Private generators, exact inserted-byte manifests, complete traces, validation and content hashes are retained under evidence-package label `analysis/final-targeted/`. Remote run roots are `/tmp/iconic-final-targeted-_71rh5sc` and `/tmp/iconic-final-followup-_78pogl2`. The content-addressed appendix makes these paths supplementary rather than the sole evidence reference.

## Coverage and fixture limits

The pass contains 26 bounded runs: six competing-Flooding probes; four ability-bearing poison/Scavenger probes plus one repeat; four ordinary poison/attack terminal probes plus one repeat; six Nightfall/Voodoo damage probes including two nonlethal controls and two lethal repeats; and four confirmations using original Scavenger card 204. These are observations, not 26 newly passing permanent engine tests.

Original actions are retained with logging/fixture prefixes or endpoints; the death-observer function has a logging prefix and adjusted CodeSize. Exact insertion accounting follows the previous report. The previous mislabeled A(96403) payload checksum was corrected in these new manifests: it is captured before adding the function hook. No ordering-changing artificial death callback is injected. An independent action/tag/branch-boundary check passed the original and all 22 distinct new variants. It is structural validation, not a second AVM1 interpreter.

Some probes continue into normal AI play after the requested phase. **Only the first requested phase and its logged endpoints support the phase conclusions below.** Late snapshots can contain unrelated AI actions and are excluded. Instrumentation adds execution cost; output order is action order in this instrumented emulator, not a wall-clock timing guarantee.

## Competing Flooding sources

Each mirrored setup has Life 502 in creature slots 5, 6 and 8. Flooding is card 713. The trigger requests the original acting-side phase after the ordinary monitor scan.

| Setup, tested on both seats | Phase observation |
| --- | --- |
| One source each side; explicitly remove the acting side's source before phase | The opposing source remains; flooding remains active; acting-side slots 6/8 die and slot 5 survives |
| One source each side; acting side has zero Water | Creature deaths occur; acting-side source fails upkeep and clears; opposing source remains and keeps flooding active |
| Two acting-side sources in permanent slots 1/2, only one Water | First source survives its upkeep; second clears; flooding remains active and vulnerable creatures die |

At the same-side case's first permanent endpoint both sources are still present; at the second, slot 2 is cleared. This is direct ordered evidence rather than inference from the final count. The opposite-side source is not charged by the acting side's phase. Subsequent AI turns may remove it later; those do not contradict the first-phase result.

Static anchors: monitor A(6472071):2051–2300 rescans both sides' occupied Flooding sources; upkeep A(6213786):2843–3028 checks Water and removes or consumes, mirrored at A(6182941). Root creature traversal precedes permanent traversal at frames 159/164 and 192/197. These observations narrow competing-source visibility at the tested boundary, not arbitrary removal inside a reentrant effect.

## Death observers: a supported chain, not invented recursion

The direct `deathtrigger` body A(96403):16214–18484 was inspected across its complete dispatch. Its 12 call sites request visual/initialization timelines or quanta helpers. The branches grow Scavengers, update Bone Wall, reserve Boneyard Skeletons, and grant Soul Catcher quanta. There is no direct damaging death-observer call in this body. Dynamic-name calls and indirect timeline effects elsewhere are a separate limitation; this is not a proof that all possible recursive death chains are impossible.

The supported scenario uses two creatures with one current/base health and one poison, plus Boneyard 207 and Soul Catcher 215. The initial exploratory versions assigned Scavenger to Life 502; the four confirmation variants instead initialize **original Scavenger 204** in slot 1 or 2. The damaged/poisoned starting state is fixture data; damage resolution and observer dispatch use the original phase and helper.

- Scavenger in slot 2: slot 1's original turn resolves its attack and death. At observer entry the Scavenger has one health; after the observer it has two. Its own poison turn leaves one health. One death is observed in that requested creature traversal.
- Scavenger in slot 1: it dies before the second creature's turn. Its later replacement is a Skeleton, not a surviving Scavenger observer. Slot 2 also dies; two death notifications and distinct Boneyard replacements are observed.

Both seats show these order-sensitive results. The Life-with-Scavenger rescue probe repeats the same first-phase sequence. Source anchors: original creature phase A(6268825)/A(6351383), Scavenger updates A(96403):16276–16779, Boneyard reservation 17080–17969, death effect A(6149751):346–750. Original Scavenger fields are in the recovered card timeline at card frame 204; its original field actions are A(5141427) and A(5441797).

This establishes observer effects influencing a later casualty. It **does not establish self-recursive or observer-caused lethal reentry**. The missing prerequisite is a verified authored path that creates such a chain; adding a synthetic damaging callback would manufacture the answer. No additional runtime permission alone resolves that evidence gap.

## Terminal outcomes through original damage

### Ordinary phase controls

Both players start at positive HP=1, with an original Life 502 on each side. In poison variants each player also has one poison; attack variants have none. The controller requests one original acting-side phase, without zeroing HP or invoking loss/win.

The human phase yields win entry/settlement; the enemy phase yields loss entry. Poison runs end with one HP versus zero; the human attack case records opposing HP below zero at win entry, while the mirrored loss path records player HP zero. These are sequential lethal threats, not a demonstration of two simultaneous deaths. The repeated human poison probe has the same terminal sequence. Root poison anchors are A(6477249):593–874 and A(6492614):247–528; creature attack damage remains inside the original phase.

### One shared removal causing competing Voodoo damage

This provides an authored damage path beyond the earlier both-zero fixture. Setup initializes Nightfall 1106 and original Voodoo Dolls 1112. Before the trigger, both dolls have `passive=voodoo`, current health 17 and `defvoodoo=17`; shared Nightfall is one. Players are assigned **positive** HP=1 (or two for controls). The controller removes the source's card/control and requests its original reset. It does not call Voodoo, assign lethal HP, or inject damage ordering. This is a source-removal state transition, not a validated full Destroy-card targeting/cost transaction.

The original monitor withdraws the Nightfall bonus, reduces doll health from 17 to 16 and invokes the original Voodoo helper. Static anchors: A(6472071):1259–1643 processes the player slot and calls Voodoo; the following mirrored slot branch follows it. A(96403):14719–15192 compares current and tracked doll health, then calls `addhpe`/`addhp` for the difference. The terminal consequences arise from those original damage helpers.

| Board order | Positive starting HP | Ordered observed result |
| --- | --- | --- |
| Player doll slot 1, enemy doll slot 1 | 1 each | Win entry/settlement; player remains 1, enemy reaches 0; no loss entry |
| Player doll slot 2, enemy doll slot 1 | 1 each | Loss entry, then win entry/settlement; both HP reach 0 |
| Same two board orders, controls | 2 each | Both players lose one HP without a terminal transition; dolls settle at 16 health |

The two lethal cases are repeated in fresh disposable runs. The slot change exposes different intermediate terminal behavior under one common source-removal event. It is not an invariant rule that either the first or last lethal call always wins: the earlier callback/lifetime effects and root timeline transitions matter. Win settlement entry is observed; reward persistence, historical server resolution and final rendered UI are not validated.

## Current implementation comparison and proposed regressions

The current comparison points are [game.rs](../third_party/openetg/src/rs/src/game.rs): `v_endturn`, `die`, `deatheffect`, `dmg_die` and buff-health/Voodoo handling; and [skill.rs](../third_party/openetg/src/rs/src/skill.rs): Boneyard, Flooding and Nightfall effects. The player-death code assigns a winner only while `winner==0`; the Flash client can execute conflicting root terminal handlers. This is a concrete architectural/behavioral distinction, not a mandate to reproduce the client defect. No new current-engine diagnostic was run in this observation pass, so these rows are not falsely marked tested-equivalent or newly failing.

Suggested permanent tests, after evidence/policy review:

1. Both-seat competing Flooding: source identity, remaining quanta, creature-death events and source-removal events in order, including two sources with only one upkeep payment.
2. Both-seat original Scavenger in slots 1 versus 2 under poison: health at observer completion, number of deaths, survival and Boneyard slot identities. Final creature count alone misses the rescue boundary.
3. Nightfall removal with two Voodoo Dolls: a nonlethal two-HP control proving two damage events; the two one-HP board orders as explicit terminal-policy fixtures.
4. Verify settlement/reward/return-to-title occurs exactly once under the selected policy. Do not encode two conflicting settlements as a desired remaster behavior merely because this Ruffle client executes both handlers.

Use the existing [Original behavioral test module](../native/tests/original.rs) and maintain separate Open-mode coverage. These are proposals only; production code and tests remain unchanged.

## Terminal-policy options for review

| Proposal, not selected | Player-visible tradeoff |
| --- | --- |
| Commit the first lethal result and stop further gameplay effects | Predictable single result and no later reversal; turn/slot processing order can decide close outcomes, and later healing or damage does not resolve |
| Finish the current authored effect, then settle once; double knockout is a draw | Treats shared effects symmetrically and avoids slot-dependent outcomes; needs a precise effect boundary, draw/reward semantics and explicit divergence from the preserved client |
| Finish the effect, then use an explicit tie-break rule | One winner and one settlement; requires a documented preference such as active player or defender, which cannot be inferred from these traces |
| Preserve the observed last-terminal outcome but deduplicate settlement | Closer to these Ruffle traces in specific cases; remains sensitive to clip lifetime/slot order and does not provide a general historical rule without further evidence |

No option has been chosen or implemented. The original-bug-versus-remaster decision belongs in the implementation policy ledger after review, not silently in the test oracle.

## Remaining limits and stop point

The requested accessible paths are now documented. Remaining uncertainty is specific: no authored damaging observer reentry was established; arbitrary cross-clip interleavings and source removal within other callbacks are untested; this Ruffle build is not Adobe; the profile/server/reward persistence contract is unavailable. No access denial or installation blocker occurred. No broader runtime or infrastructure work is proposed implicitly.

Only documentation is delivered to the repository. The existing 117 native/upstream tests, 130 replays and 13/13 headless suites were not rerun for this observation/documentation pass; their previous result is preserved, not newly claimed.

## Final validation and private evidence hashes

All 26 confinement checks passed; each variant emitted its trigger exactly once. Every wrapper returned zero with the expected bounded player timeout. The original SWF and runtime retained the hashes above, and the final scoped process inventory found no test Ruffle, Xvfb or Bubblewrap processes. Runtime error logs contain blocked deck-data resolution, blocked OpenH264 acquisition and absent audio-device errors; these were retained and did not prevent the specified trace checkpoints. No AVM action exception appeared among the logged errors.

| Private evidence file | SHA-256 |
| --- | --- |
| `run_remote.py` | `2474d8b01c6dfdf5a9262e1f2a5271b3fa67ba88b7db7c14b318dff894336e83` |
| `followup_remote.py` | `f6b5aedd7cb443826ef5ea870d8cd275eee94eaf5a6f8cfbfb3561b76b11e740` |
| `evidence.json` | `afbcac840223c5f7de7b73bcfe24e3faa492dc08c5430dc65fc3f848cd351be9` |
| `followup-evidence.json` | `41d6511814d6cc564b61b5ac7214b0b39b090135dc9a9f19af1b1f9390c035f6` |
| `validation.json` | `13e0ad878a33f71e2d9ec1e2ad75bbcc4d7b655c67a55aa4010abef37ba617d0` |
| `final-verification.json` | `c4beceb425263f34662b093eceabf7031d72b459e8f602f2ce2c3f04bcb9bf77` |
| `death-dispatch-call-sites.json` | `5de3c0c97f609711a592809e228788eb85479ba0adf75c6cc6ff393fa23b5488` |

Batch A is the first matrix; B is the follow-up with actual Voodoo damage and original Scavenger cards. Repeated runs reuse the same variant hash.

| Batch / private variant | SHA-256 |
| --- | --- |
| A / flood_cross_remove | `71897ef6a61a72fc0cfd3cb93d81d55886f7225e9b0f86117ce6408ae12ec9db` |
| A / flood_cross_remove_e | `ac0dcc1858693e05f07b749d16cb9b7d7e2f1adcab63924a88d0a9d185028b7c` |
| A / flood_cross_unpaid | `1d532e9e4520538b9b2eedd794c08e19f5dcfad844e5400787fd1047cd763b12` |
| A / flood_cross_unpaid_e | `2213b5071510f424bff63b8b33123b23988765ad472584723a88dc9834a7b8be` |
| A / flood_same_one | `5b4286fabfac8373b0b60981a9d11e3bac1bf7f19f76715153e08d9886f5cd19` |
| A / flood_same_one_e | `73fbdad69cda3840c3134cb589a6544191f033464d9f8e89886ee42d0cb5c02a` |
| A / death_rescue | `a37389db9ea060b7bb3c7c6815cc3753a897b489e917933d7ead9f1fe36bb65d` |
| A / death_rescue_e | `99ce32723f4ea843ce3217cf5ff4df42983b695fd60d3258cfd9ccfd33c364e1` |
| A / death_reverse | `51a77d487a38d9807468b123d1c3723a9742c65a495e6db2a4ad250bba9628e0` |
| A / death_reverse_e | `eb943b4c81f709baa5fc6c4a5bad8f73fafe0b98746407e169a3183e951dd51a` |
| A / damage_poison | `6ae6102ec64c3e610424b0f5229cd5c66c47dea49cb2f90a5cab362bc8b67db6` |
| A / damage_poison_e | `51c2334fbe21f41a9c97b8137b56ce82d954ae7151645ea9d1951243e93f5546` |
| A / damage_attack | `1e599203abab8c518d1c0ed8e09f96a3a3b0022d1940e1f72509a15f187eb21f` |
| A / damage_attack_e | `cce572541d9327005f639bb8c3d4373acdd3770a180e46279b23383a2a9cd68f` |
| B / voodoo_playerfirst | `05fea6c7a75cc5d8d40f0cf00fde8a21108851d88e43cef622c1ec9c6e804880` |
| B / voodoo_enemyfirst | `383660fc1e5374fb92d8a5ee299e0aba2885273f394e60367b65f5e78a94d2e3` |
| B / voodoo_control | `69ff97f1135e9b609cc32da90fc7aba75f785570ff64da985e0cc47272abfaf8` |
| B / voodoo_control_enemyfirst | `3a3d6909cfac018990e68e4bd000ba6c9d61d193d36e357e416d4f3589716be0` |
| B / death_rescue | `6b9856f48679eed438e4fe7babbc8d0b9bf7b6a9927809d0be209b2798738e39` |
| B / death_rescue_e | `6f93b7fcb1a26a408a40abbedf42e2a9187c1311258474c7cacca715c53f5bc2` |
| B / death_reverse | `5389aa8b0d65b02d476db641000210f4f8aea84f2437acd04f7a92f1a51fd6f8` |
| B / death_reverse_e | `efc1a39e77772be9b8152fb00fef974eea3e0eaf2095ed11e1bbcbb4018a9a91` |
