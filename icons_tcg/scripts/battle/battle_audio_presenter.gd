## BattleAudioPresenter — the audio layer of CardBattleController.
##
## A sibling of BattleResultsPresenter (which does the visual half: log lines, arrows, floating
## numbers). This one turns the same TCGMatchManager signals into sound, and does nothing else: it
## owns no game state, makes no gameplay decisions, and every method is a signal handler that reads
## a result the engine already computed. Deleting it silences the match and changes nothing else.
##
## It is deliberately a SEPARATE presenter rather than `AudioMgr.play_sfx()` calls sprinkled through
## the controller, for two reasons:
##   • The engine is chatty. Resolving one attack emits ~22 signals, and a momentum chain or a
##     four-target splash multiplies that. Every rule about which of those bursts becomes one audible
##     sound lives here, in one file, instead of being re-derived at each call site.
##   • The signal set is the contract. When an engine signal is added, the question "does this make
##     a noise?" has exactly one place to be answered.
##
## Attack sounds are keyed by ELEMENT, resolved with `attacker.get_active_element()` — the same call
## the engine itself uses to pick the attack element (TCGMatchManager._resolve_attack), so what you
## hear always matches what was rolled, including gear and stance overrides. AudioMgr's own
## SFX_REPEAT_GUARD then collapses the same element firing several times in one instant into a
## single hit, which is why a splash across four creatures reads as one impact rather than four
## phasing copies of it.
##
## Connected in CardBattleController._connect_signals and built once in _ready — single-player /
## host path only, matching BattleResultsPresenter (a viewer renders from snapshots and never
## connects these signals). A LAN guest/spectator instead makes its noise from what the snapshots
## carry — battle music from setup_viewer, the turn chime + card plays + element hits + the
## conclude sting from the viewer seam (BattleViewerController.play_sfx / play_element_sfx and
## MultiplayerBattleViewController._play_conclude_sting) — so both paths speak the same sound
## language without a live engine.
class_name BattleAudioPresenter
extends RefCounted

## Pitch spread applied to element hits, so a repeated attack doesn't sound machine-gunned.
const HIT_PITCH_VARIATION: float = 0.08

var _bc: CardBattleController


func _init(bc: CardBattleController) -> void:
	_bc = bc


# ---------------------------------------------------------------------------
# Match lifecycle
# ---------------------------------------------------------------------------

## Battle music takes over from the menu loop for the length of the match. CardBattleController
## restores the menu track on the way out (see _on_match_ended there).
func on_match_started() -> void:
	AudioMgr.play_music(&"battle", 0.8)


## Match end: the stinger plays over the music rather than replacing it — the post-game screen is
## still a menu, so the controller's teardown is what swaps the track back.
func on_match_ended(result: String) -> void:
	AudioMgr.play_sfx(&"victory" if result == "victory" else &"defeat")


func on_turn_started(_turn_num: int, _is_player: bool) -> void:
	AudioMgr.play_sfx(&"turn_start")


# ---------------------------------------------------------------------------
# Play phase
# ---------------------------------------------------------------------------

func on_creature_spawned(_card: TCGCardInstance, _row: Constants.BoardRow, _slot: int) -> void:
	var ability: CardAbility = _card.definition.attack_ability if _card != null and _card.definition != null else null
	if ability != null and AudioMgr.sound_path(ability.spawn_sound_id) != "":
		AudioMgr.play_sfx(ability.spawn_sound_id)
	else:
		AudioMgr.play_sfx(&"card_play", 0.05)


func on_gear_equipped(_creature: TCGCardInstance, _gear: TCGCardInstance) -> void:
	AudioMgr.play_sfx(&"card_play", 0.05)


## A special card's own damage lands through attack_resolved (the engine re-emits it with the
## special as the attacker), so this only marks the card hitting the table.
func on_special_played(_card: TCGCardInstance, _result: Dictionary) -> void:
	AudioMgr.play_sfx(&"card_play", 0.05)


# ---------------------------------------------------------------------------
# Combat
# ---------------------------------------------------------------------------

## The main hit sound. A dodge is silent on purpose: BattleResultsPresenter already spawns a "DODGE"
## popup, and an attack that connected with nothing should not sound like one that did. An immune
## hit is likewise silent for the same reason.
func on_attack_resolved(attacker: TCGCardInstance, _target: TCGCardInstance, result: Dictionary) -> void:
	if attacker == null:
		return
	if bool(result.get("dodged", false)) or bool(result.get("immune", false)):
		return
	if not result.get("counterattack", false):
		_play_authored_hit(attacker, int(attacker.get_active_element()))
	_play_shield_break(result)


## Layers the glass tink over the hit when this attack broke through a shield.
##
## The engine has no "shield broke" flag, so it is derived: the shield absorbed part of the hit AND
## damage still reached HP, which can only happen once the shield was fully spent. A hit the shield
## soaked entirely (hp_lost == 0) left it standing and stays silent.
func _play_shield_break(result: Dictionary) -> void:
	if int(result.get("shield_absorbed", 0)) > 0 and int(result.get("hp_lost", 0)) > 0:
		AudioMgr.play_sfx(&"shield_break", 0.05)


## A parry is the defender striking back, so it sounds with the DEFENDER's element — which the
## engine hands over directly rather than making this re-derive it.
func on_parry_resolved(defender: TCGCardInstance, _attacker: TCGCardInstance, damage: int,
		element: Constants.ElementType) -> void:
	if damage <= 0:
		return
	_play_authored_hit(defender, int(element))


## Damage straight to a player's HP (an unblocked attacker, deck-out chip, a direct-damage special).
func on_direct_damage_dealt(attacker: TCGCardInstance, _target_is_player: bool, damage: int,
		element: Constants.ElementType) -> void:
	if damage <= 0:
		return
	_play_authored_hit(attacker, int(element))


## Splash hits share the primary attack's instant, so the repeat guard folds them into that one
## impact. The call is still made rather than skipped: a splash that lands on its own — the primary
## dodged, the splash did not — must be audible.
func on_splash_resolved(attacker: TCGCardInstance, _primary: TCGCardInstance,
		_splash_target: TCGCardInstance, result: Dictionary) -> void:
	if attacker == null or bool(result.get("dodged", false)) or bool(result.get("immune", false)):
		return
	_play_authored_hit(attacker, int(attacker.get_active_element()))
	_play_shield_break(result)


func _presentation_ability(attacker: TCGCardInstance) -> CardAbility:
	if attacker == null or attacker.definition == null:
		return null
	if attacker.definition.card_class == Constants.CardClass.SPECIAL:
		return attacker.definition.get_special_ability()
	return attacker.get_active_ability()


## Empty retains the established element sound, __none__ deliberately silences the hit, and an
## invalid authored id safely falls back to the element instead of making an ability mute.
func _play_authored_hit(attacker: TCGCardInstance, element: int) -> void:
	var ability := _presentation_ability(attacker)
	var sound_id: StringName = ability.sound_effect_id if ability != null else &""
	# Explicit CC0 attacks are scheduled at their visual arrival, not engine mutation.
	if str(sound_id).begins_with("cc0_"): return
	if sound_id == &"__none__":
		return
	if sound_id != &"" and AudioMgr.sound_path(sound_id) != "":
		AudioMgr.play_sfx(sound_id, HIT_PITCH_VARIATION)
		return
	AudioMgr.play_element_sfx(element, HIT_PITCH_VARIATION)


func on_creature_killed(_card: TCGCardInstance) -> void:
	AudioMgr.play_sfx(&"creature_death", 0.08)

## Discrete resolved keyword events only. Derived stat refreshes never call this.
func on_keyword_resolved(card: TCGCardInstance, keyword: StringName) -> void:
	if card == null or card.definition == null:return
	for ability: CardAbility in [card.get_active_ability(),card.definition.passive_ability]:
		if ability == null or ability.keyword != keyword:continue
		if str(ability.sound_effect_id).begins_with("cc0_"):
			var owner:int=_bc._attack_arrows_overlay.get_instance_id() if _bc != null and _bc._attack_arrows_overlay != null else 0
			AudioMgr.play_sfx(ability.sound_effect_id,0.0,owner)
			return

func on_upkeep_audio(card: TCGCardInstance, keyword: StringName, healed: int, damaged: int, overheal: int) -> void:
	if healed+damaged+overheal>0:on_keyword_resolved(card,keyword)

func on_recovery_audio(card: TCGCardInstance, result: Dictionary, keyword: StringName) -> void:
	if not result.get("targets_hit",[]).is_empty():on_keyword_resolved(card,keyword)
