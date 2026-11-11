# Testing Editor — 2026-11-10

## Delivered scope

The source-only developer editor lists 189 selectors: every current shared/TCG
and TD runner selector, plus the retained `verify_ui*.tscn` scenes and developer
editor-menu check. Groups and search select a test or filtered playlist. Actual
fixture windows play sequentially in child Godot processes, with live fixture
output, strict results, cancellation and retained evidence. Some logic tests do
not show UI. Six retained rendering fixtures explicitly require a visible window.
Listing a fixture is not a claim that it passes current code.

Open the source project on Xena with pinned Godot 4.7.2; enable **DEV TOOLS** in
Mods, open **>_**, move to **EDITORS**, then choose **TESTING EDITOR**. **PLAY
SELECTED** runs the selected row; **PLAY GROUP** runs the current filtered list.
**STOP** cancels only that playlist; **EVIDENCE** opens its retained files. Runs
live under `user://testing_editor/runs/`, outside the active profile.

The tool requires Linux, Python, a full source checkout and the pinned Godot editor
binary with prepared imports/native prerequisites. Exported/mobile products do
not advertise its launcher. Source desktop replay, Dummy audio and injected input
do not certify physical Android. Future in-app/device test playback needs explicit
fixture lifecycle adapters; existing fixtures cannot safely run inside a live
profile/tree because they intentionally write saves and quit their process.

## Contracts and safeguards

- Generate `shared/ui/testing_editor/catalog.json` from the three runner registries
  with `python3 tools/ui_test_catalog.py`. Stored runner hashes reject stale data
  when opening or starting playback. The catalogue check also covers every retained
  `verify_ui*.tscn` scene, so existing UI fixtures are not silently omitted.
- Existing runners keep headless defaults. Their opt-in visible mode uses
  compatibility rendering and Dummy audio. Preserve per-check disposable XDG
  profiles, shared profiles between restart stages, ordered stages, completion
  markers, strict post-marker errors, source-drift checks and full evidence.
- Playlist workers execute argument arrays without a shell. Reject unknown or
  duplicate IDs, wrong engine versions, output inside source and existing evidence.
  Capture paths belong to the run even if the host shell has older capture paths;
  ordinary CLI runs preserve explicitly supplied capture inputs.
- Immediate close is cancellable even before worker startup. Stop/signals terminate
  only the worker's owned process group; profiles and evidence are retained.
- Tests never run inside the host game process. Real child playback checks that
  the host profile identity and currency remain unchanged.

Rendered review exposed a reusable-button edge case: clipped native text suppresses
minimum-size notifications when responsive text changes within a fixed-height
button. The shared button now derives a bounded natural text width and refreshes
it on theme notifications. An enlarged Close label is checked at all four sizes.
The earlier UI batch's audio, ownership and context checks are rerun against this
refinement; it does not change reward or persistence behavior.

Retained UI-polish playback keeps its authored core/no-mods scope, uses the current
isolated-profile guard and capture location, and checks the adaptive `BoxContainer`
history row rather than a retired concrete `HBoxContainer` assumption. Its portrait
fixture selects an available authored image instead of assuming the first developer
deck has artwork. No history layout, card artwork or gameplay policy changed.

## Evidence and boundaries

Evidence root:
`/home/mara/Documents/Codex/2026-11-09/task/testing-editor/`.

- `worker-tests-final.log`: eight Python checks cover complete registry/UI-scene
  coverage, ordered cross-runner playback, restart isolation, host/capture-path
  preservation, strict failure after a success marker, unknown/existing/source
  output refusal, visible prerequisites, and immediate/active cancellation.
  These use a fake engine to isolate worker behavior.
- Actual Godot checks exercise the production developer registry and both Play
  paths, a real child button check, live results/evidence and immediate close.
  Rendered context review covers 1280×720, 1920×1080, 1024×600 and true 4:3 at
  1024×768 with enlarged/handheld text. `renders-accepted/` retains the four PNGs;
  `render-accepted.log` has 45 passing assertions and visible child playback.
- `prepared-final-checks/results.json`:45editor,24button and373production-context assertions pass after the cache prerequisite was restored. `polish-prepared/results.json` passes the adapted retained polish check; developer-menu andUI50 checks pass in `additional-checks/`.
- `final-parse.log`:1,279scripts checked, zero failures.
- Scoped final checks, parsing and integration manifests are retained beside the
  renderer/worker evidence. The imported-cache prerequisite and exact source
  manifests distinguish valid runs from preparation failures.

Active and earlier task import directories disappeared during validation. Affected
runs logged missing imported scenes/textures/audio and are rejected as acceptance
evidence, even when a completion marker appeared. Only the active candidate cache
was restored privately from the repository's prepared imports; no source, personal
profile, release or infrastructure repair was performed. `cache-restoration.json`
records that boundary. Earlier source/evidence archives remain preserved.

Not every one of the 189 catalogue entries was executed as part of this feature.
Retained tests keep their actual assertions and may expose older failures; the
editor reports them rather than claiming a blanket green suite. Remote CI at the
last pushed commit still has the unrelated pinned-Godot HTTP504 bootstrap failure.
No new push or release was made for this phase.

S25 conversion, False-God season unlock and the campaign season carousel follow
this editor as a separate authorized phase. No full season content is claimed here.
