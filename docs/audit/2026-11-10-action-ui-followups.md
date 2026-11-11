# Shared action UI follow-up batch — 2026-11-10

## Scope and baseline

The tested foundation is preserved in local commit
`cac36638642215dac75e5457dea3c604a6d7804f` (57 verified files; parent
`68d1b78537ce5256297202531838a04a154e434c`). It was not pushed. The UI work uses
an isolated copy of all 8,523 tracked source files at that commit; integration
checks the baseline hashes before replacing only reviewed files.

Mara reported the code35 Android build looks good so far. This is a user-reported
smoke result, not exhaustive lifecycle, touch/controller, latency or platform
acceptance. The agent has no connected ADB device. Existing APKs and personal
profiles/releases were preserved.

## Delivered behavior

- `MenuActionButton` and its scene retain native Button focus/activation, shared
  context/theme/text owners, centered text, red close/back/exit, orange mod
  actions, optional passive owned end widgets and explicit configuration.
  Symmetric reserved margins keep unequal end widgets from shifting the text.
  Foreign widget ownership is rejected; late descendants remain passive.
- AudioMgr's single existing global hook owns default/custom click sound,
  including runtime opt-out and re-enable/reparent. Four Elements campaign
  actions use its private/public adapter rather than adding another sound hook.
- Bounded adopters: workspace toolbar, Mods create/edit/delete, Elements campaign
  actions/Oracle, audio transport and Radio Close. Existing authored buttons and
  branded glyph components retain their owners. Elements editor workspace passes
  its own text context.
- Native UI pad fallbacks fill missing pad actions without changing key bindings
  or an action that already has any pad mapping. Raw Accept exposed that the
  pinned runtime's built-in map here had keyboard-only UI events. See ADR 0166.
- Battle Radio keeps playback centered on the full footer, aligned to the palette
  baseline; visualizer/palette remain two right-hand single-line rows. Track
  metadata uses one line with its full tooltip. Footer height follows measured
  controls rather than a hardcoded allocation. Mixer/playback/dismissal owners
  remain unchanged.
- Campaign poster `WIN` means the win reward at 100/100 player HP, explained in
  How to Play and the challenge tooltip. Results separate frozen win reward,
  actual entry refund, latched reel bonuses and total credit. Both the Rewards
  summary and the reel caption follow the same second-reel latch.

## Reward finding and unchanged settlement

Level 3's 100/100-HP win reward is 40. An actual paid entry refund of 10 makes 50;
matching the first two faces twice adds another 10, making 60. A separate possible
path is overhealed 150 HP: win50 plus refund10 also makes60. The report alone does
not establish which path occurred in Mara's match.

The result components are captured from the initial settlement, not recomputed
from later engine mutations. The focused fixture uses a real terminal level-3
engine, two real manual reel spins and the existing receipt/currency transaction;
it checks the displayed60 against committed currency and rejects a second payout
for the same match. Existing reward fixtures cover failed writes, retries,
duplicates, profile guards and reel timing. No reward table, RNG draw, receipt key,
transaction identity, save schema or payout arithmetic changes in this batch.

## Measured layout comparison

A retained identical probe opens Radio through the real production SoundButton
on the committed baseline and candidate. Both use the pinned Godot4.7.2, isolated
fresh profiles, the same track and actual aspect-matched canvases: 1920×1080 at
16:9, 1843×1080 at1024×600 and1440×1080 at4:3. Values below are logical canvas
pixels, not physical touch-target measurements or performance timings.

| Scope | Baseline | Candidate |
| --- | --- | --- |
| Footer, ordinary text |112|100|
| Footer, simulated handheld text |112|100–110|
| Track metadata lines |2|1|
| Playback bottom versus palette bottom |−60|0|
| Visualizer height, ordinary text |138|178–186|
| Visualizer height, simulated handheld |138|135–172|

The handheld floor deliberately spends some reclaimed room on readable mixer,
metadata and selector text; the small-screen visualizer is therefore not uniformly
larger. This is a geometry/readability change, not a claim of frame-time gain.

## Evidence and limits

Evidence root on Xena:
`/home/mara/Documents/Codex/2026-11-09/task/ui-followups/`.

- `foundation-commit.json`: exact foundation commit and contents.
- `regressions/results.json`: 11 passing affected selectors; the flow selector's
  initial sandbox run failed on LAN sockets, then `flow-network/results.json`
  passes217checks with that prerequisite available. No infrastructure repair.
- `aspect-check/results.json`:370 production-context assertions and18 earlier
  component assertions. The final component check adds raw finger/pad events,
  mapping preservation/idempotence and long/passive widget behavior.
- `pad-final/results.json`:24 component assertions, cross-game settings/VFX and
  pause lifecycle pass. Raw pad Accept uses the native focus path.
- `settled-final/results.json`: final373context assertions,156reward assertions and24component assertions all pass.
- `renders-delivered/`:35 whole-screen PNGs for campaign, Mods, Radio, editor and
  Rewards; normal and24-pixel-floor handheld simulation at1280×720,1920×1080,
  1024×600 and1024×768. The first render attempt used a fixed-width logical
  canvas despite a4:3 window and was not accepted; the retained final fixture
  asserts actual aspect and records canvas geometry.
- `radio_comparison.gd/.tscn`, `radio-baseline.json`, `radio-candidate.json`:
  reproducible like-for-like geometry probe. Baseline source hashes are retained.
- Broad script parse (`final-parse.log`:1,277scripts, zero failures), documentation and final integration evidence are retained
  alongside the scoped test reports. Source hashes distinguish later test/input
  refinements from the unchanged rendered chrome.

No physical Android or hardware-controller check was performed for this UI batch;
synthetic input, software-rendered desktop review and isolated persistence checks
have narrower scope. No export certification is implied.

Last pushed `4def3d48` CI was rechecked: Elements integrity succeeded; shared
contracts failed pinned-engine installation with HTTP504 before behavior checks,
then artifact upload found no evidence directories. Local unpushed commits have
no corresponding remote CI run. The existing bootstrap failure was not repaired.

The Testing Editor is the next separate authorized phase. Full S25 conversion,
False-God unlock and campaign season carousel follow it; neither is delivered by
this UI batch.
