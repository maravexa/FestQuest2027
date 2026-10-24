# Offline client observation plan — startup observed, battle setup unresolved

Latest targeted continuation: [RUFFLE_TARGETED_FINAL](RUFFLE_TARGETED_FINAL.md) records competing Flooding, original-card observer interactions and actual Nightfall/Voodoo lethal damage. Earlier open-case statements below are scoped historical findings; the new report gives current limits and unselected terminal-policy proposals. No further execution is implied.

Current status: the approved continuation validated the offline duel fixture and completed bounded combat observations. See [RUFFLE_COMBAT_OBSERVATION](RUFFLE_COMBAT_OBSERVATION.md) for exact coverage, isolation, fixture limitations and remaining scenarios. Earlier inventory/startup-only statements below are historical stages; they do not describe the latest coverage. No further execution is implied by this plan.

A subsequently approved bounded original-client observation has now executed through offline startup only; see [RUFFLE_STARTUP_OBSERVATION](RUFFLE_STARTUP_OBSERVATION.md). No battle scheduling was observed and no parity claim follows. Earlier synthetic sections below retain their historical scope. The synthetic-only Adobe and subsequent approved Ruffle preflight results are recorded below. Current scope is Ruffle only: the user reports the normal Adobe launch fails for Elements while Play with Ruffle works. This report is not independent original-game execution evidence. No further Adobe experiments are proposed. The working six-Aether ability is an approved remaster repair; the remaining questions concern AVM1 scheduling. See [static evidence](UNCERTAINTY_RESOLUTION.md) and [implementation ledger](IMPLEMENTATION_1327.md).

## Runtime and access inventory

Read-only inventory on Cyberdeck (`cyberdeck01`) succeeded through the approved host execution context, using normal SSH configuration, `BatchMode=yes`, `StrictHostKeyChecking=yes` and `UpdateHostKeys=no`. No runtime or game was launched. The earlier SSH error was caused by the execution sandbox mapping host root ownership to nobody; host metadata was correct and a configuration-only host check passed. No SSH repair, bypass or permission change was needed.

The installation identifies itself as **Flashpoint 14.0.3 for Linux — Tuxedo Guppy (20251201)**. The preserved Elements 1.327 catalogue names `FPSoftware\Flash\flashplayer_32_sa.exe`. Current `Data/execs.json` maps that Windows path to `FPSoftware/Flash/flash32.sh` on Linux. This establishes the configured runtime route, not proof of which runtime was used in a historical session.

| Existing file relative to `/opt/Flashpoint/` | Static identity and architecture | SHA-256 |
| --- | --- | --- |
| `FPSoftware/Flash/flash32` | Adobe Flash Player markers, `LNX 32,0,0,465`; ELF x86-64, native Linux | `7f4776d49555dca48c0b73efc2473be9e4f6ae6a36e0c3cb83b83b3d2b0e4ec2` |
| `FPSoftware/Flash/flashplayer_32_sa.exe` | Adobe / Shockwave Flash; PE fixed and string version 32.0.0.465; Windows PE32 Intel i386 | `54e58ac629cfa62ffbecf732ac091c1cc36980b075f21cfa48c1c2fa95b0a9f7` |
| `FPSoftware/Flash/flashplayer11_9r900_152_win_sa_debug.exe` | Adobe Systems; PE fixed/string version 11.9.900.152; Windows PE32 Intel i386; debug-named file | `ecd6224a28f95b64a93b4b5b391227f6745c654b602d8a4caaf7637d970ec38e` |
| `FPSoftware/Wine/bin/wine` | ELF x86-64 launcher; embedded build paths mention wine-10.20-amd64, not a verified runtime version | `26f6a7b08eb2ee9bc42c98cedda7c235d1474d342a13ffcc4480559ba872de0e` |
| `Data/Ruffle/standalone/latest/ruffle` | ELF x86-64 emulator; exact standalone version not established | `4a051a41bd16662a372ab516de77b306dc2b6121e3867bae35b2bea8383bafe4` |

These are existing-file fingerprints and embedded identity evidence, not independently authenticated Adobe distributions. The Windows 32 executable has an empty PE Security Directory, so no embedded Authenticode signature was available there. Flash runtime files and the inspected mapping/script are root-owned but mode 777; hashes must be rechecked on a private read-only snapshot before any approved execution. Do not change the installation permissions in this task. The web Ruffle package identifies `@ruffle-rs/ruffle` version `0.8.0-nightly.2026.10.13`; that does **not** establish the standalone binary's version.

`flash32.sh` creates missing Adobe/Macromedia profile-directory symlinks to Wine storage when that storage exists, then starts `./flash32`. Therefore the proposed disposable run must invoke the pinned native binary directly, not this wrapper or the normal Flashpoint launcher. Script SHA-256 is `37b6816c0061cf7b245b7332b84d9b03b0a9024141ae6bcc33255e4827dbf115`; mapping SHA-256 is `bb5cd9456755b15d496ccac77dfd5040be2d80583918ffa378d6b2a18ff6550d`. No saves or profile contents were inspected.

Cyberdeck has `/usr/bin/Xvfb`, `/usr/bin/Xephyr`, `/usr/bin/bwrap` and `/usr/bin/unshare`. Their paths were checked, but display startup, shared-library availability and namespace permissions were not tested. Xena's earlier limited inventory found no equivalent Flash/display runtime in the searched locations. The initial candidate was native Adobe 32.0.0.465 with Xvfb on Cyberdeck. The user subsequently selected Ruffle instead; the Ruffle result and current proposal below supersede that candidate.

Tracing remains unverified: native Flash32 contains `TraceOutputFileEnable`, `ErrorReportingEnable` and `flashlog.txt` strings. Windows Flash32 contains trace-log strings; the debug-named 11.9 file also contains error-reporting strings. These are evidence of logging-related code, not proof that either binary enables ActionScript trace output, a debugger interface, instruction tracing or frame/action tracing in this environment. No such capability was executed or demonstrated. Original game action/frame hooks would still require private instrumentation or an independently verified debugger facility.

## Proposed containment and approval boundaries

1. Any later original-client observation requires separate approval for the pinned Ruffle build below on Cyberdeck with existing Xvfb. Invoke its private read-only snapshot directly, without Flashpoint wrappers. Stop if dependencies or isolation are unavailable; no installation, Adobe/Wine fallback or security changes are included. Results will be emulator observations, not original Adobe scheduling.
2. Use a fresh private disposable directory per run. Mount the original SWF read-only under `/input`, with SHA-256 `ed265382a655c0341d33c4995e31449c5f338e68474150424f1270659946298f`. Put HOME, XDG directories, Flash shared objects, logs, TEMP and any WINEPREFIX under disposable `/work`. Expose no normal home, saves, credentials, SSH agent, D-Bus, audio socket or host display socket. Record a mount manifest and before/after host-profile hashes; retain trace evidence privately and do not delete existing data.
3. Proposed Linux containment is Bubblewrap with `--unshare-net --unshare-pid --unshare-ipc --unshare-uts --die-with-parent --new-session`, read-only explicit runtime/library mounts, a private `/tmp`, `/proc` and minimal `/dev`. Use a dedicated disposable display server **inside** that sandbox, not the desktop X socket. Build the final wrapper only after approval: start `/usr/bin/Xvfb` with `-nolisten tcp` on a private display inside the namespace, then the pinned read-only Ruffle snapshot against the separately approved private SWF. Do not expose the host X socket. Mount the existing runtime/library directories read-only, with only `/work` writable; no full host home or Flashpoint tree mount. The synthetic Ruffle wrapper described below has exercised this isolation; original-game execution remains unapproved. If unprivileged namespaces fail, stop rather than changing sysctls, permissions or security policy.
4. Before loading any SWF, verify namespace isolation using a harmless process: distinct network namespace, no non-loopback interface/routes, only enumerated read-only inputs and disposable outputs, isolated HOME/profile paths. This check itself requires approval to create the temporary namespace. No firewall changes, host service binding, persistent network rules or system settings are proposed.
5. If the client requires URL-origin/deck loading, use an in-sandbox loopback-only fixture server with a disposable hosts mapping and synthetic scenario data. Do not mount historical saves or run the archived CGI/PHP authentication backend. The catalogue says only single-player is preserved; the historical server is unavailable. Direct-file loading versus the archived HTTP origin must be logged as a possible confound, not assumed equivalent.

## Trace method and limits

First run an unmodified hashed client with scripted input timestamps and frame capture to establish visible behavior. Do not rely on video alone for within-frame ordering. If the identified player is a debug build, verify its trace-output support with a tiny synthetic AVM1 file before the game. Otherwise request permission to produce a **private instrumented copy**: add append-only event records to a preallocated in-memory buffer and export that buffer only after the scenario settles. Avoid per-event network/file calls or new frame listeners that could perturb scheduling. A missing safe buffer export/debug transport is a blocker, not permission to patch arbitrary behavior.

Instrumentation should record sequence number, root/child frame, event entry/exit, requested frame transition, object path, occupancy/identity, relevant stats, global Flood flag, player HP and requested terminal label. Instrument the original call sites listed below, preserve each unmodified instruction and record an offset-remapping manifest, instrumentation diff and new hash. Label all results from modified bytes. Compare uninstrumented visible outcomes with minimal and expanded instrumentation; inconsistent outcomes leave the question unresolved. No bulk recovered source or SWF enters git.

An Adobe projector under Wine is original Flash bytecode execution but still a compatibility-host observation, not proof of historical Windows timing. The existing Ruffle emulator, if separately approved for comparison, is only comparative evidence. The native Adobe Linux player removes Wine as a compatibility layer but still does not establish historical Windows scheduling. Match exact scenarios, seeds/fixture state and input timing across runtimes; disagreeing traces must be reported by runtime/version. Never resolve a discrepancy by simply choosing emulator behavior. Repeated consistent original-player traces plus the existing bytecode dependencies provide the strongest available client evidence; historical server behavior remains out of scope.

## Discriminating scenarios

Run each seat and reverse observer/slot placement where applicable. Record initial state explicitly; if deterministic state injection is necessary, perform it before resuming playback and label the altered setup. Do not infer frame order from local opcode order.

| Scenario | Trace points / state | Competing outcomes and regression enabled |
| --- | --- | --- |
| Funded Flood, vulnerable slots 5/6/8 | Placement A(6209685):3228–3291 / A(6178626):3417–3480; creature death predicates A(6268825):9541–9632 / A(6351383):9391–9482; root frames159/164 and192/197 | Control confirms completed-placement boundary. Then place immediately before turn request to distinguish completed callback from queued placement. |
| Flood with zero upkeep, then source destruction, then two sources with only one removed | Upkeep A(6213786):2843–3028 / A(6182941):6153–6338; monitor A(6472071):2051–2360; flag at every creature predicate | Does creature death occur before upkeep removal? Does a monitor tick clear Flood before the next creature? Remaining-source case distinguishes flag clearing from per-source state. Do not extrapolate to all same-tick actions. |
| Phoenix with Aflatoxin, Scavenger, Boneyard and Soul Catch | Reset A(6259671):889–951; effect A(6149751):346–750; helper A(96403):16214–18485; replacement init entry/exit, ctrl/def/iexist and old/new stats | Reserved slot is already known unavailable to Boneyard. Determine whether observers see initialized replacement fields and whether spawned observers enter the same traversal. Repeat ordinary death, a second queued death and an occupied effect clip. |
| Both players become lethal in one monitor pass; reverse source seat | Monitor A(6470006):1902–2023; every HP helper terminal request; root frames242/243/245/247; pending child actions and clip removal | First request wins, last request wins, or queued action/teardown changes the result. Include a queued heal and a lethal death-trigger case; capture final terminal label and any post-terminal stat changes. Keep native first-winner policy until supported. |

The bounded result should contain input-state manifests, runtime/version/hash, original/instrumented hashes, ordered traces, visible outcomes, repeated-run agreement and remaining confounds. It should propose regression expectations for each resolved scenario rather than implement new rules during observation.

## Earlier Adobe synthetic preflight result

**Containment and synthetic execution passed; reliable action/frame log capture did not. Elements was not opened.** The approved test ran on Cyberdeck using the existing native Adobe Linux 32.0.0.465, Bubblewrap **0.13.1**, Xvfb package **21.1.25-2** and GNU coreutils timeout **9.12**. The runtime SHA-256 was checked before each probe and after all probes, unchanged from the inventory above. No Wine, Ruffle, Flashpoint wrapper or runtime installation was used.

Before launching Flash, each sandbox asserted a distinct network namespace, only the loopback interface, no IPv4 routing entries, absent normal home/host session paths and live X socket, and read-only `/usr` and `/input` mounts. Bubblewrap used `--unshare-all --die-with-parent --new-session`, a private `/proc`, minimal `/dev`, private `/tmp`, empty `/etc`, a cleared environment, disposable HOME/XDG paths and only the selected run's `/work` as persistent writable storage. No normal saves, credentials, host display socket or original SWF were mounted. Xvfb ran on the private display `:91` with `-nolisten tcp`; its process was trapped and reaped. The outer invocation was bounded at 25 seconds, with a three-second forced-kill grace; Flash was bounded at eight seconds with a two-second grace. Confinement logs record the effective mounts and namespace identities.

The synthetic uncompressed SWF8 contained three frames: frame one issued `trace(SYNTHETIC_F1_A)` then `trace(SYNTHETIC_F1_B)`; frame two issued `trace(SYNTHETIC_F2_C)` and Stop; frame three held an unreachable marker. Two independent disposable profiles set `ErrorReportingEnable=1`, `TraceOutputFileEnable=1` and `MaxWarnings=0` in HOME/mm.cfg, with an existing disposable Flash Logs directory. Both player processes remained open until the expected timeout (exit124), but neither stdout/stderr nor any generated Flash log contained the markers. No `flashlog.txt` was created. A separate synthetic control added `fscommand:quit` in frame two and exited0 before timeout. This supports actual SWF action execution, not merely successful GUI launch; it does not prove ordering of the unobserved trace calls.

The expected capture mechanism was Flash `trace()` output to disposable `flashlog.txt`, with stdout/stderr captured separately. That mechanism was not demonstrated in this binary/configuration. Embedded logging strings and the existence of a debug-named alternate player are insufficient to claim otherwise. These tests do not establish that every possible logging configuration is unsupported, nor that an instrumented event-buffer export would fail.

Warnings were preserved, not suppressed: the minimal filesystem lacked default fontconfig configuration; the NVIDIA VDPAU backend was absent; Xvfb emitted a private socket-directory warning and nonfatal XKB warnings. The quit control also emitted GLib-GObject shutdown criticals despite exit0. The private X socket appeared and the quit control executed, but this is not clean visual/audio validation. No host libraries, settings, security policy or installation permissions were changed to remove warnings.

### Retained evidence and preservation

On Cyberdeck, `/tmp/iconic-synthetic-preflight-8e4xfm7e` retains two initial runs and `/tmp/iconic-synthetic-quit-control-719536e_` retains the control. Each contains the generated synthetic SWF and scripts, read-only runtime copy, SHA-256 manifest, confinement logs, tool versions, process outcomes and disposable profile files. These are task-generated directories; they were retained rather than deleting data. They may be cleared by normal temporary-directory maintenance. The Xena task evidence under `analysis/synthetic-preflight/` retains the generators, captured outputs and `final-remote-evidence.json` (including manifests, mount reports and log contents), independent of those temporary paths.

All three runs generated `settings.sol` only beneath their disposable HOME. No user save contents were inspected. A final scoped process check found **no remaining test Flash, Xvfb or Bubblewrap processes**. The installed runtime retained SHA-256 `7f4776d49555dca48c0b73efc2473be9e4f6ae6a36e0c3cb83b83b3d2b0e4ec2`. No original Elements bytes were supplied to the sandbox. No remote persistent access or security change occurred.

## Ruffle-only synthetic preflight result

**PASS for the tested synthetic trace transport and isolation; no Elements execution and no Adobe parity claim.** The installed standalone binary at `/opt/Flashpoint/Data/Ruffle/standalone/latest/ruffle` now identifies itself as:

- `Ruffle 0.8.0-nightly.2026.10.23-nightly`
- Commit `029c6633bc0f6cece6be18b9c56f7dad20ad3c95`, build date 2026-10-23; Linux ELF x86-64.
- SHA-256 `c9bc4025200a683adf1974aee36dcbe68fc9398741cd0cbd6f8beb0529cf40d2`.

This differs from the earlier inventory fingerprint. No runtime download/update was performed by this task; the cause of the external change was not investigated. The current hash was pinned before the probe and verified unchanged afterward. Version/help were obtained inside offline containment. The initial CLI check without HOME/XDG paths panicked because Ruffle could not locate its data directory; adding disposable HOME/XDG paths resolved that startup requirement without exposing host data or weakening isolation.

CLI help verifies memory storage, socket denial, URL-opening denial, filesystem-access denial, script-duration limits and graphics selection. It advertises no dedicated frame/instruction-trace flag. The tested `RUST_LOG=info,avm_trace=info` configuration successfully exposes ActionScript `trace()` events through the `avm_trace` logger in captured process output. This is an observed capture mechanism, not an assumed debugging interface.

The synthetic SWF is identical to the first Adobe trace probe, SHA-256 `39b899b2677a7f80ce25f22fb9aea607e0aa33e3fdc634b3577f5f9d26c63f6a`. Both fresh-profile runs captured exactly:

```text
SYNTHETIC_F1_A
SYNTHETIC_F1_B
SYNTHETIC_F2_C
```

Each marker appeared once, in that order; `SYNTHETIC_UNREACHED_F3` was absent after frame-two Stop. The independent log parser asserted the entire sequence on both runs. Wall-clock log timestamps differed and are not treated as deterministic frame clocks. This demonstrates the tested sequential and cross-frame marker order on this emulator only; it does not establish nested clip, replacement, monitor or terminal scheduling.

The invocation **inside the already verified sandbox and private Xvfb display** was:

```sh
RUST_LOG=info,avm_trace=info timeout --signal=TERM --kill-after=2s 8s \
  /input/ruffle --graphics gl --gamemode off --storage memory \
  --tcp-connections deny --open-url-mode deny --filesystem-access-mode deny \
  --volume 0 --max-execution-duration 2 /input/probe.swf
```

The wrapper retains `--unshare-all`, a cleared environment, only read-only `/usr` and `/input`, disposable `/work`, private `/tmp`/`proc`/minimal devices, no host home/session/socket mounts, and the prelaunch namespace/mount/interface assertions used above. A 25-second outer timeout bounds the wrapper; the stopped GUI player reached its expected eight-second timeout (exit124) on both runs. Xvfb was terminated and reaped. Rendering used OpenGL on llvmpipe (CPU), without exposing a host GPU or desktop display. Tools remained Bubblewrap 0.13.1, Xvfb package 21.1.25-2 and timeout 9.12.

### Limits and preserved errors

Ruffle reported a local OpenH264 mismatch (expected 2.7.0, installed 2.6.0), attempted its automatic codec download, and failed to send the request inside the disconnected network namespace. **No download succeeded and no codec was installed.** Do not grant network access or repair dependencies to silence this error. Synthetic AVM1 markers still executed; codec/video behavior is unvalidated.

Audio-device initialization failed despite volume zero; font, missing session bus, XSETTINGS, virtual display dimensions and XKB warnings were retained. None was suppressed or fixed by weakening confinement. These outcomes do not validate visual, audio, video or interactive original-game behavior. Log timestamps and added trace calls may affect timing; subsequent instrumented-client findings must identify that perturbation risk.

The user waived preservation requirements for Flashpoint/Elements saves, but requested no deletion. No existing saves were read or deleted, and disposable isolation remained in use for repeatability. Normal IconicElements/FestQuest profiles and unrelated home data were not mounted or accessed.

### Evidence and cleanup

Cyberdeck evidence remains at `/tmp/iconic-ruffle-preflight-j07d97r2`: synthetic inputs/generator, pinned runtime copy, hash manifest, two confinement logs, captured player/Xvfb logs, tool versions and disposable Ruffle configuration/cache. Xena task evidence under `analysis/ruffle-preflight/` contains `cli.txt`, `run_remote.py`, `remote-output.txt` and `evidence.json`; the latter retains full logs, exact sequence assertions, manifests and confinement reports. Temporary remote evidence may be cleared by normal temporary-directory maintenance.

A final scoped process check found **no remaining test Ruffle, Xvfb or Bubblewrap processes**. The installed binary hash remained unchanged. No Adobe, Wine, Elements SWF, installer or live display session was launched in this continuation. Only this document changed in the repository; gameplay, existing tests, patches and lockfile were preserved.

## Approval needed before original-client traces

The smallest next proposal is a separately approved, bounded **Ruffle-only Elements observation** in the same offline containment, using this pinned binary and the primary original SWF hash. Begin with an unmodified client loading check, then narrowly instrument private copies at the already mapped Flooding and death/terminal sites to emit structured trace markers. Include any deterministic fixture injection or private loopback-only data server explicitly in that approval. Never mount real profiles or allow external networking to make startup work; stop and report missing required inputs instead.

Ruffle capture now supports that emulator experiment; it does not resolve the original Adobe scheduling questions by itself. Label every conclusion as static-original evidence, observed Ruffle behavior, or unresolved Adobe behavior. Do not change gameplay rules solely to match emulator timing, and do not claim exhaustive parity from a few scenarios. No original-client execution is authorized or performed by this synthetic result.

## Executed original-client pass: limited to startup

The approved Ruffle-only pass is recorded in [RUFFLE_STARTUP_OBSERVATION](RUFFLE_STARTUP_OBSERVATION.md). All four runs preserved offline confinement; original SWF and runtime hashes were unchanged, and no test processes remained. The unchanged client could not fetch deck variables. A private copy supplying only the recovered archived deck-data variables reached login with the same eight-event sequence twice. No credentials or real profile data were used.

No validated offline duel was established, so the requested combat scenarios remain unexecuted. The immediate next work is to derive and review the minimal profile/login response and ordinary duel-init fixture, then verify its state invariants before interpreting combat traces. This supersedes the earlier assumption that a synthetic logging preflight alone was enough to begin those scenarios. Do not bypass the setup dependency with a direct battle-frame jump, open external networking, or change gameplay from these startup observations.
