extends Node
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const Rewards = preload("res://mods/iconic_elements/scripts/reward_flow.gd")
var checks:=0
var failures:=0
var captures:=""
var metrics:Array=[]
func check(ok:bool,label:String)->void:
 checks+=1;print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func frames(n:=15)->void:
 for i in n:await get_tree().process_frame
func shot(tag:String)->void:
 if captures.is_empty() or DisplayServer.get_name()=="headless":return
 await RenderingServer.frame_post_draw
 get_viewport().get_texture().get_image().save_png(captures.path_join(tag+".png"))
func resize(extent:Vector2i,handheld:bool)->void:
 UITextStandard._min_physical_px_cache=24 if handheld else 12
 get_window().content_scale_mode=Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
 get_window().content_scale_size=Vector2i(roundi(float(extent.x)/extent.y*1080),1080)
 get_window().content_scale_aspect=Window.CONTENT_SCALE_ASPECT_KEEP_HEIGHT
 get_window().size=extent
 await frames(25)
 check(absf(get_viewport().get_visible_rect().size.x/get_viewport().get_visible_rect().size.y-float(extent.x)/extent.y)<.001,"fixture canvas matches physical aspect "+str(extent))
func button_check(button:Button,tag:String)->void:
 check(button is MenuActionButton and button.focus_mode==Control.FOCUS_ALL,tag+" native shared action and focus")
 var bounds:=get_viewport().get_visible_rect()
 check(bounds.grow(1).encloses(button.get_global_rect()) and button.size.y>=48,tag+" contained touch geometry")
 var style:=button.get_theme_stylebox("normal")
 var text_width:=button.get_theme_font("font").get_string_size(button.text,HORIZONTAL_ALIGNMENT_LEFT,-1,button.get_theme_font_size("font_size")).x
 check(text_width<=button.size.x-style.content_margin_left-style.content_margin_right+1,tag+" whole action text fits")
 check(button.get_theme_font_size("font_size")*float(get_window().size.y)/bounds.size.y>=11.9,tag+" physical text floor")
func _ready()->void:
 if not Guard.require_isolated("Action UI contexts"):AudioMgr.request_quit(2);return
 for arg:String in OS.get_cmdline_user_args():
  if arg.begins_with("--capture-dir="):captures=arg.trim_prefix("--capture-dir=");DirAccess.make_dir_recursive_absolute(captures)
 run.call_deferred()
func run()->void:
 TCGRulesetHost.launch_identity=&"iconic_elements"
 ProfileMgr.create_profile("Action UI contexts","res://icons_tcg/data/test/test_player_deck.tres")
 var catalog:=Catalog.new();catalog.rebuild(CardDatabase.get_all_cards())
 var collection:=Collection.new();collection.configure(catalog);check(collection.choose_starter(6)==OK,"native onboarding completed")
 for handheld:bool in [false,true]:
  for extent:Vector2i in [Vector2i(1280,720),Vector2i(1920,1080),Vector2i(1024,600),Vector2i(1024,768)]:
   await resize(extent,handheld)
   var tag:="%dx%d-%s"%[extent.x,extent.y,"handheld" if handheld else "normal"]
   var host:Control=load("res://icons_tcg/scenes/tcg_main.tscn").instantiate();add_child(host);await frames(25)
   # Native Campaign is reached through the actual ruleset host, rather than a reduced row fixture.
   host._on_campaign_pressed();await frames(25)
   if not handheld and extent==Vector2i(1280,720) and DisplayServer.get_name()!="headless": await get_tree().create_timer(6).timeout
   var menu:Control=host._elements_instance
   check(menu!=null,tag+" real native campaign host")
   if menu!=null:
    var oracle:Button=menu.find_child("OracleButton",true,false)
    button_check(oracle,tag+" Oracle")
    check(oracle._start.size.x>oracle._end.size.x and oracle.get_theme_stylebox("normal").content_margin_left==oracle.get_theme_stylebox("normal").content_margin_right,tag+" unequal Oracle widgets preserve centered text")
    await shot(tag+"-campaign")
   host._close_elements_screen();await frames()
   host._show_mods();await frames()
   var mods:UnifiedMods=host._mods_instance
   for button:Button in [mods._create_btn,mods._edit_btn,mods._delete_btn]:
    button_check(button,tag+" mod "+button.text)
    check(button.effective_intent()==MenuActionButton.Intent.MOD,tag+" mod action orange semantic")
   await shot(tag+"-mods")
   host.queue_free();await frames()
   TCGRulesetHost.launch_identity=&"core_tcg"
   host=load("res://icons_tcg/scenes/tcg_main.tscn").instantiate();add_child(host);await frames(25)
   var sound:SoundButton
   var pending:Array[Node]=[host]
   while not pending.is_empty():
    var node:Node=pending.pop_back()
    if node is SoundButton:sound=node;break
    pending.append_array(node.get_children())
   check(sound!=null,tag+" production sound entry exists")
   sound.open_popup();await frames()
   var radio=sound._popup
   check(radio!=null,tag+" production sound entry opens radio")
   var footer:Control=radio._radio.find_child("RadioFooter",true,false)
   var transport:Control=radio._radio.find_child("RadioTransport",true,false)
   var selectors:Control=radio._radio.find_child("RadioSelectors",true,false)
   var bounds:=get_viewport().get_visible_rect()
   check(bounds.grow(1).encloses(radio.frame.get_global_rect()) and radio.frame.get_global_rect().grow(1).encloses(selectors.get_global_rect()),tag+" radio frame and selectors contained")
   check(not transport.get_global_rect().intersects(selectors.get_global_rect()),tag+" transport separate from right selectors")
   check(absf(transport.get_global_rect().get_center().x-footer.get_global_rect().get_center().x)<1,tag+" playback centered on full footer")
   check(absf(transport.get_global_rect().end.y-selectors.get_global_rect().end.y)<1,tag+" playback aligns with palette baseline")
   check(absf(footer.size.y-selectors.get_combined_minimum_size().y)<1 and footer.size.y<=132 and not radio._radio._now_playing.text.contains("\n"),tag+" two compact rows with one metadata line")
   check(radio.close_button.effective_intent()==MenuActionButton.Intent.CLOSE,tag+" radio close red semantic")
   for row:Control in selectors.get_children():
    var label:Label=row.get_child(1)
    check(label.get_theme_font("font").get_string_size(label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,label.get_theme_font_size("font_size")).x<=label.size.x+1,tag+" selector name fits one line")
   metrics.append({"tag":tag,"window":str(extent),"canvas":str(bounds.size),"footer":str(footer.get_global_rect()),"transport":str(transport.get_global_rect()),"selectors":str(selectors.get_global_rect()),"frame":str(radio.frame.get_global_rect())})
   await shot(tag+"-radio")
   var track:=AudioMgr.current_music();var paused:=get_tree().paused
   radio.close_button.pressed.emit();await frames()
   check(not is_instance_valid(radio) and AudioMgr.current_music()==track and get_tree().paused==paused,tag+" dismiss preserves playback and pause state")
   host.queue_free();await frames()
   var editor=load("res://icons_tcg/scenes/card_editor.tscn").instantiate();add_child(editor);await frames(25)
   for button:Node in editor._workspace._toolbar.get_children():
    if button is Button:button_check(button,tag+" editor "+button.text)
   await shot(tag+"-editor")
   editor.queue_free();await frames()
   TCGRulesetHost.launch_identity=&"iconic_elements"
 # Reproduce the reported level-3 ambiguity with a real terminal engine and frozen entry cost.
 var engine:=Match.new();var opponent:=catalog.opponent_definition(3,7,234)
 check(engine.start(catalog.cards,[catalog.starter_deck(6),opponent.cards],[6,7],238,0),"reward display match starts")
 engine.winner=0;engine.players[0].hp=100;engine.players[0].max_hp=100;engine.set_meta("iconic_elements_entry_cost",10)
 var before_credit:=CurrencyMgr.get_currency(Collection.CURRENCY_ID)
 var rewards:=Rewards.new();rewards.configure(engine,0,3,false,["etg_v_1601"])
 var result:=rewards.present(self);await frames()
 check(result._rewards_note_label.text=="Win (full HP ×2): 40 Electrum · Entry refund: 10\nReel bonuses: 0 · Total credit: 50","40 win and 10 entry refund are visibly separate")
 # Frozen components must survive later engine changes without repricing this receipt.
 engine.players[0].hp=150;engine.set_meta("iconic_elements_entry_cost",99)
 rewards._refresh_reward_breakdown()
 check(result._rewards_note_label.text.contains("Win (full HP ×2): 40") and result._rewards_note_label.text.contains("Entry refund: 10"),"presentation does not recompute frozen entitlements")
 for spin in 2:
  result._manual_spin_btn.pressed.emit()
  while result._slot_machine.is_spinning():await frames(1)
 check(result._rewards_note_label.text.contains("Reel bonuses: 10 · Total credit: 60") and result._rewards_doubloon_label.text=="Match credit: +60 Electrum","two actual matching spins reconcile the displayed 40 win to 60 total credit")
 check(rewards.flush() and CurrencyMgr.get_currency(Collection.CURRENCY_ID)==before_credit+60,"displayed total equals the actual committed currency delta")
 var duplicate:=Rewards.new();duplicate.configure(engine,0,3,false,opponent.cards)
 check(not duplicate.settle().fresh and duplicate.flush() and CurrencyMgr.get_currency(Collection.CURRENCY_ID)==before_credit+60,"reopening the same terminal match cannot pay the displayed total again")
 for extent:Vector2i in [Vector2i(1280,720),Vector2i(1024,600),Vector2i(1024,768)]:
  await resize(extent,true)
  result.set_active_tab(PostGameController.TAB_REWARDS);await frames()
  check(get_viewport().get_visible_rect().grow(1).encloses(result._rewards_note_label.get_global_rect()),"reward breakdown in bounds "+str(extent))
  await shot("reward-%dx%d"%[extent.x,extent.y])
 result.queue_free();await frames()
 if not captures.is_empty():
  var file:=FileAccess.open(captures.path_join("action-ui-metrics.json"),FileAccess.WRITE);file.store_string(JSON.stringify(metrics,"  "))
 print("ACTION UI CONTEXT: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(1 if failures else 0)
