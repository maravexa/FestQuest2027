extends Node
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const Battle = preload("res://mods/iconic_elements/scripts/battle_view.gd")
const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
const Oracle = preload("res://mods/iconic_elements/scripts/oracle_service.gd")
const Menu = preload("res://mods/iconic_elements/scripts/menu.gd")
const ModPopup = preload("res://mods/iconic_elements/scripts/popup.gd")
const Preview = preload("res://mods/iconic_elements/scripts/preview_controller.gd")
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Chart = preload("res://shared/ui/charts/score_history_chart.gd")
const Accounts = preload("res://shared/ui/currency_accounts.gd")
const Ledger = preload("res://shared/util/currency_ledger.gd")
const Clock = preload("res://shared/ui/radial_countdown.gd")
class SettledBattle extends Battle:
 func _show_opening_coin_flip() -> void: _coin_flip_presenting=false
var catalog: RefCounted
var checks:=0
var failures:=0
func check(ok: bool, text: String) -> void:
 checks+=1; print(("PASS " if ok else "FAIL ")+text)
 if not ok: failures+=1
func frames(n:=8) -> void:
 for index in n: await get_tree().process_frame
func _ready() -> void:
 if not Guard.require_isolated("Android round33"): get_tree().quit(2);return
 run.call_deferred()
func resize_to(extent: Vector2i) -> void:
 get_window().content_scale_mode=Window.CONTENT_SCALE_MODE_DISABLED;get_window().content_scale_size=Vector2i.ZERO;get_window().size=extent
 await frames(16)
func capture(name: String) -> void:
 if DisplayServer.get_name()=="headless":return
 for arg: String in OS.get_cmdline_user_args():
  if arg.begins_with("--capture-dir="):
   var path:=arg.trim_prefix("--capture-dir=");DirAccess.make_dir_recursive_absolute(path)
   await RenderingServer.frame_post_draw;get_viewport().get_texture().get_image().save_png(path.path_join(name+".png"))
func fresh(side:=0) -> RefCounted:
 var engine:=Match.new();var deck:Array=[];deck.resize(30);deck.fill("etg_v_1100")
 check(engine.start(catalog.cards,[deck,deck],[6,6],414,side),"native fixture starts")
 return engine
func spawn(engine: RefCounted,side: int,zone: String,code: int) -> void:
 check(engine.sandbox_edit({"operation":"spawn","side":side,"zone":zone,"code":code}),"spawn %d %s"%[code,zone])
func tap(at: Vector2) -> void:
 var press:=InputEventScreenTouch.new();press.index=0;press.pressed=true;press.position=at;Input.parse_input_event(press)
 await frames(2)
 var release:=InputEventScreenTouch.new();release.index=0;release.pressed=false;release.position=at;Input.parse_input_event(release)
 await frames(3)
func swipe(at: Vector2,delta: Vector2) -> void:
 var press:=InputEventScreenTouch.new();press.index=0;press.pressed=true;press.position=at;Input.parse_input_event(press);await frames(2)
 var drag:=InputEventScreenDrag.new();drag.index=0;drag.position=at+delta;drag.relative=delta;Input.parse_input_event(drag);await frames(2)
 press.pressed=false;press.position=drag.position;Input.parse_input_event(press);await frames(3)
func mount(engine: RefCounted,side:=0) -> Control:
 var board:=SettledBattle.new();board.configure(catalog,engine,side);add_child(board);return board
func run() -> void:
 ProfileMgr.create_profile("Android round33","res://icons_tcg/data/test/test_player_deck.tres")
 ProjectSettings.set_setting("input_devices/pointing/emulate_mouse_from_touch",true)
 get_node("/root/TouchScroll").set_process_input(true)
 catalog=Catalog.new();catalog.rebuild(CardDatabase.get_all_cards())
 await resize_to(Vector2i(1280,720))
 for side in [0,1]:
  for code in [2211,1207,2009,4211,3207,4009]:
   var engine:=fresh(side)
   for copy in 3:spawn(engine,1-side,"permanent",code)
   spawn(engine,side,"hand",1606)
   check(engine.sandbox_edit({"operation":"quanta","side":side,"element":6,"value":75}),"Deflagration funded")
   var board:=mount(engine,side);await frames();await board.wait_for_presentations()
   var index:int=engine.players[side].hand.find("etg_v_1606")
   board._hand_selected(index);await frames()
   var target:Dictionary=engine.players[1-side].pillars[0];var uid:=int(target.uid);var tile:Control=board._unit_controls[uid]
   check(tile.data.presentation_group_uids.size()==3 and tile.targetable,"stack exposes native legal targets")
   var sent:Array=[]
   board.action_requested.connect(func(action:Dictionary)->void:
    sent.append(action)
    check(engine.play(side,int(action.index),int(action.target_side),int(action.target_uid)),"native Deflagration accepts tap"))
   await tap(tile.get_global_rect().get_center());await frames()
   check(sent.size()==1,"one touch submits one stack target for %d seat %d"%[code,side])
   check(engine.players[1-side].pillars.size()==2,"Deflagration removes one native permanent from visual group")
   check(not tile._title.visible and not tile._title_band.visible,"ordinary permanent keeps art and counters without title")
   board.queue_free();await frames()
 var engine:=fresh()
 while not engine.players[0].hand.is_empty():check(engine.play(0,0),"empty native hand with zero-cost pillars")
 for copy in 3:spawn(engine,0,"permanent",2211)
 for member:Dictionary in engine.players[0].pillars:
  if int(member.code)==2211:check(engine.sandbox_edit({"operation":"edit_card","uid":int(member.uid),"casts":1}),"ready native permanent casts")
 for element in range(1,13):check(engine.sandbox_edit({"operation":"quanta","side":0,"element":element,"value":75}),"activation funded")
 var board:=mount(engine);await frames();await board.wait_for_presentations()
 var member:Dictionary=engine.players[0].pillars.filter(func(card:Dictionary)->bool:return int(card.code)==2211)[0]
 var tile:Control=board._unit_controls[int(member.uid)]
 print("READY STATE ",tile._active_count.text," visible=",tile._active_count.visible," data=",tile.data.get("presentation_active_count")," has=",tile.data.get("presentation_has_activation"))
 check(tile._active_count.text=="3" and tile._active_count.visible,"stack displays three ready native objects")
 var used:Array=[]
 board.action_requested.connect(func(action:Dictionary)->void:
  used.append(action.source_uid);check(engine.activate(0,int(action.source_uid)),"tap activates native Mindgate"))
 await swipe(tile.get_global_rect().get_center(),Vector2(30,0))
 check(used.is_empty() and int(tile._active_count.text)==3,"dragging a permanent never activates it")
 for count in range(2,-1,-1):
  await tap(tile.get_global_rect().get_center());board.refresh();await frames();await board.wait_for_presentations();await frames()
  check(int(tile._active_count.text)==count,"ready counter falls to %d"%count)
 check(used.size()==3 and used[0]!=used[1] and used[1]!=used[2],"successive taps choose distinct unused permanents")
 await capture("permanent-ready-count")
 board.queue_free();await frames()
 await verify_trackers()
 await verify_menu()
 await verify_previews()
 print("ANDROID ROUND33: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(0 if failures==0 else 1)
func verify_trackers() -> void:
 var score:=ScoreHistoryOverlay.new();add_child(score);await frames()
 var raw:Array=[]
 for index in 4:raw.append({"score_before":100+index,"score_after":101+index,"score_delta":1,"timestamp":1700000000+index,"match_count":1})
 check(score.set_series(ScoreHistory.from_legacy(raw,104))==OK,"score observations accepted")
 await frames()
 score._show_bucket({"open":100,"high":104,"low":100,"close":104,"delta":4,"count":4,"source_indices":[0,1,2,3]})
 check(score._cluster_summary.get_child_count()==10 and score._cluster_summary.get_child(8).text=="Δ Delta","cluster stats use aligned Δ Delta key/value rows")
 check(score._cluster_matches.get_child_count()==4,"cluster exposes all four matches")
 score._cluster_matches.get_child(1).pressed.emit()
 check(score._result_heading.text=="MATCH 2" and score._cluster_scroll.visible,"match item drills into its details")
 check(not score._filter_note.visible,"chart controls have no duplicate explanatory strip")
 score._help_mode="touch";score._show_hint();await frames()
 var controller:=InputEventJoypadButton.new();controller.pressed=true;score._input(controller)
 check(not "Wheel" in score._hint_popup._message_label.text and "Focus" in score._hint_popup._message_label.text,"open hint updates for controller input")
 score._hint_popup.queue_free();await frames()
 check((score._close_button.get_theme_stylebox("normal") as StyleBoxFlat).bg_color==MenuStyle.EXIT_FILL,"score Close is red")
 for mode:String in ["touch","controller","mouse"]:
  var help:String=preload("res://shared/ui/input_help.gd").chart(mode)
  check((not "Wheel" in help and not "middle drag" in help) if mode!="mouse" else "Wheel" in help,"help is specific to "+mode)
 await capture("score-cluster")
 score.queue_free();await frames()
 var account:=Accounts.new();account.configure({"currency_id":"doubloons","currency_label":"Doubloons"});add_child(account);await frames()
 var rows:Array=[{"id":"a","currency_id":"doubloons","settled_at":1700000000,"score_before":10,"score_after":15,"score_delta":5,"reason":"First credit","game_id":"tcg","meta":{"tag":"old"}},{"id":"b","currency_id":"doubloons","settled_at":1700007200,"score_before":15,"score_after":12,"score_delta":-3,"reason":"Last debit","game_id":"tcg","meta":{"tag":"new"}}]
 account._show_transactions(rows);await frames()
 check(not "|" in account._transaction_text(rows) and account._transaction_text(rows).begins_with("[color=#e5484d]-3"),"ledger has delta-first newest entries without dividers")
 var first:Node=account._transaction_entries.get_child(0)
 check(first.get_node("TransactionSummary").size.x>account._transaction_scroll.size.x*.8,"transaction summaries fill their available column")
 first.get_node("TransactionSummary").pressed.emit();await frames()
 var metadata:GridContainer=first.get_node("TransactionMetadata")
 check(metadata.visible and metadata.get_child_count()==rows[1].size()*2 and metadata.get_child(1).text=="b","transaction accordion reveals all metadata as key/value pairs")
 await capture("currency-accordion")
 first.get_node("TransactionSummary").pressed.emit();check(not metadata.visible,"transaction accordion collapses")
 await swipe(first.get_node("TransactionSummary").get_global_rect().get_center(),Vector2(0,30))
 check(not metadata.visible,"swiping a transaction does not open metadata")
 await tap(first.get_node("TransactionSummary").get_global_rect().get_center())
 check(metadata.visible,"a fresh touch tap opens transaction metadata")
 check((account._close_button.get_theme_stylebox("normal") as StyleBoxFlat).bg_color==MenuStyle.EXIT_FILL,"currency Close matches the score exit style")
 var chart:Control=account._chart;chart.continuous_candles=true;chart.time_axis=true;chart.set_entries(Ledger.candles(rows,"doubloons"));await frames()
 var candles:Array=chart._aggregate_visible()
 check(candles.size()>2 and candles.any(func(c:Dictionary)->bool:return int(c.count)==0),"quiet transaction periods have flat carry-forward candles")
 var contiguous:=true;var flat:=true
 for index in range(1,candles.size()):
  contiguous=contiguous and is_equal_approx(candles[index-1].axis_end,candles[index].axis_start)
  if int(candles[index].count)==0:flat=flat and float(candles[index].open)==float(candles[index-1].close) and float(candles[index].close)==float(candles[index].open)
 check(contiguous and flat,"every period covered with unchanged balance between transactions")
 check(chart.entries.size()==2,"display fill does not fabricate saved transactions")
 check(chart._display_points[-1].x<=chart._plot_rect().end.x and chart._display_points[0].x>=chart._plot_rect().position.x,"partial first and last candles remain drawn inside chart")
 check(account._transaction_time(0)=="—","older unknown transaction time stays unknown")
 var old_span:float=chart.view_end-chart.view_start
 var center:Vector2=chart.get_global_rect().get_center()
 var motion:=InputEventMouseMotion.new();motion.position=center;Input.parse_input_event(motion);await frames(2)
 var finger0:=InputEventScreenTouch.new();finger0.index=0;finger0.pressed=true;finger0.position=center-Vector2(40,0);Input.parse_input_event(finger0);await frames(2)
 var finger1:=InputEventScreenTouch.new();finger1.index=1;finger1.pressed=true;finger1.position=center+Vector2(40,0);Input.parse_input_event(finger1);await frames(2)
 var pinch:=InputEventScreenDrag.new();pinch.index=1;pinch.position=center+Vector2(80,0);pinch.relative=Vector2(40,0);Input.parse_input_event(pinch);await frames(2)
 finger1.pressed=false;finger1.position=pinch.position;Input.parse_input_event(finger1);finger0.pressed=false;Input.parse_input_event(finger0);await frames()
 check(chart.view_end-chart.view_start < old_span and chart._touches.is_empty(),"chart owns actual two-finger pinch including secondary release")

 account._show_bucket(candles.filter(func(c:Dictionary)->bool:return int(c.count)==0)[0]);await frames();check(account._transaction_entries.get_child_count()==1,"quiet candle opens an empty transaction list")
 var quiet_bounds:Vector2=chart._score_bounds()
 check(quiet_bounds.x<=15 and quiet_bounds.y>=15,"quiet-period Y axis includes the carried balance")
 check(chart._display_points.size()>0 and chart._display_points[0].y>=chart._plot_rect().position.y and chart._display_points[0].y<=chart._plot_rect().end.y,"quiet-period candles remain visibly inside the plot")
 await capture("currency-quiet-period")
 account.queue_free();await frames()
func verify_menu() -> void:
 var collection:=Collection.new();collection.configure(catalog);check(collection.choose_starter(6)==OK,"menu starter ready")
 var oracle:=Oracle.new();oracle.configure(catalog);check(bool(oracle.claim(Oracle.utc_day(),812).get("ok",false)),"daily Oracle claim establishes cooldown")
 var menu:=Menu.new();add_child(menu);await frames(40)
 check(menu._oracle_clock.visible and not menu._oracle_reward_marker.visible,"Oracle cooldown replaces reward marker")
 check(menu._oracle_button.find_child("OracleVisions",true,false).text=="7","vision value is a separate control beside eye")
 var eye:Control=menu._oracle_button.find_child("OracleEye",true,false)
 var visions:Control=menu._oracle_button.find_child("OracleVisions",true,false)
 check(visions.get_global_rect().position.x>=eye.get_global_rect().end.x and visions.get_global_rect().position.x-eye.get_global_rect().end.x<12,"vision count directly follows eye icon")
 check(Clock.short_time(22*3600)=="22h" and Clock.short_time(44*60)=="44m" and Clock.short_time(32)=="32s","countdown uses short hour minute second labels")
 var now:=int(Time.get_unix_time_from_system());menu._oracle_clock.deadline=now+18*3600;menu._oracle_clock.tick(now)
 check(is_equal_approx(menu._oracle_clock.fraction,.25),"countdown arc advances clockwise through elapsed day")
 await capture("oracle-countdown")
 menu._oracle_clock.deadline=now;menu._oracle_tick=0;menu._process(1)
 check(not menu._oracle_clock.visible and menu._oracle_reward_marker.visible,"blue notification replaces finished countdown")
 await capture("oracle-ready")
 menu._show_help();await frames(16)
 var popup:Control
 for child:Node in menu.get_children():
  if child is StyledConfirmDialog and child.visible:popup=child
 check(popup!=null,"How to Play opens production popup")
 if popup!=null:
  var scroll:ScrollContainer=popup.find_child("PopupBodyScroll",true,false)
  var text:Control=scroll.get_child(0)
  var motion:=InputEventMouseMotion.new();motion.position=text.get_global_rect().intersection(scroll.get_global_rect()).get_center();Input.parse_input_event(motion);await frames()
  var touch_scroll:Node=get_node("/root/TouchScroll");touch_scroll.set_process_input(true)
  check(touch_scroll._scrollable_under_pointer()==scroll,"non-scrolling help text resolves to parent touch scroller")
  var touch:=InputEventScreenTouch.new();touch.index=0;touch.pressed=true;touch.position=motion.position;Input.parse_input_event(touch);await frames(2)
  var drag:=InputEventScreenDrag.new();drag.index=0;drag.position=motion.position-Vector2(0,90);drag.relative=Vector2(0,-90);Input.parse_input_event(drag);await frames(3)
  touch.pressed=false;Input.parse_input_event(touch);await frames()
  check(scroll.scroll_vertical>0,"actual touch drag scrolls How to Play")
  await capture("help-touch-scroll")
 menu.queue_free();await frames()
func verify_previews() -> void:
 var card:Dictionary=catalog.cards.etg_v_2102.duplicate(true)
 card.merge({"uid":12,"attack":4,"full_attack":10,"base_attack":10,"printed_attack":4,"hp":2,"max_hp":8,"frozen":2,"delayed":1,"flags":["nocturnal","momentum","airborne","immaterial","aquatic","poisonous","reflective","ranged","patience","sanctuary"],"status":{"frozen":2,"delayed":1,"poison":3,"charges":2}},true)
 var preview:=Preview.new();preview.match_context=true;preview.input_passthrough=true;add_child(preview);await frames()
 for extent:Vector2i in [Vector2i(1920,1080),Vector2i(1280,720),Vector2i(1024,600),Vector2i(1440,1080)]:
  get_window().content_scale_mode=Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
  get_window().content_scale_aspect=Window.CONTENT_SCALE_ASPECT_KEEP_HEIGHT
  get_window().content_scale_size=Vector2i(roundi(float(extent.x)/extent.y*1080),1080)
  get_window().size=extent;await frames(20)
  print("PREVIEW TARGET window=",get_window().size," canvas=",get_viewport().get_visible_rect().size)
  preview.show_elements_hover(card,get_viewport().get_visible_rect().size*.5);await frames(16)
  var portrait:Rect2=preview._creature_panel.get_global_rect();var stats:Rect2=preview._aura_panel_container.get_global_rect()
  check(stats.end.x<=portrait.position.x+1 and not stats.intersects(portrait),"status grid stays beside card at %s"%extent)
  check(not preview._aura_scroll.get_v_scroll_bar().visible and not preview._creature_panel._atk_ability_text.scroll_active,"hover contains no scrolling surfaces at %s"%extent)
  check(preview._creature_panel._atk_ability_text.get_content_height()<=preview._creature_panel._atk_ability_text.size.y+1,"native card prose fits the fixed reader at %s"%extent)
  if preview._aura_side.size.y>preview._aura_scroll.size.y+1:
   print("STATUS OVERFLOW ",extent," panel=",preview._aura_panel_container.size," body=",preview._aura_side.size," columns=",preview._aura_grid.columns)
   for row:AuraSlotDisplay in preview._aura_rows:
    if row.visible:print("ROW ",row._name_label.text," = ",row._compact_value.get_parsed_text()," size=",row.size," key=",row._name_label.size," value=",row._compact_value.size)
  check(preview._aura_side.size.y<=preview._aura_scroll.size.y+1,"all compact native stats fit vertically at %s"%extent)
  check(preview._aura_rows.filter(func(row:AuraSlotDisplay)->bool:return row.visible).size()==Adapter.inspection_effects(card).size(),"all native statuses retained at %s"%extent)
  await capture("hover-%d"%extent.x);preview.hide_preview()
 preview.queue_free();await frames()
