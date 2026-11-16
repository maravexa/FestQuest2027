extends Node
class EmpireProbe:
 extends EIMainController
 var launched:Dictionary={}
 func _start_match(config:Dictionary)->void:launched=config
var failures:=0
var checks:=0
func check(ok:bool,label:String)->void:
 checks+=1;print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func frames(n:=8)->void:
 for i in n:await get_tree().process_frame
func shot(tag:String)->void:
 if DisplayServer.get_name()=="headless":return
 await RenderingServer.frame_post_draw
 get_viewport().get_texture().get_image().save_png(OS.get_environment("TCG_CONFORMANCE_CAPTURE_DIR").path_join(tag+".png"))
func resize(extent:Vector2i,large:bool)->void:
 UITextStandard._min_physical_px_cache=24 if large else 12
 get_window().content_scale_mode=Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
 get_window().content_scale_size=Vector2i(roundi(float(extent.x)/extent.y*1080),1080)
 get_window().content_scale_aspect=Window.CONTENT_SCALE_ASPECT_KEEP_HEIGHT
 get_window().size=extent
 await frames(15)
func _ready()->void:
 if OS.get_environment("TCG_CONTRACT_USER_ROOT").is_empty():get_tree().quit(2);return
 run.call_deferred()
func run()->void:
 ProfileMgr.create_profile("UI round 2","res://icons_tcg/data/test/test_player_deck.tres")
 DevTools.set_dev_tools_enabled(true)
 for large:bool in [false,true]:
  for extent:Vector2i in [Vector2i(1920,1080),Vector2i(1280,720),Vector2i(1024,600),Vector2i(1024,768)]:
   await resize(extent,large)
   var tag:="%dx%d-%s"%[extent.x,extent.y,"large" if large else "normal"]
   var menu:=EmpireProbe.new();menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);add_child(menu);await frames()
   check(menu._menu.find_children("*","Button",true,false).all(func(b:Button):return b.text!="HELP"),tag+" Empire title omits Help")
   menu._show_setup();await frames()
   check(menu._setup.personality.get_item_metadata(0)==-1,tag+" default AI strategy remains random")
   if not large and extent==Vector2i(1920,1080):
    seed(4981);var strategies:={}
    for attempt in 12:
     menu._launch_new_match()
     for mode in menu.launched.ai_personalities:strategies[mode]=true
    check(strategies.size()>1,"default random strategy produces varied existing AI modes")
    randomize()
   var buttons:Array=menu._setup.find_children("*","Button",true,false).filter(func(b:Button):return b.is_visible_in_tree())
   for button:Button in buttons:
    check(get_viewport().get_visible_rect().grow(2).encloses(button.get_global_rect()),tag+" setup choice contained: "+button.text)
   check(menu._setup.find_children("*","ScrollContainer",true,false).all(func(c:Control):return not c.is_visible_in_tree()),tag+" skirmish has no scrolling dependency")
   await shot(tag+"-empire-skirmish")
   menu._setup._faction_buttons[2].pressed.emit();menu._setup._map_buttons[1].pressed.emit();menu._opp_opt.select(2);menu._setup.personality.select(1);menu._launch_new_match()
   check(menu.launched.enemy_factions.size()==3 and menu.launched.ai_personalities.all(func(n):return n==0),tag+" setup maps real opponent count and AI strategy")
   check(not menu.launched.enemy_factions.has(menu.launched.player_faction),tag+" opponents exclude selected faction")
   check(menu.launched.player_faction==EILibrary.S25_GUILDS[2],tag+" faction button configures its actual faction")
   check(menu.launched.map_id==EILibrary.maps()[1].id,tag+" battlefield button configures its actual map")
   menu.queue_free();await frames()
   var mini:MiniMainController=load("res://icons_mini/scenes/mini_main.tscn").instantiate();add_child(mini);await frames(20)
   for tile:Button in mini._tiles:
    if not tile.visible:continue
    var metadata:PanelContainer=tile.get_node("GameMetadata")
    check(absf(tile.size.x-tile.size.y)<1,tag+" game cover stays square")
    check(tile.get_global_rect().grow(1).encloses(metadata.get_global_rect()),tag+" metadata fits inside cover")
    check(not (tile.get_node("GameMetadata/Content/Name") as Label).text.is_empty(),tag+" name inside tile")
    check(not (tile.get_node("GameMetadata/Content/Achievements") as Label).text.is_empty(),tag+" achievements inside tile")
    check((tile.get_node("GameArt") as TextureRect).texture!=null,tag+" square artwork loaded")
   check(mini._column.get_child_count()==3,tag+" metadata no longer below game squares")
   await shot(tag+"-icons-mini")
   if large and extent==Vector2i(1024,768):
    for index in mini._games.size():
     mini._select_page(index);await get_tree().create_timer(0.3).timeout
     check(mini._tiles[2].get_node("GameMetadata/Content/Name").text==mini._game_name(mini._games[index]),"rendered artwork and metadata follow "+str(mini._games[index].game_id))
     await shot(tag+"-icons-mini-"+str(mini._games[index].game_id))
   mini.queue_free();await frames()
   var root:=Control.new();root.size=get_viewport().get_visible_rect().size;add_child(root)
   var hud:=EIHud.new();hud.setup(root,func(_d):pass,func(_s):pass,func():pass);hud.build();hud.world=EIWorld.new();hud._refresh_build_names();hud._refresh_costs(EIEconomy.new());await frames(12)
   check(hud._tabs.visible==(extent.x<1600 or large),tag+" physical width selects readable compact command bar")
   check(hud._build_entries.size()>=7 and hud._build_entries.all(func(e:Dictionary):return EILibrary.mod_id_for_building(e.def.id)!="example_ei"),tag+" live build palette uses real building definitions")
   check(hud._section_nodes[0].find_children("*","ScrollContainer",true,false).is_empty(),tag+" building commands never need scrolling")
   for entry:Dictionary in hud._build_entries:
    check(root.get_global_rect().grow(2).encloses(entry.button.get_global_rect()),tag+" real build choice contained")
    check(entry.name_label.get_theme_font("font").get_string_size(entry.name_label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,entry.name_label.get_theme_font_size("font_size")).x<=entry.name_label.size.x+1,tag+" complete real building name fits")
   await shot(tag+"-empire-build")
   hud.world.free();root.queue_free();await frames()
 var td:TDMainController=load("res://icons_td/scenes/td_main.tscn").instantiate();add_child(td);await frames(15)
 check(td._map_editor_button.text=="EDITOR" and td._particle_editor_button==null,"one TD title editor entry")
 td._open_editor_menu();await frames()
 var entries:Array=td._editor_menu.find_children("*","Button",true,false).filter(func(b:Button):return b.text in ["MAP / CARD EDITOR","PARTICLE EDITOR"])
 check(entries.size()==2,"TD editor menu contains both existing launch routes")
 await shot("td-editor-menu")
 preload("res://shared/ui/overlay_host.gd").route_system_back(get_viewport());await frames()
 check(td._editor_menu==null,"system Back dismisses the editor chooser without leaving TD")
 for caption:String in ["MAP / CARD EDITOR","PARTICLE EDITOR"]:
  td._open_editor_menu();await frames()
  for button:Button in td._editor_menu.find_children("*","Button",true,false):
   if button.text==caption:button.pressed.emit();break
  await frames(20)
  check(td._editor_menu==null,"TD route dismisses its menu before opening "+caption)
  if caption=="MAP / CARD EDITOR":
   check(td._editor_instance is EditorTabHost,"TD keeps the existing Map/Card Editor host")
   td._on_editor_closed()
  else:
   check(is_instance_valid(td._particle_editor_instance),"TD keeps the existing Particle Editor")
   if is_instance_valid(td._particle_editor_instance):check(td._particle_editor_instance.card_preview_factory.is_valid(),"TD particle route retains the tower preview factory")
   if is_instance_valid(td._particle_editor_instance):td._particle_editor_instance._request_close()
  await frames(12)
 td._open_editor_menu();await frames();DevTools.set_dev_tools_enabled(false);await frames()
 check(td._editor_menu==null and not td._map_editor_button.visible,"disabling developer tools also closes the editor chooser")
 td.queue_free();await frames()
 await verify_action_pages()
 verify_elements_progress()
 var brawl:Control=load("res://icon_brawl/scenes/ib_main.tscn").instantiate();add_child(brawl);await frames()
 check(brawl._menu.find_children("*","Button",true,false).all(func(b:Button):return b.text!="HELP"),"Brawl title omits Help")
 brawl.queue_free();await frames()
 print("MINI UI ROUND2: %d checks; %d failures"%[checks,failures])
 AudioMgr.request_quit(0 if failures==0 else 1)

func verify_action_pages()->void:
 var host:=Control.new();host.size=get_viewport().get_visible_rect().size;add_child(host)
 var panel:=EIBuildingPanel.new();panel.setup(null,host,func():return null,func():pass)
 panel.reserved_height=func():return 300.0
 panel._panel=PanelContainer.new();host.add_child(panel._panel)
 var body:=VBoxContainer.new();var calls:={"count":0}
 for index in 20:
  var action:=EIWidgets.make_button("Action %d"%index);action.custom_minimum_size.y=64
  action.pressed.connect(func():calls.count+=1);body.add_child(action)
 panel._attach_body(body);panel._position(null);await frames()
 check(panel._panel.find_children("*","ScrollContainer",true,false).is_empty(),"entity actions have no scroll container")
 check(panel._pager._pages.size()>1,"dense entity actions use explicit pages")
 for page in panel._pager._pages.size():
  panel._position(null);await frames()
  for action:Button in body.get_children():
   if action.visible:
    check(panel._panel.get_global_rect().encloses(action.get_global_rect()),"paged entity action stays inside its panel")
    action.pressed.emit()
  check(panel._panel.get_global_rect().end.y<=host.size.y-300,"entity page stays above real HUD reserve")
  if page+1<panel._pager._pages.size():panel._pager._next.pressed.emit()
 check(calls.count==20,"every existing entity action remains reachable exactly once")
 panel.close();host.queue_free();await frames()
func verify_elements_progress()->void:
 var provider:=TCGRulesetHost.provider_for_identity({"id":&"iconic_elements"})
 var path:=ProfileMgr.get_profile_path("iconic_elements_collection.json")
 var file:=FileAccess.open(path,FileAccess.WRITE)
 file.store_string(JSON.stringify({"owned":{"a":2,"b":1,"c":0},"progression":{"score":37,"match_count":9,"wins":{"0":2,"1":3}}}));file.close()
 var before:=FileAccess.get_file_as_string(path)
 check(provider.launcher_progress()=="Cards unlocked: 2 · Score: 37 · Wins: 5 · Matches: 9","Elements tile reads actual card, score, win and match counters")
 check(FileAccess.get_file_as_string(path)==before,"reading launcher metadata leaves the owned profile untouched")
