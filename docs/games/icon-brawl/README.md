# Icon Brawl

## Scope

Icon Brawl is the Season-25 2.5D platform-fighter mini-game in `icon_brawl/`, registered through `addons/icon_brawl/`. It translates Icon cards through `IconUnitProfile` and resolves attacks through frame-data combat.

## Match contract

- A fighter uses startup → active → recovery frames for weak, strong, and special attacks.
- Damage increases smooth, percent-based knockback; KOs occur only beyond stage blast bounds.
- The combat resolver owns hit arbitration, hit-stop, clash/priority, counter-hits, shielding, grabs, and dodge interaction.
- Fighters support DI, ledges, teching, stale-move handling, combos, charged smashes, special meter, input buffering, and reactive AI.

## Local boundaries

- `icon_brawl/scripts/sim/`: fighter, resolver, stage, AI, damage model
- `icon_brawl/scripts/input/`, `render/`, `ui/`: local presentation/input
- `icon_brawl/data/`, `scenes/`, `types/`: stages, frame data, and runtime scenes

## Related knowledge

- Shared card-to-unit contract: `shared/combat/icon_unit_profile.gd`
- Character animation: [../../systems/character/animation.md](../../systems/character/animation.md)
- Historical combined source: [../../archive/games/ICON_BRAWL_ARENA.md](../../archive/games/ICON_BRAWL_ARENA.md)

## Runtime and devices

Movement is analog; dodge, grab and shield consume rebindable namespaced actions. Controller combat
buttons are consumed before menu back handling. The shared touch adapter supports simultaneous
movement, jump/attack and held shield/charge. Local pause and focus loss clear buffered actions;
terminal results freeze fighters before showing the shared result screen. Help is accessible from
the menu and pause descriptor.

The optional 3D renderer consumes per-game shadow, object shadow, AA and atmospheric fog settings.
Compatibility FXAA requests use 2x MSAA. Scoped decorative particle quality preserves simple impact
and shield feedback at Off. The launch receipt retains the initiating profile; AI-disabled matches,
custom stages and custom move sessions remain practice. Save failures expose Retry Save and explicit
Leave Without Saving. Main-menu navigation never settles the same result again.

Trusted providers can use `IBMoveLibrary.register_card_move(card_id, move, mod_id)` to supply a
validated `IBAttackDef` for one fighter slot. Registration stores a detached copy, rejects nonfinite
or unbounded workload fields, and is consumed when the fighter is constructed. `unregister_mod`
removes owned overrides; live fighters retain their starting definitions. Core default moves stay
unchanged for other cards.

`tools/verify_arena_brawl_runtime.tscn` exercises scoring, simultaneous touch ownership, reset behavior,
move validation and once-only navigation. Rendered Android/controller/thermal acceptance is still
required separately.


## One-on-one baseline (phases 0–1)

Play selects the player's fighter and opponent from the owned fighter roster, plus stage,
AI difficulty and a rule preset. Empty rosters disable Fight. Standard is 3 stocks / 180 seconds;
Quick is 1 stock / 60 seconds and counts as practice. Training has unlimited time/stocks,
an initially idle dummy, reset/refill, 0/50/100% foe damage controls and optional active-hitbox/timing
visuals in Pause. Training is always practice. Saved results offer Rematch with a new run receipt.

The player Jump action is independent of Aim Up (default Up Arrow / left-stick up).
Existing keyboard/controller bindings remain per-game and rebindable. Horizontal analog movement
uses the shared 0.2 axis deadzone. Controller disconnect and focus loss pause and clear held/buffered
intent. Short attacks and jump presses during hit-stop are retained until the fighter can act.
Local two-player device assignment remains outside this single-player-versus-AI slice.

The fighter/resolver retain their existing seconds-based timers on the 60 Hz physics loop;
render rate does not advance combat. Fighters mark pending blast KOs and stop participating in
combat. The match controller adjudicates all KOs after fighters and the resolver have advanced.
A same-tick final double KO grants no victory, independent of fighter iteration order. Timeout
compares stocks first, then lower accumulated damage; exact ties grant no victory. The existing
boolean progression schema records these no-victory outcomes as losses. No sudden death is implied.
A respawn resets state, separates spawn positions and grants 1.5 seconds of invulnerability;
starting an attack, charge or grab ends that protection.

Scene-owned audio consumes attack starts, committed hits/blocks/clashes/shield breaks/grabs,
KOs and terminal results using the shared AudioMgr registry and global mixer. Existing special
cast IDs are honored; leaving a match stops its voices and restores menu music.

The landscape touch trial uses eight explicit buttons including independent Jump, plus a Move/Aim
region. Movement no longer triggers Jump; full charge/shield holds remain available. HUD panels
move above touch regions. Layout/ownership checks and desktop simulations are evidence of routing,
not physical mobile acceptance. Adjustable layouts, gestures and controller-level touch parity are
not claimed. Fighter archetypes/editor, new move families, local versus and online play are deferred.

### Verification

With pinned Godot and prepared imports, run:

```sh
python3 tools/run_tcg_contract_checks.py --godot <godot-4.7.2> --checks brawl_slice arena_brawl_runtime minigame_rebinding gameplay_device_actions particle_runtime_quality
python3 tools/run_tcg_contract_checks.py --godot <godot-4.7.2> --checks brawl_rendered --visible
```

The focused slice uses synthetic cards and actual fighters/resolver; the rendered fixture launches
production setup/match/results with owned source Icons and a disposable profile. Its screenshots
are written to `/tmp/ib-verification/rendered`. Rendering is required for `brawl_rendered`.
Physical USB/Bluetooth controllers, Android multitouch/Back/app switching, audio listening and
15–20-minute mobile thermal/frame-time measurements remain acceptance tasks. Target sustained
60 fps on an agreed supported device; no mobile performance measurement is supplied by headless tests.


## Fighter selection and launch balance

Both seats use Brawl-local adapters of the shared Quickplay `deck_picker_grid.gd`.
Each Icon is a detached one-card display entry; no display deck is saved or registered.
The full eight-Icon roster fits in four columns / two rows without scrolling. Player selection
uses a blue border and opponent selection uses orange. Seats remain independent, permit mirror
matches and preserve selected IDs on refresh when those IDs remain eligible. The shared grid
continues to own artwork loading/cancellation, captions and keyboard/controller button behavior.

Brawl compresses card attack into a 4.8–7.5 base strength before move, charge, stale and counter
modifiers. Default uncharged weak/strong/special hits therefore deal about 3–4.5 / 10–15 / 9–13.5%.
All fighters share the 123% danger-color reference; card HP adds a bounded 0.92–1.08 weight factor.
HUD colors are bands only: crossing a band does not multiply launch abruptly.

Launch speed is `(6 + 30 * (post_hit_percent / 123)^1.7) * clamp(sqrt(strength / 12), .55, 1.8)
/ weight`, followed by the existing move/counter knockback scale. This is a danger curve rather
than a KO trigger. Stage position, direction, move strength, charge, weight, DI and recovery all
remain relevant. Even a low-percent fighter can fall after being knocked offstage if it does not
recover; no low-percent invulnerability or scripted KO threshold is added.

`verify_brawl_balance.gd`, called by `brawl_slice`, runs 411 assertions and nine repeatable launch
scenarios through actual fighter physics on Skybridge. Reference attack-5/HP-10 strong hits at
19% and 123% start at center; the former stays onstage while the latter crosses the blast line.
A weak hit at 123% survives. Edge, vertical, DI, heavier and charged-counter scenarios preserve
position/move differences. These fixtures are reproducible tuning evidence, not a statistical
claim about every matchup or a substitute for human playtesting.
