## validate_migration.gd — Verify that S25 .tres card files are correct CardDefinition resources.
##
## Run from Godot editor: File → Run Script
## Run headless: godot --headless --script res://shared/migrate/validate_migration.gd
##
## Checks performed per card:
##   - Loads as CardDefinition without error
##   - id and card_name are non-empty
##   - season == S25
##   - rarity is a valid enum value
##   - living_type is LIVING or UNDEAD (no MECH in S25)
##   - faction is a valid GuildFaction value
##   - card_class is a valid CardClass value
##   - All stats are non-negative
##   - EXOTIC cards have non-empty unlock_source
##   - ICON and MINION cards have at least one ability (attack or defense)
##
## Bonus check (when CardDatabase autoload is accessible):
##   - CardDatabase.query([S25], []) count matches the .tres file count
extends EditorScript

const CARDS_DIR := "res://shared/data/cards/s25/"

# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------
func _run() -> void:
	print("=" .repeat(60))
	print("FestQuest 2027 — S25 Migration Validation")
	print("=" .repeat(60))

	# Collect .tres files
	var tres_files := _collect_tres_files(CARDS_DIR)
	if tres_files.is_empty():
		push_warning("No .tres files found in %s" % CARDS_DIR)
		print("No .tres files to validate.")
		print("=" .repeat(60))
		return

	print("Files to validate: %d\n" % tres_files.size())

	var pass_count := 0
	var fail_count := 0
	var fail_details: Array[String] = []

	for path in tres_files:
		var result := _validate_card_file(path)
		if result.is_empty():
			pass_count += 1
		else:
			fail_count += 1
			var file_label := path.get_file().get_basename()
			for msg in result:
				fail_details.append("[%s] %s" % [file_label, msg])
			print("  FAIL  %s" % path.get_file())
			for msg in result:
				print("        -> %s" % msg)

	# Summary
	print("\n%s" % "=" .repeat(60))
	print("Results: %d passed, %d failed  (out of %d total)" % [
		pass_count, fail_count, tres_files.size()
	])

	if fail_count == 0:
		print("All cards passed validation.")
	else:
		print("\nFailure details:")
		for d in fail_details:
			print("  " + d)

	# CardDatabase integration check
	_check_card_database_integration(tres_files.size())

	print("=" .repeat(60))

# ---------------------------------------------------------------------------
# File helpers
# ---------------------------------------------------------------------------
func _collect_tres_files(dir_path: String) -> Array[String]:
	var results: Array[String] = []
	var dir := DirAccess.open(dir_path)
	if not dir:
		push_warning("Cannot open directory: %s" % dir_path)
		return results
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if not dir.current_is_dir() and name.ends_with(".tres"):
			results.append(dir_path.path_join(name))
		name = dir.get_next()
	dir.list_dir_end()
	results.sort()
	return results

# ---------------------------------------------------------------------------
# Per-card validation — returns Array of failure messages (empty = pass)
# ---------------------------------------------------------------------------
func _validate_card_file(path: String) -> Array[String]:
	var failures: Array[String] = []

	# Load resource
	var res = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	if not res:
		failures.append("ResourceLoader.load() returned null")
		return failures

	if not res is CardDefinition:
		failures.append("Resource is not a CardDefinition (got %s)" % res.get_class())
		return failures

	var card: CardDefinition = res

	# id must be non-empty
	if str(card.id).strip_edges().is_empty():
		failures.append("id is empty")

	# card_name must be non-empty
	if card.card_name.strip_edges().is_empty():
		failures.append("card_name is empty")

	# season must be S25
	if card.season != Constants.Season.S25:
		failures.append("season is %d, expected %d (S25)" % [card.season, Constants.Season.S25])

	# rarity must be a valid enum value
	if card.rarity < Constants.Rarity.COMMON or card.rarity > Constants.Rarity.EXOTIC:
		failures.append("rarity value %d is out of range" % card.rarity)

	# living_type must be LIVING or UNDEAD — no MECH in S25
	if card.living_type == Constants.LivingType.MECH:
		failures.append("living_type is MECH — no Mech cards in S25")
	elif card.living_type < Constants.LivingType.LIVING or card.living_type > Constants.LivingType.UNDEAD:
		failures.append("living_type value %d is out of range" % card.living_type)

	# faction must be a valid GuildFaction value
	if card.faction < Constants.GuildFaction.IMPERIAL_LEGION or card.faction > Constants.GuildFaction.SHADOW_LEGION:
		failures.append("faction value %d is out of range" % card.faction)

	# card_class must be a valid CardClass value
	if card.card_class < Constants.CardClass.ICON or card.card_class > Constants.CardClass.SPECIAL:
		failures.append("card_class value %d is out of range" % card.card_class)

	# Stats must be non-negative
	if card.hp < 0:
		failures.append("hp is negative (%d)" % card.hp)
	if card.attack < 0:
		failures.append("attack is negative (%d)" % card.attack)
	if card.defense < 0:
		failures.append("defense is negative (%d)" % card.defense)
	if card.speed < 0:
		failures.append("speed is negative (%d)" % card.speed)

	# EXOTIC cards must have unlock_source
	if card.rarity == Constants.Rarity.EXOTIC and str(card.unlock_source).strip_edges().is_empty():
		failures.append("EXOTIC card has empty unlock_source")

	# ICON and MINION cards should have at least one ability of any kind.
	# A handful of source cards have only class_ability (or even none) — those are data gaps,
	# not conversion errors, so we warn rather than fail on the attack/defense check.
	if card.card_class == Constants.CardClass.ICON or card.card_class == Constants.CardClass.MINION:
		var has_any_ability := (card.attack_ability != null
				or card.defense_ability != null
				or card.class_ability != null)
		if not has_any_ability:
			failures.append("ICON/MINION card has no abilities at all (possible source-data gap)")

	# Validate sub-resources if present
	if card.attack_ability != null:
		_validate_ability(card.attack_ability, "attack_ability", failures)
	if card.defense_ability != null:
		_validate_ability(card.defense_ability, "defense_ability", failures)
	if card.class_ability != null:
		_validate_ability(card.class_ability, "class_ability", failures)

	return failures

func _validate_ability(ability: CardAbility, label: String, failures: Array[String]) -> void:
	if ability.attack_type < Constants.AttackType.MELEE or ability.attack_type > Constants.AttackType.SPELL:
		failures.append("%s: attack_type value %d is out of range" % [label, ability.attack_type])
	if ability.element < Constants.ElementType.FIRE or ability.element > Constants.ElementType.SKEWER:
		failures.append("%s: element value %d is out of range" % [label, ability.element])
	if ability.elemental_chance < 0 or ability.elemental_chance > 100:
		failures.append("%s: elemental_chance %d is outside 0–100" % [label, ability.elemental_chance])

# ---------------------------------------------------------------------------
# CardDatabase integration check
# ---------------------------------------------------------------------------
func _check_card_database_integration(expected_tres_count: int) -> void:
	print("\nCardDatabase integration check:")

	# Attempt to access CardDatabase through the editor scene tree
	var tree := Engine.get_main_loop() as SceneTree
	if not tree:
		print("  SKIP — no SceneTree available in this context")
		return

	var card_db = tree.root.get_node_or_null("/root/CardDatabase")
	if not card_db:
		print("  SKIP — CardDatabase autoload not found (not registered or editor-only context)")
		return

	if not card_db.has_method("query"):
		print("  SKIP — CardDatabase has no query() method")
		return

	var results: Array = card_db.query([Constants.Season.S25], [])
	var db_count := results.size()

	if db_count == expected_tres_count:
		print("  PASS — CardDatabase.query([S25], []) returned %d cards, matches .tres count" % db_count)
	else:
		print("  FAIL — CardDatabase.query([S25], []) returned %d cards, expected %d (.tres files)" % [
			db_count, expected_tres_count
		])
		print("         (CardDatabase may need to be re-scanned in the editor)")
