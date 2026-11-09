extends Node
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
const Oracle = preload("res://mods/iconic_elements/scripts/oracle_service.gd")
const OracleView = preload("res://mods/iconic_elements/scripts/oracle_view.gd")
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const Battle = preload("res://mods/iconic_elements/scripts/battle_view.gd")
const Accounts = preload("res://shared/ui/currency_accounts.gd")
class SettledBattle extends Battle:
 func _show_opening_coin_flip() -> void: _coin_flip_presenting=false
var checks:=0
var failures:=0
var metrics:Array=[]
var catalog:RefCounted
func check(ok:bool,label:String) -> void:
 checks+=1;print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func frames(n:=18) -> void:
 for i in n:await get_tree().process_frame
func capture(name:String) -> void:
 if DisplayServer.get_name()=="headless":return
 for arg:String in OS.get_cmdline_user_args():
  if arg.begins_with("--capture-dir="):
   var path:=arg.trim_prefix("--capture-dir=");DirAccess.make_dir_recursive_absolute(path)
   await RenderingServer.frame_post_draw
   var shot:=get_viewport().get_texture().get_image()
   shot.save_png(path.path_join(name+".png"))
   metrics.append({"capture":name,"image_size":str(shot.get_size()),"window":str(get_window().size),"canvas":str(get_viewport().get_visible_rect().size)})
   var f:=FileAccess.open(path.path_join("context-metrics.json"),FileAccess.WRITE);f.store_string(JSON.stringify(metrics,"  "))
func _ready() -> void:
 if not Guard.require_isolated("Inspection context"):get_tree().quit(2);return
 run.call_deferred()
func configure_window(extent:Vector2i,handheld:bool) -> void:
 UITextStandard._min_physical_px_cache=24.0 if handheld else 12.0
 get_window().content_scale_mode=Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
 get_window().content_scale_size=Vector2i(roundi(float(extent.x)/extent.y*1080),1080)
 get_window().content_scale_aspect=Window.CONTENT_SCALE_ASPECT_KEEP_HEIGHT
 get_window().size=extent
 await frames(30)
 if extent.x<extent.y:
  check(get_viewport().get_visible_rect().size.x<get_viewport().get_visible_rect().size.y,"narrow fixture has a genuinely portrait canvas")
func inspect_geometry(preview:CardPreviewController,label:String,sparse:=false) -> void:
 var viewport:=Rect2(Vector2.ZERO,get_viewport().get_visible_rect().size)
 var outer:=preview.get_preview_rect();var card:=preview._creature_panel.get_global_rect()
 var occupied:=card.get_area()
 check(preview.is_preview_visible() and viewport.grow(1).encloses(outer),label+" visible and contained")
 check(absf(card.size.x/card.size.y-5.0/7.0)<.005,label+" portrait keeps 5:7")
 var growth:=UITextStandard.growth_for_role(UITextStandard.Role.BODY,preview)
 var flank_records:Array=[]
 for pair:Array in [[preview._aura_panel_container,preview._aura_side,240.0],[preview._gear_panel_container,preview._gear_side,200.0]]:
  var panel:Control=pair[0];var body:Control=pair[1]
  if not panel.visible:continue
  var box:=panel.get_global_rect();occupied+=box.get_area()
  var expected_height:=card.size.y
  check(box.size.x<=float(pair[2])*growth+1,label+" retains authored TCG flank width")
  check(absf(box.size.y-expected_height)<2,label+" flank spans the full card height")
  check(viewport.grow(1).encloses(box) and not box.intersects(card),label+" flank stays beside portrait in bounds")
  check(body.size.y<=box.size.y+1,label+" every effect/equipment row fits without scrolling")
  check(absf(box.position.y-card.position.y)<1,label+" flank top aligns with the card")
  flank_records.append({"rect":str(box),"expected_width_max":float(pair[2])*growth,"content_height":expected_height})
 if preview._aura_panel_container.visible and preview._gear_panel_container.visible:
  check(not preview._aura_panel_container.get_global_rect().intersects(preview._gear_panel_container.get_global_rect()),label+" status/equipment panels do not overlap")
 check(occupied/viewport.get_area()<.6,label+" opaque inspection occupies less than 60 percent of screen")
 for row:AuraSlotDisplay in preview._aura_rows:
  if not row.visible:continue
  check(row.get_global_rect().grow(1).encloses(row._name_label.get_global_rect()),label+" key/title fits its row")
  if row.compact_inspection:
   var font:Font=row._name_label.get_theme_font("font")
   var longest:=0.0
   for word:String in row._name_label.text.split(" "):longest=maxf(longest,font.get_string_size(word,HORIZONTAL_ALIGNMENT_LEFT,-1,row._name_label.get_theme_font_size("font_size")).x)
   check(row._name_label.size.x+1>=longest,label+" keys retain whole words")
   check(row.get_global_rect().grow(1).encloses(row._compact_value.get_global_rect()),label+" value fits its row")
   check(row._compact_value.get_content_height()<=row._compact_value.size.y+1,label+" wrapped value remains visible")
  check(row._name_label.get_theme_font_size("font_size")>=UITextStandard.size_for(UITextStandard.Role.CAPTION,row),label+" responsive text floor retained")
 check(not preview._aura_scroll.get_v_scroll_bar().visible and not preview._gear_scroll.get_v_scroll_bar().visible,label+" no hover scrollbar")
 metrics.append({"context":label,"window":str(get_window().size),"canvas":str(viewport.size),"outer":str(outer),"card":str(card),"flanks":flank_records,"occupied_fraction":occupied/viewport.get_area()})
func initially_bounded(preview:CardPreviewController,label:String) -> void:
 check(Rect2(Vector2.ZERO,get_viewport().get_visible_rect().size).grow(1).encloses(preview.get_preview_rect()),label+" first-frame inspection is bounded")
func unobscured(preview:CardPreviewController,control:Control,label:String) -> void:
 var boxes:Array[Control]=[preview._creature_panel,preview._aura_panel_container,preview._gear_panel_container]
 check(boxes.all(func(panel:Control)->bool:return not panel.visible or not panel.get_global_rect().intersects(control.get_global_rect())),label+" stays visible outside inspection")
func run() -> void:
 ProfileMgr.create_profile("Inspection context","res://icons_tcg/data/test/test_player_deck.tres")
 catalog=Catalog.new();catalog.rebuild(CardDatabase.get_all_cards())
 var collection:=Collection.new();collection.configure(catalog);check(collection.choose_starter(6)==OK,"isolated starter prepared")
 var oracle:=Oracle.new();oracle.configure(catalog);check(bool(oracle.claim(Oracle.utc_day(),812).get("ok",false)),"isolated Oracle fortune prepared")
 for config:Array in [[Vector2i(1280,720),false],[Vector2i(1024,600),true],[Vector2i(1920,1080),true],[Vector2i(1024,768),true]]:
  await configure_window(config[0],config[1])
  var tag:="%dx%d-%s"%[config[0].x,config[0].y,"handheld" if config[1] else "standard"]
  if config[0].x<config[0].y:tag="narrow-"+tag
  await oracle_context(tag)
  await elements_context(tag)
  await tcg_context(tag)
  if config[0].x==1024:await trackers_context(tag)
 UITextStandard._min_physical_px_cache=-1
 print("INSPECTION CONTEXT: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(0 if failures==0 else 1)
func oracle_context(tag:String) -> void:
 var view:=OracleView.new();view.configure(catalog);add_child(view);await frames(40)
 for mode in 3:
  MiniGameSettings.set_video(&"tcg",&"hover_info",mode)
  view.reward_card.pressed.emit();await frames()
  check(view._preview.is_preview_visible() and not view._preview._aura_panel_container.visible and not view._preview._gear_panel_container.visible,"real Oracle card-only mode %d "%mode+tag)
  view._preview.hide_preview()
 MiniGameSettings.set_video(&"tcg",&"hover_info",2)
 view.reward_card.pressed.emit();await frames(2);initially_bounded(view._preview,"Oracle "+tag);await frames(28)
 inspect_geometry(view._preview,"Oracle reward "+tag,true)
 check(not view._preview._aura_panel_container.visible and not view._preview._gear_panel_container.visible,"Oracle card never shows match status "+tag)
 unobscured(view._preview,view._back_button,"Oracle Back "+tag)
 await capture("oracle-reward-"+tag)
 var key:=InputEventKey.new();key.pressed=true;key.keycode=KEY_ESCAPE;view._preview._input(key);await frames()
 check(not view._preview.is_preview_visible(),"Oracle Escape dismisses detail "+tag)
 view._pet_display.pressed.emit();await frames(24)
 inspect_geometry(view._preview,"Oracle pet "+tag,true)
 await capture("oracle-pet-"+tag)
 var light:Dictionary={}
 for entry:Dictionary in catalog.cards.values():
  if int(entry.get("element",0))==8 and str(entry.get("kind",""))=="creature":light=entry;break
 view._preview.show_elements_card(light,get_viewport().get_visible_rect().size*.5);await frames()
 var bar:PanelContainer=view._preview._creature_panel._stats_area.get_node("ElementsTopBar")
 var name_label:Label=bar.get_node("Row/Name")
 var bg:Color=(bar.get_theme_stylebox("panel") as StyleBoxFlat).bg_color
 check(preload("res://mods/iconic_elements/scripts/card_adapter.gd").contrast_ratio(bg,name_label.get_theme_color("font_color"))>=4.5,"real Light title foreground contrasts with its surface "+tag)
 await capture("oracle-light-title-"+tag)
 view._preview.hide_preview();view.queue_free();await frames()
func elements_context(tag:String) -> void:
 var engine:=Match.new();var deck:Array=[];deck.resize(30);deck.fill("etg_v_1600")
 check(engine.start(catalog.cards,[deck,deck],[6,6],414,0),"native match starts "+tag)
 check(engine.sandbox_edit({"operation":"spawn","side":0,"zone":"creature","slot":0,"code":2102}),"native Devourer enters board "+tag)
 check(engine.sandbox_edit({"operation":"spawn","side":1,"zone":"creature","slot":0,"code":2102}),"native opponent enters board "+tag)
 var board:=SettledBattle.new();board.configure(catalog,engine,0);add_child(board);await frames(24);await board.wait_for_presentations()
 var unit:Dictionary=engine.players[0].creatures[0];var tile:Control=board._unit_controls[int(unit.uid)]
 var press:=InputEventScreenTouch.new();press.index=3;press.pressed=true;press.position=tile.size*.5;tile._gui_input(press);await frames(2);initially_bounded(board._preview,"Elements "+tag);await frames(22)
 inspect_geometry(board._preview,"Elements match "+tag,true)
 var desc_point:float=board._preview._creature_panel._atk_ability_text.get_theme_font_size("normal_font_size")*board._preview._creature_panel.scale.y
 var status_point:float=board._preview._aura_rows[0]._compact_value.get_theme_font_size("normal_font_size")
 check(absf(desc_point-status_point)<=1,"native description matches rendered status font "+tag)
 check(board._preview.get_preview_rect().end.x<=board._hand_area.get_global_rect().position.x,"native board hover stays left of hand "+tag)
 var value_x:=-1.0
 for row:AuraSlotDisplay in board._preview._aura_rows:
  if not row.visible:continue
  if value_x<0:value_x=row._compact_value.global_position.x
  check(absf(row._compact_value.global_position.x-value_x)<1,"native values share one aligned column "+tag)
 unobscured(board._preview,board._end_button,"Elements Done "+tag)
 await capture("elements-match-"+tag)
 press.pressed=false;tile._gui_input(press);await frames()
 check(not board._preview.is_preview_visible(),"native touch release dismisses hover "+tag)
 board._navigation.active=true;board._navigation.rebuild(board)
 var hand:Array=board._navigation.entries.filter(func(e:Dictionary)->bool:return e.kind=="hand")
 if not hand.is_empty():
  board._navigation.key=hand[0].key
  var inspect:=InputEventAction.new();inspect.action=&"ie_inspect";inspect.pressed=true;board._input(inspect);await frames()
  check(board._preview.is_preview_visible(),"controller opens native inspection "+tag)
  inspect_geometry(board._preview,"Elements controller hand "+tag,true)
  check(board._preview.get_preview_rect().end.x<=board._hand_area.get_global_rect().position.x,"native hand hover stays left of hand "+tag)
  await capture("elements-hand-"+tag)
  var cancel:=InputEventAction.new();cancel.action=&"ie_cancel";cancel.pressed=true;board._input(cancel);await frames()
  check(not board._preview.is_preview_visible(),"controller cancel dismisses native inspection "+tag)
 for mode in 3:
  MiniGameSettings.set_video(&"tcg",&"hover_info",mode);await frames()
  press.pressed=true;tile._gui_input(press);await frames()
  check(board._preview.is_preview_visible()==(mode>0),"native touch mode %d visibility "%mode+tag)
  check(board._preview._aura_panel_container.is_visible_in_tree()==(mode==2),"native touch mode %d status "%mode+tag)
  await capture("elements-mode-%d-"%mode+tag)
  press.pressed=false;tile._gui_input(press);await frames()
  if DisplayServer.get_name()!="headless":
   var button:Control=board._combat_log._info_btn
   var tap:=InputEventScreenTouch.new();tap.index=0;tap.pressed=true;tap.position=get_viewport().get_final_transform()*button.get_global_rect().get_center();Input.parse_input_event(tap);await frames(2)
   tap.pressed=false;Input.parse_input_event(tap);await frames()
   check(MiniGameSettings.video_index(&"tcg",&"hover_info")==posmod(mode+1,3),"actual top-bar touch cycles once "+tag)
   MiniGameSettings.set_video(&"tcg",&"hover_info",mode);button.grab_focus()
   var confirm:=InputEventKey.new();confirm.keycode=KEY_ENTER;confirm.pressed=true;Input.parse_input_event(confirm);await frames(2)
   confirm.pressed=false;Input.parse_input_event(confirm);await frames()
   check(MiniGameSettings.video_index(&"tcg",&"hover_info")==posmod(mode+1,3),"real focused top-bar confirm cycles once "+tag)
   button.release_focus()
 MiniGameSettings.set_video(&"tcg",&"hover_info",2)
 board.queue_free();await frames()
func tcg_context(tag:String) -> void:
 var battle:CardBattleController=load("res://icons_tcg/scenes/card_battle.tscn").instantiate();add_child(battle)
 var manager:=TCGMatchManager.new();battle.add_child(manager);battle.match_manager=manager
 manager.board_state=TCGBoardState.new();battle._game_board.board_state=manager.board_state
 manager.match_state=TCGMatchManager.MatchState.IN_PROGRESS;manager.current_phase=Constants.TurnPhase.PLAY;manager.is_player_turn=true;manager.active_spawn_points=3
 var definition:CardDefinition=CardDatabase.get_card(&"il_beast_tamer_jason").duplicate(true)
 definition.card_name="Beast Tamer Jason with a long identifying name"
 var card:=TCGCardInstance.create_from_definition(definition,true);card.creature_state=Constants.CreatureState.AWAKE;card.combat_turns_remaining=1;card.switch_stance(Constants.Stance.DEFENSE)
 for gear:CardDefinition in CardDatabase.get_all_cards():
  if gear.card_class==Constants.CardClass.GEAR and CardDatabase.get_active_card_texture(gear.id)!=null:
   card.equipped_weapon=TCGCardInstance.create_from_definition(gear,true);card.equipped_armor=card.equipped_weapon;break
 manager.board_state.get_back_row(true)[0]=card
 manager.board_state.get_back_row(false)[0]=TCGCardInstance.create_from_definition(definition,false)
 manager.board_state.player_hand.append(TCGCardInstance.create_from_definition(definition,true))
 battle._game_board.refresh_full_board();battle._refresh_hand();battle.interaction_state=CardBattleController.InteractionState.PLAY_IDLE;battle.set_hand_expanded(true);await frames(40)
 check(battle._hand_area._hand_cards.size()==1 and battle.is_hand_expanded(),"real TCG hand is expanded with a card "+tag)
 var slot:CardSlot=battle._game_board._player_back_slots[0]
 var press:=InputEventScreenTouch.new();press.index=4;press.pressed=true;press.position=slot.size*.5;slot._on_gui_input(press);battle._card_preview._process(1);await frames(2);initially_bounded(battle._card_preview,"TCG "+tag);await frames(28)
 inspect_geometry(battle._card_preview,"TCG match "+tag)
 check(battle._card_preview._aura_rows.all(func(row:AuraSlotDisplay)->bool:return not row.visible or row._detail_text.get_parsed_text()!="Ability"),"TCG ability rows retain their descriptions "+tag)
 check(battle._card_preview._gear_panel_container.visible,"real TCG equipment flank shown "+tag)
 check(battle._card_preview._amulet_slot.visible and battle._card_preview._shield_slot.visible and battle._card_preview._potion_slot.visible,"TCG empty gear placeholders retained "+tag)
 check(battle._card_preview._amulet_slot._gear_name_label.text=="Empty","TCG empty gear label retained "+tag)
 check(battle._card_preview._weapon_slot._art_rect.texture!=null,"equipped card artwork loaded "+tag)
 unobscured(battle._card_preview,battle._hand_area._end_button,"TCG End "+tag)
 unobscured(battle._card_preview,battle._combat_log,"TCG top bar "+tag)
 await capture("tcg-match-"+tag)
 var hand_card:TCGCardInstance=manager.board_state.player_hand[0]
 battle._card_preview.queue_preview(hand_card,battle._hand_area.get_global_rect().get_center(),true,manager.board_state,true,true);await frames()
 check(battle._card_preview.get_preview_rect().end.y<=battle._hand_area.get_global_rect().position.y,"TCG own-hand hover stays above expanded hand "+tag)
 await capture("tcg-hand-"+tag)
 battle._card_preview.queue_preview(card,slot.get_global_rect().get_center(),false,manager.board_state,true,true);await frames()
 var reference_path:="res://tools/ui35_reference/card_preview_controller.gd"
 if ResourceLoader.exists(reference_path):
  battle._card_preview.hide_preview()
  var reference:Control=load(reference_path).new();battle.add_child(reference)
  reference.queue_preview(card,slot.get_global_rect().get_center(),false,manager.board_state,true,true);await frames(30)
  var reference_box:Rect2=reference._aura_panel_container.get_global_rect()
  metrics.append({"context":"original TCG reference "+tag,"status_rect":str(reference_box),"gear_rect":str(reference._gear_panel_container.get_global_rect()),"card":str(reference._creature_panel.get_global_rect()),"preview_scale":str(reference._preview_panel.scale)})
  await capture("tcg-original-reference-"+tag)
  reference.queue_free();await frames()
  battle._card_preview.queue_preview(card,slot.get_global_rect().get_center(),false,manager.board_state,true,true);await frames()

 press.pressed=false;press.position=Vector2(-20,-20);slot._input(press);await frames()
 check(not battle._card_preview.is_preview_visible(),"TCG touch release dismisses hover "+tag)
 for mode in 3:
  MiniGameSettings.set_video(&"tcg",&"hover_info",mode);await frames()
  press.pressed=true;slot._on_gui_input(press);battle._card_preview._process(1);await frames()
  check(battle._card_preview.is_preview_visible()==(mode>0),"TCG touch mode %d visibility "%mode+tag)
  check(battle._card_preview._aura_panel_container.is_visible_in_tree()==(mode==2),"TCG touch mode %d status "%mode+tag)
  if mode>0:check(battle._card_preview.get_preview_rect().end.y<=battle._hand_area.get_global_rect().position.y,"TCG preview stays above full-width hand "+tag)
  if DisplayServer.get_name()!="headless":
   var button:Control=battle._combat_log._info_btn
   MiniGameSettings.set_video(&"tcg",&"hover_info",mode);button.grab_focus()
   var confirm:=InputEventKey.new();confirm.keycode=KEY_ENTER;confirm.pressed=true;Input.parse_input_event(confirm);await frames(2)
   confirm.pressed=false;Input.parse_input_event(confirm);await frames()
   check(MiniGameSettings.video_index(&"tcg",&"hover_info")==posmod(mode+1,3),"TCG focused top-bar confirm cycles once "+tag)
   button.release_focus();MiniGameSettings.set_video(&"tcg",&"hover_info",mode)
   press.pressed=true;slot._on_gui_input(press);battle._card_preview._process(1);await frames()
  await capture("tcg-mode-%d-"%mode+tag)
  press.pressed=false;slot._input(press);await frames()
 MiniGameSettings.set_video(&"tcg",&"hover_info",2)
 battle.queue_free();await frames()
func trackers_context(tag:String) -> void:
 var score:=ScoreHistoryOverlay.new();add_child(score);await frames()
 check(score._close_button.has_node("UITextResponder"),"score Close follows responsive text roles "+tag)
 check((score._close_button.get_theme_stylebox("normal") as StyleBoxFlat).bg_color==MenuStyle.EXIT_FILL,"score Close red "+tag)
 score._help_mode="touch";score._show_hint();await frames()
 check(not "Wheel" in score._hint_popup._message_label.text,"touch chart help has no mouse instructions "+tag)
 check((score._hint_popup._ok_button.get_theme_stylebox("normal") as StyleBoxFlat).bg_color==MenuStyle.EXIT_FILL,"tracker help Close red "+tag)
 score._hint_popup.queue_free();await frames();await capture("score-tracker-"+tag)
 score.queue_free();await frames()
 var account:=Accounts.new();account.configure({"currency_id":"doubloons","currency_label":"Doubloons"});add_child(account);await frames()
 check(account._close_button.has_node("UITextResponder"),"currency Close follows responsive text roles "+tag)
 check((account._close_button.get_theme_stylebox("normal") as StyleBoxFlat).bg_color==MenuStyle.EXIT_FILL,"currency Close red "+tag)
 await capture("currency-tracker-"+tag)
 account.queue_free();await frames()
