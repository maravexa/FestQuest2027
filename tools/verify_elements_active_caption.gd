extends Node
const Catalog=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd")
const Match=preload("res://mods/iconic_elements/scripts/seasons/s25_match.gd")
const Battle=preload("res://mods/iconic_elements/scripts/seasons/s25_battle_view.gd")
var failures:=0
func _ready()->void:
 if not preload("res://mods/iconic_elements/tests/test_profile_guard.gd").require_isolated("Active caption rendering"):get_tree().quit(2);return
 run.call_deferred()
func run()->void:
 ProfileMgr.create_profile("Active caption","res://icons_tcg/data/test/test_player_deck.tres")
 var catalog:=Catalog.new();catalog.attach_checked_artwork()
 var mage:String=catalog.id_for_source("mg_fire_mage_mik");var deck:Array=[];var foe:Array=[]
 for i in 30:deck.append(mage if i<6 else "etg_v_1600");foe.append("etg_v_1800")
 var engine:=Match.new()
 if not engine.start(catalog.cards,[deck,foe],[6,8],73,0):print("FAIL ",engine.error);AudioMgr.request_quit(1);return
 for step in 128:
  if engine.players[0].creatures.any(func(unit:Dictionary)->bool:return unit.id==mage):break
  if not engine.ai_step():break
 var battle:=Battle.new();battle.configure(catalog,engine,0);add_child(battle)
 await get_tree().create_timer(3.4).timeout
 for extent:Vector2i in [Vector2i(1280,720),Vector2i(1024,768)]:
  get_window().size=extent;get_window().content_scale_size=Vector2i(roundi(float(extent.x)/extent.y*1080),1080);get_window().content_scale_aspect=Window.CONTENT_SCALE_ASPECT_KEEP_HEIGHT
  for i in 25:await get_tree().process_frame
  var found:=false
  for widget:Control in battle._widgets.values():
   if widget.get_script()==preload("res://mods/iconic_elements/scripts/card_view.gd") and widget.data.get("id")==mage and widget.data.get("slot",-1)>=0:
    found=widget._ability.visible and "[img=14x14]" in widget._ability.text and "Fire Bolt" in widget._ability.text and widget._ability.get_content_height()<=widget._ability.size.y
  if not found:failures+=1
  print(("PASS " if found else "FAIL ")+"real native active caption has cost, orb and unclipped ability line "+str(extent))
  var directory:String=OS.get_environment("TCG_CONFORMANCE_CAPTURE_DIR")
  if DisplayServer.get_name()!="headless" and not directory.is_empty():
   await RenderingServer.frame_post_draw;get_viewport().get_texture().get_image().save_png(directory.path_join("active-caption-%dx%d.png"%[extent.x,extent.y]))
 battle.queue_free();print("ELEMENTS ACTIVE CAPTION: ",failures," failures");AudioMgr.request_quit(1 if failures else 0)
