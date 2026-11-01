## TD settlement display with the shared Campaign reels and profile-bound reward collection.
extends MatchResultOverlay

const Opponents = preload("res://icons_td/scripts/data/td_opponent_catalog.gd")
var slot_machine: SlotMachineController = null
var _run: Dictionary = {}
var _claimed: bool = false
var _reward_notice: Label = null

func configure_spoils(run: Dictionary, tier: int) -> void:
	if not IconsTDSaveManager.has_unclaimed_spoils(run): return
	var cards: Array[CardDefinition] = Opponents.spoils_cards(StringName(str(run.get("opponent_id", ""))))
	if cards.is_empty(): return
	_run = run.duplicate(true)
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
	body.add_child(slot_machine)
	slot_machine.configure(cards, tier, TDCampaignCatalog.season_for(StringName(str(run.get("level_id", "")))))
	slot_machine.card_won.connect(_on_card_won)
	slot_machine.collectable_won.connect(func(path: String) -> void:
		_reward_line("All collectables already found." if path.is_empty() else "Collectable: " + ConceptArtLibrary.title_for(path)))
	slot_machine.jackpot_won.connect(func(amount: int) -> void: _reward_line("Jackpot: +%d doubloons" % amount))
	slot_machine.finished.connect(_on_spins_finished)
	_reward_notice = make_body_line(column_bodies[2], "Spin the reels to claim your spoils.", UITextStandard.Role.BODY)
	for connection: Dictionary in _continue_btn.pressed.get_connections():
		_continue_btn.pressed.disconnect(connection.callable)
	_continue_btn.pressed.connect(_spin_or_continue)
	_continue_btn.text = "SPIN ALL"
	_retry_btn.disabled = true
	set_active_tab(1)
	set_tab_marker(2, true)
	_on_frame_resized.call_deferred()

func _spin_or_continue() -> void:
	if slot_machine == null or not slot_machine.has_spins_remaining():
		continue_requested.emit()
		return
	if slot_machine.is_spinning(): return
	if not _owner_active():
		set_active_tab(2)
		_reward_notice.text = "Switch back to the profile that played this match to collect its spoils."
		return
	if not _claimed:
		if not IconsTDSaveManager.claim_spoils(_run):
			set_active_tab(2)
			_reward_notice.text = "Spoils could not be claimed. Retry after restoring the save location."
			return
		_claimed = true
	set_active_tab(1)
	_continue_btn.disabled = true
	slot_machine.spin_all()

func _owner_active() -> bool:
	return ProfileMgr.has_profile() and ProfileMgr.get_profile_id() == str(_run.get("profile_id", ""))

func _on_card_won(card: CardDefinition) -> void:
	if not _owner_active() or not _claimed: return
	CardCollectionMgr.add_card(card.id, "td_reward")
	_reward_line("Card won: " + card.card_name)

func _reward_line(text: String) -> void:
	_reward_notice.hide()
	make_body_line(column_bodies[2], text, UITextStandard.Role.BODY, MenuStyle.COIN_GOLD)
	set_tab_marker(2, true)

func _on_spins_finished() -> void:
	_continue_btn.disabled = false
	_continue_btn.text = "CONTINUE"
	_retry_btn.disabled = false
	if _reward_notice.visible:
		_reward_notice.text = "No prizes this time." if _owner_active() else "Spins stopped because the active profile changed."

func _on_frame_resized() -> void:
	super._on_frame_resized()
	if is_instance_valid(slot_machine):
		var fit: float = minf(column_content_width() / SlotMachineController.natural_width(), column_content_height() / SlotMachineController.natural_height(false))
		slot_machine.set_reel_scale(clampf(fit, 0.5, SlotMachineController.REEL_SCALE_FULL))
