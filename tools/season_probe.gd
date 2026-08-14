## Headless probe for the season gate. Reports what BuildProfile says this run ships and what
## CardDatabase / StatsMgr actually produced, so `--seasons=` can be verified without an export.
##
## Autoload names are not global identifiers while a --script tool compiles, and autoload _ready()
## runs after _initialize(), so everything happens from _process on a later frame.
extends SceneTree

var _frames: int = 0


func _process(delta: float) -> bool:
	_frames += 1
	if _frames < 3:
		return false

	var bp = load("res://shared/util/build_profile.gd")
	var card_db: Node = root.get_node_or_null("CardDatabase")
	var stats: Node = root.get_node_or_null("StatsMgr")

	print("=== BuildProfile ===")
	print("  shipped_seasons  = ", bp.shipped_seasons())
	print("  ships s25/s26/s27 = %s / %s / %s" % [
		bp.ships_season_slug("s25"), bp.ships_season_slug("s26"), bp.ships_season_slug("s27")])

	print("=== CardDatabase ===")
	var all: Array = card_db.get_all_cards()
	var per_season: Dictionary = {}
	for card in all:
		per_season[card.season] = int(per_season.get(card.season, 0)) + 1
	print("  total cards = ", all.size())
	for key in [0, 1, 2, 3]:
		if per_season.has(key):
			print("    season %d -> %d cards" % [key, per_season[key]])

	print("=== StatsMgr ===")
	print("  is_season_unlocked S25/S26/S27 = %s / %s / %s" % [
		stats.is_season_unlocked(0), stats.is_season_unlocked(1), stats.is_season_unlocked(2)])
	print("  get_unlocked_seasons = ", stats.get_unlocked_seasons())
	print("  filter_unlocked_seasons([0,1,2]) = ", stats.filter_unlocked_seasons([0, 1, 2]))

	print("=== ConceptArtLibrary ===")
	var cal = load("res://icons_tcg/scripts/concept_art_library.gd")
	print("  shipped_season_folders = ", cal.shipped_season_folders())

	print("=== DeckBuilder deck dirs ===")
	var dbc = load("res://icons_tcg/scripts/deck_builder_controller.gd")
	print("  shipped_deck_dirs = %d of %d" % [dbc.shipped_deck_dirs().size(), dbc.DECK_DIRS.size()])

	quit()
	return true
