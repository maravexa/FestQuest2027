# Named mini-game decks

Status: accepted

Date: 2026-10-02

IconsTD uses the shared deck-building UI, saved-deck picker and Icon portrait controls for named four-Icon/four-Special loadouts. The shared roster workflow accepts an optional deck library; flat-roster consumers and TCG Standard/XL rules retain their existing behavior.

TD named compositions, active selection and portrait preferences belong to the initiating profile's `icons_td.json`, separately from TCG `DeckMgr`. Existing TD roster data migrates to a named deck without discarding displaced or unavailable card IDs. The legacy roster accessors remain views of the active TD deck.

A portrait change saves independently of pending composition edits, following ADR 0009. Its preference is displayed only when that Icon occurs in the displayed composition. Selecting a saved deck chooses the next TD match's loadout; card edits require Save. Profile changes reload the current owner's selection and drafts cannot write into another profile.

Named-deck writes use the existing atomic TD commit boundary. Failed saves or selection changes retain the previous active deck and file. Shared UI consumers use the supplied library and deck resources, never a same-named TCG deck as a substitute.
