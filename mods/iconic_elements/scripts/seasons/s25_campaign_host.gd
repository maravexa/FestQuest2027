extends Node
## Season-owned orchestration; Original menu fields and recovery services keep their own identities.
const Registry=preload("res://mods/iconic_elements/scripts/seasons/s25_registry.gd")
const Catalog=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd")
const Collection=preload("res://mods/iconic_elements/scripts/seasons/s25_collection.gd")
const Session=preload("res://mods/iconic_elements/scripts/seasons/s25_session.gd")
const Match=preload("res://mods/iconic_elements/scripts/seasons/s25_match.gd")
const Battle=preload("res://mods/iconic_elements/scripts/seasons/s25_battle_view.gd")
const Library=preload("res://mods/iconic_elements/scripts/seasons/s25_collection_view.gd")
const Style=preload("res://mods/iconic_elements/scripts/menu_style.gd")
const Adapter=preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Policy=preload("res://mods/iconic_elements/scripts/seasons/s25_policy.gd")
const Modal=preload("res://mods/iconic_elements/scripts/seasons/s25_popup.gd")
var catalog:RefCounted
var collection:RefCounted
var session:RefCounted
var engine:RefCounted
var error:=""
var _owner:WeakRef
var _profile:=""
var _scope:=""
var _overlay:Control
var _kind:=""
var _starter_popup:Control
var _generation:=0
var _busy:=false
var _blocked:=false
var _restoring:=false
var _posters:Array[Button]=[]
var _opponents:Dictionary={}
var _rng:=RandomNumberGenerator.new()
func _init(host:Control)->void:_owner=weakref(host);_rng.randomize()
func owner_menu()->Control:return _owner.get_ref() as Control if _owner!=null else null
func current()->bool:return ProfileMgr.has_profile() and _profile==str(ProfileMgr.get_profile_id()) and _scope==ProfileMgr.get_profile_dir()
func owns_overlay(control:Control)->bool:return is_instance_valid(_overlay) and control==_overlay
func _fail(message:String)->bool:
 error=message
 var owner:=owner_menu()
 if owner!=null and is_instance_valid(owner._status):owner._status.text=message
 if is_instance_valid(_overlay) and _overlay.has_method("_notice"):_overlay._notice(message,"error")
 return false
func ensure_loaded()->bool:
 if current() and catalog!=null and collection!=null and session!=null:
  if collection.load_profile() and session.load_pending():error="";return true
  return _fail(collection.error if not collection.error.is_empty() else session.error)
 invalidate()
 _profile=str(ProfileMgr.get_profile_id());_scope=ProfileMgr.get_profile_dir()
 if not ProfileMgr.has_profile():return _fail("Choose a profile before opening S25.")
 var pending:Dictionary=Session.peek_frozen_identity()
 if not pending.get("ok",false):return _fail(str(pending.get("error","Saved S25 data is unavailable.")))
 catalog=Catalog.new(pending.get("identity",{}))
 if not catalog.error.is_empty():return _fail(catalog.error)
 catalog.attach_checked_artwork()
 collection=Collection.new();collection.configure(catalog)
 if not collection.error.is_empty():return _fail(collection.error)
 session=Session.new()
 if not session.configure(catalog,collection):return _fail(session.error)
 error="";return true
func invalidate()->void:
 _generation+=1;_busy=false;_restoring=false;_blocked=false
 if is_instance_valid(_starter_popup):_starter_popup.queue_free()
 _starter_popup=null;catalog=null;collection=null;session=null;engine=null;error="";_posters.clear();_opponents.clear()
func wallet()->Dictionary:
 if not current() or collection==null:return {}
 var state:Dictionary=collection.state()
 return {"amount":collection.balance(),"score":collection.score(),"history":state.get("history",[])}
func build_level_page()->Control:
 var row:=HBoxContainer.new();row.name="S25LevelButtons";row.add_theme_constant_override("separation",10);row.size_flags_vertical=Control.SIZE_EXPAND_FILL
 _posters.clear();_opponents.clear()
 if not ensure_loaded():Style.label(row,error,22);return row
 for level:Dictionary in catalog.level_definitions():
  var tier:int=int(level.id);var faction:int=_rng.randi_range(1,6)
  var opponent:Dictionary=catalog.opponent_definition(tier,faction,int(_rng.randi()))
  _opponents[tier]=opponent.duplicate(true)
  var button:=Style.action_button(row,"",start_level.bind(tier),Color("e8c77c"),64)
  button.name="S25Level%dButton"%tier;button.size_flags_vertical=Control.SIZE_EXPAND_FILL;button.custom_minimum_size.x=0
  var margin:=MarginContainer.new();margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);margin.mouse_filter=Control.MOUSE_FILTER_IGNORE
  for edge:String in ["left","right","top","bottom"]:margin.add_theme_constant_override("margin_"+edge,10)
  button.add_child(margin)
  var column:=VBoxContainer.new();column.mouse_filter=Control.MOUSE_FILTER_IGNORE;column.add_theme_constant_override("separation",8);margin.add_child(column)
  var title:=Style.label(column,str(level.name).to_upper(),28);title.name="S25LevelTitle";title.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER;title.custom_minimum_size.y=72
  UITextStandard.attach(title,UITextStandard.Role.HEADER,{"base_size":28,"keep_color":true})
  var art:=TextureRect.new();art.name="S25OpponentArt";art.mouse_filter=Control.MOUSE_FILTER_IGNORE;art.expand_mode=TextureRect.EXPAND_IGNORE_SIZE;art.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED;art.size_flags_vertical=Control.SIZE_EXPAND_FILL
  for id:String in opponent.cards:
   if catalog.cards[id].source_class=="ICON":art.texture=Adapter.card_art(catalog.cards[id]);break
  column.add_child(art)
  var reward:Dictionary=Policy.reward(tier,100,100,true)
  var detail:=Style.label(column,"%d HP\nWIN %d e\nENTRY %d e"%[int(level.hp),int(reward.electrum),Policy.entry_cost(tier)],22);detail.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
  UITextStandard.attach(detail,UITextStandard.Role.BODY,{"base_size":22,"keep_color":true})
  button.tooltip_text="%s · %s\nWin credit shown at 100/100 HP. Entry is spent once. Exact HP/mastery credit is shown in results."%[str(level.name),Catalog.LABELS[faction]]
  _posters.append(button)
 refresh_controls()
 return row
func refresh_controls()->void:
 if collection==null:return
 for tier in _posters.size():
  var button:Button=_posters[tier]
  if not is_instance_valid(button):continue
  button.disabled=not current() or collection.needs_starter() or _busy or _restoring or _blocked or session.has_active() or collection.balance()<Policy.entry_cost(tier)
 var owner:=owner_menu()
 if owner!=null and owner._season_id==&"s25":owner._refresh_season_controls()
func ensure_starter(after:Callable=Callable())->bool:
 if not ensure_loaded():return false
 if not collection.needs_starter():return true
 if is_instance_valid(_starter_popup):return false
 var column:=VBoxContainer.new();column.add_theme_constant_override("separation",10)
 for faction in range(1,7):
  Style.action_button(column,Catalog.LABELS[faction],func()->void:
   if not current():return
   if collection.choose_starter(faction)!=OK:_fail(collection.error);return
   if is_instance_valid(_starter_popup):_starter_popup.queue_free()
   _starter_popup=null;refresh_controls()
   if after.is_valid():after.call(),Color("67d47a"),56)
 _starter_popup=Modal.open_content(owner_menu(),"CHOOSE S25 STARTER",column)
 return false
func open_collection(mode:String="library")->void:
 if owner_menu()._overlay!=null:return
 if not ensure_starter(func()->void:open_collection(mode)):return
 var view:=Library.new();view.configure(catalog,collection,mode);view.closed.connect(close_overlay)
 _mount(view,"library")
func open_score()->void:
 if not ensure_loaded() or owner_menu()._overlay!=null:return
 var tracker:=preload("res://mods/iconic_elements/scripts/seasons/s25_score_tracker.gd").new();tracker.configure(collection);tracker.closed.connect(close_overlay);_mount(tracker,"score")
func open_challenges()->void:
 if not ensure_loaded():return
 var state:Dictionary=collection.state();var message:=""
 for tier in 6:message+="%s · %d wins\n"%[Policy.LEVEL_NAMES[tier],int(state.get("wins",{}).get(str(tier),0))]
 Modal.information(owner_menu(),"S25 CHALLENGES",message)
func start_level(tier:int)->void:
 var owner:=owner_menu()
 if owner==null or owner._overlay!=null or _busy or _restoring:return
 var admitted:Dictionary=owner._s25_admission()
 if not admitted.get("ok",false):_fail(str(admitted.get("error","S25 is unavailable.")));return
 if not ensure_starter(func()->void:start_level(tier)):return
 if not session.load_pending():_fail(session.error);return
 if session.has_active():_fail("Resume or discard the saved S25 match first.");return
 if not _opponents.has(tier) or collection.balance()<Policy.entry_cost(tier):_fail("This S25 challenge is unavailable.");return
 if not Registry.runtime_matches(catalog.backend_identity(),admitted):_fail("Restart the app to load the current S25 rules before starting a new match.");return
 var deck:Dictionary=collection.active_deck();var invalid:String=collection.validate_owned_deck(deck.get("cards",[]))
 if not invalid.is_empty():_fail(invalid);return
 var foe:Dictionary=_opponents[tier];engine=Match.new(catalog.backend_identity())
 if not engine.start(catalog.cards,[deck.cards,foe.cards],[int(deck.mark),int(foe.mark)],int(_rng.randi())):_fail(engine.error);engine=null;return
 var level:Dictionary=catalog.level_definitions()[tier].duplicate(true);level["opponent_name"]=str(foe.name);level["deck_name"]=str(foe.name)
 engine.configure_level(level)
 if not engine.error.is_empty() or not session.begin(engine,tier):_fail(engine.error if not engine.error.is_empty() else session.error);engine=null;return
 _mount_battle()
func _mount(control:Control,kind:String)->void:
 var owner:=owner_menu()
 if owner==null or owner._overlay!=null:control.queue_free();return
 _overlay=control;_kind=kind;owner._mount_overlay(control)
func _mount_battle()->void:
 var battle:=Battle.new();battle.configure(catalog,engine,0)
 battle.action_gate=func()->bool:return _blocked or _busy or _restoring or not current()
 battle.recovery_gate=func()->bool:return _blocked or not current()
 battle.action_requested.connect(_on_action);battle.exit_requested.connect(forfeit);battle.suspend_requested.connect(close_overlay)
 if not engine.recovery_changed.is_connected(_save_changed):engine.recovery_changed.connect(_save_changed)
 _mount(battle,"battle");_generation+=1;_busy=false;_blocked=false
 if engine.winner>=0:_finish_match(_generation)
 else:_begin_ai()
func _save_changed()->void:
 if not current() or engine==null or _kind!="battle":return
 if not session.save(engine):_blocked=true;_fail(session.error);_show_retry()
func _show_retry()->void:
 if not is_instance_valid(_overlay) or _overlay.get_node_or_null("S25RetrySave")!=null:return
 var retry:=MenuActionButton.make("RETRY S25 SAVE",retry_save,{"intent":MenuActionButton.Intent.MOD,"min_height":56})
 retry.name="S25RetrySave";retry.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP);retry.position=Vector2(-160,80);_overlay.add_child(retry)
func retry_save()->void:
 if not current() or session==null or engine==null:return
 if not session.load_pending():_fail(session.error);return
 if session.document.get("status")!="settled" and not session.save(engine):_fail(session.error);return
 _blocked=false
 if is_instance_valid(_overlay):
  var retry:=_overlay.get_node_or_null("S25RetrySave")
  if retry!=null:retry.queue_free()
  _overlay.refresh()
 if engine.winner>=0:_finish_match(_generation)
 else:_begin_ai()
func _on_action(action:Dictionary)->void:
 if _busy or _blocked or not current() or engine==null or _kind!="battle":return
 if not engine.apply_action(0,action):_fail(engine.error);_overlay.refresh();return
 _overlay.refresh()
 if _blocked:return
 if engine.winner>=0:_finish_match(_generation)
 else:_begin_ai()
func _begin_ai()->void:
 if _busy or _blocked or engine==null or engine.winner>=0 or engine.turn!=1 or _kind!="battle":return
 _busy=true;_run_ai(_generation,weakref(_overlay))
func _run_ai(generation:int,view:WeakRef)->void:
 var steps:=0
 while steps<256:
  await get_tree().process_frame
  if generation!=_generation:return
  if not current() or _blocked or view.get_ref()!=_overlay or not is_instance_valid(_overlay):_busy=false;return
  if _overlay.is_match_paused() or _overlay.is_presenting_actions():continue
  if engine.winner>=0 or engine.turn!=1:break
  if not engine.ai_step(1):
   if not engine.end_turn(1,0 if engine.players[1].hand.size()>=8 else -1):_blocked=true;_fail(engine.error)
   _overlay.refresh();break
  steps+=1;_overlay.refresh()
 if generation!=_generation or not current():return
 if steps==256 and engine.turn==1 and engine.winner<0:
  engine.end_turn(1,0 if engine.players[1].hand.size()>=8 else -1);_overlay.refresh()
 _busy=false
 if _blocked:return
 if engine.winner>=0:_finish_match(generation)
func _finish_match(generation:int)->void:
 if generation!=_generation or _busy or _blocked or not current() or _kind!="battle" or engine==null:return
 _generation+=1;generation=_generation
 _busy=true;var battle:Control=_overlay
 await battle.wait_for_presentations()
 if generation!=_generation:return
 if not current() or _overlay!=battle or not is_instance_valid(battle):_busy=false;return
 if not session.settle(engine):_blocked=true;_busy=false;_fail(session.error);_show_retry();return
 _detach_overlay()
 var owner:=owner_menu()
 var result:Control=preload("res://mods/iconic_elements/scripts/seasons/s25_results.gd").present(owner,engine,session,collection)
 if result==null:_busy=false;_fail("The S25 result could not be displayed. Its receipt was preserved.");close_overlay();return
 _overlay=result;_kind="results";owner._overlay=result;result.back_requested.connect(close_overlay);_busy=false
func forfeit()->void:
 if _blocked or not current() or engine==null or _kind!="battle":return
 if engine.winner<0 and not engine.disconnect_side(0):_fail(engine.error);return
 if _blocked:return
 _busy=false;_finish_match(_generation)
func _detach_overlay()->void:
 var owner:=owner_menu();var previous:Control=_overlay
 _overlay=null;_kind=""
 if owner!=null and owner._overlay==previous:owner._overlay=null
 if is_instance_valid(previous):
  previous.get_parent().remove_child(previous);previous.queue_free()
func close_overlay()->void:
 if _kind=="battle" and current() and engine!=null:
  if _blocked or not session.save(engine):_blocked=true;_fail(session.error);return
 _generation+=1;_busy=false;_restoring=false
 if engine!=null and engine.recovery_changed.is_connected(_save_changed):engine.recovery_changed.disconnect(_save_changed)
 _detach_overlay();engine=null
 var owner:=owner_menu()
 if owner!=null and owner.is_inside_tree() and not owner.is_queued_for_deletion():
  if collection!=null and current():collection.load_profile()
  owner._refresh_menu();owner._menu.show();owner._profile_bar.show();owner._profile_bar.process_mode=Node.PROCESS_MODE_INHERIT
func cancel_resume()->void:
 _generation+=1;_restoring=false;_busy=false
 var owner:=owner_menu()
 if owner!=null:owner._refresh_menu()
func resume()->void:
 if _restoring or owner_menu()._overlay!=null:return
 if not ensure_loaded() or not session.load_pending():_fail(error if not error.is_empty() else session.error);return
 if not session.has_active():_fail("No active S25 match is saved for this profile.");return
 _restoring=true;_generation+=1;var generation:=_generation
 var restored:Dictionary=await session.restore_async(func()->bool:return current() and _restoring and generation==_generation and is_instance_valid(owner_menu()) and owner_menu().is_inside_tree())
 if generation!=_generation or not current():return
 _restoring=false
 if not restored.get("ok",false):_fail(str(restored.get("error","The S25 match could not be restored.")));return
 engine=restored.match;_mount_battle()
func discard_saved()->void:
 if not ensure_loaded() or not session.has_active():return
 var binding:String=session.document.checksum
 var dialog:=StyledConfirmDialog.new();dialog.setup("DISCARD S25 MATCH","Discard this saved S25 run? Its completed entry remains spent.","DISCARD","CANCEL");owner_menu().add_child(dialog)
 dialog.confirmed.connect(func()->void:
  dialog.queue_free()
  if not current() or not session.load_pending() or session.document.get("checksum")!=binding:_fail("The saved S25 run changed. It was preserved.");return
  if not session.abandon():_fail(session.error);return
  owner_menu()._refresh_menu())
 dialog.canceled.connect(dialog.queue_free);dialog.popup()
func add_recovery_controls(parent:Node)->void:
 var pending:Dictionary=Session.peek_frozen_identity()
 if not pending.get("found",false):return
 var row:=HBoxContainer.new();row.name="S25RecoveryControls";row.add_theme_constant_override("separation",10);parent.add_child(row)
 Style.action_button(row,"RESUME S25 MATCH",resume,Style.GOLD,48)
 Style.action_button(row,"DISCARD S25 MATCH",discard_saved,Color("bf4545"),48)
 if _restoring:Style.action_button(row,"CANCEL RESUME",cancel_resume,Style.MUTED,48)
func _exit_tree()->void:
 _generation+=1
 if current() and _kind=="battle" and engine!=null and session!=null:session.save(engine)

func show_help()->void:
 Modal.information(owner_menu(),"HOW TO PLAY","""S25 has its own cards, decks, Electrum account and score. Choose a starter once, then use the shared Deck and Shop controls. Cost affinity and attack element are separate. Chroma grants mixed resources across twelve affinities.

Select a creature for its current native stance, attack, grave and equipment choices. DONE advances the turn and resolves remaining automatic actions. Inspect the complete rules, life, armor, speed and elemental pips.

The six challenges use the displayed entry and HP settings. WIN is the exact credit at 100/100 HP; the actual health/mastery credit is recorded at settlement. Entry is spent once. The result and account tracker show the credited amount.

A saved run can be resumed independently of a later season unlock or mod toggle. Save and Return preserves it; Quit Match forfeits through the native engine. S25 rules are sealed and inspectable in its library.""")
func open_multiplayer()->void:
 var admitted:Dictionary=owner_menu()._s25_admission()
 if not admitted.get("ok",false) or not BuildProfile.has_lan_multiplayer():_fail("S25 LAN requires an available season and a native build.");return
 if not ensure_starter(open_multiplayer):return
 if not Registry.runtime_matches(catalog.backend_identity(),admitted):_fail("Restart the app to load current S25 rules before opening LAN.");return
 var deck:Dictionary=collection.active_deck()
 if deck.is_empty() or not collection.validate_owned_deck(deck.cards).is_empty():_fail("Choose a playable owned S25 deck first.");return
 var controller:=preload("res://mods/iconic_elements/scripts/seasons/s25_multiplayer.gd").new()
 controller.deck_identity=deck;controller.configure(catalog,int(deck.mark),deck.cards);controller.closed.connect(close_overlay)
 _mount(controller,"multiplayer")
