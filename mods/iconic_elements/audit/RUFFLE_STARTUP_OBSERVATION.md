# Offline Ruffle observation: startup boundary, battle scenarios not reached

Continuation: [the validated offline duel and combat report](RUFFLE_COMBAT_OBSERVATION.md) supersedes the missing-setup blocker below. This page retains the earlier startup-only evidence.

The approved bounded observation loaded Elements 1.327 under the pinned Ruffle build in verified offline isolation. It established a repeatable startup boundary, **not Flooding, death or winner scheduling**. No IconicElements gameplay changed. Ruffle observations are emulator behavior, not independent proof of Adobe scheduling.

## Identity and containment

Original artifact SHA-256: `ed265382a655c0341d33c4995e31449c5f338e68474150424f1270659946298f`, unchanged before/after on Cyberdeck. Ruffle: `0.8.0-nightly.2026.10.23-nightly`, commit `029c6633bc0f6cece6be18b9c56f7dad20ad3c95`, SHA-256 `c9bc4025200a683adf1974aee36dcbe68fc9398741cd0cbd6f8beb0529cf40d2`, also unchanged. Bubblewrap 0.13.1, Xvfb package 21.1.25-2, timeout 9.12; OpenGL/llvmpipe software rendering.

Each run rechecked confinement before loading the client: separate network namespace, only loopback and no IPv4 routes, no normal home/session/display paths, read-only runtime and system dependencies, private display and disposable HOME/XDG. The prior Ruffle restrictions remained enabled: memory storage, denied sockets, URL opening and noninteractive filesystem access. Each player had an eight-second lifetime with a two-second kill grace; each wrapper had a 25-second bound. Four runs completed with expected player timeout124; private Xvfb was terminated/reaped. No test Ruffle/Xvfb/Bubblewrap processes remained after the final check. Existing saves and credentials were neither read nor deleted.

Ruffle still attempted its automatic OpenH264 acquisition; offline isolation blocked the request and no download succeeded. Audio initialization errors, unavailable fonts, unsupported display filtering and virtual-display warnings were retained. Nothing was installed or opened to the network to remove them. This is not visual/audio validation.

## Private variants and change accounting

| Input | SHA-256 | Changes |
| --- | --- | --- |
| Unmodified control | Original hash above | Exact original bytes, no fixture or logging changes |
| `entries.swf` | `7a1dd4bcd550da9f59d91d6233353e3866c6a991fc451357feb0db4da9309d08` | Entry-only trace prefixes in 121 DoAction blocks: root actions plus selected mapped engine action tags. No variable fixture |
| `archived-decks-bootstrap.swf` | `52db947efa343df49c0618b676711037051efd8802df6d180b029fbab9510e92` | Same prefixes, plus a one-time explicitly labeled archived-data fixture before root frame-four action A(793460) |

The patcher decompresses to FWS, prepends independent literal-string Push/Trace actions, adjusts containing tag lengths and the SWF length, and retains every original action payload byte after each prefix. Relative branches within original payloads are unchanged; no instruction-level branch insertion or opcode replacement occurs there. The private manifest records each original tag/scope/frame, original payload hash and exact inserted prefix bytes. Logging changes execution cost, so even faithful retained action bytes do not make the instrumented runtime timing identical to the control.

The additional fixture parses the already recovered `decks7.txt`, SHA-256 `05f727383dc1ab7a604cb4a965bed7c55a433961d5960fd7fd365aaf52cb87df`, as URL-encoded key/value data, trims surrounding whitespace and assigns 131 root string values once. It also sets one private audit sentinel. It logs `FIXTURE|archived_decks7_variables|not_server_response` before assignment. This is an injected local setup, **not an observed server response**, authenticated profile, or battle state. It does not assign HP, creatures, quanta, death flags or terminal state, and does not jump directly to a battle frame.

## Observed sequence and repeatability

1. The unmodified client loaded the SWF but reported domain-resolution failure for `http://www.elementsthegame.com/decks7.txt` in the disconnected namespace. No internal trace events are claimed for this uninstrumented control.
2. The entry-only copy executed root frame-one actions A(71), A(493), frame-two A(39737), A(96403), then frame-three A(792630). It repeatedly entered frame four A(793460) and frame five A(794767) without reaching the start/login entry during the bound.
3. The archived-data copy emitted that same initial sequence through frame four, then the explicit fixture marker, then root frame seven A(799817), with no further root/battle entry observed before timeout.
4. A fresh disposable repeat of the archived-data copy emitted the **same complete eight-event sequence**, in order. Wall-clock timestamps were not compared as deterministic clocks.

The exact repeated sequence is:

```text
OBS root frame=1 tag=71
OBS root frame=1 tag=493
OBS root frame=2 tag=39737
OBS root frame=2 tag=96403
OBS root frame=3 tag=792630
OBS root frame=4 tag=793460
FIXTURE archived_decks7_variables (injected, not server response)
OBS root frame=7 tag=799817
```

This supports the narrow conclusion that the archived variable fixture passes the offline data-loading gate and reaches the ordinary login entry on this Ruffle build. It does not show that the original client can start a battle without further server-derived state or a separately validated offline setup.

## Comparison with original static evidence

Under the original hash and [evidence address convention](../ENGINE_EVIDENCE.md):

- A(792630):226–251 requests deck variables and resets `ctrlload`; the observed failed request is consistent with this path.
- A(793460):231–368 checks load state/version and requests `start` or its alternate; A(794767):0–9 returns to `load`. These support the observed frame4/frame5 loop and the fixture-assisted transition. The fixture supplied the gating state, so the transition is not evidence of successful asynchronous loading.
- A(799817):198–374 sets the username/password prompt and follows a separate trainer branch or stops. The fixture did not enable trainer; the observed endpoint is consistent with the ordinary login entry.
- A(809922):241–443 validates username/password and sends profile/login variables to `testo5.php`. No credentials were entered and no login request was deliberately issued. This identifies a remaining setup dependency, not proof that a live server is unavoidable: a fully specified offline response/setup may be possible, but was not established in this pass.

## Requested scenario coverage

| Scenario | Executed coverage | Conclusion / remaining work |
| --- | --- | --- |
| Same-tick Flood placement/removal | Not reached; no validated duel state | No new timing conclusion; five-slot completed-placement rule remains supported by prior static evidence only |
| Failed Flood upkeep / competing sources | Not reached | No conclusion on monitor-versus-upkeep callback visibility |
| Replacement initialization and nested death observers | Not reached | No conclusion on initialized-field visibility or newly spawned observers |
| Boneyard reservation | Not reached dynamically | Prior static `ctrl` reservation/vacancy predicate remains evidence; not newly runtime-verified |
| Simultaneous lethal / winner precedence | Not reached | Native policy unchanged; no emulator or Adobe winner-order conclusion |

The blocker is **missing validated offline login-to-duel setup**, not a tool approval denial or a broken trace transport. No forced battle jump was used: that could skip initialization and produce misleading ordering evidence. Distinguish this unfinished setup work from a claim that runtime tracing is impossible.

## Reproduction and retained evidence

Private Xena task evidence is organized under `analysis/elements-ruffle-observation/`: `patcher.py`, `run_remote.py`, `repeat_remote.py`, `evidence.json`, `startup-summary.json` and `summary.json`. The full evidence includes all four logs, confinement reports, exact inserted-prefix manifests, original/variant/runtime hashes and cleanup result. These paths are artifact labels within the private analysis workspace; the hashes and original offsets above make the report intelligible without that workspace.

Cyberdeck retains task-created directories `/tmp/iconic-elements-observation-6qy9ak74` and `/tmp/iconic-elements-startup-repeat-a2ieva_7`, containing original/private input copies, manifests and disposable logs/profiles. No unknown data was deleted. Temporary-directory maintenance may remove these; the local patcher and manifests reproduce the variants from the exact original and deck-data hashes. Revalidate the runtime fingerprint rather than following a mutable `latest` path blindly. No recovered source, SWFs, artwork or audio were added to the repository.

## Smallest next step

Derive and review a minimal offline login/profile-to-duel fixture from the preserved client response handlers and ordinary duel initialization, with explicit required fields and invariants for both seats. This is additional setup analysis, not justification for enabling network access or using live credentials. Validate that the ordinary initialization path creates the expected board/monitor state before injecting any combat scenario. A local fixture must be labeled as injected, and scheduling hooks must not perform the event sequence they are meant to observe.

A continuation should then run only the discriminating combat cases using the same Ruffle hash/isolation and clearly distinguish static-original facts, injected state, observed emulator callbacks and unresolved Adobe behavior. No gameplay fix or claim of original scheduling parity follows from this startup result.
