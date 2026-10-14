# Original Elements native engine

This optional GDExtension runs the pinned upstream openEtG Rust `Game` with `CardSet::Original`. The 478 default authored Original rows, activated and passive skills, targeting, combat, text, AI, and procedural AI4 deck generation come from that engine. [Source provenance and local patches](../third_party/openetg/README.md) are checked before each build.

Build from the repository root with Rust and Cargo installed:

```sh
python3 mods/iconic_elements/native/build_native.py --test
```

The locked dependency graph uses `godot = 0.5.5` with default features disabled, the Godot 4.4 API and `lazy-function-tables`. Lazy binding is required for the TCG and Mini 2D no-3D templates: unused Node3D/XR methods are absent from those engines and must not be resolved during extension initialization. The adapter uses `RefCounted` and does not call those methods. This binding option changes neither the rules nor the request/presentation protocol. The build writes a platform library, `bin/build-info.json`, and `bin/iconic_elements.gdextension`. Build metadata records each generated platform artifact's embedded rules revision and SHA-256 independently; the exporter verifies the selected library rather than trusting whichever platform was compiled most recently. Godot loads the descriptor explicitly through the mod backend. `.gdignore` keeps the native folder out of ordinary asset scanning, so other games do not load or depend on this extension. Generated native binaries are local build artifacts. Supported desktop exports inject the descriptor and copy the matching library through `addons/iconic_elements_export`; the clean release stager requires both Linux and Windows builds. After rebuilding an already loaded extension, restart Godot to use the new library.

`--debug` selects a debug build. `--target <rust-target-triple>` supports Linux, Windows, macOS, and Android when the corresponding Rust target and linker are installed. Android builds locate LLVM through `ANDROID_NDK_HOME`, `ANDROID_NDK_ROOT`, or an SDK side-by-side NDK (including the standard `~/Android/Sdk` location) and target API 24. Noninteractive shells missing rustup on PATH can use the installed `~/.cargo/bin` toolchain. These target mappings do not establish platform runtime support; only platforms actually built and exercised should be reported as tested. Browser/Web exports are unavailable for this native adapter.

The registered `IconicElementsNative` class extends `RefCounted`. Its `request(json: String) -> String` method accepts a JSON object and returns `{ok: true, ...}` or `{ok: false, error: String}`. A rejected operation preserves the last valid state. There is no simulation fallback.

Commands:

- `catalog` returns the 478 exact identities, card data, all trigger skill names, and upstream card text. Optional `overrides` apply the same bounded edited fields used by `start`.
- `generate_deck` takes `e1`, `e2`, and `seed`; returns original AI4 `codes`, `mark`, and `raw_codes` including the encoded mark.
- `start` takes two numeric code arrays in `decks`, two `marks`, an optional 32-bit `seed`, and optional `overrides`. It initializes two players with the original 100 HP, seven-card opening hands, and original resource/turn behavior.
- `configure` takes `side`, `hp`, `draw_power`, `deck_power`, and `mark_power` before the first move. It reconstructs the exact initial game with those original initialization parameters and the same seed.
- `action` takes `side` and `type`. `cast` uses `source_uid` and `target_uid`; `end_turn` uses `discard_uid` when the hand is full; `concede` preserves the original pending resignation behavior on the inactive player's turn. The adapter validates owner, turn, live source, affordability, targeting, and required discard before calling upstream.
- `ai` executes one original AI move for the active side. Godot controls presentation pacing and cancellation between moves.
- `state` returns the current complete runtime snapshot and upstream hash. The caller must remove hidden information before transmitting it to another player.
- `disconnect` applies upstream player death immediately as an administrative match-ending exception. It is distinct from normal original resignation.
- `sandbox` is the Dev-Tools-only mutation boundary used by the in-match `/sandbox`
  UI. Its bounded operations edit quanta/player rules, spawn or remove zone cards,
  and change live instance stats or copy/clear abilities. These mutations bypass
  player-action legality but remain authoritative input to later rules and AI.
- `metadata` returns the pinned revision and effect enum names.

Snapshots include original instance UIDs, hand and deck instances, current attack/HP/DR, statuses, flags, trigger text, legal target UIDs, phase, turn, winner, revision, turn number, last move, and decoded effects. `kind` is the authored card kind; `runtime_kind` tracks the original zone/transformation kind. `last_move.from_hand` supports card-play presentation. Effects preserve their original four-value representation in `fx_raw`; decoded resource effects use `{type: "quanta", uid, amount, element}`. Snapshot reads do not consume RNG or mutate the game.

`compact: true` opts into lightweight deck entries containing only `uid` and
`code`; live hand/board state is unchanged. The complete API remains the default.
Godot uses compact snapshots. Native `observations` report actual damage,
creature death, and exact-UID direct removals with cause/source context; targeted creature activations also carry
source/target UIDs, activation element and damage totals. The Godot adapter applies
visibility before logs or presentation events enter LAN snapshots. See
[ADR 0043](../../../docs/architecture/decisions/0043-iconic-elements-native-observations.md).

Run `cargo run --release --locked --manifest-path mods/iconic_elements/native/Cargo.toml --example benchmark_snapshots`
from the repository root to compare complete and compact snapshot sizes and local
encoding time on the same seeded AI4 state.

`tests/original.rs` covers original-only rule examples, startup and initial AI moves for all 65 valid imported decks, and deterministic AI matches. `--test` also runs the complete bundled upstream unit suite. The longer replay check runs each valid imported deck against a starter for two seeds, comparing every move and state hash with effects enabled and disabled until a terminal result (1,600-move bound):

```sh
python3 mods/iconic_elements/tests/run_integrity.py --native-only --output /tmp/iconic-elements-integrity
```

The integrity runner derives the compile-time rules revision from the native builder and passes it to every Cargo stage. Direct Cargo examples require `ICONIC_ELEMENTS_RULES_REVISION` to match the current application/mod version.

`python3 mods/iconic_elements/native/run_godot_smoke.py` creates a minimal project and disposable XDG profile, then runs `tests/native_smoke.gd` against a copy of the built library. It exercises actual Godot registration, catalog loading, startup, play, resource effects, turns, and terminal concession, and preserves the log in its printed temporary evidence directory. Use `--godot /path/to/godot` when needed.

Card overrides are arrays of `{code, ...fields}` records. Allowed fields are `element` (0–12),
`attack`/`hp` (−99–99), `cost`/`cast_cost` (0–75), and `cost_element`/`cast_element` (0–12).
All values must be integers; unknown fields, duplicate codes and unavailable identities are rejected.
Shield block is authored as `hp`, matching the original engine. Names, kinds, skills, flags and
upgrade identity are fixed. Per-match owned card copies are shared by AI clones and installed before
initial deck creation. New cards and transformations use those values; defaults remain static and
no global catalogue is mutated or leaked. Hashes include nonempty overrides in code order.

## Wiki fidelity setup

Opening seats are selected by one seeded native RNG draw before deck initialization. Seat IDs,
marks, ownership and difficulty remain fixed. Reconfiguring difficulty before the first move
reproduces the toss and shuffle. The first player begins with seven cards; the second player's
normal draw occurs at their first turn. `start.starting_side` (0/1) is an optional fixture override;
normal campaign and LAN omit it. An AI opening requires the presentation caller to start its turn.

`configure.low_hand_draw: true` restricts a player's configured draw power to one whenever their
hand starts the draw step above two cards. Halfbloods configure 150 HP, triple mark, draw power two,
low-hand draws and **deck power one** (64 cards). False Gods retain unconditional double draws and
doubled decks. Catalogue generation chooses both Halfblood elements independently, including all
12 mono-element combinations. Training now has 50 HP; level 1 has 100 HP. Both use random base-card
opponents including rares. The wiki does not establish their precise generator distribution: the
local generator uses 16 Quantum Pillars plus 24 random nonresource cards in a 40-card deck, with a
random mark. This distribution is an explicit reconstruction limit.

Each native player snapshot exposes `flooding_safe_slots` (23 without Flooding; normally 8 initially,
then 6), and field units expose `flooded` and `flooding_danger`. The latter excludes Water, Chroma,
immaterial and burrowed creatures. These describe the current native slot boundary, not a new
historical interpretation or a guarantee that later removal of Flooding will leave the boundary fixed.

Hecate's wiki correction is a catalogue runtime overlay: 9 Obsidian Towers, 1 Eclipse and 3 Nightmares
in the 33-card half-deck, doubled at setup. Imported files remain pinned; `source_encoded` and
`fidelity_source` retain provenance. Akebono remains unavailable because code 3042 is unresolved.

Independent fixtures cover Patience's three bonuses, mutation readiness, the Flooding boundary and
immunities, Halfblood hand-size thresholds, seeded opening seats and preserved difficulty identity.

Native `metadata.rules_revision` must match `Constants.BUILD_VERSION`.
`metadata.presentation_version` must also be 10; it identifies grouped attack
observations, resolved dodge outcomes, post-shield damage and reactive Freeze/Delay state,
signed quanta presentation, effective intermediate HP, combat stats and charge counts, explicit removals, exact death replacements and the selected native ability name for each observed effect. LAN advertises this presentation
protocol in its ruleset identity and requires both seated presenters to finish
before accepting another action or advancing the turn clock.

Each observation carries a revision-scoped `presentation_id`. Attack observations
also identify `hit`, `block`, or `dodge`, keep a present shield as the visual target unless
Momentum bypasses it, carry the attacker's post-reaction Freeze/Delay values, and capture the
target's charge count at that impact. Health observations retain source UID
and native post-effect HP. Raw group boundaries never enter the public event
stream. History pruning occurs between actions so a large volley stays complete.

The native
builder injects that version at compile time and rejects a mismatched mod manifest;
the export plugin rejects stale native build metadata, an unrecorded target, or
bytes that do not match the target's recorded checksum before packaging. Missing or
older metadata disables the backend with a rebuild/restart message, including
previously loaded stale extensions. Build metadata records this revision separately
from immutable upstream provenance.
