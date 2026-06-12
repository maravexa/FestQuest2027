## test_stance_toggle.gd — Phase 6 minimal reproduction test for stance toggle crash.
## Attach to a plain Node2D scene (or run via tcg_test_match.tscn with substitution).
## Tests whether switch_stance() itself is safe, isolated from all UI/display code.
## If this test CRASHES, the bug is in TCGCardInstance.switch_stance() itself.
## If this test PASSES, the crash is in the visual update chain (CardSlot, tweens, layout).
extends Node2D

func _ready() -> void:
	var all_cards: Array[CardDefinition] = CardDatabase.get_all_cards()
	if all_cards.is_empty():
		push_warning("test_stance_toggle: CardDatabase empty — cannot run test")
		return

	var card_def: CardDefinition = all_cards[0]
	var instance: TCGCardInstance = TCGCardInstance.create_from_definition(card_def, true)
	# Advance to AWAKE so can_attack() works
	instance.creature_state = Constants.CreatureState.AWAKE
	instance.combat_turns_remaining = 3

	push_warning("TEST: Created: ", instance.definition.card_name)
	push_warning("TEST: Initial stance: ", instance.stance)

	# Toggle stance 100 times — does it crash?
	for i: int in range(100):
		if instance.stance == Constants.Stance.ATTACK:
			instance.switch_stance(Constants.Stance.DEFENSE)
		else:
			instance.switch_stance(Constants.Stance.ATTACK)

	push_warning("TEST: Toggled 100 times, final stance: ", instance.stance)
	push_warning("TEST PASSED — stance toggle itself is safe (crash is in visual update chain)")
