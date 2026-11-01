extends Node
const Config=preload("res://shared/vfx/tracer_configuration.gd")
const Visual=preload("res://shared/vfx/combat_path_visual.gd")
var out:=OS.get_environment("PARITY_PCM_DIR").get_base_dir()
func _ready()->void:
 process_mode=Node.PROCESS_MODE_ALWAYS
 get_tree().paused=false
 print("VFX40 render start")
 await get_tree().process_frame
 if DisplayServer.get_name()=="headless":get_tree().quit(2);return
 var stats:Array=[]
 for dimensions in [Vector2i(1280,720),Vector2i(915,412)]:
  var vp:=SubViewport.new();vp.size=dimensions;vp.render_target_update_mode=SubViewport.UPDATE_ALWAYS;add_child(vp)
  var bg:=ColorRect.new();bg.color=Color("141c29");bg.size=dimensions;vp.add_child(bg)
  var overlay:=AttackArrowsOverlay.new();overlay.size=dimensions;vp.add_child(overlay)
  var previews:Array[Dictionary]=[]
  var ids=["mg_fire_mage_mik","mg_ice_mage_ram","mg_arch_mage_mara"]
  for i in 3:
   var def:CardDefinition=CardDatabase.get_card(ids[i]);var card:=TCGCardInstance.create_from_definition(def,true);card.stance=Constants.Stance.ATTACK
   var y:float=50.0+i*(dimensions.y-70.0)/3.0
   for x in [15.0,dimensions.x-115.0]:
    var panel:CardSlot=preload("res://icons_tcg/ui/card_slot.tscn").instantiate();panel.position=Vector2(x,y-20);panel.size=Vector2(100,100);vp.add_child(panel);panel.update_display(card)
   var label:=Label.new();label.position=Vector2(140,y-28);label.text=def.card_name+" · preview above / live below";label.add_theme_font_size_override("font_size",18);vp.add_child(label)
   var ability:CardAbility=def.attack_ability;var config:=Config.resolve(ability,ability.element)
   previews.append({"source":card,"from_global":Vector2(125,y+20),"to_global":Vector2(dimensions.x-130,y+20),"damage":1,"element":ability.element})
   var request:=AttackArrowsOverlay.FlashRequest.new(Vector2(125,y+55),Vector2(dimensions.x-130,y+55),1,ability.element)
   request.tracer_particle_id=config.tracer_particle_id;request.tracer_options=config.tracer_options;request.duration_scale=8
   overlay.add_flash_request(request)
  print("VFX40 cards constructed ",dimensions)
  overlay.set_preview_arrows(previews)
  for frame in 20:await get_tree().process_frame
  print("VFX40 frames settled ",dimensions)
  await RenderingServer.frame_post_draw
  vp.get_texture().get_image().save_png(out.path_join("preview-live-%dx%d.png"%[dimensions.x,dimensions.y]))
  overlay.clear_all();vp.queue_free();await get_tree().process_frame
 # Bounded stress is explicitly a renderer microbenchmark, not full-board gameplay performance.
 var root:=Node2D.new();add_child(root)
 for tier in [1,2,3]:
  var nodes:Array=[]
  for i in 32:
   var node:=Visual.new();root.add_child(node);node.position=Vector2(30,(i%16)*35);node.configure(2,800,3.25,Color.ORANGE,30,tier,{"beam_density":3,"beam_flow":1,"beam_flow_velocity":600});nodes.append(node)
  for frame in 20:await get_tree().process_frame
  var samples:Array[float]=[];var before:=Time.get_ticks_usec()
  for frame in 120:
   await get_tree().process_frame
   var now:=Time.get_ticks_usec();samples.append((now-before)/1000.0);before=now
  samples.sort();stats.append({"tier":tier,"p50_ms":samples[60],"p95_ms":samples[114],"max_ms":samples[-1],"active_motes":Visual.active_motes,"effects":32,"damage_scale":3.25,"density":3})
  for node in nodes:node.queue_free()
  await get_tree().process_frame
 var f:=FileAccess.open(out.path_join("render-performance.json"),FileAccess.WRITE);f.store_string(JSON.stringify(stats,"  "));f.close()
 root.queue_free();await get_tree().process_frame
 print("VFX40 rendered captures and bounded stress complete ",stats)
 get_tree().quit()
