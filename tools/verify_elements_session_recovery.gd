extends Node
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const Recovery = preload("res://mods/iconic_elements/scripts/recovery_coordinator.gd")
const Oracle = preload("res://mods/iconic_elements/scripts/oracle_service.gd")
const Rewards = preload("res://mods/iconic_elements/scripts/reward_flow.gd")
const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
const Menu = preload("res://mods/iconic_elements/scripts/menu.gd")
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const FIXTURE := "user://elements_session_recovery_fixture.json"
var failures := 0

class FailedStore extends RefCounted:
	func commit(_identity: String, _payload: Dictionary, _context: Dictionary, _revision: int) -> Dictionary:
		return {"error": ERR_CANT_CREATE, "message": "Injected storage failure"}

class NoticeView extends Control:
	var message := ""
	func _notice(value: String, _kind: String = "") -> void:
		message = value

class MenuOwner extends "res://mods/iconic_elements/scripts/menu.gd":
	func _ready() -> void: pass

func _check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1

func _ready() -> void:
	if not Guard.require_isolated("Elements session recovery"):
		AudioMgr.request_quit(2)
		return
	_run.call_deferred()

func _run() -> void:
	var writing := "--write" in OS.get_cmdline_user_args()
	var catalog := Catalog.new()
	catalog.rebuild(CardDatabase.get_all_cards())
	if writing:
		ProfileMgr.create_profile("Elements session recovery", "res://icons_tcg/data/test/test_player_deck.tres")
		var collection := Collection.new()
		collection.configure(catalog)
		_check(collection.choose_starter(6) == OK, "starter is profile-owned")
		var oracle := Oracle.new()
		oracle.configure(catalog)
		var claimed: Dictionary = oracle.claim(Oracle.utc_day(), 2027)
		_check(bool(claimed.get("ok", false)), "Oracle fixture creates pet")
		if not bool(claimed.get("ok", false)):
			_finish(writing)
			return
		var pet_id := str(oracle.active_pet().id)
		_check(CurrencyMgr.apply_currency_transaction(Oracle.CURRENCY_ID, "recovery_fixture_funding", 100, {}, str(ProfileMgr.get_profile_id())) == OK, "fixture has entry funds")
		var engine := Match.new()
		_check(engine.start(catalog.cards, [catalog.starter_deck(6), catalog.starter_deck(7)], [6, 7], 125, 0, [pet_id, ""]), "native recoverable match starts")
		engine.end_turn(0)
		_check(engine.ai_step(1), "native AI resolved command enters recovery journal")
		var recovery := Recovery.new()
		var context := {"mode": "campaign", "entry_cost": 5, "level": 1, "pet_id": pet_id,
			"opponent_ids": catalog.starter_deck(7), "opponent_name": "Recovery fixture"}
		_check(recovery.begin(engine, context), "initial authoritative session durable before entry effects: " + recovery.error)
		_check(CurrencyMgr.apply_currency_transaction(Oracle.CURRENCY_ID, "iconic_elements:entry:" + engine.match_id, -5, {}, recovery.profile_id, true) == OK, "entry charge committed once")
		_check(oracle.consume_pet_battle(pet_id, engine.match_id), "pet admission committed once")
		# Leave the session in its admitting phase: the next process must retry without charging twice.
		var fixture := {"profile": recovery.profile_id, "match": engine.match_id,
			"revision": engine.revision, "turn": engine.turn, "pet": pet_id,
			"money": CurrencyMgr.get_currency(Oracle.CURRENCY_ID), "battles": int(oracle.active_pet().get("battles", 0))}
		var file := FileAccess.open(FIXTURE, FileAccess.WRITE)
		file.store_string(JSON.stringify(fixture))
		file.close()
	else:
		var collection := Collection.new()
		collection.configure(catalog)
		var fixture: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
		_check(str(ProfileMgr.get_profile_id()) == str(fixture.profile), "fresh process restores initiating profile")
		var recovery := Recovery.new()
		var engine := Match.new()
		_check(recovery.restore(engine, catalog), "fresh process restores native match and completes admission: " + recovery.error)
		if not recovery.error.is_empty():
			_finish(writing)
			return
		_check(engine.match_id == fixture.match and engine.revision == int(fixture.revision) and engine.turn == int(fixture.turn), "native journal restores identity and accepted action position")
		var oracle := Oracle.new()
		oracle.configure(catalog)
		_check(CurrencyMgr.get_currency(Oracle.CURRENCY_ID) == int(fixture.money), "interrupted admission retry does not charge entry again")
		_check(int(oracle.active_pet().get("battles", 0)) == int(fixture.battles), "interrupted admission retry does not consume pet twice")
		_check(oracle.consume_pet_battle(str(fixture.pet), engine.match_id), "pet receipt accepts repeated identity")
		_check(not oracle.consume_pet_battle("wrong_pet", engine.match_id), "pet receipt rejects changed pet identity")
		_check(not recovery.begin(engine, recovery.context), "new launch cannot overwrite pending match")
		_check(not recovery.admit_without_recovery(engine, catalog, recovery.context), "unsaved-build admission cannot bypass an existing session")
		var old_store: RefCounted = recovery.store
		recovery.store = FailedStore.new()
		var menu := Menu.new()
		menu.match_state = engine
		menu._recovery = recovery
		menu._status = Label.new()
		var view := NoticeView.new()
		add_child(view)
		menu._overlay = view
		menu._on_recovery_changed()
		await get_tree().process_frame
		_check(menu._recovery_blocked and not view.message.is_empty(), "checkpoint failure closes local action gate and explains retry")
		var before_revision: int = engine.revision
		menu._on_action({"type": "end_turn"})
		_check(engine.revision == before_revision, "blocked local input cannot advance authoritative state")
		menu._overlay = null
		menu._status.free()
		menu.free()
		view.queue_free()
		recovery.store = old_store
		_check(recovery.save(engine), "failed checkpoint remains retryable")
		var owner := MenuOwner.new()
		owner.catalog = catalog
		owner.collection.configure(catalog)
		owner._recovery = Recovery.new()
		owner._menu = Control.new()
		owner._profile_bar = ProfileBar.new()
		owner.add_child(owner._menu)
		owner.add_child(owner._profile_bar)
		add_child(owner)
		owner._status = Label.new()
		owner.add_child(owner._status)
		_check(owner._recovery.load_pending(), "discard fixture binds pending session")
		owner._confirm_discard_session()
		var stale_dialog: StyledConfirmDialog
		for child: Node in owner.get_children():
			if child is StyledConfirmDialog: stale_dialog = child
		_check(stale_dialog != null, "discard requires an explicit dialog")
		owner._recovery = Recovery.new()
		_check(owner._recovery.load_pending(), "replacement coordinator loads current session")
		if stale_dialog != null: stale_dialog.confirmed.emit()
		_check(owner._recovery.load_pending() and not owner._recovery.session.is_empty(), "confirmation cannot discard through a replaced profile coordinator")
		_check(owner._status.text.contains("Reopen"), "stale discard asks to reopen instead of changing saved state")
		var previous_binding: Dictionary = owner._capture_recovery_confirmation()
		_check(owner._recovery.save(engine) and owner._recovery_confirmation_current(previous_binding), "unchanged checkpoint preserves confirmation revision")
		_check(engine.end_turn(engine.turn, 0), "new accepted turn changes the recovery payload")
		_check(owner._recovery.save(engine), "changed checkpoint advances the session revision")
		_check(not owner._recovery_confirmation_current(previous_binding), "same coordinator rejects confirmation for an older session revision")
		await get_tree().process_frame
		owner._resume_saved_match()
		_check(owner._recovery_restoring and not owner._can_start_recoverable_match(), "in-flight resume blocks a new match")
		var resume_generation: int = owner._recovery_restore_generation
		owner._resume_saved_match()
		_check(owner._recovery_restore_generation == resume_generation, "duplicate Resume cannot start another replay")
		owner._cancel_recovery_restore()
		await get_tree().process_frame
		await get_tree().process_frame
		_check(owner._overlay == null and owner._recovery.load_pending() and not owner._recovery.session.is_empty(), "canceling Resume preserves saved match without mounting partial battle")
		await owner._resume_saved_match()
		_check(owner._overlay != null and owner.match_state.match_id == fixture.match, "menu resume mounts the recovered live battle")
		if owner._overlay != null:
			owner._overlay.request_system_pause()
			await get_tree().process_frame
			await get_tree().process_frame
			_check(owner._overlay.is_match_paused(), "resumed battle supports local pause")
			var save_button: Button
			for extra: Control in owner._overlay._pause_overlay._extras:
				if extra is Button and extra.text == "Save and Return": save_button = extra
			_check(save_button == null, "pause has no redundant Save and Return")
			_check(owner._overlay != null and owner._recovery.load_pending() and not owner._recovery.session.is_empty(), "system pause preserves the recoverable live match")
		owner.queue_free()
		await get_tree().process_frame
		var restored := Match.new()
		var again := Recovery.new()
		_check(again.restore(restored, catalog), "save and resume retains live engine")
		_check(restored.disconnect_side(0), "restored native state accepts next authoritative command")
		_check(again.save(restored), "terminal state durable before settlement")
		var rewards := Rewards.new()
		rewards.configure(restored, 0, 1, false, again.context.opponent_ids)
		rewards.settle()
		_check(rewards.flush(), "explicit terminal exit commits rewards")
		var money_before := CurrencyMgr.get_currency(Oracle.CURRENCY_ID)
		var duplicate := Match.new()
		var last := Recovery.new()
		_check(last.restore(duplicate, catalog), "terminal recovery available before tombstone")
		var duplicate_rewards := Rewards.new()
		duplicate_rewards.configure(duplicate, 0, 1, false, last.context.opponent_ids)
		var settled: Dictionary = duplicate_rewards.settle()
		_check(not bool(settled.get("fresh", true)) and CurrencyMgr.get_currency(Oracle.CURRENCY_ID) == money_before, "existing reward receipt prevents duplicate settlement")
		_check(last.retire_if_settled(duplicate), "confirmed terminal receipt retires session")
		_check(last.load_pending() and last.session.is_empty(), "retirement hides prior live generations")
		var unsaved_context := {"mode": "quickplay", "entry_cost": 0, "level": 0, "pet_id": "", "opponent_ids": [], "opponent_name": "Practice"}
		_check(last.admit_without_recovery(duplicate, catalog, unsaved_context), "explicit unsaved build path retains ordinary admission")
		_check(last.load_pending() and last.session.is_empty(), "unsaved build admission creates no misleading recovery record")
		ProfileMgr.create_profile("Foreign session profile", "res://icons_tcg/data/test/test_player_deck.tres")
		_check(not last.save(duplicate), "profile switch prevents stale coordinator writes")
	_finish(writing)

func _finish(writing: bool) -> void:
	print("ELEMENTS SESSION %s: %s (%d failures)" % ["WRITE" if writing else "RESTART", "PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
