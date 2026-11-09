extends Node
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Progression = preload("res://mods/iconic_elements/scripts/progression_policy.gd")
const Chart = preload("res://shared/ui/charts/score_history_chart.gd")
const Accounts = preload("res://shared/ui/currency_accounts.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
var checks := 0
var failures := 0
func check(ok: bool, text: String) -> void:
 checks += 1
 print(("PASS " if ok else "FAIL ")+text)
 if not ok: failures += 1
func frames(n := 8) -> void:
 for i in n: await get_tree().process_frame
func _ready() -> void:
 if not Guard.require_isolated("Android bug regression"): AudioMgr.request_quit(2); return
 run.call_deferred()
func popup_of(host: Node) -> StyledConfirmDialog:
 for child: Node in host.get_children():
  if child is StyledConfirmDialog: return child
 return null
func capture(name: String) -> void:
 if DisplayServer.get_name() == "headless": return
 for arg: String in OS.get_cmdline_user_args():
  if arg.begins_with("--capture-dir="):
   var path := arg.trim_prefix("--capture-dir="); DirAccess.make_dir_recursive_absolute(path)
   await RenderingServer.frame_post_draw
   get_viewport().get_texture().get_image().save_png(path.path_join(name+".png"))
func resize_to(extent: Vector2i) -> void:
 get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
 get_window().content_scale_size = Vector2i.ZERO
 get_window().size = extent
 await frames(15)
func run() -> void:
 ProfileMgr.create_profile("Android fixes", "res://icons_tcg/data/test/test_player_deck.tres")
 for ability: String in ["losecharge", "blockwithcharge"]:
  for amount: int in [3,2,1,0]:
   var text := Adapter.stats_bbcode({"kind":"shield","presentation_equipment":true,"charges":amount,"skills":{"auto":ability}})
   check(text.contains("%dx"%amount),"shield %s displays native %d, including terminal zero"%[ability,amount])
 var old := Progression.initial(); old.erase("quest_times")
 check(Progression.valid(old),"legacy progression without dates stays valid")
 var bad := old.duplicate(true); bad.quest_times={"0":{"unlocked_at":-1}}
 check(not Progression.valid(bad),"invalid quest time rejected")
 var catalog := Catalog.new(); catalog.rebuild(CardDatabase.get_all_cards())
 var collection := Collection.new(); collection.configure(catalog); check(collection.choose_starter(6)==OK,"starter commits initial quest unlock")
 var initial := collection.progression_state()
 check(int(initial.quest_times["0"].unlocked_at)>0,"new profile records first quest unlock")
 collection._state.progression.wins["0"]=1
 check(collection._write(collection._state)==OK,"fixture records prerequisite through persistence")
 check(collection.claim_quest()==OK,"quest claim commits completion and next unlock together")
 check(collection.load_profile(),"quest dates reload")
 var progress := collection.progression_state()
 check(progress.quest==1 and progress.quest_times["0"].completed_at>0 and progress.quest_times["1"].unlocked_at==progress.quest_times["0"].completed_at,"quest dates survive disk reload")
 var balance := CurrencyMgr.get_currency(Collection.CURRENCY_ID)
 check(collection.claim_quest()==ERR_UNAVAILABLE and CurrencyMgr.get_currency(Collection.CURRENCY_ID)==balance,"repeated claim does not duplicate quest payout")
 collection._state.progression.deck_improved=true
 check(collection._write(collection._state)==OK,"next quest prerequisite persisted")
 var blocker := ProfileMgr.get_profile_path(Collection.FILE_NAME)+".tmp"
 DirAccess.make_dir_recursive_absolute(blocker)
 check(collection.claim_quest()!=OK,"failed quest participant prevents claim")
 DirAccess.remove_absolute(blocker)
 check(collection.load_profile() and collection.progression_state().quest==2 and CurrencyMgr.get_currency(Collection.CURRENCY_ID)==balance+20,"prepared quest claim recovers reward and metadata together")
 var recovered := collection.progression_state()
 check(recovered.quest_times["1"].completed_at>0 and recovered.quest_times["2"].unlocked_at==recovered.quest_times["1"].completed_at,"recovered claim preserves recorded completion and next unlock")
 check(collection.load_profile() and CurrencyMgr.get_currency(Collection.CURRENCY_ID)==balance+20,"repeated recovery does not pay twice")
 # Opening old quests never fabricates dates or rewrites personal history.
 var legacy := collection._state.duplicate(true); legacy.progression.erase("quest_times")
 check(collection._write(legacy)==OK and collection.load_profile() and not collection.progression_state().has("quest_times"),"legacy dates remain unknown without migration writes")
 var menu := load("res://mods/iconic_elements/scenes/main_menu.tscn").instantiate() as Control
 add_child(menu); await frames(40)
 for extent: Vector2i in [Vector2i(1024,600),Vector2i(600,900),Vector2i(360,640)]:
  await resize_to(extent)
  menu._open_quests(); await frames(15)
  var popup := popup_of(menu)
  check(popup!=null,"quests popup opens")
  if popup!=null:
   check(popup._panel.get_global_rect().end.x<=extent.x+1 and popup._panel.get_global_rect().end.y<=extent.y+1 and popup._panel.global_position.x>=0 and popup._panel.global_position.y>=0,"quests panel contained "+str(extent))
   var active := popup.find_child("ActiveQuest2",true,false) as Control
   var completed := popup.find_child("CompletedQuest0",true,false) as Control
   check(active!=null and completed!=null and active.get_index()<completed.get_index(),"active quests precede completed list "+str(extent))
   check(active!=null and completed!=null and active.get_child(0).get_theme_color("font_color")==Color("e8c77c") and completed.get_child(0).get_theme_color("font_color")==Color("67d47a"),"quest status colors "+str(extent))
   check(completed!=null and completed.get_child(1).text.contains("Unknown"),"older quest times explicitly unknown")
   await capture("quests-%d"%extent.x)
   popup.queue_free(); await frames()
  menu._show_help(); await frames(15)
  popup=popup_of(menu)
  check(popup!=null,"help popup opens")
  if popup!=null:
   check(popup._panel.get_global_rect().end.y<=extent.y+1 and popup._panel.get_global_rect().end.x<=extent.x+1,"help panel contained "+str(extent))
   var body := popup.find_child("PopupBodyScroll",true,false) as ScrollContainer
   check(body!=null and str(body.get_child(0).text).contains("[b][color=#e8c77c]"),"help headings bold gold")
   await capture("help-%d"%extent.x)
   popup.queue_free(); await frames()
 menu.queue_free(); await frames()
 var chart := Chart.new(); chart.size=Vector2(900,360); chart.time_axis=true; add_child(chart)
 var data: Array=[]
 for i in 2000:
  data.append({"id":str(i),"count":1,"x_start":i+1,"x_end":i+1,"open":100+i,"close":101+i,"low":99+i,"high":102+i,"timestamp":1700000000+i*60})
 chart.set_entries(data)
 var grouped: Array=chart._aggregate_visible()
 var total := 0
 for row: Dictionary in grouped: total+=int(row.count)
 check(grouped.size()<50 and total==2000,"dense chart groups all observations into a bounded display")
 check(grouped[0].open==100 and grouped.back().close==2100 and grouped[0].low==99 and grouped.back().high==2101,"aggregate OHLC preserves endpoints and extrema")
 chart.view_start=1000*60; chart.view_end=1005*60
 check(chart._aggregate_visible().size()<=7,"zoom groups only selected time range")
 var bounds := chart._score_bounds(); var step: float = chart._y_tick
 check(is_zero_approx(fmod(bounds.x,step)) and is_zero_approx(fmod(bounds.y,step)),"visible Y bounds use round tick multiples")
 chart.reset_view()
 var plot:=chart._plot_rect(); var before:=chart.view_end-chart.view_start
 var range_events: Array=[]
 chart.range_selected.connect(func(a: float,b: float):range_events.append([a,b]))
 chart.select_range(Vector2(plot.position.x+plot.size.x*.25,100),Vector2(plot.position.x+plot.size.x*.75,100))
 check(is_equal_approx(chart.view_end-chart.view_start,before*.5) and range_events.size()==1 and range_events[0][0]>1700000000,"drag range preserves exact timestamp domain")
 check(data.size()==2000 and data[0].open==100,"display grouping never changes source observations")
 await resize_to(Vector2i(1024,600))
 chart.position=Vector2(64,120); chart.size=Vector2(896,360); chart.reset_view(); await frames()
 await capture("dense-line")
 chart.set_chart_type(&"candle"); await frames()
 await capture("dense-candles")
 chart.queue_free(); await frames()
 CurrencyMgr.add_doubloons(20,"Credit fixture","icons_and_minions")
 CurrencyMgr.spend_doubloons(3,"Debit [color=red] fixture","icons_and_minions")
 var screen := Accounts.new(); screen.configure({"currency_id":"doubloons","currency_label":"Doubloons"}); add_child(screen); await frames(12)
 check(screen._log.text.find("Debit")<screen._log.text.find("Credit"),"newest transaction first")
 check(screen._log.text.contains("[color=#e5484d]-3[/color]") and screen._log.text.contains("[color=#67d47a]+20[/color]") and not screen._log.text.contains("[color=red] fixture"),"only signed amounts colored; provenance escaped")
 check(screen.find_child("ScoreHistoryShell",true,false)!=null,"currency reuses score tracker shell")
 check(screen._date("2026-11-08T12:34:56Z")>0 and screen._date("2026-11-08T24:00:00")==-1,"exact UTC range input validates seconds")
 check(not screen._filter_note.visible and not screen.find_child("CurrencyRange",true,false).visible,"explanations and advanced filters do not crowd default view")
 for extent: Vector2i in [Vector2i(1024,600),Vector2i(600,900)]:
  await resize_to(extent); await frames(10)
  check(screen._accounts.size.x<=screen.size.x and screen._chart.get_global_rect().end.x<=extent.x+1,"currency controls contained "+str(extent))
  await capture("currency-%d"%extent.x)
 screen.queue_free(); await frames()
 var tracker := preload("res://mods/iconic_elements/scripts/score_tracker.gd").new()
 tracker.configure([],0,catalog); add_child(tracker); await frames()
 check(tracker.find_children("*","Button",true,false).filter(func(b):return b.text=="ACCOUNTS").is_empty(),"no duplicate accounts tab")
 tracker._select_history(true); await frames()
 check(tracker.get_node_or_null("CurrencyView")!=null,"currency tab opens unified tracker")
 tracker.get_node("CurrencyView").score_requested.emit(); await frames()
 check(tracker.get_node_or_null("CurrencyView")==null,"score tab returns without losing tracker")
 tracker.queue_free(); await frames()
 var radio:=preload("res://shared/ui/radio_dropdown.gd").new(); AudioMgr.play_music(&"menu",0); add_child(radio); await frames()
 for extent: Vector2i in [Vector2i(1024,600),Vector2i(600,900),Vector2i(360,640)]:
  await resize_to(extent); await frames(12)
  var footer:=radio._radio.find_child("RadioFooter",true,false) as Control
  var transport:=radio._radio.find_child("RadioTransport",true,false) as Control
  var selectors:=radio._radio.find_child("RadioSelectors",true,false) as Control
  check(footer!=null and transport!=null and selectors!=null,"radio controls available")
  if footer!=null and transport!=null and selectors!=null:
   check(absf(transport.get_global_rect().get_center().x-footer.get_global_rect().get_center().x)<3,"transport centered "+str(extent))
   check(not transport.get_global_rect().intersects(selectors.get_global_rect()) and selectors.get_global_rect().end.x<=extent.x+1,"radio selectors separate and contained "+str(extent))
   check(radio.frame.get_global_rect().encloses(selectors.get_global_rect()) and radio.frame.get_global_rect().end.y<=extent.y+1,"radio footer inside frame and viewport "+str(extent))
   check(radio._radio._palette_label.global_position.y>radio._radio._visualizer_label.global_position.y,"palette directly below visualizer")
   await capture("radio-%d"%extent.x)
 radio.queue_free(); await frames()
 print("ANDROID BUGS: %d checks; %d failures"%[checks,failures])
 AudioMgr.request_quit(0 if failures==0 else 1)
