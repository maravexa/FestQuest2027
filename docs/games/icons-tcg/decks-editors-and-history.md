# Icons TCG Decks, Editors, and History

## Scope

This domain covers deck construction, card/deck authoring tools, player profile surfaces, and recorded-match features under `icons_tcg/`.

## Contracts

- Deck legality, ownership, and persistence flow through the shared collection/deck services; do not create alternate acquisition or save paths.
- Deck Builder, DeckXL, Deck Editor, and Card Editor are separate UI tools over shared card and deck data.
- Match history and replay artifacts are structured records; preserve event compatibility when changing match behavior.
- Player profile screens, art gallery, skins, achievements, and jukebox are presentation consumers of shared data/services.

## Read when

Changing deck formats, editor persistence, card authoring, replay/event schemas, profile tabs, or gallery/skin behavior.

## Related knowledge

- [data spine](../../systems/data-spine.md)
- [AI and networking](ai.md), [networking.md](networking.md)
- [legacy detailed reference](../../ICONS_AND_MINIONS.md)
