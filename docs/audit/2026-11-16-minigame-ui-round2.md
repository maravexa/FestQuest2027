# Mini-game UI batch acceptance — 2026-11-16

This batch implements the requested Empire, Icons Mini and IconsTD presentation
changes. IconBrawl scope is only removing its title Help button; the separate
fighter/editor work and its commits are preserved. All earlier uncommitted owned
overlay work is retained. This batch remains uncommitted.

## Result and boundaries

- Empire's live command palette excludes the `example_ei` authoring entry and
  presents real faction-resolved buildings, names, costs and artwork. It has no
  ScrollContainer. Eight commands fit two rows; additional authored building
  choices use pages. Physical width and measured enlarged names select compact
  tabs. Empty/noninteractive wide HUD areas consume pointer events instead of
  forwarding them into the field. The example pack and user mod settings are not changed.
- Entity actions use tap-operated pages; garrison portraits remain complete rows.
  The non-pausing action panel draws above field touch controls, with its own
  rename surface above it. An opt-in `GameplayTouchControls.gui_exclusion` supplied
  by Empire prevents a new finger inside the panel from starting a field gesture;
  existing fingers retain their owner. Other callers keep their existing behavior.
- Empire's skirmish screen presents six playable factions, five existing maps,
  one to five distinct rivals, existing AI strategies and a real selection
  summary. Match admission, roster fallback and persistence remain controller-owned.
  Random AI remains the default. A pinned-engine probe confirmed that OptionButton
  ID `-1` becomes `0`; strategy values therefore use item metadata, with a seeded
  regression protecting the default.
- Empire and IconBrawl title Help actions are removed. Match Help remains available.
  Empire's main menu frame/scroll behavior and branded appearance are preserved.
- Icons Mini squares contain the game name, live existing progress and achievements
  on translucent black panels. Existing selection, wraparound, swipe, launch,
  Mods and Back routes remain. Six original generated covers live in
  `icons_mini/assets/game_tiles/`, with prompts/provenance in `generation.json`.
  Original PNGs are retained; runtime imports are capped at 512 pixels. Existing
  card/mod/character artwork is not replaced.
- Elements' trusted provider supplies a read-only launcher summary of its owned
  document. Rendering a cover does not initialize native/season catalogues or
  repair/write an account. Other games retain their descriptor-owned metadata.
- IconsTD has one developer-gated `EDITOR` title action. Its chooser opens the
  existing Map/Card and Particle editors. The tower preview factory uses the
  proper preview seam. Overlay reparenting no longer clears TD's Particle Editor
  reference as though the editor were destroyed. Existing unsaved-change guards
  retain their owners.

No fighter/combat code, game-owned save protocol, scoring, simulation cadence or
multiplayer clock was changed by this batch. The optional field-touch exclusion
is inactive for other games. Broader refactors and overlay phase 4 remain separate.

## Local evidence

Pinned engine: `4.7.2.stable.official.ed1daf0bf`.

- `mini_ui_round2`: **477 checks, zero failures**, including actual selection-to-
  config mapping, default/random AI, real costs/names, no-scroll palettes, complete
  metadata, all covers, both real TD editor launch routes, synthetic system Back,
  and dense entity-action reachability.
- Full UI-source-snapshot parse: **1,369 scripts, zero new failures**.
- `empire_rendered`: real Fastest8 admission, actual HQ action pages, touch-region
  exclusions, selection gestures and pause. This is desktop-simulated input.
- Focused `empire_runtime`, `menu_standards`, `mini_game_ui`, `mini_game_progress`,
  `minigame_pause_lifecycle`, `minigame_rebinding` and `owned_ui_overlays` pass.
- Menu/HUD captures cover 1920×1080, 1280×720, 1024×600 and 1024×768 with normal and
  enlarged text; every game cover has a selected 4:3 capture. Production Empire
  views are checked separately. No portrait acceptance is claimed.
- Existing disabled hosted-CI policy remains unchanged. All runs use disposable
  XDG profiles; normal user data and signing credentials are not copied or edited.

Durable working evidence is under
`/home/mara/Documents/Codex/2026-11-15/task/ui-round2-evidence/`; release proof is
under the sibling `round2-release/` directory. Logs preserve completion markers,
source manifests and captures. The incremental integration patch excludes the
shared generated test catalogue, which is regenerated from the combined checkout
so the parallel Brawl selectors are preserved.

## Android candidate and publication

The versioned private Mini2D package is `0.7.12-Alpha-S25r7`, code **43**. It covers
launcher/TD/shared UI changes; Empire/Brawl play remains outside the Mini2D product.
The final wide-screen Empire HUD pointer-boundary correction is source-only; it
does not change any reachable Mini2D game and does not warrant a second 2D release.
The standing release line reuses code42's unchanged Original native binaries and
all published retained S25 engines, plus the pre-existing checkout's retained
inputs. Current S25 rules/content/native hashes are unchanged. All **117 TCG and
Elements recovery source fingerprints** equal code42.

The real stripped Linux template passes **100 / 86 / 86** current, retained and
older-rule checks. **1,075 APK scripts** equal tested Linux bytecode, with **7,001
PCK checksums**, all nine retained Android S25 witnesses, private audio boundaries,
normal boot, package identity and 16KB ELF/ZIP alignment checked. Signing with the
established Cyberdeck key preserves **7,072 non-signature ZIP entries** and changes
no normal profiles or keystore bytes.

Actual code42 checkpoints created in disposable profiles pass all **eight** paired
prepare/recover/settle/receipt stages across TCG, Original Elements and S25.
These establish local compatibility, not physical Android Back/relaunch acceptance.

Published [versioned code43 APK](http://gystlab.vexa.heim/apk/IconsMini2D-0.7.12-Alpha-S25r7-PRIVATE-code43.apk):
341,094,907 bytes; SHA256
`ba97c113351c3c6e906e31be306d96e49a576185c60d27188f2967155fb5b7fb`.
Both full HTTP download URLs match the signed package. Every older build link
passes HTTP HEAD/range checks, and all 24 older remote APK hashes are unchanged.
Detailed proof is in `round2-release/PUBLICATION_REPORT.json`. The publisher retains all 24 older APKs,
checks their hashes, preserves the stylesheet/site link, and checks the approved
LAN vhost hash. No nginx changes or reloads are part of this release.

An automated approval review rejected a full nginx configuration retrieval because
it could expose sensitive settings. The approved safer check returns only the
specific LAN vhost's routing directives and hash; that hash matches the retained
code42 vhost byte-for-byte. Publication was initially denied for missing approval
evidence; the explicit October 28 standing user approval was then retrieved before
one authorized retry. Neither rejected command executed.

## Remaining acceptance

No Android device is attached. Physical touch, Android Back, background/relaunch,
controller hardware, sustained mobile performance/thermal behavior and listening
checks remain unverified. Existing oversized landmark-tree composition in Empire
is preserved, as documented in its verification contract. No claim of complete
cross-platform or exhaustive gameplay acceptance is made.
