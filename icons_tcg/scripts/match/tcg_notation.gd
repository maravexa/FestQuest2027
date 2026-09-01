## TCGNotation — THE board/square/card naming standard for Icons & Minions match logs.
##
## Every human-readable reference to a board position — combat-log lines, structured
## CombatEvents, replay playback, dev tooling — goes through these helpers, so the whole
## game describes a square with one name. The scheme reads like chess coordinates:
##
##   RANK (the digit) is the row line, fixed in ENGINE coordinates, counted from
##   Player 1's edge of the table:
##       1 = P1 back row      2 = P1 front row
##       3 = P2 front row     4 = P2 back row
##   P1 is the engine's `true` side (You in single-player, seat A / the host in LAN);
##   P2 is the `false` side (the opponent / seat B). Ranks never flip with the camera:
##   a LAN guest whose board renders mirrored still reads their own creatures on ranks
##   3-4, exactly as both players of a chess game share one set of square names.
##
##   FILE (the letter) is the slot index within the row, `a` = slot 0, counted from
##   Player 1's left. A standard front row spans a-i (9 slots), a back row a-d (4);
##   the derivation is open-ended so an XL board simply continues the alphabet.
##
##   So "e2" is P1's front-row slot 4 and "b4" is P2's back-row slot 1. The two player
##   faces (the identity squares) are named "P1" and "P2"; decks and graveyards are
##   prose ("P1's graveyard") — cards there have no square.
##
##   A CARD on a square is named `<display name> <square>` — "Trash Cat e2". The square
##   suffix is what disambiguates duplicate copies, the way a chess log tells two
##   knights apart by the square they stand on; card names never carry counters.
##
## The glyphs used by log lines (ARROW/HIT/KILL) are chosen from the faces shipped in
## assets/fonts/ (see shared/ui/text/ui_symbol_font.gd) plus Latin-1, so the web build
## renders them without system fonts. Check any new glyph with
## tools/probe_font_coverage.tscn before adding it here.
class_name TCGNotation
extends RefCounted

## Play / movement marker: "Trash Cat → e2". U+2192, shipped in fq_symbols_math.ttf.
const ARROW: String = "→"
## Attack marker between attacker and target: "Trash Cat e2 × Rotfang e3". U+00D7 (Latin-1).
const HIT: String = "×"
## Kill marker appended to a slain creature's reference. U+2715, shipped in fq_symbols_misc.ttf.
const KILL: String = "✕"
## Detail separator inside one line: "… × Rotfang e3 · 3 dmg". U+00B7 (Latin-1).
const SEP: String = "·"

## Single-letter phase codes for the syslog `[turn:phase]` prefix (DRAW/PLAY/COMBAT/END).
const PHASE_LETTERS: Array[String] = ["D", "P", "C", "E"]


## The rank digit (1-4) for a row line. `is_player_side` is the ENGINE side (true = P1).
static func rank_of(is_player_side: bool, row: Constants.BoardRow) -> int:
	if is_player_side:
		return 1 if row == Constants.BoardRow.BACK else 2
	return 3 if row == Constants.BoardRow.FRONT else 4


## The file letter for a slot index within its row: 0 = "a", 1 = "b", …
static func file_of(slot: int) -> String:
	if slot < 0:
		return "?"
	return String.chr("a".unicode_at(0) + slot)


## The square name for a board position, e.g. square_for(true, FRONT, 4) == "e2".
static func square_for(is_player_side: bool, row: Constants.BoardRow, slot: int) -> String:
	return "%s%d" % [file_of(slot), rank_of(is_player_side, row)]


## The face (identity square) name for a side: "P1" / "P2".
static func face_of(is_player_side: bool) -> String:
	return "P1" if is_player_side else "P2"


## The square a live board creature stands on, or "" when it is not on the board (hand,
## graveyard, deck). Position is looked up live, so call this BEFORE a death/move removes
## the card — the same before-mutation rule the momentum/special pre_death_pos captures follow.
static func square_of(board_state: TCGBoardState, card: TCGCardInstance) -> String:
	if board_state == null or card == null:
		return ""
	var pos: Dictionary = board_state.find_card_position(card)
	if pos.is_empty():
		return ""
	return square_for(card.controller_is_player, pos.get("row", Constants.BoardRow.FRONT), int(pos.get("slot", -1)))


## Plain-text reference to a card: `<name> <square>` when it stands on a square, else just
## the name (a card in hand / the graveyard has no square). This is the canonical way any
## log or tool names a card instance.
static func card_ref(board_state: TCGBoardState, card: TCGCardInstance) -> String:
	if card == null or card.definition == null:
		return "?"
	var sq: String = square_of(board_state, card)
	if sq.is_empty():
		return card.definition.card_name
	return "%s %s" % [card.definition.card_name, sq]


## The single-letter phase code for the syslog prefix ("D"/"P"/"C"/"E").
static func phase_letter(phase: int) -> String:
	if phase >= 0 and phase < PHASE_LETTERS.size():
		return PHASE_LETTERS[phase]
	return "-"
