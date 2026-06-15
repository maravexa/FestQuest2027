## JRPGBattleController — UI layer for the turn-based battle engine.
## Listens to JRPGBattleEngine signals and renders the battle state.
## Calls submit_player_action() when the player makes a choice.
class_name JRPGBattleController
extends Control

# ---------------------------------------------------------------------------
# Node references
# ---------------------------------------------------------------------------

@onready var _turn_label: Label = $MainVBox/TurnLabel
@onready var _enemy_list: VBoxContainer = $MainVBox/EnemySection/EnemyList
@onready var _log_label: Label = $MainVBox/LogPanel/MarginContainer/LogLabel
@onready var _party_list: VBoxContainer = $MainVBox/PartySection/PartyList
@onready var _action_menu: VBoxContainer = $MainVBox/PartySection/ActionArea/ActionMenu
@onready var _target_menu: VBoxContainer = $MainVBox/PartySection/ActionArea/TargetMenu

# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------

var _engine: JRPGBattleEngine = null
var _pending_member_index: int = -1
var _pending_abilities: Array[JRPGAbility] = []
var _pending_action: Dictionary = {}

# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

## Called by FestQuestManager after the engine is ready.
func setup(engine: JRPGBattleEngine) -> void:
	_engine = engine
	_engine.battle_started.connect(_on_battle_started)
	_engine.turn_started.connect(_on_turn_started)
	_engine.player_action_needed.connect(_on_player_action_needed)
	_engine.action_resolved.connect(_on_action_resolved)
	_engine.battle_ended.connect(_on_battle_ended)


func _ready() -> void:
	visible = false

## The shared pause overlay (Resume / Theme), shown on Escape during an active battle. The JRPG
## battle has no quit flow, so the overlay hides its Quit button.
var _pause_overlay: PauseOverlay = null

## Escape during a battle opens the shared pause menu so the player can restyle the FestQuest play
## context. Only acts while the battle is on-screen; the overlay handles its own Escape-to-resume.
func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.keycode != KEY_ESCAPE:
		return
	if _pause_overlay != null and is_instance_valid(_pause_overlay):
		return
	get_viewport().set_input_as_handled()
	var overlay := PauseOverlay.new()
	overlay.setup(&"fq_play", "Quit", false)
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	overlay.resumed.connect(func() -> void: _pause_overlay = null)
	add_child(overlay)
	_pause_overlay = overlay

# ---------------------------------------------------------------------------
# Engine signal handlers
# ---------------------------------------------------------------------------

func _on_battle_started() -> void:
	_rebuild_enemy_list()
	_rebuild_party_list()
	_action_menu.visible = false
	_target_menu.visible = false
	_turn_label.text = "Battle!"
	_log_label.text = "The battle begins!"


func _on_turn_started(actor_type: String, actor_index: int) -> void:
	var actor_name: String
	if actor_type == "party":
		actor_name = _engine.party[actor_index].member_name
	else:
		actor_name = str(_engine.enemies[actor_index].get("display_name", "Enemy"))
	_turn_label.text = "%s's turn" % actor_name


func _on_player_action_needed(member_index: int, abilities: Array[JRPGAbility]) -> void:
	_pending_member_index = member_index
	_pending_abilities = abilities
	_target_menu.visible = false
	_rebuild_action_menu(abilities)
	_action_menu.visible = true


func _on_action_resolved(result: Dictionary) -> void:
	var msg: String = result.get("result", "")
	_log_label.text = msg
	_rebuild_enemy_list()
	_rebuild_party_list()


func _on_battle_ended(result: String, _encounter_data: Dictionary) -> void:
	_action_menu.visible = false
	_target_menu.visible = false
	if result == "victory":
		_turn_label.text = "Victory!"
		_log_label.text = "All enemies defeated!"
	else:
		_turn_label.text = "Defeat!"
		_log_label.text = "Your party has fallen..."

# ---------------------------------------------------------------------------
# Action menu
# ---------------------------------------------------------------------------

func _rebuild_action_menu(abilities: Array[JRPGAbility]) -> void:
	ListBuilder.clear_children(_action_menu)

	_action_menu.add_child(ListBuilder.make_button("Attack", _on_attack_selected))

	for ability: JRPGAbility in abilities:
		var text: String = "%s  (%d MP)" % [ability.ability_name, ability.mp_cost]
		_action_menu.add_child(ListBuilder.make_button(text, _on_ability_selected.bind(ability)))


func _on_attack_selected() -> void:
	_pending_action = {"type": "attack"}
	_show_target_menu("enemy")


func _on_ability_selected(ability: JRPGAbility) -> void:
	_pending_action = {"type": "ability", "ability": ability}
	match ability.target_type:
		Constants.TargetType.SINGLE_ENEMY:
			_show_target_menu("enemy")
		Constants.TargetType.SINGLE_ALLY:
			_show_target_menu("party")
		_:
			# ALL_ENEMIES, ALL_ALLIES, SELF — no manual target selection needed
			_pending_action["target_indices"] = []
			_submit_action()

# ---------------------------------------------------------------------------
# Target menu
# ---------------------------------------------------------------------------

func _show_target_menu(side: String) -> void:
	_action_menu.visible = false
	_target_menu.visible = true

	ListBuilder.clear_children(_target_menu)

	_target_menu.add_child(ListBuilder.make_label("Select target:"))

	if side == "enemy":
		for i: int in range(_engine.enemies.size()):
			var e: Dictionary = _engine.enemies[i]
			if e.get("hp", 0) > 0:
				var hp: int = e.get("hp", 0)
				var max_hp: int = e.get("max_hp", hp)
				var text: String = "%s  HP: %d/%d" % [str(e.get("display_name", "Enemy")), hp, max_hp]
				_target_menu.add_child(ListBuilder.make_button(text, _on_target_selected.bind([i])))
	else:
		for i: int in range(_engine.party.size()):
			var m: JRPGPartyMember = _engine.party[i]
			if m.is_alive():
				var text: String = "%s  HP: %d/%d" % [m.member_name, m.current_hp, m.max_hp]
				_target_menu.add_child(ListBuilder.make_button(text, _on_target_selected.bind([i])))

	_target_menu.add_child(ListBuilder.make_button("Back", _on_back_from_targets))


func _on_target_selected(target_indices: Array) -> void:
	_pending_action["target_indices"] = target_indices
	_submit_action()


func _on_back_from_targets() -> void:
	_target_menu.visible = false
	_rebuild_action_menu(_pending_abilities)
	_action_menu.visible = true


func _submit_action() -> void:
	_action_menu.visible = false
	_target_menu.visible = false
	_engine.submit_player_action(_pending_action)

# ---------------------------------------------------------------------------
# Status rebuilds
# ---------------------------------------------------------------------------

func _rebuild_enemy_list() -> void:
	ListBuilder.clear_children(_enemy_list)

	for i: int in range(_engine.enemies.size()):
		var e: Dictionary = _engine.enemies[i]
		var hp: int = e.get("hp", 0)
		var max_hp: int = e.get("max_hp", hp)
		var card_name: String = str(e.get("display_name", "Enemy"))
		if hp <= 0:
			_enemy_list.add_child(ListBuilder.make_label("  %s  [Defeated]" % card_name, 0, true))
		else:
			_enemy_list.add_child(ListBuilder.make_label("  %s  HP: %d / %d" % [card_name, hp, max_hp]))


func _rebuild_party_list() -> void:
	ListBuilder.clear_children(_party_list)

	for i: int in range(_engine.party.size()):
		var m: JRPGPartyMember = _engine.party[i]
		if not m.is_alive():
			_party_list.add_child(ListBuilder.make_label("  %s  [KO]" % m.member_name, 0, true))
		else:
			_party_list.add_child(ListBuilder.make_label("  %s  HP: %d/%d  MP: %d/%d" % [
				m.member_name, m.current_hp, m.max_hp, m.current_mp, m.max_mp,
			]))
