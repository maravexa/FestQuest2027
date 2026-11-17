extends Node
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Store = preload("res://shared/util/profile_json.gd")
var failures := 0
var events: Array = []
func check(ok: bool, label: String) -> void:
 print(("PASS " if ok else "FAIL ") + label)
 if not ok: failures += 1
func frames() -> void:
 for _i: int in 8: await get_tree().process_frame
func _ready() -> void:
 if not Guard.require_isolated("Core achievement restart"): AudioMgr.request_quit(2); return
 run.call_deferred()
func run() -> void:
 AchievementMgr.achievement_unlocked.connect(func(id: StringName, _title: String, _description: String) -> void: events.append(str(id)))
 var phase := "prepare"
 if "--recover" in OS.get_cmdline_user_args(): phase = "recover"
 if "--verify" in OS.get_cmdline_user_args(): phase = "verify"
 if phase == "prepare":
  ProfileMgr.create_profile("Core restart", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
  var owner := str(ProfileMgr.get_profile_id())
  var blocker := ProfileMgr.get_profile_path(AchievementMgr.ACHIEVEMENTS_FILE)+".tmp"
  DirAccess.make_dir_recursive_absolute(blocker)
  check(CurrencyMgr.apply_profile_transaction("restart-earned:v1",1000,{},owner,false,false,"Qualified result","icons_and_minions","doubloons",1000)==OK,"qualified wallet commits before interrupted achievement write")
  await frames()
  check(CurrencyMgr.get_gameplay_doubloons()==1000 and not AchievementMgr.is_unlocked(&"core_earn_1000") and events.is_empty(),"interrupted unlock cannot publish or lose earned credit")
  check(Store.write("user://core-achievement-restart.json",{"profile":owner,"balance":CurrencyMgr.get_doubloons_raw()})==OK,"restart oracle retained")
 else:
  var fixture: Dictionary = Store.read("user://core-achievement-restart.json").data
  check(ProfileMgr.switch_profile(fixture.profile),"restart restores owner")
  await frames()
  var path := ProfileMgr.get_profile_path(AchievementMgr.ACHIEVEMENTS_FILE)
  if phase == "recover":
   check(not AchievementMgr.is_unlocked(&"core_earn_1000") and events.is_empty(),"blocked startup cannot announce an uncommitted unlock")
   DirAccess.remove_absolute(path+".tmp")
   AchievementMgr.check_all()
   check(AchievementMgr.is_unlocked(&"core_earn_1000") and events.count("core_earn_1000")==1,"retry commits and announces exactly once")
   ProfileMgr.set_profile_picture(&"achievement:core_earn_1000")
  else:
   check(AchievementMgr.is_unlocked(&"core_earn_1000") and events.is_empty(),"later startup reads durable unlock without re-announcing")
   check(ProfileMgr.get_profile_picture()==&"achievement:core_earn_1000" and ProfileMgr.get_picture_source_texture(ProfileMgr.get_profile_picture())!=null,"earned avatar survives restart")
  AchievementMgr.check_all()
  check(CurrencyMgr.apply_profile_transaction("restart-earned:v1",1000,{},fixture.profile,false,false,"Qualified result","icons_and_minions","doubloons",1000)==OK,"same receipt remains retryable")
  check(CurrencyMgr.get_gameplay_doubloons()==1000 and CurrencyMgr.get_doubloons_raw()==int(fixture.balance),"restart and retries preserve exact balance and earned total")
  check(events.count("core_earn_1000")== (1 if phase=="recover" else 0),"repeated checks cannot duplicate notification")
 print("CORE ACHIEVEMENTS RESTART %s: %s (%d failures)" % [phase.to_upper(),"PASS" if failures==0 else "FAIL",failures])
 AudioMgr.request_quit(0 if failures==0 else 1)
