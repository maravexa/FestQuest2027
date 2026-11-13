# 0193: Empire authoritative world foundation

Status: Accepted (2026-11-13).

[Downstream admission](0191-downstream-foundation-admission.md) authorizes Empire
foundation work after the accepted card-game closeout. Empire retains its rules,
profile document, public IDs and terminal receipts; the shared store does not
become an RTS engine.

`EIWorld` owns 60 Hz simulation steps, stable match-local entity IDs and a separate
seeded gameplay RNG. Each step advances faction research/cooldowns, AI and hero
respawns/fog, then buildings, units and projectiles in retained roster order.
Projectiles present at step start advance after units; newly fired shots start
flight on the following step. The first terminal event stops remaining phases.
An eight-step callback budget retains the whole unprocessed time remainder.
Decorative rendering and audio never consume this RNG or decide damage. The
existing homing projectile remains the sole ranged arrival/damage owner, with its
24-unit speed, three-second lifetime and 0.5-unit arrival threshold unchanged.

The authoritative terrain sampler uses the Balanced grid spacing throughout a
match. Terrain Density rebuilds a separate display mesh. This prevents graphics
settings from changing land/coast decisions or a restored world's next outcome.
Scatter planning receives a detached copy of terrain samples and its own map RNG;
workers do not access the live scene or simulation generator.

The versioned world codec records authoritative orders, entity references,
production/research, economy, garrisons/contributor attribution, research effects,
AI, projectiles, hero respawns, cooldowns and current/explored fog knowledge.
Validation precedes candidate construction; references are restored in two passes.
Only installed definitions are resolved. Exact installed map data, engine version,
authoritative source provenance and gameplay content bind compatibility. Art/model
substitutions remain presentation changes. Shared packaged provenance is augmented
at build time; retained card-game identity owners remain unchanged.

World floats use an explicit single-key `float64` object containing sixteen
lowercase hexadecimal characters for eight IEEE754 bytes. Bounds and plain-data
validation precede decoding; malformed/nonfinite values are rejected. RNG state
and seed use canonical decimal strings. This preserves exact coordinates, timers,
negative zero and tiny finite values through JSON. A normal six-faction map exposed
Godot 4.7.2 decimal reparse drift: `1.206889304477838e-14` became
`1.2068893044778381e-14`, invalidating a shared-store checksum on reread. The Empire
transport avoids that input; it does not change or claim to repair shared storage
or earlier TCG/Elements records.

The existing Play flow offers resume or explicit discard of a compatible session.
There is no additional main-menu button. Autosaves capture completed steps and
submit detached work; only confirmed worker completion advances the durable
revision. Initial admission, pause/focus suspension and terminal settlement drain
pending work before their synchronous barrier. A terminal checkpoint freezes the
outcome and initiating receipt before progression commits; retirement follows the
once-only profile receipt. Failure retains the checkpoint for retry. Foreign,
corrupt, changed-content and unsupported records remain preserved. No recovery
restores or rewinds a profile's collection/economy document.

The Empire save-manager receipt adoption method is a trusted internal game API,
like `begin_run`/`settle_run`. Its callers are `EIMatchController.setup` after
validated durable context/revision and candidate-world restoration, and
`ei_session_coordinator.gd::settle_terminal` after a confirmed durable terminal record.
There is no new external mod, plugin or wire entrypoint for receipt adoption.

This is local checkpoint continuation, not a command-journal/replay protocol or a
power-loss/fsync guarantee. Physical Android lifecycle, two-device networking,
thermal/rendering budgets, Windows and stripped-product runtime acceptance require
separate evidence. See [Empire verification](../../games/empire-icon/verification.md)
for executable checks, measured costs and their limits.
