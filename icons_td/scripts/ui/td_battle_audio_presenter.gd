## Presents resolved TD outcomes through shared music, element hits and UI sounds.
## The engine owns results; AudioMgr coalesces repeated simultaneous element sounds.
## TDBattleController restores menu music when this match leaves the scene tree.
class_name TDBattleAudioPresenter
extends RefCounted

## Pitch spread applied to element hits, so sustained tower fire doesn't sound machine-gunned.
## Matches BattleAudioPresenter.HIT_PITCH_VARIATION.
const HIT_PITCH_VARIATION: float = 0.08


# ---------------------------------------------------------------------------
# Match lifecycle
# ---------------------------------------------------------------------------

## Battle music takes over from the menu loop for the length of the level. TDBattleController
## restores the menu track in _exit_tree (this is a RefCounted with no tree notifications, and the
## controller's exit covers the routes that never produce a result — forfeit, the CyberGIRL popping
## the layer — as well as the ones that do).
func on_match_started() -> void:
	AudioMgr.play_music(&"battle", 0.8)


## Level end: the stinger plays over the music, and the controller's teardown swaps the track back.
func on_match_ended(won: bool) -> void:
	AudioMgr.play_sfx(&"victory" if won else &"defeat")


## Sending a wave is IconsTD's turn boundary, so it gets the card game's turn bell. Driven from
## wave_changed, which TDEngine emits only from start_next_wave.
func on_wave_started(_index: int, _total: int) -> void:
	AudioMgr.play_sfx(&"turn_start")


# ---------------------------------------------------------------------------
# Building
# ---------------------------------------------------------------------------

## Successful player deployment uses its authored spawn cue or the shared card-play fallback.
func on_tower_placed(card: CardDefinition = null) -> void:
	var ability: CardAbility = card.attack_ability if card != null else null
	var sound_id: StringName = ability.spawn_sound_id if ability != null else &""
	if sound_id == &"__none__": return
	AudioMgr.play_sfx(sound_id if sound_id != &"" and AudioMgr.sound_path(sound_id) != "" else &"card_play", 0.05)


## Selling a tower — the undo of a deployment, so it takes the softer "back" click rather than the
## card-on-table sound, the same distinction AudioMgr's global hook draws for a Back button.
func on_tower_sold() -> void:
	AudioMgr.play_sfx(&"ui_back")


## Flipping a placed tower's stance (right-click). A toggle, so it gets the toggle tick — the same
## sound the global hook gives a CheckBox.
func on_tower_stance_toggled() -> void:
	AudioMgr.play_sfx(&"ui_toggle")


## A refused placement (unaffordable, unbuildable cell, Icon already deployed). The engine has
## already pushed the reason to the combat log; this is the audible half of the same rejection.
func on_placement_rejected(_reason: String) -> void:
	AudioMgr.play_sfx(&"ui_error")


## A tower crossing an XP threshold — IconsTD's own beat, with no card-game counterpart. It borrows
## the confirm chime rather than a combat sound: it is a reward, not an impact.
func on_tower_leveled(_pos: Vector2, _new_level: int) -> void:
	AudioMgr.play_sfx(&"ui_confirm")


# ---------------------------------------------------------------------------
# Combat
# ---------------------------------------------------------------------------

## The main hit sound, one per resolved hit (primary and each splash target). A DODGE and an IMMUNE
## hit are silent on purpose, exactly as in the card game: TDField already floats the "DODGE" / "0"
## label, and a shot that connected with nothing must not sound like one that did.
func on_hit_landed(info: Dictionary) -> void:
	_play_cast(info)
	if bool(info.get("dodged", false)) or bool(info.get("immune", false)):
		return
	var sound_id: StringName = info.get("sound_effect_id", &"")
	if sound_id == &"__none__":
		# Explicit hit silence also silences its shield-break layer (ADR 0192).
		return
	AudioMgr.play_ability_hit(sound_id, int(info.get("element", Constants.ElementType.PHYSICAL)), HIT_PITCH_VARIATION)
	_play_shield_break(info)

## Every committed Special has one cast cue. Utility Specials also resolve their
## impact sound here because they have no per-target hit_landed notification.
func on_special_cast(info: Dictionary) -> void:
	_play_cast(info)
	if bool(info.get("presents_on_hit", false)):
		return
	var sound_id: StringName = info.get("sound_effect_id", &"")
	if sound_id == &"__none__":
		return
	AudioMgr.play_ability_hit(sound_id, int(info.get("element", Constants.ElementType.PHYSICAL)), HIT_PITCH_VARIATION)


## Cast is independent of hit success and explicit hit silence. Unset, missing
## and __none__ cast IDs add no cue; they never borrow the impact fallback.
func _play_cast(info: Dictionary) -> void:
	var sound_id: StringName = info.get("cast_sound_id", &"")
	if sound_id not in [&"", &"__none__"] and AudioMgr.sound_path(sound_id) != "":
		AudioMgr.play_sfx(sound_id, HIT_PITCH_VARIATION)


## Layers the glass tink over the hit when this shot broke through a creep's shield.
##
## Derived exactly as BattleAudioPresenter derives it, because neither engine has a "shield broke"
## flag: the shield absorbed part of the hit AND damage still reached HP, which can only happen once
## the shield was fully spent. A hit the shield soaked entirely (hp_lost == 0) left it standing and
## stays silent.
func _play_shield_break(info: Dictionary) -> void:
	if int(info.get("shield_absorbed", 0)) > 0 and int(info.get("hp_lost", 0)) > 0:
		AudioMgr.play_sfx(&"shield_break", 0.05)


## A creep dying, whatever killed it. Driven from TDEngine.creep_killed rather than hit_landed's
## `killed` flag, because a creep that burns down on an element tick dies with no hit to hang the
## sound on — and a poisoned wave expiring in silence is the case that would be most obviously wrong.
func on_creep_killed(_pos: Vector2, _is_boss: bool) -> void:
	AudioMgr.play_sfx(&"creature_death", 0.08)


## A creep reaching the base. IconsTD's direct damage, and sounded the same way: with the element the
## base was hit WITH, so the leak carries the identity of the creep that got through.
func on_base_leaked(element: Constants.ElementType, damage: int) -> void:
	if damage <= 0:
		return
	AudioMgr.play_element_sfx(int(element), HIT_PITCH_VARIATION)
