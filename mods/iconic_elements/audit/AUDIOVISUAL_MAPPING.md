# Current private audio correction

The historical milestones below describe earlier builds, including their incomplete
five-ID router. The current correction supersedes those routing claims: see
[ADR 0115](../../../docs/architecture/decisions/0115-private-match-original-audio.md)
and the [33-ID original inventory](ORIGINAL_AUDIO_INVENTORY.md).

Private gameplay no longer honors generic authored SFX overrides or generic
fallbacks. Original-only routing starts automatically from bundled build features,
including existing profiles; deliberate card silence and mixer mute/volume remain.
Public behavior is unchanged. Unmapped private cues are silent. This is not complete
Flash parity: clip segmentation/envelopes, interrupted timelines, some nested
triggers and attack-strength variants remain open.

Permanent `tests/verify_private_match_audio.gd` starts real native matches and casts
Poison, Parallel Universe, Reverse Time, Adrenaline, Ice Bolt, Fire Bolt, Drain Life and Nova on both seats through
`Match.play` and a mounted `Battle` presentation. It checks playing voice hashes,
nonzero captured SFX bus PCM, generic suppression, fresh startup and persisted mute
on a second process. This is stronger than jukebox/asset tests but is desktop
packaged execution, not Android device audibility. The private Android package is
validated separately. See the task evidence report for exact final counts.

## Historical milestone record

### First private development milestone

Scoped presentation implementation, not exhaustive original parity. Original SWF
SHA-256: `ed265382a655c0341d33c4995e31449c5f338e68474150424f1270659946298f`.
Offsets follow [ENGINE_EVIDENCE](../ENGINE_EVIDENCE.md). No recovered source/audio
is included in these documents.

| Semantic | Evidence / confidence | Implemented behavior | Coverage |
|---|---|---|---|
| Poison, repeated hits, Neuro card-play consequence | V1: sprite 2521 frame 534, StartSound 6152757; avatar 2708/2724 frame 2; sound 38 | Observation 10 follows each actual increment. Private 38 or public poison; purple target burst including players | `native/tests/semantic_av.rs`, `tests/verify_semantic_av.gd`, both seats |
| Neuro reapplication | N1: original hit paths set Neuro to one; no separate sound established | Observation 11 after assignment, including unchanged one. Yellow particles; no second sound. Blocks/dodges emit neither application | Same fixtures |
| Purify | V1/C1, action 39737:35853–36090 / 38374–38611 and 41005–41160; avatar frame 21 sound 200 | Observation 12 after resets; private 200 or heal replacement, buff particle | Both seats, player/creature; state/hash neutrality |
| Heal | V1, creature 37; avatar frame 71 sound 2699; not all callers mapped | Positive health observation selects target-kind clip and green particle | Cue-selection plus existing health-order tests |
| Death | D3: logic frame 514 precedes sound frame 518, tag 6151805, ID 2475 | Private 2475 or generic death sound at current death presentation boundary with smoke. Original later-frame delay is not reproduced | Cue selection; existing ordered-death suites |
| Replacement/removal | Dedicated original clip association unresolved | Public card-play/shield-break cue; replacement buff uses retained source position if needed | Existing replacement/UI tests; cue selection |
| Quanta | Q2: pools change before signed per-element feedback | Existing generation wipes/pulses and signed text; negative amounts add spending particle. No invented sound | Existing resource/UI tests; no-sound cue assertion |
| Nightfall/Eclipse | Rules established; original audiovisual mapping incomplete | Per-UID added/removed boundary cue, public magic sound and buff/debuff. Explicit remaster choice after observations | Mirrored adapter boundary tests |
| Combat/menu/settlement | Original mapping incomplete | Existing impact/miss/button/music/reward/victory handling retained | Existing UI/reward suites |

## Ordering and limits

Notifications retain causal group and target/seat metadata. Cloak uses the existing
redacted-event contract. The presentation queue handles semantic events with its
existing health/death events. Snapshot status feedback is suppressed only when an
explicit current-action notification exists for that target; sandbox/legacy
snapshot-only feedback remains.

Events remain distinct but the mixer deliberately coalesces the same sound within
50 ms. This is the established remaster policy, not original Flash interruption
parity. Quality Off suppresses particles independently of sound; card silence
suppresses sound independently of particles.

Only five original IDs are assigned: 38, 200, 37, 2699, 2475. All 33 originals can
be verified/decoded privately; the other IDs are not assigned speculative events.
Original hit variants, quanta/aura/menu audio, complete ability coverage, exact
frame delay and shared-clip interruption remain open. Aura comparison does not
observe a transient add-and-remove entirely within one atomic action.

## Private development use

[ADR 0112](../../../docs/architecture/decisions/0112-private-elements-audio.md)
owns the boundary. `scripts/private_audio_fingerprints.gd` contains hashes only.
A private desktop executable reads the new effect bundle externally. Existing
packaged music has the overlap/provenance limitation described below. Default presets cannot enable the private loader.

```sh
python3 tools/check_private_elements_audio.py
python3 tools/check_private_elements_audio.py --index
python3 tools/test_private_elements_audio.py
GODOT_BIN=/path/to/godot python3 tools/run_private_elements_audio.py \
  --bundle /absolute/private/sounds --verify
```

Without `--verify`, the launcher opens the development menu with a private window
title. `--binary /absolute/private/executable` selects a separately built private
desktop binary. The launcher verifies disposable-profile isolation before game
loading. It does not read/change normal saves or settings.

Install or chain `tools/hooks/pre-commit` in additional clones. It checks staged
bytes rather than just working files. The isolated checkout has the hook enabled;
source scanning is also an integrity stage. Raw originals renamed to other file
types are detected by hash. Export filtering excludes known raw hashes and
unapproved MP3 resources. Deliberate conversion or disabled guards is outside
these accidental-inclusion controls; this is not a license checker.

## Validation meaning

Native fixtures compare observer-enabled and silent game hashes, repeated hits,
legal card play, deterministic block/dodge and cure/reset. Godot fixtures check
order, visibility, clip choice, authored/silent overrides, repeat suppression,
mixer mute/zero-volume and actual emitters at Off/High quality. Private mode also
PCM-decodes all 33 files and reports the selected audio driver.

PulseAudio playback validates the software path, not human audibility, speaker
routing or phone behavior. The delivered public 0.7.3 APK remains unchanged.

## Package comparison and final validation

SWF IDs 36 and 39 match portions of existing tracked False God and piano music,
including the unchanged public 0.7.3 APK. All 27 audio resources in the private
Linux export match that APK byte-for-byte. No extracted effect file was newly
embedded; existing music clearance is unresolved. The 33 recovered sound
definitions therefore must not all be described as distinct sound effects.

The aggregate gate passed 145 native tests, 130 deterministic replays and 14/14
headless suites. Subsequent path-validation and source-privacy refinements passed
35 AV checks and the privacy suite; the full aggregate snapshot predates those
last two refinements. Private decoding checked all 33 files. The rebuilt no-3D
packaged probe passed default-off and opt-in playback using external sound 38,
nonzero PCM and PulseAudio. This is software playback evidence, not confirmed
speaker or phone audibility. No Android AV build was produced.

## Private Android import

[ADR 0113](../../../docs/architecture/decisions/0113-private-audio-mobile-import.md)
extends the external bundle boundary for scoped mobile import. The separate JSON
bundle is selected through Android's native file picker, verified against all 33
hashes, and copied into the dedicated app-private store. Import does not enable
playback; the private-only menu control requires a separate opt-in. Disabled and
ordinary builds use existing effects. No broad storage permission is requested.

Private Android version code 15 carries the AV protocol 11 ARM64 engine and the
existing Cyberdeck signer. APK contents include no new original effects; its 27
audio resources match public code 14. Existing music overlaps 36/39 remain as
previously documented. Host validation passed 52 AV/import checks, UI and privacy
suites, 145 native tests, 130 replays, and a two-process import/reload/PCM probe.
Phone picker routing, installation and audible output remain unverified. These
checks do not constitute a new full 14-suite run or exhaustive original parity.

## Self-contained private Android successor

[ADR 0114](../../../docs/architecture/decisions/0114-private-audio-bundled.md)
replaces the import ceremony for private code 16. Both private runtime features
are required to consume the embedded, fingerprint-verified bundle automatically.
All normal sound overrides, silence, mute/volume and repeat guards still apply.
The packaged public control has no bundle and cannot select original effects.
Private package validation decoded all 33 clips via PulseAudio without an import,
opt-in environment or saved enable marker. Only the existing five IDs are mapped.

Source checks passed (48 AV, 1190 UI, 77 privacy); 145 native tests and 130 replays
passed. The packaged AV run passed 113 of 114 checks: default playback/decoding and
mute checks passed, but the player particle-emitter assertion failed. Static
inspection identifies a likely pre-existing exported preset-discovery gap:
`ParticlePresetLibrary._scan` skips `.tres.remap`, while APKs contain those remaps.
The same scanner and remapped asset predate this private change. The original red
packaged test is retained; no expectation was weakened and no particle fix was
made. Android visual behavior still needs device validation. A follow-up exact
packaged lookup diagnostic could not run because the existing custom template
was compiled without scene-path overrides; no runtime/configuration was changed.

## Correction validation (private code 17)

Final host-package real-match checks: 209 fresh, 211 reused-profile/persisted-mute, all passing. Eight spell routes on both seats produced original-hash streams and nonzero SFX PCM. The final Android APK carries byte-identical compiled router, battle, menu, reward and bundle-loader scripts and the same verified bundle. Android playback remains device-unverified. Final contracts passed 52 AV, 186 interaction, 77 privacy and 139 reward assertions; native 145 tests and 130 replays passed. The prior particle-emitter issue is not resolved by these audio tests. Full caller, SOUNDINFO and Flash scheduler parity remain open.
