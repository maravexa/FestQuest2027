# ADR 0071: Public card presentation and catalogue controls

Status: accepted

Date: 2026-10-09

## Context

Alternate rulesets had to write private browser and deck-picker fields. Iconic Elements also
converted native, already-redacted card dictionaries into gameplay resources and instances simply
to render catalogue cards. The existing `CardViewCodec` remains the TCG snapshot compatibility
boundary; a local UI contract must not replace it or weaken hidden-card redaction.

## Decision

`CardPresentationModel` carries presentation-only identity, artwork/focus, costs, stat rows, ability
sections, badges, accessibility text, privacy and capabilities. Core can adapt a real TCG instance;
alternate rulesets adapt their already-redacted native view.

`CardBrowserController` accepts an optional presentation provider. Catalogue identity, filtering,
selection and actions continue to use stable `CardDefinition` IDs, while capable tiles bind the
model without constructing a match instance. Existing tiles retain the instance bridge. Elements
pilots this in its Bazaar detail panel and scaled catalogue tile.

Browser and saved-deck widgets expose narrow methods for sort/group state, filter construction,
popup lifecycle, entry metadata, catalogue configuration, search focus and refresh. Consumers do
not inspect the corresponding private controls or storage.

## Consequences

- Migrated Elements catalogue rendering does not invent runtime card state.
- Native cost/trigger formatting and privacy remain owned by the Elements adapter.
- Match, hand, reward and editor callers of `make_instance` remain an explicit compatibility
  inventory during incremental migration.
- The model is not serialized and does not replace `CardViewCodec` or native wire views.

## Related implementation and knowledge

- Code/configuration: `icons_tcg/scripts/presentation/card_presentation_model.gd`,
  `icons_tcg/ui/card_browser_controller.gd`, `icons_tcg/ui/deck_picker_button.gd`,
  `mods/iconic_elements/scripts/card_adapter.gd`, `mods/iconic_elements/scripts/detail_panel.gd`
- Documentation: `docs/games/icons-tcg/decks-editors-and-history.md`,
  `docs/games/icons-tcg/presentation-and-input.md`
- Extends: ADR 0034 and ADR 0045
