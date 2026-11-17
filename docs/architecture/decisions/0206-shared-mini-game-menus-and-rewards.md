# ADR 0206: Shared mini-game menus and campaign spoils

Status: Accepted

## Decision

First-party title menus use Campaign, Quickplay, Multiplayer and Mods in that order.
IconsTD omits Multiplayer. ProfileBar owns game exit; title-menu editor shortcuts
move to a green Editors action above the contextual Mods list, visible only with
Dev Tools enabled. Existing editor eligibility and unsaved-change guards remain.
This supersedes earlier title-menu editor placement requirements, including the
TD chooser placement described in the shared UI contract.

Empire, Arena and Brawl expose truthful Campaign and LAN Multiplayer placeholders.
Their existing Quickplay and practice eligibility remain unchanged. This decision
authorizes neither new campaigns nor networking. Arena controls remain accessible
from Quickplay and pause/help routes.

Core doubloon campaign spoils share one policy and deterministic resolver. Existing
TCG seed strings, frozen plans, receipt identities, championship guarantees and
opponent/season fallback behavior remain compatible. New TD wins freeze rewards
with qualified progression before presentation. The profile transaction journal
commits prizes and a reward cursor together. Recovery reuses frozen outcomes and
identities; historical claimed flags stay consumed, and historical unclaimed flags
without a frozen plan are preserved without inventing missing context. This
supersedes TD's former discard-on-close spoils behavior for new frozen rewards.
No Quickplay reward entitlement is added. Elements retains its own economy and
settlement, sharing only the authored reel timing profile: manual locks at
25/38/64 of 21 Hz frames and finishes at 79; Spin All locks at 19/26/46 and finishes
at 57, with a final three-frame pause.

## Consequences

Unsupported/corrupt plans block reward writes and remain intact. Profile switches
cannot redirect prizes. Save/archive validation must retain and validate frozen
plans. Tests use disposable profiles and distinguish rendered/synthetic acceptance
from physical hardware. Hosted CI remains disabled.
