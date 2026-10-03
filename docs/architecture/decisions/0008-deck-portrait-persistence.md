# Deck portrait persistence

Status: accepted

A deck may carry an optional `DeckDefinition.profile_card_id`. It is honored only
when it identifies an Icon still in that deck; otherwise the existing derived
portrait applies. Older decks and save files need no migration.

`DeckMgr` persists the field for Standard and XL decks in both profile storage and
save-slot serialization. Cosmetic changes use `set_deck_profile_card` and emit
`deck_profile_changed`; they do not commit pending card edits or award XL-save
progression. The Deck Editor preserves the player's portrait preference when
activating a fresh copy of a shipped deck. Portrait picking changes the saved
player copy, not the shipped resource.
