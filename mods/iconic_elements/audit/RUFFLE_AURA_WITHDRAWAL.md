# Offline Ruffle aura-withdrawal observation

**Conclusion for the tested client/build:** the aura monitor clears all lethal casualties before their death observers execute. A one-health Scavenger cannot be rescued by another casualty's growth callback. A Scavenger that survives withdrawal at one health receives growth later. This resolves the immediate-versus-deferred question for these scenarios; it is not independent Adobe scheduling proof or a universal death-order rule.

## Provenance and isolation

Original Elements 1.327 SWF SHA-256: `ed265382a655c0341d33c4995e31449c5f338e68474150424f1270659946298f`. Archived deck data SHA-256: `05f727383dc1ab7a604cb4a965bed7c55a433961d5960fd7fd365aaf52cb87df`. Both were verified unchanged before and after.

Pinned installed Ruffle: `0.8.0-nightly.2026.10.23-nightly`, commit `029c6633bc0f6cece6be18b9c56f7dad20ad3c95`; runtime SHA-256 `c9bc4025200a683adf1974aee36dcbe68fc9398741cd0cbd6f8beb0529cf40d2`. Identity follows the previously captured version output and unchanged binary hash; the recorded hash is not independent authenticity certification. No runtime was downloaded, updated or substituted.

Every run passed the existing Bubblewrap 0.13.1 preflight: private network namespace, loopback only/no routes, no normal home/run/opt or live display mounted, read-only system/runtime inputs, cleared environment, disposable HOME/XDG state and private Xvfb display. Xvfb package 21.1.25-2 and timeout 9.12 bounded each player to 14 seconds and wrapper to 25 seconds. Ruffle retained memory storage, socket/URL/filesystem denial and script-duration limits. No confinement was weakened for codec, font or audio warnings. All 18 wrappers returned zero; player exit 124 was the expected GUI timeout. No AVM1 action error appeared. No test Ruffle, Xvfb or Bubblewrap process remained.

Normal FestQuest profiles were never mounted on Cyberdeck. The Xena before/after inventory also confirmed all 613 normal-profile files unchanged. Existing saves were neither restored nor deleted. Task-generated disposable evidence was retained.

## Fixture, instrumentation and validity

The already validated archived-deck/synthetic-profile login-to-AI2-to-original-duel fixture was reused. Original card timelines initialize Bone Dragon201, Scavenger204, Boneyard207, Nightfall1106 or fresh Eclipse3106. There is one Boneyard on each side. Initialization checks confirm occupied creatures have completed initialization and the expected shared aura level before wounding. Both player HP values remain nonlethal; no terminal-policy probe is implied.

After two monitor visits, fixture code sets only the two selected creatures' current health to one (or two for the surviving-Scavenger control) and poison to zero. It retains their initialized base health and abilities. The source is then cleared and its original reset requested. **Source removal is a controlled direct state transition, not a validated full Destroy-card targeting/cost transaction.** The subsequent monitor, reset, death-effect and observer code is original. No synthetic damaging observer, callback queue, growth or casualty ordering is injected.

Private copies add trace prefixes/postfixes around the existing monitor, initialization and death actions and a trace prefix inside `deathtrigger`, updating its function CodeSize. Original branch bodies and internal relative branch directions are retained. Exact insertion bytes, synthetic profile data and hashes are in private manifests. The original plus 14 variants passed independent tag/action length and branch-target checks; this is structural checking, not a second interpreter. Trace calls add execution cost, so wall-clock timing is not an oracle.

Capture uses the already verified `RUST_LOG=info,avm_trace=info` transport. The audit counter counts monitor visits, not Flash frames or milliseconds. Checkpoints distinguish initialized state, injected wound, requested removal, monitor entry/exit, death-helper entry and death-effect return.

## Scenario coverage and ordered results

There were 14 distinct setups and four fresh-profile repeats, 18 runs total.

| Setups | Observed sequence |
| --- | --- |
| Nightfall: Dragon slot1, Scavenger slot2; both seats | Both current HP1 → monitor clears both card/occupancy → slot2 death observer → slot1 death observer. Scavenger never survives to receive growth |
| Nightfall: Scavenger slot1, Dragon slot2; both seats | Same batch clearing and slot2-before-slot1 callback order; reversing ability identity does not rescue it |
| Nightfall: two Scavengers in slots1/2; both seats | Both clear before either observer; neither rescues the other |
| Nightfall: Dragon/Scavenger on opposite seats in slot1; swap identities | Both clear before observers; enemy clip callback precedes human clip callback in these boards |
| Nightfall control: Dragon HP1, later Scavenger HP2; both seats | Monitor clears Dragon and leaves Scavenger HP1 → one death callback → surviving Scavenger HP2 |
| Fresh Eclipse: Dragon/Scavenger and two-Scavenger setups; both seats | Same casualty-clearing boundary and callback ordering as the corresponding Nightfall cases |
| Repeat Nightfall/Eclipse Dragon-then-Scavenger on both seats | All four ordered checkpoint/state sequences exactly match their first runs |

In a representative human-side run, both creatures are occupied at the wound checkpoint. At the next monitor exit, both have card0/ctrl0/currentHP0 but `iexist=1`. At the first death-helper entry, slot2 has cleared `iexist`, while slot1 remains pending. The audit counter is2 at the clearing monitor exit and6 at the observer entries; those numbers identify checkpoints, not a required four-frame delay. The mirrored run has the same relationship.

The two-health controls are important: growth was not disabled by instrumentation. The surviving original Scavenger retains card204 and ends at HP2 after the callback. In the lethal cases, later checkpoints instead show initialized Skeleton206 replacements, not rescued Scavengers.

## Pending death slots and callback ordering

Cleared occupancy does not immediately make every slot available to Boneyard. At the first helper entry in the same-seat two-casualty cases, slot1 remains pending with `iexist=1`; the first Skeleton is reserved in slot2. After the second death effect, slot1 can be reserved. Both Boneyards eventually create two distinct Skeletons per side. Cross-seat cases likewise skip the other seat's pending slot before choosing its next free position.

This matches the independent static guard in `deathtrigger`, A(96403):17354 and17799: a Boneyard vacancy requires cleared occupancy/base health **and no pending existence flag**. The ordinary death effect A(6149751):366–750 clears that flag and reserves any intrinsic replacement before observer dispatch. A future synchronous implementation must preserve this pending-slot distinction rather than merely zeroing the whole board and letting Boneyard claim any vacancy.

Observed callbacks are `/c2/instantfx` then `/c1/instantfx`, or the mirrored pair; cross-seat slot1 callbacks are `/ce1/instantfx` then `/c1/instantfx`. Original placement metadata is consistent with descending parent depth: c1 depth6144 at tag6280484, c2 depth6444 at6280526, ce1 depth10862 at6363061, ce2 depth11172 at6363105, all root frame152. **Descending depth is an inference consistent with these cases, not a proven general scheduler rule.** The monitor's ascending slot scan and the death helper's ascending interleaved observer loop are different orders from this clip-callback sequence.

## Eclipse installation versus withdrawal

Fresh Eclipse is initialized into a zero-level board, then wounded. No Nightfall-to-Eclipse upgrade is performed. The known asymmetric installation branch and possible residual extra health are therefore not used to derive casualty scheduling. These observations do not approve reproducing that probable historical defect. They support the common final-withdrawal branch A(6472071):1214–2035, including its clear-before-later-observer boundary.

## Narrow implementation recommendation, not applied

For the aura-withdrawal correction, use a bounded two-stage resolution:

1. Apply the shared-aura change and per-creature stat/Voodoo changes, collecting and clearing every lethal casualty before invoking its death observers. Preserve first-winner handling for damage and completion of already committed effects.
2. Retain per-casualty identity, slot, replacement eligibility and a pending-slot reservation until that casualty's death effect is processed. Then release that reservation, install any intrinsic replacement, and dispatch observers once.

Do not call ordinary immediate `die` for each creature during the scan: the first callback could rescue a later creature contrary to every tested lethal case. Do not make all cleared slots freely available to Boneyard either. Add regressions for both one-health Scavengers dying, the two-health survivor growing afterward, mirrored pending-slot reservation, and unchanged ordinary single-death behavior.

The exact callback-drain ordering still needs an explicit implementation contract. These cases support slot2-before-slot1 and enemy-before-human for these placed clips; they do not authorize rewriting all death dispatch or claiming Adobe order. Preserve the separate statically confirmed Scavenger helper order (slot-interleaved seats) when an observer call actually runs. The Eclipse Voodoo relay gap and the probable installation defect remain separate decisions. No gameplay fix, persistent schema or reward change was made here.

## Limits and preservation

This is instrumented Ruffle evidence on the pinned build. Controlled wounds/removal bypass the full action transaction; no real account/server, save behavior, arbitrary nested damage chain, large board, mixed replacement type or general clip topology is established. No new audio/UI/performance claim follows. First-winner policy remains accepted but was not newly exercised by these nonlethal-player fixtures.

The previous engine audit status remains133 native passes/three active failures,130 replay passes and13/13 headless suites from its prior execution; no engine tests were rerun in this documentation/observation pass. The experiment does not turn those red implementation tests green.

Only evidence/reconstruction/sign-off documents changed in the repository. Original/instrumented assets, copied code and full disassembly remain private. No installation, security change, gameplay edit, commit or push occurred.

## Reproducible private evidence

Private evidence package: `analysis/aura-observation/`. Remote task directory: `/tmp/iconic-aura-withdrawal-6grymzhy`. It contains read-only input copies, exact instrumentation manifests, per-run confinement/player logs, hashes and disposable profiles. The local package retains complete logs/metadata, parsed ordered snapshots, four-pair equality assertions and final process/hash verification, so the remote temporary path is not the only reference. Names below address private artifacts; no original source/assets are distributed here.

| Evidence artifact | SHA-256 |
| --- | --- |
| `patcher.py` | `116693a37e7a99f2cc916d9cfa43e5fee5050281da1db42406bb948888aa9916` |
| `run_remote.py` | `b71624b848316e563253d304fe8e4854b37f60fcf98b5054ac6d0cd4b1f1969a` |
| `evidence.json` | `6e5dcff8f37b933dd623437d2b63c109fbce30ae65790cae28766570c7faabdb` |
| `summary.json` | `8988e3c6b70b932a375690363fff9cf26057c3c716750cc6ed98beacb03d5628` |
| `final-remote.json` | `fa9d2131494efc5dafda04aee15e6771050b1ad5c6bf3a7027f86f1577bb0e94` |
| `structure-validation.json` | `8796d0268f4d423720cad496143654fdd02da68bfc5e2a7994d91700e70f9b02` |

| Private variant | SHA-256 |
| --- | --- |
| `n_p_later` | `6d04e97c35c9120045915b45666676480d7ce8a3332245d925d30e8913e8a425` |
| `n_e_later` | `911c155fcf7b905558a6d1caed015d5a72f89dcf10a702d5d5e20ec15c70989b` |
| `n_p_first` | `fd612a65bc2c51102e0fe1fe04d7ad6acb52f091ee5da9d071da8831d6d4bae4` |
| `n_e_first` | `e42aa77989c8285988c04830af414d4958b233886f5f5f91192064e49f6f6621` |
| `n_p_cross` | `ecfc471da1c42d1201b0246109b2be8d4922170f8ae1fd4546149e6adca0109f` |
| `n_p_cross_reverse` | `d020e9d09e2928b25de5a1907c61fa8e0595de0995b97152acbdee04bc9acd04` |
| `n_p_control` | `3cce81a019029703722a2692e0fb0fcf4d8a596774808f35b5566298a78d2170` |
| `n_e_control` | `126b7b044aaa0eedbd741124afbafd08ced4116ffd36eb09ba05a057c2e1857e` |
| `n_p_both` | `d06a5fe2ead7664823b732d298618d15f282d9f331006aede52a62b1de5f7376` |
| `n_e_both` | `d24ee24d0d2c1c3b858fcb698f25938f911ad9228665291ddeb95735fc4b4d2e` |
| `e_p_later` | `2e4e101c5980e07bc23bc722a4acbc613e3b18e84f0a8fc882a6d98dce2815a5` |
| `e_e_later` | `ef2dfcfe379316036ef0d902200a843684500cf2235bc2b8647f3ed02e819dee` |
| `e_p_both` | `142220b580a644fa53f0cd28e2385b2b5bc7c118692a0a2e6ff3f22c7dc8fefe` |
| `e_e_both` | `5f4f6399ae4064c309e7911110f235b0c270f0aaca8c7746902ad3bdc28b260b` |
