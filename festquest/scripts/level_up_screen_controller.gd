## LevelUpScreenController — shown after defeating a zone boss.
## Displays party-wide level-up info: stat changes and new abilities per member.
class_name LevelUpScreenController
extends Control

signal level_up_acknowledged

@onready var _title_label: Label = $PanelContainer/VBoxContainer/TitleLabel
@onready var _member_list: VBoxContainer = $PanelContainer/VBoxContainer/ScrollContainer/MemberList
@onready var _continue_btn: Button = $PanelContainer/VBoxContainer/ContinueButton

var _level_up_data: Dictionary = {}


func _ready() -> void:
	_continue_btn.pressed.connect(_on_continue_pressed)
	visible = false


## Receives the output from FestQuestManager.level_up_party().
## level_up_data: {member_id: {stat_boosts: Dictionary, new_ability: JRPGAbility}}
func setup(level_up_data: Dictionary, new_level: int, party: Array[JRPGPartyMember]) -> void:
	_level_up_data = level_up_data
	_title_label.text = "Level Up! Party is now Level %d" % new_level
	_populate_members(party)
	visible = true


func _populate_members(party: Array[JRPGPartyMember]) -> void:
	for child: Node in _member_list.get_children():
		child.queue_free()

	for member: JRPGPartyMember in party:
		var member_data: Dictionary = _level_up_data.get(member.member_id, {})
		if member_data.is_empty():
			continue

		# Member separator
		var sep: HSeparator = HSeparator.new()
		_member_list.add_child(sep)

		# Name
		var name_label: Label = Label.new()
		name_label.text = member.member_name
		name_label.add_theme_font_size_override("font_size", 18)
		_member_list.add_child(name_label)

		# Stat boosts
		var boosts: Dictionary = member_data.get("stat_boosts", {})
		var boost_parts: Array[String] = []
		if boosts.get("hp", 0) > 0:
			boost_parts.append("+%d HP" % boosts["hp"])
		if boosts.get("mp", 0) > 0:
			boost_parts.append("+%d MP" % boosts["mp"])
		if boosts.get("attack", 0) > 0:
			boost_parts.append("+%d Attack" % boosts["attack"])
		if boosts.get("defense", 0) > 0:
			boost_parts.append("+%d Defense" % boosts["defense"])
		if boosts.get("speed", 0) > 0:
			boost_parts.append("+%d Speed" % boosts["speed"])

		if boost_parts.size() > 0:
			var stats_label: Label = Label.new()
			stats_label.text = "  Stats: %s" % ", ".join(boost_parts)
			_member_list.add_child(stats_label)

		# New ability
		var ability: JRPGAbility = member_data.get("new_ability")
		if ability != null:
			var ability_label: Label = Label.new()
			var type_name: String = _get_damage_type_name(ability.damage_type)
			ability_label.text = "  New: %s (%s) — %s" % [ability.ability_name, type_name, ability.description]
			ability_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_member_list.add_child(ability_label)


func _get_damage_type_name(dt: Constants.DamageType) -> String:
	match dt:
		Constants.DamageType.PHYSICAL: return "Physical"
		Constants.DamageType.MAGICAL: return "Magical"
		Constants.DamageType.HEAL: return "Heal"
		Constants.DamageType.REPAIR: return "Repair"
		Constants.DamageType.BUFF: return "Buff"
		Constants.DamageType.DEBUFF: return "Debuff"
	return "Unknown"


func _on_continue_pressed() -> void:
	visible = false
	level_up_acknowledged.emit()
