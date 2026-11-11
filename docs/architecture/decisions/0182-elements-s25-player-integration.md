# ADR 0182: S25 player admission and presentation ownership

Status: Accepted for the integration boundary. Date: 2026-11-11.

## Decision

Register S25 as a data-only tuning child of Iconic Elements. It is not another
launcher minigame and cannot register executable code through a manifest. A
reviewed parent-owned season registry resolves the sealed native catalogue. New
admission requires the enabled child, Original quest >=7 and complete verified
player integration for the installed platform. Keep partial integration gated.
Recovery resolves its frozen run independently of those new-admission toggles.

Only the level-button region rotates between Original and S25. Header, profile,
currency, deck/shop, PVP, library, challenges, Oracle and exit retain fixed host
positions; their actions and data route explicitly through the selected season.
Do not let an S25 control silently spend or edit Original state. Unsupported
season features show their actual availability at the relevant control.

Reuse the shared catalogue shell, browsers, native Elements card presentation,
menu actions, profile controls, input navigation and battle presenter. Season
adapters own their data and exact typed choices. Source faction, cost affinity,
attack element, life, stance, action budget, armor, equipment and elemental pips
are distinct presentation fields. Presentation never recomputes native legality.
S25 numeric/rule editing remains sealed rather than silently uploading overrides;
its full compiled rules are inspectable. Original's editor contract is unchanged.

S25 deck codes and drafts carry explicit season/content identity. Invalid,
stale-profile or incompatible saved drafts preserve their bytes. Saving an
incomplete draft never changes the active playable deck or grants ownership.
LAN peers must agree on S25 content/protocol and cannot upload rules or cross
season ownership. Exact choices remain host-validated seat/revision-bound
commands; remote presentation is never a recovery authority.

This contract does not itself certify completed UI, LAN, export or Android
acceptance. Record production-context landscape/4:3, touch/controller and Effects
Off checks separately from physical device and network testing before activation.
