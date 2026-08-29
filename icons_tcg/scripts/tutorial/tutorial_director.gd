## TutorialDirector — the per-match driver of a tutorial lesson's hint script.
##
## Created by CardBattleController (only when the match carries a tutorial_level) once the match
## manager exists. It watches the live match signals, and the first time each hint's trigger
## condition occurs it queues that hint's full-screen TutorialPopup. While a popup is up (or more
## are queued) it holds TCGMatchManager's action gate, so the AI freezes between actions instead
## of playing on behind the explainer; the player's own input is blocked by the popup's full-rect
## catcher (and the battle hotkeys by CardBattleController._is_popup_open). Dismissing the last
## queued popup releases the gate and the match resumes exactly where it paused.
##
## Every hint fires at most once per match (TutorialLevels re-supplies the script on a replay).
## The trigger vocabulary is documented on TutorialLevels — this class is its interpreter.
class_name TutorialDirector
extends Node

var _bc: CardBattleController = null
var _mm: TCGMatchManager = null

## The lesson's hint dictionaries, in authored order (which is also the tie-break when several
## trigger off one event — they queue in script order).
var _hints: Array = []

## Hint ids already fired this match: { id: true }.
var _fired: Dictionary = {}

## Hints waiting to be shown while another popup is up.
var _queue: Array[Dictionary] = []

## The popup currently on screen, or null.
var _popup: TutorialPopup = null

## AI attacks per creature this turn (TCGCardInstance → count), for the multi_attack trigger.
var _ai_attack_counts: Dictionary = {}

var _match_over: bool = false

func setup(bc: CardBattleController, level: Dictionary) -> void:
	_bc = bc
	_mm = bc.match_manager
	_hints = level.get("hints", [])

	# The gate holds while anything is showing OR still queued, so a burst of triggers freezes
	# the AI until the player has read the whole chain.
	_mm.action_gate = _gate_held

	_mm.match_started.connect(_on_match_started)
	_mm.match_ended.connect(_on_match_ended)
	_mm.turn_started.connect(_on_turn_started)
	_mm.creature_spawned.connect(_on_creature_spawned)
	_mm.element_stack_applied.connect(_on_element_stack_applied)
	_mm.special_played.connect(_on_special_played)
	_mm.creature_stance_changed.connect(_on_stance_changed)
	_mm.parry_resolved.connect(_on_parry_resolved)
	_mm.creature_stunned.connect(_on_creature_stunned)
	_mm.momentum_chain.connect(_on_momentum_chain)
	_mm.attack_resolved.connect(_on_attack_resolved)
	_mm.direct_damage_dealt.connect(_on_direct_damage)
	_mm.creature_killed.connect(_on_creature_killed)
	_mm.gear_equipped.connect(_on_gear_equipped)
	_mm.splash_resolved.connect(_on_splash_resolved)
	_mm.splash_heal_resolved.connect(_on_splash_heal_resolved)
	_mm.consumable_healed.connect(_on_consumable_healed)

## True while the AI should stay parked (read by the match manager's action gate).
func _gate_held() -> bool:
	return _popup != null or not _queue.is_empty()

## Whether a hint popup is currently on screen (CardBattleController blocks hotkeys behind it).
func is_popup_open() -> bool:
	return _popup != null

## Escape route: dismiss the open popup exactly as its CONTINUE button would.
func dismiss_current_popup() -> void:
	if _popup != null:
		_popup.dismiss()

# ---------------------------------------------------------------------------
# Trigger evaluation
# ---------------------------------------------------------------------------

## Queues every not-yet-fired hint whose trigger is of `trigger_type` and passes `check` (called
## with the hint's `when` dictionary). Script order is preserved.
func _fire_matching(trigger_type: String, check: Callable = Callable()) -> void:
	if _match_over:
		return
	for hint: Dictionary in _hints:
		var hint_id: String = str(hint.get("id", ""))
		if _fired.has(hint_id):
			continue
		var when: Dictionary = hint.get("when", {})
		if str(when.get("type", "")) != trigger_type:
			continue
		if check.is_valid() and not bool(check.call(when)):
			continue
		_fired[hint_id] = true
		_queue.append(hint)
	_show_next_if_idle()

## True when the `when` dictionary's `cards` list names this card id (or lists nothing).
static func _when_lists_card(when: Dictionary, card_id: StringName) -> bool:
	var cards: Array = when.get("cards", [])
	return cards.is_empty() or card_id in cards

## True when the `when` dictionary's optional `side` ("player" / "ai") matches whose creature this
## is. Absent means either side fires it — the default, because a hint explaining a mechanic is
## worth showing whoever demonstrates it first.
static func _when_accepts_side(when: Dictionary, is_player: bool) -> bool:
	if not when.has("side"):
		return true
	return str(when["side"]) == ("player" if is_player else "ai")

func _on_match_started() -> void:
	_fire_matching("match_start")

func _on_match_ended(_result: String) -> void:
	# The post-game screen owns the ending — stop firing and drop anything still queued. An open
	# popup is left alone (the post-game overlay draws above it; dismissing it costs nothing).
	_match_over = true
	_queue.clear()
	# A parked AI loop must never dangle across the end of the match.
	_mm.action_gate_released.emit()

func _on_turn_started(_turn_num: int, _is_player: bool) -> void:
	_ai_attack_counts.clear()
	# Deferred: turn_started fires at the top of _begin_turn, BEFORE the draw phase runs and the
	# turn's bodies are made combat-ready — by end of frame the board state answers honestly.
	_eval_player_turn_conditions.call_deferred()

## The two condition-shaped triggers, both meaningful only on the player's turn: the first turn
## they have a ready attacker facing enemies (player_ready_attack), and the first time the AI
## board is swept clear while they can still swing (enemy_board_empty).
func _eval_player_turn_conditions() -> void:
	if _match_over or _mm == null or _mm.board_state == null:
		return
	if _mm.match_state != TCGMatchManager.MatchState.IN_PROGRESS or not _mm.is_player_turn:
		return
	var has_ready_attacker: bool = false
	for creature: TCGCardInstance in _mm.board_state.get_all_creatures(true):
		if creature.is_alive() and creature.creature_state == Constants.CreatureState.AWAKE:
			has_ready_attacker = true
			break
	if not has_ready_attacker:
		return
	var enemies_alive: bool = false
	for enemy: TCGCardInstance in _mm.board_state.get_all_creatures(false):
		if enemy.is_alive():
			enemies_alive = true
			break
	if enemies_alive:
		_fire_matching("player_ready_attack")
	else:
		_fire_matching("enemy_board_empty")

func _on_creature_spawned(card: TCGCardInstance, _row: Constants.BoardRow, _slot: int) -> void:
	if card.owner_is_player:
		return
	var card_id: StringName = card.definition.id
	_fire_matching("enemy_spawn", func(when: Dictionary) -> bool:
		return _when_lists_card(when, card_id))

func _on_element_stack_applied(_target: TCGCardInstance, element: Constants.ElementType, _new_count: int) -> void:
	_fire_matching("element_applied", func(when: Dictionary) -> bool:
		return int(when.get("element", -1)) == element)

func _on_special_played(card: TCGCardInstance, result: Dictionary) -> void:
	var card_id: StringName = card.definition.id
	_fire_matching("special_played", func(when: Dictionary) -> bool:
		return _when_lists_card(when, card_id))
	# A healing special reports its total here rather than through attack_resolved, so this is the
	# only place a board-wide mend (Nature's Mending, Soothing Broth) can raise the heal trigger.
	if int(result.get("total_healed", 0)) > 0:
		_fire_matching("heal")
	# The stun trigger also accepts its listed stun SPECIALS: Lullaby's stun happens inside the
	# resolver without a creature_stunned emission, so the cast itself is the reliable moment.
	_fire_matching("stun", func(when: Dictionary) -> bool:
		return card_id in (when.get("cards", []) as Array))

func _on_stance_changed(card: TCGCardInstance, stance: Constants.Stance) -> void:
	var card_id: StringName = card.definition.id
	var is_player: bool = card.controller_is_player
	_fire_matching("stance_change", func(when: Dictionary) -> bool:
		if not _when_lists_card(when, card_id):
			return false
		if not _when_accepts_side(when, is_player):
			return false
		return not when.has("stance") or int(when["stance"]) == stance)

func _on_parry_resolved(defender: TCGCardInstance, _attacker: TCGCardInstance, _damage: int, _element: Constants.ElementType) -> void:
	# Only when the AI's defender punished the PLAYER's attacker — the counterdamage hint reads
	# "your melee attacker just got bitten back", and the player's own PARRY guards would
	# otherwise fire it backwards.
	if defender != null and not defender.controller_is_player:
		_fire_matching("parry")

func _on_creature_stunned(_card: TCGCardInstance) -> void:
	_fire_matching("stun")

func _on_momentum_chain(_attacker: TCGCardInstance, _killed: TCGCardInstance, _pos: Dictionary, _chain: Array[Dictionary]) -> void:
	_fire_matching("momentum")

## One attack carries three of the trigger vocabulary's events, all read off the result the damage
## pipeline hands back rather than off separate signals — the pipeline is where "was this dodged /
## resisted / healed" is actually decided, and it reports all three in the same dictionary.
func _on_attack_resolved(attacker: TCGCardInstance, _target: TCGCardInstance, result: Dictionary) -> void:
	_track_ai_attack(attacker)
	if bool(result.get("dodged", false)):
		_fire_matching("dodge")
	# IMMUNE is the total case of the same thing, so one hint covers both — the copy names the
	# difference, and firing separately would mean whichever landed first silenced the other.
	if int(result.get("resisted", 0)) > 0 or bool(result.get("immune", false)):
		_fire_matching("resisted")
	if int(result.get("healed", 0)) > 0:
		_fire_matching("heal")


## Gear reaching a creature, from either side. `when.gear` filters by the gear's slot — the four
## permanent subclasses as authored ("weapon" / "shield" / "armor" / "amulet") plus "potion" for the
## consumable slot, which is resolved through the same helper equip_gear dispatches on so the hint
## and the engine can never disagree about what a potion is. No `gear` list means any gear at all.
func _on_gear_equipped(_creature: TCGCardInstance, gear: TCGCardInstance) -> void:
	if gear == null or gear.definition == null:
		return
	var subclass: String = "potion" if TCGCardInstance.is_consumable_gear(gear.definition) \
		else gear.definition.subclass.to_lower()
	_fire_matching("gear_equipped", func(when: Dictionary) -> bool:
		var wanted: Array = when.get("gear", [])
		return wanted.is_empty() or subclass in wanted)


func _on_splash_resolved(_attacker: TCGCardInstance, _primary: TCGCardInstance,
		_splash_target: TCGCardInstance, _result: Dictionary) -> void:
	_fire_matching("splash")


func _on_splash_heal_resolved(_attacker: TCGCardInstance, _primary: TCGCardInstance,
		_splash_target: TCGCardInstance, healed: int) -> void:
	if healed > 0:
		_fire_matching("heal")


func _on_consumable_healed(_creature: TCGCardInstance, healed: int, _damaged: int) -> void:
	if healed > 0:
		_fire_matching("heal")

func _on_direct_damage(attacker: TCGCardInstance, _target_is_player: bool, _damage: int, _element: Constants.ElementType) -> void:
	_track_ai_attack(attacker)

## multi_attack: an AI CREATURE's second strike inside one turn. attack_resolved is also emitted
## for special-card "hits", so gear/special classes are filtered out.
func _track_ai_attack(attacker: TCGCardInstance) -> void:
	if attacker == null or attacker.controller_is_player:
		return
	var cls: int = attacker.definition.card_class
	if cls != Constants.CardClass.MINION and cls != Constants.CardClass.ICON:
		return
	var count: int = int(_ai_attack_counts.get(attacker, 0)) + 1
	_ai_attack_counts[attacker] = count
	if count >= 2:
		_fire_matching("multi_attack")

func _on_creature_killed(_card: TCGCardInstance) -> void:
	# A kill can empty the AI board mid-player-turn — the moment the face opens up.
	_eval_player_turn_conditions.call_deferred()

# ---------------------------------------------------------------------------
# Popup flow
# ---------------------------------------------------------------------------

func _show_next_if_idle() -> void:
	if _popup != null or _queue.is_empty():
		return
	var hint: Dictionary = _queue.pop_front()
	_popup = TutorialPopup.new()
	_bc.add_child(_popup)
	_popup.setup(hint)
	_popup.dismissed.connect(_on_popup_dismissed)

func _on_popup_dismissed() -> void:
	_popup = null
	if not _queue.is_empty():
		_show_next_if_idle()
		return
	# Chain drained — wake any AI loop parked on the gate.
	if _mm != null:
		_mm.action_gate_released.emit()
