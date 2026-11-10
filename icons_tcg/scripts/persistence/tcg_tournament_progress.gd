extends RefCounted
## Profile-bound bracket state; terminal after-images join the existing profile journal.
const JSONStore = preload("res://shared/util/profile_json.gd")
const Codec = preload("res://icons_tcg/scripts/persistence/tcg_tournament_snapshot_codec.gd")
const Store = preload("res://shared/persistence/active_session_store.gd")
const Campaign = preload("res://icons_tcg/scripts/persistence/tcg_campaign_rewards.gd")
const FILE := "tcg_tournament_run.json"
const VERSION := 1

static func _fail(message: String, code: int = ERR_INVALID_DATA) -> Dictionary:
	return {"error":code,"message":message,"found":false}

static func _id(value: Variant) -> bool:
	if not value is String or value.is_empty() or value.length()>128:return false
	for ch: String in value:
		if not "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-".contains(ch):return false
	return true

static func _integer(value: Variant, minimum: int = 0) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and value==floor(value) and value>=minimum and value<=2147483647

static func valid_ref(value: Variant) -> bool:
	return value is Dictionary and value.size()==5 and value.get("version")==VERSION and _id(value.get("run_id")) and _id(value.get("match_id")) and _id(value.get("session")) and _integer(value.get("revision"),1) and value.session==value.run_id+"-"+value.match_id

static func valid_launch(launch: Dictionary) -> bool:
	if launch.has("terminal"):
		var terminal: Variant=launch.terminal
		if not terminal is Dictionary or terminal.get("version")!=2 or not terminal.get("tournament_transition") is Dictionary or not valid_ref(terminal.tournament_transition.get("ref")) or not launch.get("tournament") is Dictionary or JSONStore._checksum(terminal.tournament_transition.ref)!=JSONStore._checksum(launch.tournament):return false
	var campaign: Variant=launch.get("campaign")
	return valid_ref(launch.get("tournament")) and campaign is Dictionary and campaign.get("tier") in ["tournament","xl_tournament"] and _integer(campaign.get("season")) and int(campaign.season) in StatsMgr.CAMPAIGN_SEASONS and _integer(campaign.get("faction")) and int(campaign.faction) in Constants.GuildFaction.values() and campaign.get("multiplier")==7.5 and launch.get("seed") is String and launch.seed.is_valid_int() and launch.seed.to_int()>0 and launch.seed.to_int()<=2147483647 and _integer(launch.get("ai_mode")) and int(launch.ai_mode) in Constants.AIPersonalityMode.values()

static func encode(record: Dictionary) -> Dictionary:
	return {"version":VERSION,"record":record,"checksum":JSONStore._checksum(record)}

static func validate(record: Variant, restore: bool = true) -> Dictionary:
	if not ProfileMgr.has_profile() or not record is Dictionary or record.size()!=9 or record.get("version")!=VERSION or record.get("profile")!=str(ProfileMgr.get_profile_id()) or not _id(record.get("run_id")) or not _integer(record.get("revision"),1) or record.get("phase") not in ["bracket","match","complete","abandoned"] or not record.get("bracket") is Dictionary or not record.get("context") is Dictionary or not record.get("launch") is Dictionary or not record.get("completed") is Dictionary:
		return _fail("Tournament run identity or schema is unsupported; saved data is preserved.")
	if not Store.copy_plain(record).ok or JSON.stringify(record).to_utf8_buffer().size()>Store.MAX_BYTES:return _fail("Tournament run exceeds the plain-data contract.")
	var context: Dictionary=record.context
	if context.size()!=3 or not context.get("campaign") is Dictionary or not context.get("bounty") is String or not context.get("season_filter") is Array:return _fail("Tournament campaign context is malformed.")
	var campaign: Dictionary=context.campaign
	if campaign.size()!=3 or campaign.get("tier") not in ["tournament","xl_tournament"] or not _integer(campaign.get("season")) or int(campaign.season) not in StatsMgr.CAMPAIGN_SEASONS or campaign.get("multiplier")!=7.5:return _fail("Tournament reward policy is unsupported.")
	if context.bounty.length()>256 or restore and not context.bounty.is_empty() and CardDatabase.get_card(StringName(context.bounty))==null:return _fail("Tournament bounty content is unavailable.")
	for season: Variant in context.season_filter:
		if not _integer(season) or int(season) not in Constants.Season.values():return _fail("Tournament season is unsupported.")
	if record.completed.size()>64:return _fail("Tournament transition history exceeds the bracket bound.")
	for key: Variant in record.completed:
		if not _id(key) or not record.completed[key] is String or record.completed[key].length()!=64:return _fail("Tournament transition marker is malformed.")
	if record.phase=="match":
		if not valid_launch(record.launch) or record.launch.tournament.run_id!=record.run_id or int(record.launch.tournament.revision)!=int(record.revision) or not record.launch.get("seed") is String or not record.launch.seed.is_valid_int() or record.launch.seed.to_int()<=0 or record.launch.seed.to_int()>2147483647 or not _integer(record.launch.get("ai_mode")) or int(record.launch.ai_mode) not in Constants.AIPersonalityMode.values():return _fail("Tournament active match admission is malformed.")
	elif not record.launch.is_empty():return _fail("Non-active tournament retains an unexpected match admission.")
	if restore:
		var restored:=Codec.new().restore(record.bracket)
		if not restored.get("ok",false):return _fail(str(restored.get("error","Tournament bracket cannot restore.")))
		if record.phase=="match" and str(restored.run.next_player_match().get("id",""))!=record.launch.tournament.match_id:return _fail("Active match is not the next bracket match.")
		if record.phase=="bracket" and restored.run.is_player_finished() or record.phase=="complete" and not restored.run.is_player_finished():return _fail("Tournament phase and completed bracket disagree.")
		return {"error":OK,"record":record,"run":restored.run}
	return {"error":OK,"record":record}

static func read_current() -> Dictionary:
	if not ProfileMgr.has_profile():return {"error":OK,"found":false}
	var scope:=ProfileMgr.get_profile_dir()
	var recovered:=JSONStore.recover(scope)
	if recovered!=OK:return _fail("Tournament profile transaction could not recover.",recovered)
	var probe:=FileAccess.open(scope.path_join(FILE),FileAccess.READ) if FileAccess.file_exists(scope.path_join(FILE)) else null
	if probe!=null and probe.get_length()>Store.MAX_BYTES:return _fail("Tournament run exceeds its file bound.")
	var loaded:=JSONStore.read(scope.path_join(FILE),{"version":VERSION})
	if loaded.error!=OK:return _fail("Tournament run file cannot be read; preserved.",loaded.error)
	if loaded.data.get("version")!=VERSION:return _fail("Tournament run version is unsupported.")
	if not loaded.data.has("record"):
		return {"error":OK,"found":false} if loaded.data.size()==1 else _fail("Malformed tournament tombstone.")
	if loaded.data.size()!=3 or not loaded.data.record is Dictionary or loaded.data.get("checksum")!=JSONStore._checksum(loaded.data.record):return _fail("Tournament run checksum differs; preserved.",ERR_FILE_CORRUPT)
	var checked:=validate(loaded.data.record,loaded.data.record.get("phase") in ["bracket","match"])
	if checked.error!=OK:return checked
	checked["found"]=checked.record.phase in ["bracket","match"]
	return checked

static func _write(record: Dictionary, previous: Dictionary) -> Dictionary:
	if not Store.copy_plain(record).ok:return _fail("Tournament contains unsupported values.")
	record=JSON.parse_string(JSON.stringify(record))
	var current:=read_current()
	if current.error!=OK:return current
	if JSONStore._checksum(current.get("record",{}))!=JSONStore._checksum(previous):return _fail("Tournament changed since it was read.",ERR_BUSY)
	var checked:=validate(record)
	if checked.error!=OK:return checked
	var error:=JSONStore.write(ProfileMgr.get_profile_path(FILE),encode(record))
	if error!=OK:return _fail("Tournament write failed; retry without replacing the run.",error)
	checked["found"]=record.phase in ["bracket","match"]
	return checked

static func start(run: TournamentRun, context: Dictionary) -> Dictionary:
	var current:=read_current()
	if current.error!=OK:return current
	if current.get("found",false):return _fail("Resume or explicitly abandon the current tournament first.",ERR_BUSY)
	var snapshot:=Codec.new().snapshot(run)
	if not snapshot.get("ok",false):return _fail(str(snapshot.get("error","Tournament cannot be saved.")))
	var record:={"version":VERSION,"profile":str(ProfileMgr.get_profile_id()),"run_id":"trun-"+Crypto.new().generate_random_bytes(16).hex_encode(),"revision":int(current.get("record",{}).get("revision",0))+1,"phase":"bracket","bracket":snapshot.state,"context":context.duplicate(true),"launch":{},"completed":{}}
	return _write(record,current.get("record",{}))

static func begin_match(run_id: String, launch: Dictionary, ai_mode: int) -> Dictionary:
	var current:=read_current()
	if current.error!=OK:return current
	if not current.get("found",false) or current.record.run_id!=run_id:return _fail("Tournament identity changed.",ERR_BUSY)
	if current.record.phase=="match":return current
	var match_data: Dictionary=current.run.next_player_match()
	if match_data.is_empty():return _fail("Tournament has no pending player match.")
	var record: Dictionary=current.record.duplicate(true)
	record.revision+=1;record.phase="match"
	var ref:={"version":VERSION,"run_id":run_id,"match_id":str(match_data.id),"revision":int(record.revision),"session":run_id+"-"+str(match_data.id)}
	record.launch=launch.duplicate(true);record.launch["tournament"]=ref
	record.launch["ai_mode"]=ai_mode;record.launch["seed"]=str(1+((run_id+str(match_data.id)).hash()&0x7ffffffe))
	return _write(record,current.record)

static func _launch_only(context: Dictionary) -> Dictionary:
	var launch:=context.duplicate(true)
	launch.erase("forfeit")
	return launch

static func check_match(context: Dictionary, session: String) -> Dictionary:
	if not valid_ref(context.get("tournament")) or context.tournament.session!=session:return _fail("Tournament match/session identity differs.")
	var current:=read_current()
	if current.error!=OK:return current
	if not current.get("found",false) or current.record.phase!="match" or current.record.run_id!=context.tournament.run_id or int(current.record.revision)!=int(context.tournament.revision) or JSONStore._checksum(current.record.launch)!=JSONStore._checksum(_launch_only(context)):return _fail("Tournament match context is stale or mismatched.",ERR_BUSY)
	return current

static func freeze(context: Dictionary, session: String, manager: TCGMatchManager, terminal: Dictionary, cards: Array, eligible: bool) -> Dictionary:
	var current:=check_match(context,session)
	if current.error!=OK:return current
	var run: TournamentRun=current.run
	var match_id:=StringName(str(context.tournament.match_id))
	var forfeited:=bool(context.get("forfeit",false)) or not eligible
	run.report_player_result(match_id,terminal.result=="victory" and not forfeited)
	var snapshot:=Codec.new().snapshot(run)
	if not snapshot.get("ok",false):return _fail(str(snapshot.get("error","Tournament transition cannot be frozen.")))
	var after: Dictionary=current.record.duplicate(true)
	after.revision+=1;after.phase="abandoned" if forfeited else ("complete" if run.player_won_tournament() or run.player_eliminated() else "bracket")
	after.bracket=snapshot.state;after.launch={}
	var champion:=run.player_won_tournament() and eligible and not forfeited
	terminal.version=2
	terminal.postgame={"tournament":true,"champion":champion};terminal.reward=maxi(roundi(int(terminal.reward)*7.5),0) if champion else 0
	terminal.spins=Campaign.freeze(session,context.campaign,cards,Campaign.TABLES.TOURNAMENT_TIER,StringName(current.record.context.bounty),run.player_came_through_losers()) if champion else []
	if champion or run.player_eliminated() or forfeited:terminal.campaign=context.campaign.duplicate(true)
	var marker:=JSONStore._checksum({"before":JSONStore._checksum(current.record),"after":JSONStore._checksum(after),"result":terminal.result,"session":session})
	after.completed[session]=marker
	terminal["tournament_transition"]={"version":VERSION,"ref":context.tournament.duplicate(true),"before":JSONStore._checksum(current.record),"marker":marker,"result":str(terminal.result),"after":after}
	return {"error":OK,"terminal":terminal,"run":run}

static func valid_transition(value: Variant, session: String = "") -> bool:
	if not value is Dictionary or value.size()!=6 or value.get("version")!=VERSION or not valid_ref(value.get("ref")) or not value.get("before") is String or value.before.length()!=64 or value.get("result") not in ["victory","defeat"] or not value.get("marker") is String or value.marker.length()!=64:return false
	if not session.is_empty() and value.ref.session!=session:return false
	var after: Variant=value.get("after")
	if not after is Dictionary:return false
	var unsigned: Dictionary=after.duplicate(true)
	if not unsigned.get("completed") is Dictionary:return false
	unsigned.completed.erase(value.ref.session)
	var expected:=JSONStore._checksum({"before":value.before,"after":JSONStore._checksum(unsigned),"result":value.result,"session":value.ref.session})
	if expected!=value.marker:return false
	var checked:=validate(value.get("after"))
	return checked.error==OK and checked.record.run_id==value.ref.run_id and int(checked.record.revision)==int(value.ref.revision)+1 and checked.record.phase!="match" and checked.record.completed.get(value.ref.session)==value.marker

static func prepare_transaction(terminal: Dictionary, session: String, documents: Dictionary, replayed: bool = false) -> Dictionary:
	var value: Variant=terminal.get("tournament_transition")
	if not valid_transition(value,session):return _fail("Tournament transition identity is invalid.")
	var current:=read_current()
	if current.error!=OK:return current
	if replayed:
		return {"error":OK} if current.get("record",{}).get("run_id")==value.ref.run_id and current.record.completed.get(session)==value.marker else _fail("Tournament and settlement receipts disagree.")
	if JSONStore._checksum(current.get("record",{}))!=value.before or current.record.get("run_id")!=value.ref.run_id or int(current.record.revision)!=int(value.ref.revision):return _fail("Tournament advancement is stale; run preserved.",ERR_BUSY)
	if value.result!=terminal.result or value.ref.match_id!=str(current.run.next_player_match().get("id","")):return _fail("Tournament result does not belong to its active match.")
	var before_run: TournamentRun=current.run
	before_run.report_player_result(StringName(value.ref.match_id),terminal.result=="victory" and value.after.phase!="abandoned")
	var expected:=Codec.new().snapshot(before_run)
	if not expected.get("ok",false) or JSONStore._checksum(expected.state)!=JSONStore._checksum(value.after.bracket):return _fail("Tournament advancement differs from the accepted result.")
	var champion: bool=before_run.player_won_tournament() and terminal.eligible and value.after.phase!="abandoned"
	var expected_phase: String="complete" if before_run.is_player_finished() else "bracket"
	if value.after.phase!="abandoned" and value.after.phase!=expected_phase:return _fail("Tournament result phase is inconsistent.")
	if value.after.phase=="abandoned" and terminal.eligible and terminal.result=="victory":return _fail("A qualified victory cannot abandon the run.")
	if terminal.get("postgame",{}).get("champion")!=champion or champion and terminal.get("spins",[]).size()!=10:return _fail("Championship entitlement disagrees with bracket outcome.")
	if terminal.has("campaign") and JSONStore._checksum(terminal.campaign)!=JSONStore._checksum(current.record.launch.campaign):return _fail("Tournament Campaign context differs from its admission.")
	var previous: Dictionary=current.record.duplicate(true)
	previous.revision+=1;previous.phase=value.after.phase;previous.bracket=value.after.bracket;previous.launch={};previous.completed[session]=value.marker
	if JSONStore._checksum(previous)!=JSONStore._checksum(value.after):return _fail("Tournament after-image changed unrelated run data.")
	documents[FILE]=encode(value.after)
	return {"error":OK}

static func abandon(run_id: String, expected_revision: int = -1) -> Dictionary:
	var current:=read_current()
	if current.error!=OK:return current
	if not current.get("found",false) or current.record.run_id!=run_id or current.record.phase!="bracket" or expected_revision>=0 and int(current.record.revision)!=expected_revision:return _fail("Resume the active match before forfeiting this run.")
	var record: Dictionary=current.record.duplicate(true)
	record.revision+=1;record.phase="abandoned"
	return _write(record,current.record)
