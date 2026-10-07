# ADR 0026: IconicElements presentation and LAN sessions

Status: accepted

Date: 2026-10-04

## Context

The IconicElements rules prototype needs the host game's menu and card presentation, a local challenge ladder, and real LAN play. The text-only proof scene did not satisfy those presentation or navigation requirements. Standard TCG peers must not accidentally enter an alternate engine after connecting to a mod host.

## Decision

Retain ADR 0025's separate converter, engine, runtime definitions and mod-local overrides. Supersede its restriction that IconicElements has no networking: reuse the TCG browser, lobby, profile bar and ENet session lifecycle, with an explicit alternate-engine controller/bridge that owns IconicElements actions and recipient snapshots.

Add optional mod identity (stable ID, display name and engine version) to discovery and the session handshake. Ordinary sessions omit it. Mod identity mismatches are rejected rather than being treated as a build-version consent case. The browser/lobby display a MOD label independently of build/OS/architecture. Match start must select the matching engine before any gameplay.

The host owns legal actions, its converted catalogue and all random state. Players receive only their own hand and public board information; spectators receive no hand identities. Neither deck order nor random seed is distributed through the mod's client-facing match configuration. Network data contains serializable values, never resource objects. Card art resolves locally by source ID.

Use the existing profile bar and shared card-detail/hover components with display adapters, not core resource mutation. IconicElements provides a menu, illustrated card editor, seven local difficulty choices and an art-driven battlefield. Difficulty settings belong to the mod's catalogue/engine. Top 50 is a local elite challenge, not an online ranking or fetched deck list.

## Consequences

Regular TCG behavior remains the default for older metadata without a mod identity. Alternate sessions cannot share a standard engine bridge. Profile UI can be reused without granting TCG collection rewards or writing standard match history. Saved matches, internet matchmaking and upstream client compatibility remain outside this contract.

## Related implementation and knowledge

- [ADR 0025](0025-iconic-elements-mod-engine.md), superseded only in its networking/presentation scope
- [IconicElements](../../../mods/iconic_elements/README.md)
- [TCG networking](../../games/icons-tcg/networking.md)
