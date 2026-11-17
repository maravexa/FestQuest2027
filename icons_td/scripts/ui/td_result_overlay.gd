## Frozen TD campaign spoils; animation presents outcomes, the profile journal owns prizes.
extends MatchResultOverlay
const Core = preload("res://shared/progression/core_campaign_rewards.gd")
const Opponents = preload("res://icons_td/scripts/data/td_opponent_catalog.gd")
var slot_machine: SlotMachineController
var _run: Dictionary = {}
var _plan: Dictionary = {}
var _index := 0
var _claimed := false
var _reward_notice: Label

func configure_spoils(run: Dictionary, _tier: int) -> void:
	var plan := IconsTDSaveManager.spoils_plan(run)
	if plan.is_empty() or plan.claimed: return
	_plan = plan
	_run = run.duplicate(true)
	_index = int(plan.cursor)
	var body: VBoxContainer = column_bodies[1]
	for child: Node in body.get_children():
		body.remove_child(child)
		child.queue_free()
	slot_machine = SlotMachineController.new()
	slot_machine.reward_game_id = "icons_td"
	slot_machine.show_header = false
	slot_machine.show_spin_button = false
	slot_machine.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	slot_machine.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slot_machine.payout_guard = _owner_active
	slot_machine.custom_spin_provider = _next_spin
	slot_machine.spin_count_override = plan.spins.size() - _index
	body.add_child(slot_machine)
	# Frozen faces remain playable even if the opponent catalogue changes after the win.
	var cards: Array = Opponents.spoils_cards(StringName(str(run.get("opponent_id", "")))).duplicate()
	var frozen_cards: Array = []
	for spin: Dictionary in plan.spins:
		for id: String in spin.faces:
			var card := CardDatabase.get_card(StringName(id))
			if card != null: frozen_cards.append(card)
	if cards.is_empty(): cards = frozen_cards
	slot_machine.configure(cards, int(plan.tier), int(plan.season))
	slot_machine.card_won.connect(func(card: CardDefinition) -> void: _reward_line("Card won: " + card.card_name))
	slot_machine.collectable_won.connect(func(path: String) -> void:
		_reward_line("All collectables already found." if path.is_empty() else "Collectable: " + ConceptArtLibrary.title_for(path)))
	slot_machine.jackpot_won.connect(func(amount: int) -> void: _reward_line("Jackpot: +%d copper" % amount))
	slot_machine.finished.connect(_on_spins_finished)
	_reward_notice = make_body_line(column_bodies[2], "Spin the reels to collect your saved spoils.", UITextStandard.Role.BODY)
	for connection: Dictionary in _continue_btn.pressed.get_connections():
		_continue_btn.pressed.disconnect(connection.callable)
	_continue_btn.pressed.connect(_spin_or_continue)
	_continue_btn.text = "SPIN ALL"
	if _retry_btn != null: _retry_btn.disabled = true
	set_active_tab(1)
	set_tab_marker(2, true)
	_on_frame_resized.call_deferred()

func _next_spin() -> Dictionary:
	if not _owner_active() or _index >= _plan.spins.size(): return {}
	var result := Core.view(_plan.spins[_index])
	_index += 1
	return result

func flush_spoils() -> bool:
	if _run.is_empty(): return true
	if not _owner_active(): return false
	var result := IconsTDSaveManager.settle_spoils(_run, _index)
	_claimed = result == OK and _index == _plan.spins.size()
	if result != OK and is_instance_valid(_reward_notice):
		_reward_notice.show()
		_reward_notice.text = "Spoils remain saved. Retry saving, or return through Campaign later."
	return result == OK

func _spin_or_continue() -> void:
	if slot_machine == null: continue_requested.emit(); return
	if slot_machine.is_spinning(): return
	if not _owner_active():
		_reward_notice.show()
		_reward_notice.text = "Switch back to the profile that played this match to collect its spoils."
		return
	if not slot_machine.has_spins_remaining():
		if flush_spoils(): continue_requested.emit()
		return
	set_active_tab(1)
	_continue_btn.disabled = true
	slot_machine.spin_all()

func _owner_active() -> bool:
	return ProfileMgr.has_profile() and ProfileMgr.get_profile_id() == str(_run.get("profile_id", ""))

func _reward_line(text: String) -> void:
	_reward_notice.hide()
	make_body_line(column_bodies[2], text, UITextStandard.Role.BODY, MenuStyle.COIN_GOLD)
	set_tab_marker(2, true)

func _on_spins_finished() -> void:
	_continue_btn.disabled = false
	var saved := flush_spoils()
	_continue_btn.text = "CONTINUE" if saved else "RETRY SAVE"
	if _retry_btn != null: _retry_btn.disabled = not saved
	if saved and _reward_notice.visible: _reward_notice.text = "No prizes this time."

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED: flush_spoils()

func _exit_tree() -> void:
	flush_spoils()

func _on_frame_resized() -> void:
	super._on_frame_resized()
	if is_instance_valid(slot_machine):
		var fit: float = minf(column_content_width() / SlotMachineController.natural_width(), column_content_height() / SlotMachineController.natural_height(false))
		slot_machine.set_reel_scale(clampf(fit, 0.5, SlotMachineController.REEL_SCALE_FULL))
