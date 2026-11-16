# Icon Brawl selection and launch fixes — 2026-11-16

## Scope

Two approved fixes only: shared card-art seat selection and Brawl-local damage/knockback tuning.
The checkout already contained phases 0–1 and the overlay work. No shared UI, TCG, autoload,
runner or catalogue file was modified by this follow-up. Quickplay's existing art grid is reused
through `ib_fighter_picker.gd`; its Brawl override packs the bounded roster without scrolling.
All edits remain uncommitted. No hosted CI, export or deployment ran.

## Findings and change

Raw TCG attack previously multiplied move strength and then a discontinuous 1–10× danger zone,
whose threshold also varied with card HP. This could produce extreme early launches. Base damage
is now bounded locally, danger bands use a common 123% reference, and launch growth is continuous.
HP supplies modest weight. No shared card values, move archetypes or fighter editor were changed.
The exact formula and scope of the 123% target are documented in the game README.

Both seats now show the owned Icon roster as square card-art tiles. Player has blue selection
borders; opponent has orange. Mirror matches, ID restoration, empty rosters and independent seats
remain supported. Shared Quickplay code owns artwork visibility/cancellation and button behavior.
Full-roster rendering checks verify no scrolling at 960×540, 1280×720 and 1024×768.

## Evidence

Final local commands use pinned Godot 4.7.2, disposable XDG profiles and the existing runner:

```sh
python3 tools/run_tcg_contract_checks.py --godot /home/mara/.local/opt/godot-4.7.2/godot --checks brawl_slice arena_brawl_runtime --output /tmp/ib-fixes/final-combat --timeout 90
python3 tools/run_tcg_contract_checks.py --godot /home/mara/.local/opt/godot-4.7.2/godot --checks brawl_rendered --visible --output /tmp/ib-fixes/final-render --timeout 90
```

The combat fixture contains 44 existing slice assertions plus 411 balance assertions and nine
production-physics scenarios. Reference results before the latest documentation-only changes:

| Scenario | Initial percent | Post-hit percent | Launch speed | Outcome |
| --- | --- | --- | --- | --- |
| Center, strong | 19 | 31 | 9.12 | survives; peak x 3.55 |
| Center, strong | 123 | 135 | 42.27 | lateral blast KO |
| Center, weak | 123 | 126.6 | 21.19 | survives |
| Edge, strong | 123 | 135 | 42.27 | lateral blast KO |
| Center, strong, inward DI | 123 | 135 | 42.27 | peak x reduced to 22.67; later falls without recovery |
| Center, heavier HP-20, strong | 123 | 135 | 38.10 | slower launch; still KO |
| Center, fully charged counter strong | 19 | 64 | 38.21 | lateral blast KO from fully charged counter |

The final charged case exercises actual counter damage and knockback through `take_hit`. It
intentionally does not assert immunity to low-percent KOs. The fixture provides no active recovery;
a human can lose early by falling, and fully charged counter reads remain more dangerous than
ordinary hits. Move and position differences remain meaningful.

Screenshots are under `/tmp/ib-verification/rendered/`; setup images were reviewed with all eight
fighters on both seats. Rendered checks also cover artwork, selection colors, independent mirror
selection, real launch, practice settlement, rematch and disconnect pause.

Physical touchscreen/controller acceptance and broad human balance playtesting remain outstanding.
No claim of universal KOs at 123%, or guaranteed survival below it, is made.

Final result: `final-combat/results.json` and `final-render/results.json` both report pass with
zero strict errors. Balance reports 411 passing assertions alongside 44 passing slice assertions;
the existing arena/brawl runtime and rendered flow also pass. `git diff --check` is clean and
Testing Editor catalogue validation reports 231 selectors. No shared-file edits were needed.
