## OverworldController — functional test overworld for FestQuest.
## Shows clickable zone areas, zone options, and wires up battles/shops/card tables.
## This is a system-testing overworld, not the final polished one.
class_name OverworldController
extends Control

signal enter_battle(enemies: Array[Dictionary], is_boss: bool, encounter_data: Dictionary)
signal enter_shop(season: Constants.Season)
signal enter_card_table(faction: Constants.GuildFaction, season_filter: Array)
signal request_back_to_cybergirl

var _manager: Node = null
var _battle_engine: JRPGBattleEngine = null

@onready var _map_title: Label = $MainLayout/RootVBox/MapTitle
@onready var _zone_list: VBoxContainer = $MainLayout/RootVBox/ContentRow/ZoneList
@onready var _zone_options: PanelContainer = $MainLayout/RootVBox/ContentRow/ZoneOptions
@onready var _zone_options_list: VBoxContainer = $MainLayout/RootVBox/ContentRow/ZoneOptions/VBoxContainer
@onready var _zone_title_label: Label = $MainLayout/RootVBox/ContentRow/ZoneOptions/VBoxContainer/ZoneTitleLabel
@onready var _party_status: VBoxContainer = $MainLayout/RootVBox/ContentRow/PartyStatus
@onready var _info_label: Label = $MainLayout/RootVBox/InfoLabel

var _selected_zone_index: int = -1


func setup(manager: Node, battle_engine: JRPGBattleEngine) -> void:
	_manager = manager
	_battle_engine = battle_engine
	_rebuild_zone_list()
	_rebuild_party_status()
	_zone_options.visible = false


func show_overworld() -> void:
	visible = true
	_zone_options.visible = false
	_rebuild_zone_list()
	_rebuild_party_status()
	_info_label.text = "Select a zone to explore."
	_update_title()


func _update_title() -> void:
	if _manager == null or _map_title == null:
		return
	var act_name: String = "Act 1" if _manager.current_act == Constants.Season.S25 else "Act 2"
	_map_title.text = "FestQuest — %s (Lv.%d)" % [act_name, _manager.party_level]


func _rebuild_zone_list() -> void:
	ListBuilder.clear_children(_zone_list)

	_zone_list.add_child(ListBuilder.make_label("Zones"))

	var zones: Array[ZoneDefinition] = _manager.get_zones()
	for i: int in range(zones.size()):
		var zone: ZoneDefinition = zones[i]
		var locked: bool = not _manager.zone_unlocks[i]
		var boss_cleared: bool = _manager.boss_clears[i]

		var text: String
		if locked:
			text = "%s  (Lv.%d)  — Requires Lv.%d" % [zone.zone_name, zone.required_level, zone.required_level]
		elif boss_cleared:
			text = "%s  (Lv.%d)  [Cleared]" % [zone.zone_name, zone.required_level]
		else:
			text = "%s  (Lv.%d)" % [zone.zone_name, zone.required_level]

		var btn: Button = ListBuilder.make_button(text, _on_zone_selected.bind(i))
		btn.custom_minimum_size = Vector2(300, 44)
		if locked:
			btn.modulate = Color(0.55, 0.55, 0.55, 1.0)
		btn.disabled = locked
		_zone_list.add_child(btn)


func _rebuild_party_status() -> void:
	ListBuilder.clear_children(_party_status)

	_party_status.add_child(ListBuilder.make_label("Party (Lv%d)" % _manager.party_level))

	for member: JRPGPartyMember in _manager.get_party_members():
		_party_status.add_child(ListBuilder.make_label("%s: %d/%d HP  %d/%d MP" % [
			member.member_name, member.current_hp, member.max_hp,
			member.current_mp, member.max_mp,
		]))


func _on_zone_selected(zone_index: int) -> void:
	_selected_zone_index = zone_index
	_manager.current_zone_index = zone_index
	var zone: ZoneDefinition = _manager.get_zones()[zone_index]

	_zone_title_label.text = zone.zone_name

	# Clear old option buttons (keep the title label)
	var children: Array[Node] = _zone_options_list.get_children()
	for child: Node in children:
		if child != _zone_title_label:
			child.queue_free()

	# Explore button (random encounters)
	_zone_options_list.add_child(ListBuilder.make_button("Explore", _on_explore_pressed, 40))

	# Boss button (if not cleared)
	if not _manager.boss_clears[zone_index]:
		_zone_options_list.add_child(ListBuilder.make_button(
			"Boss: %s" % zone.boss_encounter.boss_name, _on_boss_pressed, 40))

	# Shop (if available)
	if zone.has_shop:
		_zone_options_list.add_child(ListBuilder.make_button("Shop", _on_shop_pressed, 40))

	# Card table (if available)
	if zone.has_card_table:
		_zone_options_list.add_child(ListBuilder.make_button("Card Table", _on_card_table_pressed, 40))

	# Back button
	_zone_options_list.add_child(ListBuilder.make_button("Back to Map", _on_back_to_map_pressed, 40))

	_zone_options.visible = true


func _on_explore_pressed() -> void:
	var zone: ZoneDefinition = _manager.get_zones()[_selected_zone_index]
	if zone.encounter_table == null:
		_info_label.text = "No encounters in this zone."
		return

	# Auto-heal party before battle
	for member: JRPGPartyMember in _manager.get_party_members():
		member.heal_full()

	var enemies: Array[Dictionary] = EncounterSpawner.spawn_random_encounter(zone.encounter_table)
	var encounter_data: Dictionary = {
		"is_boss": false,
		"zone_id": zone.zone_id,
		"creature_tags": [],
		"enemy_count": enemies.size(),
	}
	for e: Dictionary in enemies:
		var tag: StringName = e.get("creature_tag", &"")
		if tag != &"" and tag not in encounter_data["creature_tags"]:
			encounter_data["creature_tags"].append(tag)

	_zone_options.visible = false
	visible = false
	enter_battle.emit(enemies, false, encounter_data)


func _on_boss_pressed() -> void:
	var zone: ZoneDefinition = _manager.get_zones()[_selected_zone_index]
	if zone.boss_encounter == null:
		_info_label.text = "No boss in this zone."
		return

	# Auto-heal party before battle
	for member: JRPGPartyMember in _manager.get_party_members():
		member.heal_full()

	var boss_result: Dictionary = EncounterSpawner.spawn_boss_encounter(zone.boss_encounter)
	var all_enemies: Array[Dictionary] = [boss_result["boss"]]
	all_enemies.append_array(boss_result["minions"])

	var encounter_data: Dictionary = {
		"is_boss": true,
		"zone_id": zone.zone_id,
		"creature_tags": [zone.boss_encounter.boss_id],
		"enemy_count": all_enemies.size(),
	}

	_zone_options.visible = false
	visible = false
	enter_battle.emit(all_enemies, true, encounter_data)


func _on_card_table_pressed() -> void:
	var zone: ZoneDefinition = _manager.get_zones()[_selected_zone_index]
	_zone_options.visible = false
	enter_card_table.emit(zone.faction_affinity, _manager.get_season_filter())


func _on_shop_pressed() -> void:
	_zone_options.visible = false
	enter_shop.emit(_manager.current_act)


func _on_back_to_map_pressed() -> void:
	_zone_options.visible = false


## Re-displays the zone options panel for the currently selected zone.
## Called when returning from a battle or shop/card table.
func show_zone_options() -> void:
	visible = true
	if _selected_zone_index >= 0:
		_on_zone_selected(_selected_zone_index)
	else:
		show_overworld()


## Returns true when the zone options sub-panel is visible.
func is_zone_options_visible() -> bool:
	return _zone_options != null and _zone_options.visible


## Hides zone options and returns to the zone list. Exposed for the HUD back button.
func back_to_map() -> void:
	_on_back_to_map_pressed()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if not event.is_action_pressed("ui_cancel"):
		return
	if _zone_options.visible:
		_on_back_to_map_pressed()
		get_viewport().set_input_as_handled()
	else:
		request_back_to_cybergirl.emit()
		get_viewport().set_input_as_handled()
