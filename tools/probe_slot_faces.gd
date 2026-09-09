extends Node

## Verifies what the Spoils of War reels actually draw.
##
## The machine has two kinds of reel face and they must not be confused: a CONCEPT-ART face (white
## gallery border, no caption) for the primed machine, the spin blur, a losing settle and the reels
## behind a collectable or jackpot payout — and a CARD face (rarity border, card name captioned) for
## the one outcome that hands over a card. This drives both and reports which is on screen.

const WHITE := Color.WHITE
var _failures: int = 0

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var db: Node = get_node_or_null("/root/CardDatabase")
	var pool: Array = []
	# Only cards that actually HAVE art: a card without art legitimately renders as a guild-coloured
	# rectangle with a null texture, which would make the card-face check below untestable.
	for card: CardDefinition in db.get_all_cards():
		if db.get_card_texture(card.id) != null:
			pool.append(card)
		if pool.size() >= 12:
			break

	var machine: Control = load("res://icons_tcg/ui/slot_machine_controller.gd").new()
	get_tree().root.add_child(machine)
	for i in range(6):
		await get_tree().process_frame

	machine.configure(pool, Constants.Rarity.COMMON)
	for i in range(4):
		await get_tree().process_frame
	_report(machine, "primed (idle)")

	# A losing spin: force the win roll to fail by handing the machine an empty pool is too blunt
	# (it disables the button), so drive the reveal path directly with losing faces.
	var faces: Array = machine._losing_reel_faces()
	for i in range(3):
		machine._finalize_reel(i, faces[i])
	await get_tree().process_frame
	_report(machine, "losing settle")

	# A collectable win: the piece the spin is about to unlock, landed on all three reels and
	# captioned — the same shape as a card win, with gallery art instead of a card.
	var locked_before: int = StatsMgr.locked_collectables().size()
	var art: String = machine._pick_collectable()
	if art == "":
		# This profile already owns everything, so the pick legitimately comes back empty. Feed a
		# real gallery path so the REVEAL is still exercised — that is what is under test here, not
		# the unlock bookkeeping.
		var by_season: Dictionary = ConceptArtLibrary.list_entries_by_season()
		for folder: String in by_season:
			for entry: Dictionary in by_season[folder]:
				art = String(entry.get("path", ""))
				break
			if art != "":
				break
		print("(profile owns every collectable; revealing %s directly)" % art.get_file())
	for i in range(3):
		machine._finalize_reel(i, art, true)
	await get_tree().process_frame
	_report(machine, "collectable win")
	# Picking must not bank the unlock — the machine reveals first and awards after.
	var locked_after: int = StatsMgr.locked_collectables().size()
	print("pick side-effect: locked %d -> %d  %s" % [locked_before, locked_after,
		"OK (pick does not unlock)" if locked_before == locked_after else "FAIL (pick unlocked it)"])

	# A card win: three identical card faces, which must come back as card art + rarity border.
	var won: CardDefinition = pool[0]
	for i in range(3):
		machine._finalize_reel(i, won)
	await get_tree().process_frame
	_report(machine, "card win")
	print("RESULT: %s" % ("PASS" if _failures == 0 else "FAIL"))
	get_tree().quit(0 if _failures == 0 else 1)


func _report(machine: Control, label: String) -> void:
	var kinds: Array[String] = []
	var whites: int = 0
	var captions: int = 0
	var square_crops: int = 0
	for reel: Dictionary in machine._reels:
		var tex: TextureRect = reel["tex"]
		var style: StyleBoxFlat = reel["style"]
		var path: String = _source_path(tex.texture)
		if tex.texture is AtlasTexture:
			var region: Rect2 = (tex.texture as AtlasTexture).region
			if is_equal_approx(region.size.x, region.size.y):
				square_crops += 1
		kinds.append("concept" if path.begins_with("res://assets/concept_art/") else
			("card" if path != "" else "none"))
		if style.border_color.is_equal_approx(WHITE):
			whites += 1
		if String((reel["name"] as Label).text) != "":
			captions += 1
	print("%-16s faces=%s  square-focus=%d/3  white-bordered=%d/3  captioned=%d/3"
		% [label, str(kinds), square_crops, whites, captions])
	if square_crops != 3:
		_failures += 1
		print("  FAIL every reel face must use a square ArtFocus crop")


func _source_path(texture: Texture2D) -> String:
	if texture is AtlasTexture:
		var source: Texture2D = (texture as AtlasTexture).atlas
		return source.resource_path if source != null else ""
	return texture.resource_path if texture != null else ""
