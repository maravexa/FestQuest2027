extends Node
const Store = preload("res://shared/persistence/active_session_store.gd")
const Writer = preload("res://shared/persistence/async_session_writer.gd")
const Codec = preload("res://icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd")
func _ready() -> void:
	var root := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root + "/"):
		AudioMgr.request_quit(2)
		return
	var deck := DeckDefinition.new()
	for i in 30: deck.card_ids.append(&"tf_scraphopper" if i % 2 == 0 else &"il_royal_guard")
	var manager := TCGMatchManager.new()
	manager.setup_match(deck, deck, AIPersonality.new(), [], false, 314159)
	manager.player_goes_first = true
	manager.start_match()
	var snapshot: Dictionary = Codec.new().snapshot(manager)
	if not snapshot.get("ok", false):
		push_error(str(snapshot))
		manager.free()
		AudioMgr.request_quit(1)
		return
	var store := Store.new("benchmark", "user://benchmark/", "tcg")
	var asynchronous := "--async" in OS.get_cmdline_user_args()
	var writer := Writer.new("benchmark", "user://benchmark/", "tcg")
	var submission_costs: Array[int] = []
	var serviced_frames := 0
	var costs: Array[int] = []
	var revision := 0
	for i in 12:
		var started := Time.get_ticks_usec()
		var saved: Dictionary
		if asynchronous:
			writer.submit("run", snapshot.state, {"sample": i}, revision)
			submission_costs.append(Time.get_ticks_usec() - started)
			while not writer.is_ready():
				await get_tree().process_frame
				serviced_frames += 1
			saved = writer.finish()
		else:
			saved = store.commit("run", snapshot.state, {"sample": i}, revision)
		costs.append(Time.get_ticks_usec() - started)
		if saved.error != OK:
			push_error(str(saved))
			manager.free()
			AudioMgr.request_quit(1)
			return
		revision = int(saved.revision)
	costs.sort()
	var sum := 0
	for cost in costs: sum += cost
	print("ACTIVE SESSION STORAGE BENCH bytes=%d samples=%d mean_usec=%d p50_usec=%d max_usec=%d" % [JSON.stringify(snapshot.state).to_utf8_buffer().size(), costs.size(), sum / costs.size(), costs[costs.size() / 2], costs.back()])
	if asynchronous:
		submission_costs.sort()
		var submission_sum := 0
		for cost in submission_costs: submission_sum += cost
		print("ACTIVE SESSION ASYNC SUBMIT mean_usec=%d p50_usec=%d max_usec=%d serviced_frames=%d" % [submission_sum / submission_costs.size(), submission_costs[submission_costs.size() / 2], submission_costs.back(), serviced_frames])
	writer.close()
	manager.free()
	AudioMgr.request_quit(0)
