extends Node

var failures: int = 0
var completed: bool = false

func check(label: String, passed: bool) -> void:
	print("%s %s" % ["PASS" if passed else "FAIL", label])
	if not passed:
		failures += 1

func body(side: bool, bloodlust: int = 0) -> TCGCardInstance:
	var definition := CardDefinition.new()
	definition.hp = 10
	definition.attack = 4
	definition.defense = 0
	if bloodlust > 0:
		definition.passive_ability = CardAbility.new()
		definition.passive_ability.keyword = &"BLOODLUST"
		definition.passive_ability.keyword_value = bloodlust
		definition.keywords = [&"BLOODLUST"]
	var card := TCGCardInstance.create_from_definition(definition, side)
	card.stance = Constants.Stance.ATTACK
	card.creature_state = Constants.CreatureState.AWAKE
	return card

func kill(mm: TCGMatchManager, attacker: TCGCardInstance) -> void:
	var victim := body(false)
	victim.current_hp = 1
	mm._resolve_attack(attacker, victim)
	check("Attack kills victim", not victim.is_alive())

func _ready() -> void:
	await get_tree().process_frame
	run_checks()
	check("Checks completed", completed)
	print("Bloodrage Amulet failures: %d" % failures)
	get_tree().quit(1 if failures else 0)

func run_checks() -> void:
	var definition: CardDefinition = CardDatabase.get_card(&"s26_ra_bloodrage_amulet")
	check("Exotic Redfang amulet gear", definition != null and definition.rarity == Constants.Rarity.EXOTIC and definition.faction == Constants.GuildFaction.REDFANG_ARMADA and definition.card_class == Constants.CardClass.GEAR and definition.subclass == "Amulet")
	var mm := TCGMatchManager.new()
	mm.board_state = TCGBoardState.new()
	for innate: int in [0, 1, 3]:
		var attacker := body(true, innate)
		var amulet := TCGCardInstance.create_from_definition(definition, true)
		check("Amulet equips", attacker.equip_gear(amulet))
		check("No immediate damage bonus", attacker.get_effective_attack() == 4)
		check("Additive authored Bloodlust", attacker.get_keyword_count(&"BLOODLUST") == innate + 1)
		kill(mm, attacker)
		check("First kill grants combined bonus", attacker.get_effective_attack() == 4 + innate + 1)
		kill(mm, attacker)
		check("Second kill accumulates combined bonus", attacker.get_effective_attack() == 4 + 2 * (innate + 1))
		check("Amulet removes", attacker.strip_gear(amulet))
		var before: int = attacker.get_effective_attack()
		kill(mm, attacker)
		check("Removed gear stops granting future kill bonuses", attacker.get_effective_attack() == before + innate)
	# An attack-slot source switches off in DEF stance, while the amulet stays active.
	var stanced := body(true, 1)
	stanced.definition.attack_ability = stanced.definition.passive_ability
	stanced.definition.passive_ability = null
	stanced.equip_gear(TCGCardInstance.create_from_definition(definition, true))
	stanced.stance = Constants.Stance.DEFENSE
	check("Inactive stance source does not stack", stanced.get_keyword_count(&"BLOODLUST") == 1)
	stanced.stance = Constants.Stance.ATTACK
	check("Active stance source stacks once", stanced.get_keyword_count(&"BLOODLUST") == 2)
	var bare := body(true)
	bare.definition.keywords = [&"BLOODLUST"]
	bare.equip_gear(TCGCardInstance.create_from_definition(definition, true))
	check("Bare keyword grant also stacks", bare.get_keyword_count(&"BLOODLUST") == 2)
	mm.free()
	completed = true
