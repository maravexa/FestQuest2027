# Live deck portrait preferences

Status: accepted

Supersedes the saved-composition-only picker behavior in
[0008](0008-deck-portrait-persistence.md).

Portrait pickers use the editor's current card IDs, including pending Icon replacements.
`DeckMgr.set_deck_profile_card` may validate against those working IDs and persist the
portrait preference without saving unrelated composition changes. A preference only
renders on decks containing that Icon; otherwise the derived portrait remains the fallback.

Shipped-deck presentation consumers use `DeckMgr.resolve_profile_card_id` to apply the
player's saved preference without replacing the shipped composition. Quickplay refreshes
both seats on portrait changes and deck saves, including while the screen remains open.
