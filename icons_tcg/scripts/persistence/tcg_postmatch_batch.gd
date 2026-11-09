extends RefCounted
## Profile-bound pending result for matches without an active-engine recovery session.
## A frozen plan is durable before presentation; only completion/background/exit changes profile rewards.
const JSONStore = preload("res://shared/util/profile_json.gd")
const Settlement = preload("res://icons_tcg/scripts/persistence/tcg_match_settlement.gd")
const Reels = preload("res://icons_tcg/scripts/persistence/tcg_campaign_rewards.gd")
const FILE := "tcg_pending_rewards.json"
var profile_id := str(ProfileMgr.get_profile_id())
var session_id := "postgame-" + Crypto.new().generate_random_bytes(16).hex_encode()
var terminal: Dictionary = {}
var presentation: Dictionary = {}
var index := 0
var error := ""

func is_current() -> bool:
	return ProfileMgr.has_profile() and str(ProfileMgr.get_profile_id()) == profile_id

static func read_current() -> Dictionary:
	if not ProfileMgr.has_profile(): return {"error": OK, "found": false}
	var scope := ProfileMgr.get_profile_dir()
	var recovered := JSONStore.recover(scope)
	if recovered != OK: return {"error": recovered, "found": false}
	var loaded := JSONStore.read(scope.path_join(FILE), {"version": 1})
	if loaded.error != OK: return {"error": loaded.error, "found": false}
	var data: Dictionary = loaded.data
	if data.get("version") != 1: return {"error": ERR_FILE_CORRUPT, "found": false}
	if not data.has("terminal"): return {"error": OK, "found": false}
	if data.get("profile") != str(ProfileMgr.get_profile_id()) or not data.get("session") is String or data.session.is_empty() or not data.terminal is Dictionary or not Settlement.valid_terminal(data.terminal) or not data.get("presentation") is Dictionary:
		return {"error": ERR_FILE_CORRUPT, "found": false}
	var view: Dictionary = data.presentation
	for key: String in ["player_guild", "opponent_guild", "turns", "tier", "season"]:
		if not (view.get(key) is int or view.get(key) is float) or view[key] != floor(view[key]): return {"error": ERR_FILE_CORRUPT, "found": false}
	if not view.get("campaign") is bool or int(view.tier) not in range(5) or int(view.turns) < 0: return {"error": ERR_FILE_CORRUPT, "found": false}
	return {"error": OK, "found": true, "data": data}

func stage() -> bool:
	if not is_current() or not Settlement.valid_terminal(terminal): return _fail("The reward plan is invalid or belongs to another profile.")
	var pending := read_current()
	if pending.error != OK: return _fail("Pending rewards could not be read; the saved file is preserved.")
	if pending.found:
		return true if pending.data.session == session_id and JSONStore._checksum(pending.data.terminal) == JSONStore._checksum(terminal) and JSONStore._checksum(pending.data.presentation) == JSONStore._checksum(presentation) else _fail("Finish the previous match rewards before starting another match.")
	var status := JSONStore.write(ProfileMgr.get_profile_path(FILE), {"version": 1, "profile": profile_id, "session": session_id, "terminal": terminal, "presentation": presentation})
	return true if status == OK else _fail("The pending reward plan could not be saved. Retry to preserve these rewards.")

func restore(data: Dictionary) -> bool:
	profile_id = str(data.get("profile", "")); session_id = str(data.get("session", ""))
	terminal = data.get("terminal", {}).duplicate(true); presentation = data.get("presentation", {}).duplicate(true)
	if not is_current() or not Settlement.valid_terminal(terminal): return _fail("The saved reward plan is unsupported.")
	var status: Dictionary = CurrencyMgr.profile_transaction_status("tcg-match:v1:" + session_id, profile_id, str(terminal.currency_id))
	if status.error != OK: return _fail("Reward receipts could not recover.")
	if status.applied:
		var progress := Reels.progress(profile_id, session_id, terminal)
		if progress.error != OK: return _fail("Reward receipts disagree; files are preserved.")
		index = int(progress.claimed)
	return true

func claim() -> Dictionary:
	if not is_current() or remaining() <= 0: return {}
	var spin: Dictionary = terminal.spins[index]
	index += 1
	return Reels.view(spin)

func remaining() -> int:
	return maxi(0, terminal.get("spins", []).size()-index)

func flush() -> bool:
	if not is_current(): return _fail("Switch back to the match profile to finish its rewards.")
	var result := Settlement.settle(profile_id, session_id, terminal, index)
	if result.error != OK: return _fail(str(result.get("message", "Rewards could not be saved. Retry.")))
	if remaining() == 0:
		var pending := read_current()
		if pending.error != OK: return _fail("Rewards are committed, but recovery could not close. Retry.")
		if pending.found and pending.data.session != session_id: return _fail("Another pending reward plan replaced this screen.")
		if pending.found and JSONStore.write(ProfileMgr.get_profile_path(FILE), {"version": 1}) != OK: return _fail("Rewards are committed. Retry to close recovery.")
	error = ""
	return true

func source(finish: Callable = Callable()) -> Dictionary:
	return {"spin": claim, "spins": remaining(), "award_card": func(_card: CardDefinition): return true,
		"guard": is_current, "finish": finish if finish.is_valid() else flush}

func _fail(message: String) -> bool:
	error = message
	return false
