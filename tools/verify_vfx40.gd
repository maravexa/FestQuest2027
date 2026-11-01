extends Node
const Beam=preload("res://shared/vfx/beam_parameters.gd")
const Visual=preload("res://shared/vfx/combat_path_visual.gd")
const Config=preload("res://shared/vfx/tracer_configuration.gd")
var checks:=0
var failures:Array[String]=[]
var heard:Array[StringName]=[]
func check(ok:bool,what:String)->void:
 checks+=1
 if not ok:failures.append(what);push_error(what)
func _ready()->void:
 await get_tree().process_frame
 var values={"beam_flow":2,"beam_flow_velocity":123.0,"beam_core_visible":false,"beam_orbit_pattern":1,"beam_density":2.5}
 var ability:=CardAbility.new();Beam.apply(ability,values)
 ability.cast_sound_id=&"cc0_fire_attack_cast";ability.spawn_sound_id=&"cc0_fire_creature_spawn";ability.sound_effect_id=&"cc0_fire_attack_impact"
 var copy:=CustomCardCodec.ability_from_json(CustomCardCodec.ability_to_json(ability))
 check(Beam.read(copy)==values,"beam JSON roundtrip")
 check(copy.cast_sound_id==ability.cast_sound_id and copy.spawn_sound_id==ability.spawn_sound_id,"sound JSON roundtrip")
 check(Beam.read({"beam_density":999,"beam_flow_velocity":INF}).beam_density==3.0,"bounded density")
 for damage in [1,2,3,5,7,10000]:check(Beam.damage_scale(damage)==([1.0,1.0,1.75,2.5,3.25,3.25][[1,2,3,5,7,10000].find(damage)]),"damage band")
 var view:=Visual.new();add_child(view);view.configure(1,400,1,Color.CYAN,1,3,{"beam_flow":1,"beam_flow_velocity":100,"beam_orbit_pattern":1})
 check(is_equal_approx(view.orbit_point(2,.1).x-view.orbit_point(2,0).x,10),"forward flow units per second")
 check(is_equal_approx(view.orbit_point(2,.1).y,-view.orbit_point(3,.1).y),"paired helix")
 view.configure(1,400,1,Color.CYAN,1,3,{"beam_flow":2,"beam_flow_velocity":100})
 check(view.orbit_point(5,.1).x<view.orbit_point(5,0).x,"backward flow")
 view.free()
 var nodes:Array[Node]=[]
 for i in 40:
  var v:=Visual.new();add_child(v);v.configure(2,2000,3.25,Color.ORANGE,1,3,{"beam_density":3});nodes.append(v)
 check(Visual.active_motes<=1024,"global mote budget")
 for v in nodes:v.free()
 check(Visual.active_motes==0,"budget release")
 var count:=0
 for id in AudioMgr.sound_ids():
  if not str(id).begins_with("cc0_"):continue
  count+=1
  var stream:AudioStream=AudioMgr._load_stream(id)
  check(stream!=null and stream.get_length()>0 and stream.get_length()<=1.51,"decode "+str(id))
 check(count==182,"CC0 registry denominator")
 AudioMgr.sfx_started.connect(func(id,_stream,_voice):heard.append(id))
 var overlay:=AttackArrowsOverlay.new();add_child(overlay)
 overlay.set_preview_arrows([{"from_global":Vector2(40,80),"to_global":Vector2(400,80),"damage":5,"element":0,"source":ability}])
 check(overlay.is_idle(),"preview does not block turn")
 check(overlay._arrows[0].get("planning_visual")!=null,"preview uses native path")
 var pv:Node=overlay._arrows[0].planning_visual
 check(pv._companion.parameters==values,"preview authored config")
 var req:=AttackArrowsOverlay.FlashRequest.new(Vector2(40,140),Vector2(400,140),5,Constants.ElementType.FIRE)
 req.tracer_options=values;req.cast_sound_id=ability.cast_sound_id;req.sound_effect_id=ability.sound_effect_id;req.authored_audio_at_impact=true
 overlay.add_flash_request(req)
 check(heard.has(ability.cast_sound_id) and not heard.has(ability.sound_effect_id),"cast before impact")
 overlay._process(.4)
 check(heard.has(ability.sound_effect_id),"audio at arrival")
 overlay.clear_all();await get_tree().process_frame
 check(overlay.is_idle(),"cancel clean")
 overlay.free();await get_tree().process_frame
 var source_def:=CardDefinition.new();source_def.passive_ability=CardAbility.new();source_def.passive_ability.keyword=&"BLOODLUST";source_def.passive_ability.sound_effect_id=&"cc0_sanguine_buff"
 var source:=TCGCardInstance.create_from_definition(source_def,true)
 var presenter:=BattleAudioPresenter.new(null)
 var before_cues:=heard.size();presenter.on_keyword_resolved(source,&"UNRELATED")
 check(heard.size()==before_cues,"unrelated derived keyword is silent")
 presenter.on_keyword_resolved(source,&"BLOODLUST")
 check(heard.has(&"cc0_sanguine_buff"),"resolved passive uses authored cue")
 before_cues=heard.size();presenter.on_upkeep_audio(source,&"BLOODLUST",0,0,0)
 check(heard.size()==before_cues,"zero payout has no extra cue")
 var controls:=preload("res://shared/ui/beam_parameter_editor.gd").new();add_child(controls);controls.load_values(values)
 check(controls.values()==values,"shared editor controls load exact values")
 controls.fields.beam_flow.select(1);controls.fields.beam_density.value=3
 check(controls.values().beam_flow==1 and controls.values().beam_density==3,"shared editor controls edit")
 controls.free()
 ProfileMgr.create_profile("VFX40 disposable", "res://icons_tcg/data/test/test_player_deck.tres")
 var editor=load("res://icons_tcg/scenes/card_editor.tscn").instantiate();add_child(editor)
 for frame in 5:await get_tree().process_frame
 var definition:=CardDefinition.new();definition.card_name="VFX40";definition.attack_ability=ability
 editor._load_core_card_for_editing(definition)
 check(editor._atk_data.beam_controls.values()==values,"actual TCG form loads beam controls")
 check(editor._selected_named_choice(editor._atk_data.cast_sound_id)==ability.cast_sound_id,"actual TCG cast selector")
 editor._apply_all_fields()
 check(Beam.read(editor._preview_definition.attack_ability)==values,"actual TCG form applies beam controls")
 editor.queue_free();await get_tree().process_frame
 print("VFX40 checks=%d failures=%d"%[checks,failures.size()])
 AudioMgr.request_quit(0 if failures.is_empty() else 1)
