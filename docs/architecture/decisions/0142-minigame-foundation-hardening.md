# ADR 0142: Mini-game foundation hardening

Status: accepted

Date: 2026-11-03

## Context

IconsTCG and IconicElements already share presentation, editor, catalogue and
ruleset-host services. Elements retains a separate pinned Original rules engine.
The next migration must extend these seams without replacing game mechanics.

## Decision

Imported card and artwork ownership is explicit. Existing flattened public IDs
remain compatible, but cannot establish ownership: packs `foo` and `foo_bar`
can produce the same `mod_foo_bar_baz` identity. CardDatabase registration now
requires the source mod ID. The loader rejects duplicate rows and collisions
before committing a card file; unload removes only recorded owners. Duplicate
manifest identities retain the first discovered pack. Full rescans unregister
previous content before rebuilding discovery.

Authored hit audio resolves through AudioMgr. Only a registered CC0 hit defers
to visual arrival. Unknown IDs retain element fallback; `__none__` suppresses
playback. The live presenter and arrival overlay use the same policy.

Local gameplay pause must stop authoritative local progression and compose
with tutorial gates. Network authority remains live during local menu use.
Android Back must route to the active card-game pause owner instead of allowing
implicit process exit. This is interruption protection while the process lives,
not durable recovery.

## Persistence boundary and follow-up

Spectator replay snapshots are not authoritative saves. Neither the TCG replay
recorder nor Elements receive_view can restore a live match. A future durable
session contract must bind profile, game, rules/content versions, checkpoint and
journal watermark; preserve the last valid save on failure; and prove fresh-
process recovery. Elements must journal resolved native actions, including AI
choices, rather than rerunning AI search. Global profile saves must not be used
to rewind collection or currency state.

The core acceptance gate remains open until resumable engine state, compatible
mod templates and restart/error-path checks are implemented. IconsTD and
EmpireIcon implementation remain blocked behind that gate. See the
[active refactor plan](../../plans/mini-game-foundation-refactor.md).

## Verification

Focused isolated checks cover loader collision/unload ownership and live versus
arrival audio. Lifecycle checks cover local pause and Back dispatch. Physical
Android interruption/relaunch acceptance and power-loss durability remain
separate requirements. Preserve existing save keys, wire fields, enum values,
RNG order and game-event order.
