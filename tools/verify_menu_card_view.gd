extends Node
var failures:=0
var checks:=0
func check(ok:bool,label:String)->void:
 checks+=1
 if not ok:failures+=1;push_error(label)
func frames(n:=1)->void:
 for i in n:await get_tree().process_frame
func nodes(node:Node)->int:
 var total:=1
 for child in node.get_children():total+=nodes(child)
 return total
func wait_ready(view:Node)->void:
 var deadline:=Time.get_ticks_msec()+20000
 while not bool(view.get_meta("menu_ready",false)) and Time.get_ticks_msec()<deadline:await frames()
 check(bool(view.get_meta("menu_ready",false)),"complete visible content")
func _ready()->void:
 if not preload("res://mods/iconic_elements/tests/test_profile_guard.gd").require_isolated("UI48 menu cards"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run()->void:
 ProfileMgr.create_profile("UI48 isolated","res://shared/data/decks/s25_starter_decks/trashfighters.tres");DevTools.set_dev_tools_enabled(true)
 var tile=load("res://icons_tcg/ui/menu_card_view.gd").new();tile.browser_art_managed=true;tile.show_base_stats=true;add_child(tile);tile.size=Vector2(205,280)
 var clicked:Array=[];tile.hand_card_clicked.connect(func(i:int):clicked.append(i))
 for definition:CardDefinition in CardDatabase.get_all_cards():
  var inst:=TCGCardInstance.create_from_definition(definition,true)
  tile.setup(inst,7)
  check(tile.get_card_def()==definition and tile.get_card_instance()==inst,"bound identity")
  check(tile._values==[definition.hp,definition.attack,definition.defense,StatDisplay.speed_display_value(definition.card_class,definition.speed)],"printed stats")
  check(tile._name_label.text==definition.card_name,"full title model")
  tile.set_locked(true);tile.set_violation(true);tile.set_selected(true);tile.set_dimmed(true)
  tile.setup(inst,8)
  check(not tile._locked and not tile._violation and not tile._selected and not tile._dimmed,"all recycled flags reset")
  tile.release_art()
  check(tile.get_card_def()==null and tile.get_card_instance()==null and tile._name_label.text.is_empty(),"park clears identity/text")
 check(nodes(tile)<=12,"bounded core node count")
 var d:CardDefinition=CardDatabase.get_all_cards()[0]
 tile.setup(TCGCardInstance.create_from_definition(d,true),23);tile._activate()
 check(clicked==[23],"activation uses current slot")
 tile._preview_touch_index=2;tile.release_art();check(tile._preview_touch_index==-1,"park clears active touch")
 tile._activate();check(clicked==[23] and tile.hand_index==-1,"parked tile cannot emit stale activation")
 tile.queue_free();await frames(3)
 var catalog=load("res://mods/iconic_elements/scripts/catalog.gd").new();catalog.rebuild(CardDatabase.get_all_cards())
 var adapter=load("res://mods/iconic_elements/scripts/card_adapter.gd")
 var source=load("res://mods/iconic_elements/scripts/menu_card_view.gd")
 var elt=source.create(true);elt.browser_art_managed=true;add_child(elt);elt.size=Vector2(205,280)
 var image:=Image.create(4,4,false,Image.FORMAT_RGBA8);image.fill(Color.RED);var texture:=ImageTexture.create_from_image(image)
 for data:Dictionary in catalog.cards.values():
  var model=adapter.presentation(data,false)
  elt.setup_presentation(model,2)
  check(elt.get_presentation()==model and elt._name_label.text==model.title,"Elements identity")
  check(elt._rules_source==adapter.formatted_rules(data),"shared full rules")
  check(elt._art_stats.text==adapter.stats_bbcode(data),"shared art stats")
  elt.apply_browser_artwork(texture);check(elt._art_rect.texture==texture,"current artwork applied")
  elt.release_art();elt.apply_browser_artwork(texture)
  check(elt.get_presentation()==null and elt._art_rect.texture==null and elt._rules.text.is_empty() and elt._badges.text.is_empty(),"reset rejects unbound art and clears rich text")
 check(nodes(elt)<=12,"bounded Elements node count")
 var concealed:Dictionary=catalog.cards.values()[0].duplicate(true);concealed.hidden=true
 elt.setup_presentation(adapter.presentation(concealed,false));elt.apply_browser_artwork(texture)
 check(not elt._bound_identity and elt._art_rect.texture==null,"concealed model never reveals artwork")
 elt.queue_free();await frames(3)
 var view=load("res://icons_tcg/scenes/deck_builder.tscn").instantiate();add_child(view);await wait_ready(view)
 check(view._inventory_browser.menu_tiles,"TCG menu opts in")
 check(view._inventory_browser._tiles[0].get_script().resource_path.ends_with("menu_card_view.gd"),"production core uses lightweight face")
 view.queue_free();await frames(8)
 var service=load("res://mods/iconic_elements/scripts/collection_service.gd").new();service.configure(catalog);service.choose_starter(6)
 var collection=load("res://mods/iconic_elements/scripts/collection_view.gd").new();collection.configure(catalog,true);add_child(collection);await wait_ready(collection)
 check(collection._inventory_browser._tiles[0].get_script().resource_path.ends_with("menu_card_view.gd"),"production Elements uses lightweight face")
 collection._switch_mode(false);await frames(20)
 check(not collection._inventory_browser._tiles[0].compact_face,"deck retains hand composition")
 collection._set_stacked(true);await frames(20)
 check(collection._inventory_browser._tiles[0].stacked,"stacked presentation")
 collection.queue_free();await frames(10)
 var picker=load("res://icons_tcg/ui/card_picker_popup.gd").new();add_child(picker);picker.open();await frames(30)
 check(picker._browser.menu_tiles,"editor Load Card opts into menu faces")
 check(picker._browser._tiles[0].get_script().resource_path.ends_with("menu_card_view.gd"),"editor picker uses lightweight cards")
 picker.close();await frames(3)
 check(picker._browser._bound.is_empty(),"editor close parks bindings")
 picker.open();await frames(20);check(not picker._browser._bound.is_empty(),"editor reopen restores current data")
 picker.queue_free();await frames(8)
 print("UI48_CHECKS ",checks," checks ",failures," failures")
 AudioMgr.request_quit(1 if failures else 0)
