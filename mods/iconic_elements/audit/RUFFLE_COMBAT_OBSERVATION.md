# Offline duel fixture and bounded Ruffle combat observations

Latest targeted continuation: [RUFFLE_TARGETED_FINAL](RUFFLE_TARGETED_FINAL.md) records competing Flooding, original-card observer interactions and actual Nightfall/Voodoo lethal damage. Earlier open-case statements below are scoped historical findings; the new report gives current limits and unselected terminal-policy proposals. No further execution is implied.

This continuation validated an offline duel through original initialization and completed 22 controlled probes: eight Flooding cases, four single replacement cases, four ordered double-death cases, four HP-helper probes (two repeated with additional logging), and two monitor-only terminal probes. These are **Ruffle-observed**, not independently established Adobe scheduling or authorization to change gameplay. They supersede the missing-duel prerequisite in [the startup report](RUFFLE_STARTUP_OBSERVATION.md). They do not close every nested-death or terminal interaction.

## Identity, isolation and evidence

Primary original `elt1327.swf` SHA-256: `ed265382a655c0341d33c4995e31449c5f338e68474150424f1270659946298f`. Archived `decks7.txt`: `05f727383dc1ab7a604cb4a965bed7c55a433961d5960fd7fd365aaf52cb87df`. Addresses below use [the evidence convention](../ENGINE_EVIDENCE.md): original decompressed tag offsets and action-relative decimal offsets, never modified-file offsets.

Runtime: Ruffle `0.8.0-nightly.2026.10.23-nightly`, commit `029c6633bc0f6cece6be18b9c56f7dad20ad3c95`, Linux x86-64, SHA-256 `c9bc4025200a683adf1974aee36dcbe68fc9398741cd0cbd6f8beb0529cf40d2`. Existing Bubblewrap 0.13.1, Xvfb package 21.1.25-2 and GNU timeout 9.12 were used. Original and runtime hashes were unchanged at final verification. No scoped Ruffle, Xvfb or Bubblewrap test processes remained.

Every controlled run passed a prelaunch confinement check: separate network namespace, loopback only, no IPv4 routes, no normal home/session/live-display mounts, read-only `/usr` and `/input`, private `/work`, `/tmp` and Xvfb display. Player limits were 14 seconds plus two-second kill grace; outer wrapper 25 seconds plus three-second grace. All 22 wrappers returned zero with expected player timeout. Memory storage and denied socket/URL/filesystem permissions remained enabled. OpenH264 acquisition attempts failed offline; font/audio/display warnings remain in the logs. No security settings, runtime installation, network access, credentials or normal saves were used. No new before/after profile inventory was taken: the protection evidence is the checked mount isolation, not a new profile-hash comparison.

Private evidence package label: `analysis/duel-fixture/`. Its exact runner files, complete captures, inserted-byte manifests, variant hashes and structural checks remain outside distributable code. Retained remote evidence roots are `/tmp/iconic-combat-controlled-dgd8s9li`, `/tmp/iconic-nested-repeat-lzo8u8g_` and `/tmp/iconic-terminal-monitor-b9_h57ku`; the local `full-capture.json` preserves their logs and metadata. The appendix records content hashes so these paths are not the only evidence identifiers.

## Validated setup and injected state

The fixture supplies 131 archived deck-data strings once before A(793460), then supplies a synthetic response after the original login-entry A(799817). It requests the original `loginloop`, allowing A(810909):537–2042 to validate/copy response fields and reach menu A(5632505). It then invokes the preserved AI2 button body B(1942,0,5657048): its ordinary five-electrum guard/debit and level-two selection execute. No direct jump to a battle frame is used.

Synthetic response fields are fully specified: `errorcode=0`, `id=offline-fixture`, `deck1/deck2/deck3/decka` each contain thirty `0002` card entries; each corresponding count is 30; `electrum=100`, `element=7`, `email` empty, `lonelyt=0`, `won=0`, `lost=0`, `score=0`, `quests=999`, `fo=0`. The quest value is a synthetic progression sentinel, not an authentic historical account. No login request or real account is involved. The archived opponent selection remains random; these probes do not compare whole-game RNG sequences.

Original game A(5755589), initiate A(6463485), automulligan A(6467371), and ready A(6468616) execute. The first setup trace confirms HP/max HP 100 each, seven cards each, player deck remainder 23 of 30, opponent remainder 30 of 37 in that run, empty creature/permanent control flags, positions 1 and 23, zero Flooding, and `myturn` after ready. Controlled probes set `cointoss=1` immediately before the original automulligan branch; the original branch selects the player starting seat. Earlier exploratory runs without this selection sometimes did not reach the trigger within their bound and are excluded from the 22-probe denominator.

Scenario creatures/permanents are assigned card/control fields and sent through their original initialization frame. Two ordinary monitor frame-three visits precede the trigger. The controller runs **after** original A(6472071)'s scan. This is a defined request boundary, not evidence about every possible same-frame callback ordering. Enemy Flooding probes request `maintaine` from this prepared ready state; they exercise mirrored phase code, not a complete legal AI turn from UI input.

## Flooding: mirrored phase observations

Both seats use original Life creatures (502) in one-based slots 5, 6 and 8; Flooding (713) is in permanent slot 1. Resource setup uses the original quanta helper with 10 Water, or zero for failed upkeep. Creature initialization was observed before triggering the phase.

| Probe, each seat | Trigger at the defined monitor boundary | Later observed state |
| --- | --- | --- |
| Funded source | Enter original upkeep/creature phase with settled Flooding | Slot 5 survives; 6 and 8 die; source remains; flood=1 |
| Unpaid source | Same, with zero Water | Slots 6 and 8 die before source removal; later source clears and flood=0; slot 5 survives |
| Placement request | Request source initialization and immediately request phase | Source becomes active in time for 6 and 8 to die; 5 survives |
| Removal request | Clear source card/control, request original reset, immediately request phase | Later flood=0; all three creatures survive |

The intermediate callback snapshot can show slot 6 dead while slot 8 still exists; traversal is not atomic. These observations agree with root creature traversal at frames 159/192 preceding permanent traversal at 164/197, and the mapped creature/permanent action tags A(6268825)/A(6351383), A(6213786)/A(6182941). Monitor flag recomputation is A(6472071); source application A(6209685)/A(6178626).

This narrows failed-upkeep and request-boundary behavior for this emulator. It does not prove timing for competing Flooding sources, removal inside another effect, reentrant creation, arbitrary display-depth changes, or Adobe execution. The existing completed-placement five-slot rule remains unchanged.

## Replacement visibility, observers and reservation

Single probes on each seat initialize Phoenix 612 at slot 1, Life 502 at slot 2, Boneyard 207 and Soul Catcher 215. The controller explicitly assigns `scavenger` to slot 2 as a legal ability-bearing fixture state; this does not demonstrate a card-mutation acquisition path. Aflatoxin probes additionally set the victim's `mythosis=1`. Death is requested by clearing card/control and entering the original reset frame, rather than by a fully played lethal attack.

Ordered observations on both seats:

1. At entry to original `deathtrigger`, slot 1 is already reserved (`ctrl=1`) with replacement card 613 for Phoenix, or 32 for Aflatoxin. `iexist=0`, health is zero and the old `phoenix` skill is still visible.
2. After the helper returns, the replacement is still pending initialization; the Scavenger attack has increased from 3 to 4 and Boneyard has reserved Skeleton 206 at slot 3.
3. Subsequent original initialization produces Ash 613 with `rebirth` and health 5, or Malignant Cell 32 with `infest` and health 1, and sets `iexist=1`.

Static anchor A(6149751):346–750 reserves the replacement and invokes the helper; `deathtrigger` is defined at A(96403):16214, body starts 16243. Original initialization returns are logged at A(6261394)/A(6344110). Thus reservation-before-observer agrees with static code, while pending-field visibility is the new emulator observation. Soul Catcher was present but its quanta were not asserted: this is not new coverage of its reward arithmetic.

Double probes also initialize Phoenix at slot 4 and request deaths in orders 1→4 and 4→1, on both seats. The first helper sees the corresponding requested slot replaced while the other remains cleared. The second sees both replacements. Boneyard reserves Skeletons at slots 3 then 5; Scavenger attack progresses 3→4→5. Reversing the request order reverses the observed replacement order in these probes. The fixture supplies the requests, not the subsequent helper/initialization order. It does not establish recursive observer-caused death, a newly created observer responding to the same death, or all full-board vacancy races.

## Terminal paths: distinguish helpers from monitor

The initial HP-helper probes were not valid tests of an already-simultaneous zero state. Original `adjhp` directly requests loss at A(39737):5497–5536; `adjhpe` requests win at 5993 and following actions. This matters because root timeline changes can remove the controller's movie clip. These probes are retained as diagnostic evidence, not silently relabeled simultaneous damage.

With `adjhp(0)` then `adjhpe(0)`, loss entry A(6497727), win entry A(6505647) and win-settlement A(6506330) were observed. Reversing helper calls observed win entry/settlement without a loss entry. The same sequences repeated with additional endpoint snapshots. No universal “last call wins” rule follows: callback lifetime changes are part of the behavior.

A separate monitor-only fixture writes both original encoded HP members to zero without calling terminal helpers. Both assignment orders return to the controller at root frame 155 before the next monitor frame-two entry. Both then produce:

```text
fixture writes both HP members; returns at frame 155
original monitor A(6470006)
loss entry A(6497727)
loss-action endpoint observes root current frame 247
win entry A(6505647)
win settlement entry/endpoint A(6506330), current frame 248
```

The original monitor has two separate checks: player HP/loss A(6470006):1902–1962, then opponent HP/win 1963–2023. This is consistent with both handlers executing on this Ruffle build, not a clean exclusive winner decision. A win-settlement action executed; remote persistence, every reward side effect, final UI and historical server outcome were not validated. Choosing whether to preserve this probable conflicting-terminal behavior is a remaster policy decision. Existing IconicElements terminal policy is unchanged.

## Instrumentation checks and limits

Each private variant retains original action bytes, with literal-string trace prefixes, labeled fixture/postfix blocks before the original End, and a logging prefix inside `deathtrigger`. Function CodeSize, enclosing tag lengths and SWF length are updated. Branches to an original End now reach the appended endpoint logging/fixture by design. That is an explicit control-flow instrumentation boundary, not an untouched timing claim.

An independent tag/action-length and relative-jump walker passed the unchanged original plus all 22 final variants. Its initial rejection was an original branch to the exact function-body end; checking that legal endpoint against the unchanged original resolved the checker defect. This structural check is not an independent AVM1 semantic interpreter. Logging cost and fixture scheduling can affect timing.

The raw private manifest field `original_action_sha256` for A(96403) was computed after insertion of the function-entry hook and is therefore mislabeled for that one action. Use the immutable original hash/address and the corrected payload-hash appendix in the private evidence package, not that field as an original checksum. Other exact inserted byte strings remain retained privately. No recovered source, disassembly or original assets are included in this document.

## Remaining work and proposed regression cases

No new runtime/tool access blocker remains for this bounded fixture. Historical Adobe scheduling remains unverified; no Adobe experiment, download or runtime change is proposed implicitly. The synthetic profile establishes battle initialization, not the unavailable historical server contract.

Before a gameplay change, decide whether emulator observations plus static support are sufficient evidence and whether conflicting terminal handlers should be repaired intentionally. Suggested small tests are: both-seat unpaid Flooding kills before source removal; source placement/removal at a specified phase boundary; replacement reservation before Boneyard selection; two ordered deaths with two distinct skeleton slots; and a single explicit terminal policy for simultaneous zero HP. Tests should name their chosen semantic boundary rather than emulate arbitrary frame delays.

Further bounded probes, if desired, should isolate one remaining question each: remove one of two Flooding sources between creature visits; kill a replacement from an observer before initialization; create an observer during a death scan; fill all but replacement slots before two deaths; and produce two lethal effects through a real damage path. Such results would still be Ruffle-specific. Do not infer arbitrary nested death/win order from the cases above.

No IconicElements production code, tests, vendor patches or lockfile changed in this continuation. The previously validated 117 native/upstream tests, 130 deterministic replays and 13/13 headless suites were not rerun for this documentation-only delivery.

## Content-addressed private evidence appendix

| Evidence file | SHA-256 |
| --- | --- |
| `controlled_remote.py` | `867a408fb614dd10e59ba6e92485b1a1204e82677c42c560bdc44e3478becd34` |
| `nested_remote.py` | `c4007b22d81591a739b73b4c51a790113bbd8dd915556fc9d88f81fdbf944568` |
| `terminal_remote.py` | `c4945b6d2acfa461f96a7895ced8d47a1ce732df599030d38098cf39705dcb6b` |
| `full-capture.json` | `f285c4f775c9b3d405cffc97a318d64b4d6af36b7bbed887451a772ed053aca1` |
| `corrected-original-payload-hashes.json` | `f3cf5cfd160be94f61e74cb5e0ae3551f5d0fc47d979904ae43f5d709eda24f6` |
| `final-verification.json` | `b7f9c520b3859332464ea756daaff1a8eb5b0c50b8e56bd4e5f1cc9ad610c596` |

Variant labels C, N and T identify the controlled, nested and monitor-only batches respectively. All are private instrumented copies.

| Batch / variant | SHA-256 |
| --- | --- |
| C / flood_funded | `ab4f27c97174c7e5a461ed4aaac8691a73fb11ab74600ec3a56549a19ebc30ad` |
| C / flood_unpaid | `d30920d88b34ba4a8f8574d351d7b9741b9a42f6b80f80586b973c4e0bd4a543` |
| C / flood_place | `9ade53410afb42041f3a651e7e7a2b937e03e547dcafe23d92c55ffadbbb8df1` |
| C / flood_remove | `7758ec66c68666cfeae44a8e65bb1baa78c5ef7d9d7d52c69a11fa0ed499528b` |
| C / flood_funded_e | `2794b58df938f0c5cb23f7e5c2934f254488b632331eafc1898ca03e999e8976` |
| C / flood_unpaid_e | `c61e01d00b3a3b5e474e60ed6ca4c9cae6d7d7d7ce92a20750a5053de4bc905d` |
| C / flood_place_e | `4ceb8fbba014e7d8c40687f7fd27fb4282f6b8d600ee15605a5b222838410b8b` |
| C / flood_remove_e | `686c953ae8db57cd1e7d088b027b28d2be3e9e6a6786fa23d0a95fe491125bd5` |
| C / death_phoenix | `d7067a4aade4f85456bcafe0a8b34975dd67730894026084e4711a9b2f5d2ec2` |
| C / death_aflatoxin | `8de0d3f827f9a81e5ec6e1bfe911481972b3a270a2a5409d6eb4ca43b7d106bc` |
| C / death_phoenix_e | `b8c588a9a742f2db6f740a62281ee76a111371e2f2d9659ffab6a5079838d028` |
| C / death_aflatoxin_e | `6260b8c31ec49a1cdeb5c6a802ac7c843282c086fbd642bd1eb71fe1ecd2c589` |
| C / lethal | `6fa9cf8473f82cc2662c64ebfabd8f695e710e08c6e991f56c29e85a1677d38d` |
| C / lethal_reverse | `43ab7c39cb56fc45fbb38c640ff2a97dd6498a51cab486c9c656f4f71b453994` |
| N / death_double | `98a387feab41ea10670dba3680422b61c3d411c6ba4738a9f0eef03bb97a4c91` |
| N / death_double_reverse | `7b720bb6ce3533c576c76fa2e89f506c054d26c7ccb300cec43cec3192f5bde2` |
| N / death_double_e | `b89b5aefc37a0fb2ccb0b0893fe6605b9e19087bb832f889988ee76d094f2162` |
| N / death_double_reverse_e | `23c14dcd00c180c0953f6bc0baa87942fe6ef05d7df205602218e86ce955d716` |
| N / lethal | `b716e27ce470d99484544966aec259d284b6acb1d7d634b0d128e9392a7f6287` |
| N / lethal_reverse | `054415ac075c1b3685337ceff411071eb03faf409fe3ae000d420137c4962320` |
| T / lethal | `3e45fac5b3c858d9cd376672cf4ccdc48fc7f1ad7663b00081858a53cbfc1db0` |
| T / lethal_reverse | `538ff097c9619b0166c884aeaeb9dc14ce60517c7c2997ae3b94eb78cee8db8c` |
