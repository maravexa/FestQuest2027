# ADR 0075: Display-only card model migration

Status: accepted

Date: 2026-10-09

## Context

ADR 0071 introduced `CardPresentationModel` for detached catalogues and left match, hand, reward
and editor callers on the synthetic `TCGCardInstance` bridge during incremental migration. Those
surfaces now have enough adapter-owned rendering seams to avoid inventing gameplay state.

## Decision

Iconic Elements hand tiles, detail panels, floating previews, rewards and editors bind an
already-redacted `CardPresentationModel` directly. Rebinding or parking a widget clears prior
gameplay and presentation references; hidden models clear all visible identity, rules and art.

`CardAdapter.make_definition` remains a compatibility bridge for shared catalogues and effect
pickers whose public contract requires `CardDefinition`. `make_instance` remains only for shared
legacy APIs that truly require `TCGCardInstance`. Neither bridge registers alternate-rules cards
with `CardDatabase`, enters TCG gameplay, or changes the native wire codec.

## Consequences

- Display-only Elements paths no longer manufacture mutable match instances.
- Hidden-visible rebinding is an explicit mounted-UI verification contract.
- Stable definition identity and the existing snapshot/wire formats remain unchanged.
- Remaining bridge calls are reviewed by required input type, not assumed to be display models.

## Related implementation and knowledge

- Extends [ADR 0071](0071-public-card-presentation.md).
- Code: `mods/iconic_elements/scripts/card_adapter.gd`, `hand_card.gd`, `detail_panel.gd`,
  `preview_controller.gd`, reward and editor consumers
- Documentation: `docs/games/icons-tcg/decks-editors-and-history.md`
