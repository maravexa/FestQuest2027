# Shared mini-game menus and campaign rewards — 2026-11-17

The menu/editor change is committed as `2c2d1993` on `main`. The dependent reward
change extracts the unchanged standard Doubloon policy, adds durable TD spoils and
shares the authored Elements cadence. Empire, Arena and Brawl have truthful Campaign
and LAN Multiplayer placeholders; TD has no Multiplayer. No campaigns or networking
were introduced. Elements retains its own Electrum account, loot and settlement.

Existing title-editor access moved into the contextual Mods catalogue. Fighter Editor
was added to the shared registry, TD retains its actual tower Particle preview, and
editor guards/roster context and return focus are preserved. ProfileBar owns exit.

## Reward and save evidence

- The core policy preserves tier spin counts, win chances, conditional rarity/art/
  jackpot bands and championship guarantees. Five hundred seeded plans match a
  detached pre-extraction resolver exactly, including opponent/season fallbacks.
- Existing TCG settlement identities and frozen plans remain compatible. Exact
  source aliases retain the current balance identity. New shared policy/resolver/
  timing sources participate in the implementation fingerprint; unknown sources
  and older unrelated balance identities remain rejected.
- TCG and Elements checkpoints created by the previous reward implementation were
  restored on the new implementation. Their next randomized actions match the
  uninterrupted baseline (`legacy-continuation/`, `legacy-continued/`).
- TD freezes new qualified finite-win plans with progression in `icons_td.json`.
  A single profile journal coordinates inventory, skins, art, currency and cursor.
  No separate clear-currency payment or Quickplay entitlement was added.
- The sixteen-process TD fixture interrupts each transaction participant and tests
  restart, unpresented and mid-animation plans, foreign profiles, malformed/future
  versions, exact partial collection and actual profile archive export/import.
  Historical claimed flags remain consumed. Unclaimed flags without the missing
  opponent context remain preserved and are not converted into fresh spins.
- `hard-crash-final/` and `main-hard-crash/` use a real SIGKILL during Spin All.
  A new process enters the production Campaign route and collects each prize once.
- Shared authored timing is 21 Hz: manual locks 25/38/64, completion 79; Spin All
  locks 19/26/46, completion 57 plus a final three-frame pause. Actual machine
  locks/completion were measured. There is no extra legacy one-second result hold.

## UI and game-flow evidence

Whole production title menus were captured at 1024x600, 1024x768, 1280x720 and
1920x1080. Tests check clipping against actual scroll bounds, exact mode order,
context filtering, Editors gating/green styling and return focus. Visual review
caught and corrected primary-action clipping and an unreadable Dev Tools label.
The adverse fixture includes 24 long-name contextual packs, a long player name,
enlarged body text, synthetic native controller Accept, Back and hidden-control focus.
The fixed Editors/Dev Tools row remains reachable while the pack list scrolls.

Production TD Campaign/Quickplay launches, result Spin All, failed-save Retry,
editor navigation and tower Particle preview pass. Arena's ready-match setup,
weapon pickup/AI/match completion smoke, Brawl slice/runtime and Empire session
checks pass in the frozen integrated snapshot. Active Arena wall work is retained.

## Verification scope and known failures

Pinned engine: Godot 4.7.2. All test profiles use new disposable XDG roots. No hosted
CI, releases, APKs, new networking, publications or player-profile mutations were run.

The shared regression run passes fourteen selectors covering button/overlay input,
threaded teardown, TCG Campaign recovery, currency/shop/profile transactions, mini-game
progress/restart/version checks, Arena, Brawl and Empire. Championship, interrupted
TCG reward batch and exact compatibility selectors pass separately. Integrated
Python syntax, documentation links and Testing Editor catalogue checks pass.

The integrated main TD run passes all five individual selectors, including the
1,421-script parse check, but is invalid as a stable-tree run because active save
work changed eight unrelated files. A frozen snapshot retains those save edits and
reruns the final owned implementation without source drift. The final frozen run passes all five selectors with zero source drift: sixteen
restart processes, production reward/battle flows, progression restart and all
1,421 scripts. Its owned implementation hashes match the integrated main tree.
The final evidence summary records both results explicitly rather than counting
the invalid run as a pass.

Existing failures reproduced before the reward implementation: TD `roster` dereferences a
null `_deck_count_label`, then emits a setup-time add_child/leak diagnostic; TD
`campaign` dereferences its missing TCG poster-row fixture. The broad
`menu_standards` run reports an unrelated AI-history portrait expectation. The new
focused menu, editor and TD battle/reward checks cover the changed contracts.
These older failures were not weakened or counted as passes.

An initial sandbox rendering attempt could not connect to X11/Wayland; host-display
runs then captured the real screens successfully. Simulated controller/input and
rendered desktop evidence do not establish physical Android, touch, controller,
LAN, audio, thermal or stripped-export acceptance. No such acceptance is claimed.

Evidence is retained under `/home/mara/Documents/Codex/2026-11-16/task-16/`;
`REPORT.json` contains final commits, source hashes, results and remaining limits.
