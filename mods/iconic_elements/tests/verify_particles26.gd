extends Node
const Library=preload("res://shared/util/particle_preset_library.gd")
const Catalog=preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match=preload("res://mods/iconic_elements/scripts/match.gd")
const View=preload("res://mods/iconic_elements/scripts/battle_view.gd")
const Adapter=preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Custom=preload("res://mods/iconic_elements/scripts/card_customization.gd")
const Presentation=preload("res://mods/iconic_elements/scripts/ability_presentation.gd")
const Defaults=preload("res://mods/iconic_elements/scripts/particle_defaults.gd")
const CoreDefaults=preload("res://shared/vfx/element_particle_defaults.gd")
const Preset=preload("res://shared/types/particle_preset.gd")
const PathEffect=preload("res://shared/vfx/particle_path_effect_2d.gd")
const Editor=preload("res://mods/iconic_elements/scripts/card_settings_editor.gd")
const AV=preload("res://mods/iconic_elements/scripts/semantic_av.gd")
var checks:=0
var failures:=0
var inventory:Array=[]
func check(ok:bool,label:String):
 checks+=1
 if not ok:failures+=1;push_error(label)
func _ready():
 if not preload("res://mods/iconic_elements/tests/test_profile_guard.gd").require_isolated("Particles26"):AudioMgr.request_quit(2);return
 run.call_deferred()
func settle(view):
 var start:=Time.get_ticks_msec()
 while view.is_presenting_actions() and Time.get_ticks_msec()-start<15000:await get_tree().process_frame
 check(not view.is_presenting_actions(),"bounded causal presentation")
func run():
 MiniGameSettings.set_video(&"iconic_elements",&"particle_quality",3)
 var c=Catalog.new();c.rebuild(CardDatabase.get_all_cards())
 for card:CardDefinition in CardDatabase.get_all_cards():
  for field:String in ["attack_ability","defense_ability","passive_ability","gear_ability","special_ability"]:
   var ability=card.get(field)
   if ability==null or int(ability.element)!=Constants.ElementType.STORM:continue
   inventory.append({"card":str(card.id),"name":card.card_name,"field":field,"ability":ability.ability_name,"damage":ability.damage_modifier,"keyword":str(ability.keyword),"authored":str(ability.tracer_particle_id)})
   check(CoreDefaults.tracer_for(ability.element,ability.tracer_particle_id)==(&"common_lightning_bolt" if ability.tracer_particle_id==&"" else ability.tracer_particle_id),"semantic STORM routes to bolt; authored selection wins")
 for code:int in [1905,3905,2202,4202]:
  var card:Dictionary=c.cards["etg_v_%d"%code]
  check(Defaults.event_tracer(int(card.element),card,{"type":"ability_target"})==&"common_lightning_bolt","electrical spell identity")
 for code:int in [2201,4201,4206]:check(Defaults.event_tracer(12,c.cards["etg_v_%d"%code],{"type":"attack_target"})==&"common_lightning_bolt","electrical creature identity")
 check(Defaults.event_tracer(6,c.cards.etg_v_3608,{"type":"ability_target"})==&"iconic_elements_flame_beam","Fire Storm remains fire")
 var quanta:Resource=Library.load_by_id("iconic_elements_quanta_generation",&"iconic_elements")
 for extent:float in [75.0,150.0,300.0]:
  var particle=CPUParticles2D.new();quanta.apply_to(particle,extent)
  check(is_equal_approx(particle.scale_amount_max*quanta.texture_size/extent,.048),"quanta pixel/card ratio invariant")
  check(is_equal_approx(particle.initial_velocity_max/extent,70.0/300.0),"motion/card ratio invariant")
  particle.free()
 var mixed=Preset.new();mixed.path_style=Preset.PathStyle.LIGHTNING_BOLT;mixed.visual_mode=Preset.VisualMode.CENTER_EXPLOSION
 var companion=mixed.make_companion(100.0)
 check(companion.style==4,"explicit path family wins over impact mode in preview as in gameplay")
 companion.free()
 var legacy=Preset.new();var legacy_particle=CPUParticles2D.new();legacy.apply_to(legacy_particle,100.0)
 check(is_equal_approx(legacy_particle.scale_amount_max,legacy.scale_max),"legacy presets retain tuning");legacy_particle.free()
 var path:=OS.get_environment("TCG_CONTRACT_USER_ROOT")+"/particles26-cards.json"
 c.load_customizations(path)
 var override:Dictionary={"ability_presentation":{"photosynthesis":{"sound_effect_id":"elements_private/38","projectile_style":"lightning_beam","impact_particle_id":"common_element_impact"}}}
 check(Presentation.key_for({"type":"ability_resolved","skill_id":"v_storm","ability_name":"Storm"},{})=="storm","native skill ID takes precedence over label")
 check(Custom.valid(override),"valid data-only scoped overrides")
 check(not Custom.valid({"ability_presentation":{"photosynthesis":{"sound_effect_id":"/tmp/unsafe.wav"}}}),"reject arbitrary sound paths")
 check(not Custom.valid({"projectile_style":"unknown"}),"reject unknown family")
 check(Custom.valid({"impact_particle_id":"missing_peer_preset"}),"retain safe absent peer references")
 check(c.save_card("etg_v_1503",override)==OK,"save scoped presentation")
 var loaded=Catalog.new();check(loaded.load_customizations(path),"reload profile");loaded.rebuild(CardDatabase.get_all_cards())
 check(loaded.cards.etg_v_1503.ability_presentation==override.ability_presentation,"roundtrip preserves scope")
 check(Custom.native_overrides(loaded.cards).is_empty(),"presentation does not change engine rules")
 var editor=Editor.new();editor.configure(loaded,"etg_v_1503");add_child(editor);await get_tree().process_frame
 editor._presentation_scope="photosynthesis"
 editor._set_presentation_value("projectile_style","lightning_bolt")
 check(editor.changes().ability_presentation.photosynthesis.projectile_style=="lightning_bolt","editor saves scoped family")
 editor._save();check(loaded.cards.etg_v_1503.ability_presentation.photosynthesis.projectile_style=="lightning_bolt","editor commit reaches catalogue")
 editor.queue_free();await get_tree().process_frame
 var deck=[];deck.resize(40);deck.fill("etg_v_1600")
 for side in [0,1]:
  var model=Match.new();check(model.start(loaded.cards,[deck,deck],[6,6],97,side),"native start with custom data")
  model.sandbox_edit({"operation":"spawn","side":side,"zone":"creature","slot":0,"code":1503})
  var uid=int(model.players[side].creatures[0].uid)
  model.sandbox_edit({"operation":"edit_card","uid":uid,"casts":1})
  model.sandbox_edit({"operation":"quanta","side":side,"element":8,"value":75})
  var view=View.new();view.configure(loaded,model,side,true);add_child(view);await get_tree().process_frame;await settle(view)
  var heard=[];var listener=func(id,_stream,_voice):heard.append(str(id))
  AudioMgr.sfx_started.connect(listener)
  for i in 2:
   check(model.activate(side,uid),"natural customized ability activation")
   view.refresh();await get_tree().process_frame;await settle(view)
  check(heard==["elements_private/38","elements_private/38"],"exactly one custom original cue per activation")
  print("CUSTOM_AUDIO|",side,"|",heard)
  AudioMgr.sfx_started.disconnect(listener)
  check(model.wire_catalog().etg_v_1503.ability_presentation==loaded.cards.etg_v_1503.ability_presentation,"wire data retains presentation only")
  view.queue_free();await get_tree().process_frame
 check(loaded.save_card("etg_v_1503",{})==OK and not loaded.cards.etg_v_1503.has("ability_presentation"),"reset restores backward-compatible defaults")
 await quality_contract()
 if DisplayServer.get_name()!="headless":
  await editor_screens(c)
  await render_families(c)
  await preview_contract(c,quanta)
 var out:=OS.get_environment("PARITY_PCM_DIR").get_base_dir()
 FileAccess.open(out+"/electrical-inventory.json",FileAccess.WRITE).store_string(JSON.stringify(inventory,"\t"))
 print("PARTICLES26 ",checks," checks ",failures," failures; core STORM rows=",inventory.size())
 AudioMgr.request_quit(0 if failures==0 else 1)
func render_families(c):
 for viewport_size:Vector2i in [Vector2i(1920,1080),Vector2i(1024,600)]:
  get_window().size=viewport_size;await get_tree().process_frame
  for family:int in [1,2,3,4,5]:
   var host:=Control.new();add_child(host)
   var effects:Array=[]
   var width:=get_viewport().get_visible_rect().size.x/7.6
   for element in 13:
    var tile=preload("res://mods/iconic_elements/scripts/card_view.gd").new()
    var card:Dictionary=c.cards.etg_v_1503.duplicate(true);card.element=element
    tile.configure(card);tile.size=Vector2(width,width);tile.position=Vector2(12+(element%7)*(width+8),100+(element/7)*(width+65));host.add_child(tile)
    var effect:=PathEffect.new();host.add_child(effect);effects.append(effect)
    var tint:=Adapter.element_text_color(element)
    if family==5:
     var impact:Resource=Library.load_by_id("common_element_impact",&"iconic_elements")
     effect.configure_impact(impact,tile.position+tile.size*.5,.8,width/100.0,&"iconic_elements",PackedColorArray([tint]))
    else:
     var preset:=Preset.new();preset.path_style=family;preset.inherit_element_color=true
     effect.configure_tracer(preset,tile.position+Vector2(0,width*.5),tile.position+Vector2(width,width*.5),.1,.8,width/100.0,&"iconic_elements",PackedColorArray([tint]))
     check(effect._companion!=null and effect._particles==null,"native path has a bounded geometry owner")
   for effect in effects:
    effect.set_process(false)
    if effect._particles!=null:
     effect._particles.preprocess=0;effect._particles.restart();effect._particles.emitting=true
     print("IMPACT_RENDER|",effect._particles.amount,"|",effect._particles.scale_amount_max,"|",effect._particles.process_mode,"|",effect.position)
    if effect._companion!=null:effect._companion.restart()
   await get_tree().create_timer(.18).timeout
   await RenderingServer.frame_post_draw
   get_viewport().get_texture().get_image().save_png(OS.get_environment("PARITY_PCM_DIR").get_base_dir()+"/family-%d-%dx%d.png"%[family,viewport_size.x,viewport_size.y])
   host.queue_free();await get_tree().process_frame

func preview_contract(c,quanta):
 var Preview=load("res://shared/ui/particle_editor/particle_editor.gd")
 for viewport_size:Vector2i in [Vector2i(1920,1080),Vector2i(1024,600),Vector2i(600,900)]:
  get_window().size=viewport_size;await get_tree().process_frame
  var factory=func(_definition):
   var tile=load("res://mods/iconic_elements/scripts/card_view.gd").new()
   tile.configure(c.cards.etg_v_1503)
   return tile
  var preview=Preview.open_for(self,&"iconic_elements",CardDatabase.get_all_cards(),Callable(),Callable(),factory)
  await get_tree().process_frame
  preview._selected_card=CardDatabase.get_all_cards()[0]
  preview._rebuild_preview_subject()
  for index in preview._preset_entries.size():
   if preview._preset_entries[index].preset.preset_id == "iconic_elements_quanta_generation":preview._load_entry(index);break
  await get_tree().process_frame
  var card_width:float=preview._card_host.size.x*preview._preview_canvas.scale.x
  var pixel_width:float=preview._particles.scale_amount_max*quanta.texture_size*preview._preview_canvas.scale.x
  check(is_equal_approx(pixel_width/card_width,.048),"real editor card and runtime pixel scale match")
  check(card_width <= preview._preview_stage.size.x and card_width <= preview._preview_stage.size.y,"preview card fits narrow canvas without distortion")
  check(preview._card_host.get_child_count()>0,"preview hosts production card view")
  await get_tree().create_timer(.25).timeout
  await RenderingServer.frame_post_draw
  get_viewport().get_texture().get_image().save_png(OS.get_environment("PARITY_PCM_DIR").get_base_dir()+"/editor-%dx%d.png"%[viewport_size.x,viewport_size.y])
  preview.queue_free();await get_tree().process_frame

func quality_contract():
 for tier in [0,1,2,3]:
  MiniGameSettings.set_video(&"iconic_elements",&"particle_quality",tier)
  var effect=PathEffect.new();add_child(effect)
  effect.configure_impact(Library.load_by_id("common_element_impact",&"iconic_elements"),Vector2.ZERO,.4,1.0,&"iconic_elements")
  check((effect._companion==null)==(tier==0),"impact obeys effects disabled")
  if tier>0:check(effect._companion.count==[0,8,16,32][tier],"impact density bounded by quality")
  effect.cancel();await get_tree().process_frame
  check(not is_instance_valid(effect),"cancellation releases effect")
 MiniGameSettings.set_video(&"iconic_elements",&"particle_quality",3)
 var private_setting:=OS.get_environment("ICONIC_PRIVATE_AUDIO")
 OS.set_environment("ICONIC_PRIVATE_AUDIO","0")
 if not AV.private_enabled():
  check(not AV._play_custom({"type":"ability_resolved","skill_id":"photosynthesis","presentation_id":"999:1"},{"sound_effect_id":"elements_private/38"}),"private clip cannot play through public custom routing")
 OS.set_environment("ICONIC_PRIVATE_AUDIO",private_setting)

func editor_screens(c):
 for viewport_size:Vector2i in [Vector2i(1920,1080),Vector2i(1024,600)]:
  get_window().size=viewport_size;await get_tree().process_frame
  var editor=Editor.new();editor.configure(c,"etg_v_1905");add_child(editor)
  await get_tree().process_frame
  check(editor._scope_picker.item_count>=3,"editor exposes defaults, attack and actual ability")
  check(editor._fields.projectile_style.item_count==6,"all five explicit projectile selections and automatic")
  check(editor._fields.sound_effect_id.item_count==35,"private editor lists all 33 clips plus automatic and none")
  await RenderingServer.frame_post_draw
  get_viewport().get_texture().get_image().save_png(OS.get_environment("PARITY_PCM_DIR").get_base_dir()+"/card-editor-%dx%d.png"%[viewport_size.x,viewport_size.y])
  editor.queue_free();await get_tree().process_frame
