extends Node
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Backend=preload("res://mods/iconic_elements/scripts/backend.gd")
const CATALOG:="iconic_s25_development_v1"
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
 checks+=1;print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func _ready()->void:
 if not Guard.require_isolated("S25 native development"):AudioMgr.request_quit(2);return
 run.call_deferred()
func source_effects(id:String)->Dictionary:
 var board:=TCGBoardState.new()
 for side:bool in [true,false]:
  for slot in 2:
   var definition:=CardDefinition.new();definition.hp=20;definition.attack=0;definition.defense=0;definition.speed=1
   var body:=TCGCardInstance.create_from_definition(definition,side);body.creature_state=Constants.CreatureState.AWAKE
   board.place_creature(body,Constants.BoardRow.FRONT,slot,side)
 var card:=TCGCardInstance.create_from_definition(CardDatabase.get_card(StringName(id)),true)
 SpecialResolver.resolve_special(card,board.get_front_row(false)[0],board,true)
 return {"hp":board.get_front_row(false)[0].current_hp,"delay":board.get_front_row(false)[0].lost_turn_count,
 "neighbor_hp":board.get_front_row(false)[1].current_hp,"neighbor_delay":board.get_front_row(false)[1].lost_turn_count,
 "friendly_hp":board.get_front_row(true)[0].current_hp,"friendly_delay":board.get_front_row(true)[0].lost_turn_count}

func run()->void:
 var backend:=Backend.new()
 check(backend.is_available(),"prepared native prerequisite is available")
 if not backend.is_available():finish();return
 var native:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://mods/iconic_elements/data/seasons/s25_native.json"))
 var status:Dictionary=backend.request({"cmd":"s25_status"})
 check(status.get("ok",false) and status.get("source_count")==197 and status.get("mapped_count")==native.cards.size() and status.get("ready_for_play")==false,"partial native mappings are reported separately from the full 197-card season; requires --s25-development: "+str(status.get("error","")))
 if not status.get("ok",false):finish();return
 var original:Dictionary=backend.request({"cmd":"catalog"})
 var preview:Dictionary=backend.request({"cmd":"catalog","catalog_id":CATALOG})
 check(original.get("count")==478 and preview.get("count")==478+native.cards.size()*2,"Original remains exact and development adds only mapped base/paired identities")
 check(not backend.request({"cmd":"catalog","catalog_id":"iconic_s25_v1"}).get("ok",false),"unfinished development cannot request the sealed playable season")
 var identity:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://mods/iconic_elements/data/seasons/s25_identity.json"))
 var ledger_ok:bool=identity.cards.size()==197
 for row:Dictionary in identity.cards:
  var source:CardDefinition=CardDatabase.get_card(StringName(row.id))
  var slots:Array=[]
  if source!=null:
   for field:String in ["attack_ability","defense_ability","passive_ability","gear_ability","special_ability"]:
    if source.get(field)!=null:slots.append(field)
  var row_ok:bool=source!=null and source.card_name==row.name and str(Constants.CardClass.find_key(source.card_class))==row.card_class and slots==row.source_slots
  if source!=null:
   var traits:Dictionary=row.traits
   row_ok=row_ok and traits.rarity==str(Constants.Rarity.find_key(source.rarity)) and traits.life==str(Constants.LivingType.find_key(source.living_type)) and traits.faction==str(Constants.GuildFaction.find_key(source.faction)) and traits.subclass==source.subclass and int(traits.hp)==source.hp and int(traits.attack)==source.attack and int(traits.armor)==source.defense and int(traits.speed)==source.speed and traits.companions==Array(source.companion_partner_ids).map(func(id:StringName)->String:return str(id)) and bool(traits.spell_attack)==(source.attack_ability!=null and source.attack_ability.attack_type==Constants.AttackType.SPELL) and traits.keywords==preload("res://shared/util/custom_card_codec.gd").definition_to_json(source,str(source.id)).keywords
  if source!=null and row.card_class=="GEAR":
   var ga:CardAbility=source.get_gear_ability();var spec:Dictionary=row.gear_traits
   row_ok=row_ok and spec.slot==source.subclass.to_lower() and int(spec.attack)==source.attack and int(spec.hp)==source.hp and int(spec.armor)==source.defense and int(spec.speed)==source.speed and ga!=null
   if ga!=null:
    row_ok=row_ok and spec.attack_type==str(Constants.AttackType.find_key(ga.attack_type)) and spec.element==str(Constants.ElementType.find_key(ga.element))
    for key:String in ["damage_modifier","health_modifier","keyword_value","elemental_chance_bonus","elemental_stack_immunity","overheals","stack_count"]:row_ok=row_ok and spec[key]==ga.get(key)
    row_ok=row_ok and spec.keyword==str(ga.keyword)
  if source!=null and row.card_class=="SPECIAL":
   row_ok=row_ok and row.special_profile.damage_element==str(Constants.ElementType.find_key(source.special_ability.element)) and row.special_profile.attack_type==str(Constants.AttackType.find_key(source.special_ability.attack_type))
  if not row_ok:
   var actual_traits:Dictionary={"rarity":str(Constants.Rarity.find_key(source.rarity)),"life":str(Constants.LivingType.find_key(source.living_type)),"faction":str(Constants.GuildFaction.find_key(source.faction)),"subclass":source.subclass,"hp":source.hp,"attack":source.attack,"armor":source.defense,"speed":source.speed,"companions":Array(source.companion_partner_ids).map(func(id:StringName)->String:return str(id)),"spell_attack":source.attack_ability!=null and source.attack_ability.attack_type==Constants.AttackType.SPELL,"keywords":preload("res://shared/util/custom_card_codec.gd").definition_to_json(source,str(source.id)).keywords} if source!=null else {}
   for key:String in row.traits:
    if row.traits[key]!=actual_traits.get(key):print("LEDGER TRAIT MISMATCH ",row.id," ",key,": ledger=",row.traits[key]," source=",actual_traits.get(key))
  ledger_ok=ledger_ok and row_ok
 check(ledger_ok,"stable ledger retains actual class/name and every present ability slot for all 197 source cards")
 for definition:Dictionary in native.cards:
  if definition.kind!="spell" or not definition.globals.is_empty() or definition.effects.any(func(effect:Dictionary)->bool:return effect.op not in ["damage","true_damage","delay"]):continue
  var row:Dictionary={}
  for value:Dictionary in preview.cards:
   if int(value.code)==int(definition.code):row=value;break
  check(not row.is_empty() and row.name==definition.name and row.source_id==definition.id and row.description.contains(definition.text),str(definition.id)+" native identity and text survive the Godot ABI")
  var deck:Array=[]
  for i in 30:deck.append(int(definition.code))
  var started:Dictionary=backend.request({"cmd":"start","catalog_id":CATALOG,"decks":[deck,deck],"marks":[9,9],"seed":37,"starting_side":0})
  check(started.get("ok",false),str(definition.id)+" native start")
  if not started.get("ok",false):continue
  var spawn:Dictionary=backend.request({"cmd":"sandbox","operation":"spawn","side":1,"zone":"creature","code":1502,"slot":0})
  var target:int=int(spawn.state.players[1].creatures[0].uid)
  backend.request({"cmd":"sandbox","operation":"edit_card","uid":target,"hp":20,"max_hp":20})
  var neighbor_spawn:Dictionary=backend.request({"cmd":"sandbox","operation":"spawn","side":1,"zone":"creature","code":1502,"slot":1})
  var neighbor:int=int(neighbor_spawn.state.players[1].creatures[1].uid)
  backend.request({"cmd":"sandbox","operation":"edit_card","uid":neighbor,"hp":20,"max_hp":20})
  var friendly_spawn:Dictionary=backend.request({"cmd":"sandbox","operation":"spawn","side":0,"zone":"creature","code":1502,"slot":0})
  var friendly:int=int(friendly_spawn.state.players[0].creatures[0].uid)
  backend.request({"cmd":"sandbox","operation":"edit_card","uid":friendly,"hp":20,"max_hp":20})
  var funded:Dictionary=backend.request({"cmd":"sandbox","operation":"quanta","side":0,"element":int(definition.element),"value":int(definition.cost)})
  var source:int=int(funded.state.players[0].hand[0].uid)
  var command:Dictionary={"cmd":"action","side":0,"type":"cast","source_uid":source,"target_uid":target if definition.target=="enemy_creature" else 0}
  var resolved:Dictionary=backend.request(command)
  check(resolved.get("ok",false),str(definition.id)+" real spell resolves")
  if not resolved.get("ok",false):continue
  var damage:=0;var delay:=0
  for effect:Dictionary in definition.effects:
   if effect.op=="delay":delay+=int(effect.amount)
   else:damage+=int(effect.amount)
  var creature:Dictionary=resolved.state.players[1].creatures[0]
  check(int(creature.hp)==20-damage and int(creature.delayed)==delay,str(definition.id)+" actual HP and delay match its program")
  var reference:=source_effects(str(definition.id))
  var next_creature:Dictionary=resolved.state.players[1].creatures[1]
  var ally:Dictionary=resolved.state.players[0].creatures[0]
  check(int(creature.hp)==int(reference.hp) and int(creature.delayed)==int(reference.delay),str(definition.id)+" native HP/delay agree with the real TCG Special resolver on a bare speed-one body")
  check(int(next_creature.hp)==int(reference.neighbor_hp) and int(next_creature.delayed)==int(reference.neighbor_delay) and int(ally.hp)==int(reference.friendly_hp) and int(ally.delayed)==int(reference.friendly_delay),str(definition.id)+" source/native target scope preserves neighbors and allies")
  check(int(resolved.state.players[0].quanta[str(int(definition.element))])==0 and resolved.state.players[0].hand.size()==6,str(definition.id)+" native payment and consumption occur once")
  check(not backend.request(command).get("ok",false) and backend.request({"cmd":"state"}).state.hash==resolved.state.hash,str(definition.id)+" spent source rejects without changing state")
 source_program_goldens(backend,native.cards)
 creature_heal_goldens(backend,native.cards)
 creature_profile_goldens(backend,native.cards)
 creature_upkeep_goldens(backend,native.cards)
 creature_ward_goldens(backend,native.cards)
 creature_mastery_potion_goldens(backend,native.cards)
 creature_area_goldens(backend,native.cards)
 creature_grave_action_goldens(backend,native.cards)
 creature_lifecycle_goldens(backend,native.cards)
 creature_completion_goldens(backend,native.cards)
 equipment_program_goldens(backend,native.cards)
 grave_program_goldens(backend,native.cards)
 finish()
func finish()->void:
 print("ELEMENTS S25 NATIVE: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(1 if failures else 0)

# Compare actual source resolution with the native adaptation on the shared, bare-body domain.
# Native quanta, armor persistence, automatic volleys and three-row geometry are separate contracts.
func source_program_goldens(backend:RefCounted,definitions:Array)->void:
 for mapping:Dictionary in definitions:
  if mapping.kind!="spell":continue
  if mapping.id in ["mg_special_recall","tf_special_regrowth"]:continue # Native printed Frogs differ from the synthetic source template.
  var board:=TCGBoardState.new()
  var source_units:Array=[]
  for side:bool in [true,false]:
   var units:Array=[]
   for life in 3:
    var body_def:=CardDefinition.new();body_def.hp=30;body_def.attack=3;body_def.defense=0;body_def.speed=1;body_def.living_type=life as Constants.LivingType
    var body:=TCGCardInstance.create_from_definition(body_def,side);body.creature_state=Constants.CreatureState.AWAKE;body.current_hp=10
    board.place_creature(body,Constants.BoardRow.FRONT,life,side);units.append(body)
   source_units.append(units)
  var card:=TCGCardInstance.create_from_definition(CardDatabase.get_card(StringName(mapping.id)),true)
  var source_target:TCGCardInstance=source_units[0][0] if mapping.target=="ally_creature" else source_units[1][0]
  SpecialResolver.resolve_special(card,source_target,board,true)
  var deck:Array=[]
  for i in 40:deck.append(int(mapping.code))
  var start:Dictionary=backend.request({"cmd":"start","catalog_id":CATALOG,"decks":[deck,deck],"marks":[9,9],"seed":73,"starting_side":0})
  check(start.get("ok",false),str(mapping.id)+" mixed-life golden native start")
  if not start.get("ok",false):continue
  var native_units:Array=[]
  for side in 2:
   var units:Array=[]
   for life in 3:
    var slot:int=[0,2,4][life] # One right-facing contiguous row ray in the production Elements layout.
    var spawned:Dictionary=backend.request({"cmd":"sandbox","operation":"spawn","side":side,"zone":"creature","code":1502,"slot":slot})
    var uid:=0
    for unit:Dictionary in spawned.state.players[side].creatures:
     if int(unit.slot)==slot:uid=int(unit.uid)
    backend.request({"cmd":"sandbox","operation":"edit_card","uid":uid,"hp":10,"max_hp":30,"attack":3,"s25_life":life,"abilities_code":0})
    units.append(uid)
   native_units.append(units)
  var funded:Dictionary=backend.request({"cmd":"sandbox","operation":"quanta","side":0,"element":int(mapping.element),"value":50})
  var target:int=native_units[0][0] if mapping.target=="ally_creature" else (native_units[1][0] if mapping.target=="enemy_creature" else 0)
  var response:Dictionary=backend.request({"cmd":"action","side":0,"type":"cast","source_uid":int(funded.state.players[0].hand[0].uid),"target_uid":target})
  check(response.get("ok",false),str(mapping.id)+" mixed-life golden resolves")
  if not response.get("ok",false):continue
  var equal:=true
  for side in 2:
   for life in 3:
    var original:TCGCardInstance=source_units[side][life]
    var actual:Dictionary={}
    for unit:Dictionary in response.state.players[side].creatures:
     if int(unit.uid)==int(native_units[side][life]):actual=unit;break
    if not original.is_alive():equal=equal and actual.is_empty();continue
    if actual.is_empty():equal=false;continue
    var hp_equal:bool=int(actual.hp)==original.current_hp
    # The source Feast helper bypasses the Heal matrix for Mechs (13); the documented
    # intended Heal contract leaves them at 10. Keep this discrepancy explicit and checked.
    if mapping.id=="gg_special_feast_of_champions" and life==2:
     check(int(actual.hp)==10 and original.current_hp==13,"known source Feast Mech discrepancy: native follows Heal matrix, source helper restores 3")
     hp_equal=int(actual.hp)==10 and original.current_hp==13
    equal=equal and hp_equal and int(actual.max_hp)==original.max_hp and int(actual.delayed)==original.lost_turn_count and int(actual.attack)==original.get_effective_attack() and int(actual.s25.speed)==original.get_effective_speed() and int(actual.s25.armor)==original.get_effective_shield() and int(actual.s25.dodge)==roundi(original.get_dodge_chance()*100.0) and int(actual.s25.resist)==roundi(original.get_damage_resist_pct()*100.0)
    for pair:Array in [["Fire",Constants.ElementType.FIRE],["Frost",Constants.ElementType.FROST],["Storm",Constants.ElementType.STORM],["Poison",Constants.ElementType.POISON],["Hex",Constants.ElementType.HEX],["Shred",Constants.ElementType.SHRED],["Bleed",Constants.ElementType.SANGUINE]]:
     # Outer-ring pip RNG uses a native generator; only the guaranteed core is comparable.
     if life<2 or mapping.effects.all(func(op:Dictionary)->bool:return op.op!="band_element"):
      equal=equal and int(actual.s25.pips[pair[0]])==int(original.element_stacks.get(pair[1],0))
  check(equal,str(mapping.id)+" native/source immediate stats and guaranteed pips agree across three life types, with the separately checked Feast Mech exception")

func grave_program_goldens(backend:RefCounted,definitions:Array)->void:
 for id:String in ["tf_special_regrowth","sl_special_necromancy"]:
  var mapping:Dictionary={}
  for row:Dictionary in definitions:
   if row.id==id:mapping=row;break
  if mapping.is_empty():continue
  var board:=TCGBoardState.new();var bodies:Array=[]
  for side:bool in [true,false]:
   var group:Array=[]
   for i in 2:
    var definition:=CardDefinition.new();definition.hp=3;definition.attack=3;definition.defense=0;definition.speed=1;definition.card_class=Constants.CardClass.MINION;definition.rarity=Constants.Rarity.COMMON
    var body:=TCGCardInstance.create_from_definition(definition,side);board.move_to_graveyard(body);group.append(body)
   bodies.append(group)
  var card:=TCGCardInstance.create_from_definition(CardDatabase.get_card(StringName(id)),true)
  var source_choices:Array=[bodies[1][0],bodies[0][1]]
  SpecialResolver.resolve_special(card,null,board,true,bodies[0][1] if id=="tf_special_regrowth" else source_choices)
  var deck:Array=[]
  for i in 40:deck.append(int(mapping.code))
  check(backend.request({"cmd":"start","catalog_id":CATALOG,"decks":[deck,deck],"marks":[2,2],"seed":61,"starting_side":0}).get("ok",false),id+" grave golden native start")
  var uids:Array=[]
  for side in 2:
   var group:Array=[]
   for slot in 2:
    var spawned:Dictionary=backend.request({"cmd":"sandbox","operation":"spawn","side":side,"zone":"creature","code":1502,"slot":slot})
    var uid:=int(spawned.state.players[side].creatures[0].uid);group.append(uid)
    check(backend.request({"cmd":"sandbox","operation":"s25_destroy","uid":uid}).get("ok",false),id+" native authoritative corpse recorded")
   uids.append(group)
  var funded:Dictionary=backend.request({"cmd":"sandbox","operation":"quanta","side":0,"element":int(mapping.element),"value":40})
  var request:Dictionary={"cmd":"action","type":"cast","side":0,"source_uid":int(funded.state.players[0].hand[0].uid),"target_uid":int(uids[0][1]) if id=="tf_special_regrowth" else 0}
  var chosen:Array=[uids[1][0],uids[0][1]]
  if id=="sl_special_necromancy":request.grave_choices=chosen
  var resolved:Dictionary=backend.request(request)
  check(resolved.get("ok",false),id+" native exact grave command resolves")
  if not resolved.get("ok",false):continue
  var actual:Array=resolved.state.players[0].creatures;var expected:Array=board.get_all_creatures(true)
  var target_uids:Array=[uids[0][1]] if id=="tf_special_regrowth" else chosen
  var same:bool=actual.size()==expected.size() and actual.size()==target_uids.size()
  for index in mini(actual.size(),expected.size()):
   var original:TCGCardInstance=expected[index];var unit:Dictionary=actual[index]
   same=same and int(unit.uid)==int(target_uids[index]) and int(unit.hp)==original.current_hp and int(unit.max_hp)==original.max_hp and bool(unit.s25.sleeping)==(original.creature_state==Constants.CreatureState.SLEEPING) and str(unit.s25.life)==("Undead" if original.is_undead() else "Living")
  check(same,id+" real source and native chosen corpse order, printed HP, life and sleeping state agree")

func equipment_program_goldens(backend:RefCounted,definitions:Array)->void:
 for mapping:Dictionary in definitions:
  if mapping.kind!="gear":continue
  for life in 3:
   var template:=CardDefinition.new();template.hp=20;template.attack=3;template.defense=0;template.speed=1;template.living_type=life as Constants.LivingType
   var original:=TCGCardInstance.create_from_definition(template,true);original.creature_state=Constants.CreatureState.AWAKE;original.switch_stance(Constants.Stance.ATTACK)
   var item:=TCGCardInstance.create_from_definition(CardDatabase.get_card(StringName(mapping.id)),true)
   check(original.equip_gear(item),str(mapping.id)+" real source equip, life="+str(life))
   original.apply_consumable_upkeep()
   var deck:Array=[]
   for i in 40:deck.append(int(mapping.code))
   var started:Dictionary=backend.request({"cmd":"start","catalog_id":CATALOG,"decks":[deck,deck],"marks":[9,9],"seed":73,"starting_side":0})
   var spawned:Dictionary=backend.request({"cmd":"sandbox","operation":"spawn","side":0,"zone":"creature","code":1502,"slot":0})
   var uid:int=int(spawned.state.players[0].creatures[0].uid)
   backend.request({"cmd":"sandbox","operation":"edit_card","uid":uid,"hp":20,"max_hp":20,"attack":3,"s25_life":life,"abilities_code":0})
   var funded:Dictionary=backend.request({"cmd":"sandbox","operation":"quanta","side":0,"element":int(mapping.element),"value":50})
   var source:int=int(funded.state.players[0].hand[0].uid)
   var resolved:Dictionary=backend.request({"cmd":"action","type":"cast","side":0,"source_uid":source,"target_uid":uid})
   check(resolved.get("ok",false),str(mapping.id)+" native equipment resolves, life="+str(life))
   if not resolved.get("ok",false):continue
   var actual:Dictionary=resolved.state.players[0].creatures[0]
   var same:bool=int(actual.hp)==original.current_hp and int(actual.max_hp)==original.max_hp and int(actual.attack)==original.get_effective_attack() and int(actual.s25.speed)==original.get_effective_speed() and int(actual.s25.armor)==original.get_effective_shield() and int(actual.s25.dodge)==roundi(original.get_dodge_chance()*100.0) and int(actual.s25.pips.Poison)==int(original.element_stacks.get(Constants.ElementType.POISON,0))
   if not same:print("GEAR GOLDEN MISMATCH ",mapping.id," life=",life," actual=",[actual.hp,actual.max_hp,actual.attack,actual.s25.speed,actual.s25.armor,actual.s25.dodge,actual.s25.pips.Poison]," source=",[original.current_hp,original.max_hp,original.get_effective_attack(),original.get_effective_speed(),original.get_effective_shield(),roundi(original.get_dodge_chance()*100.0),int(original.element_stacks.get(Constants.ElementType.POISON,0))])
   check(same,str(mapping.id)+" source/native equip stats, immediate potion effect and guaranteed pips agree, life="+str(life))

func creature_profile_goldens(backend:RefCounted,definitions:Array)->void:
 for mapping:Dictionary in definitions:
  if mapping.kind!="creature":continue
  for stance in [Constants.Stance.DEFENSE,Constants.Stance.ATTACK]:
   var original:=TCGCardInstance.create_from_definition(CardDatabase.get_card(StringName(mapping.id)),true)
   var profile_board:=TCGBoardState.new()
   profile_board.place_creature(original,Constants.BoardRow.BACK if original.definition.card_class==Constants.CardClass.ICON else Constants.BoardRow.FRONT,0,true)
   original.creature_state=Constants.CreatureState.AWAKE;original.switch_stance(stance)
   profile_board.refresh_all_auras()
   var deck:Array=[]
   for index in 40:deck.append(int(mapping.code))
   var started:Dictionary=backend.request({"cmd":"start","catalog_id":CATALOG,"decks":[deck,deck],"marks":[4,4],"seed":73,"starting_side":0})
   check(started.get("ok",false),str(mapping.id)+" source-profile golden starts")
   var slot:int=7 if original.definition.card_class==Constants.CardClass.ICON else 0
   var spawned:Dictionary=backend.request({"cmd":"sandbox","operation":"spawn","side":0,"zone":"creature","code":int(mapping.code),"slot":slot})
   check(spawned.get("ok",false),str(mapping.id)+" source-profile golden spawns")
   if not spawned.get("ok",false):continue
   var uid:int=int(spawned.state.players[0].creatures[0].uid)
   if stance==Constants.Stance.ATTACK:
    spawned=backend.request({"cmd":"action","type":"stance","side":0,"source_uid":uid,"stance":0})
    check(spawned.get("ok",false),str(mapping.id)+" native stance action resolves")
   var actual:Dictionary=spawned.state.players[0].creatures[0]
   var same:bool=int(actual.hp)==original.current_hp and int(actual.max_hp)==original.max_hp and int(actual.attack)==original.get_effective_attack() and int(actual.s25.armor)==original.get_effective_shield() and int(actual.s25.speed)==original.get_effective_speed() and int(actual.s25.dodge)==roundi(original.get_dodge_chance()*100.0)
   if not same:print("BODY GOLDEN MISMATCH ",mapping.id," stance=",stance," actual=",[actual.hp,actual.max_hp,actual.attack,actual.s25.armor,actual.s25.speed,actual.s25.dodge]," source=",[original.current_hp,original.max_hp,original.get_effective_attack(),original.get_effective_shield(),original.get_effective_speed(),roundi(original.get_dodge_chance()*100.0)])
   check(same,str(mapping.id)+" native/source HP, attack, shield, speed and dodge agree in stance "+str(stance))
   var native_hash:Variant=backend.request({"cmd":"state"}).state.hash
   var agrees:=true
   for element in [Constants.ElementType.PHYSICAL,Constants.ElementType.MAGIC,Constants.ElementType.POISON,Constants.ElementType.FIRE]:
    for attack_type in [Constants.AttackType.MELEE,Constants.AttackType.RANGED,Constants.AttackType.SPELL]:
     var expected:Dictionary=original.resolve_incoming_damage(element,11,attack_type==Constants.AttackType.MELEE,attack_type)
     var preview:Dictionary=backend.request({"cmd":"s25_preview_damage","target_uid":uid,"amount":11,"element":str(Constants.ElementType.find_key(element)),"attack_type":str(Constants.AttackType.find_key(attack_type))})
     if not preview.get("ok",false) or int(preview.get("effective_damage",-1))!=int(expected.damage):print("RESIST GOLDEN MISMATCH ",mapping.id," stance=",stance," element=",element," type=",attack_type," native=",preview," source=",expected)
     agrees=agrees and preview.get("ok",false) and int(preview.get("effective_damage",-1))==int(expected.damage)
   check(agrees,str(mapping.id)+" source/native first-covering elemental and typed resistance agree in both stance profiles")
   check(backend.request({"cmd":"state"}).state.hash==native_hash,str(mapping.id)+" typed preview preserves authoritative state")

func creature_heal_goldens(backend:RefCounted,definitions:Array)->void:
 for actor_name:String in ["gg_grilldaddy_seth","gg_baker_elle","gg_baker_julie","gg_chef_julia","gg_chef_liz","gg_chef_morel","gg_chef_ram","gg_line_cook","gg_sous_chef"]:
  var mapping:Dictionary={}
  for row:Dictionary in definitions:
   if row.id==actor_name:mapping=row;break
  if mapping.is_empty():return
  if mapping.body.defense_ability.element!="HEAL":continue
  for scenario:Array in [[true,0,0],[true,1,0],[true,2,0],[false,0,0],[false,1,0],[false,1,2]]:
   var friendly:bool=scenario[0];var life:int=scenario[1];var shield:int=scenario[2]
   var manager:=TCGMatchManager.new();manager.board_state=TCGBoardState.new()
   var source:=TCGCardInstance.create_from_definition(CardDatabase.get_card(StringName(actor_name)),true)
   manager.board_state.place_creature(source,Constants.BoardRow.BACK,0,true);source.creature_state=Constants.CreatureState.AWAKE
   var target_def:=CardDefinition.new();target_def.hp=30;target_def.attack=0;target_def.defense=shield;target_def.speed=1;target_def.living_type=life as Constants.LivingType
   var target:=TCGCardInstance.create_from_definition(target_def,friendly)
   manager.board_state.place_creature(target,Constants.BoardRow.FRONT,0,friendly);target.creature_state=Constants.CreatureState.AWAKE;target.current_hp=20;target.current_shield=shield
   manager._resolve_attack(source,target)
   var deck:Array=[]
   for index in 40:deck.append(int(mapping.code))
   backend.request({"cmd":"start","catalog_id":CATALOG,"decks":[deck,deck],"marks":[5,5],"seed":73,"starting_side":0})
   var spawned:Dictionary=backend.request({"cmd":"sandbox","operation":"spawn","side":0,"zone":"creature","slot":7,"code":int(mapping.code)})
   var caster:int=int(spawned.state.players[0].creatures[0].uid)
   var side:int=0 if friendly else 1
   var code:=1502
   if shield==2:
    for row:Dictionary in definitions:
     if row.id=="il_royal_guard":code=int(row.code);break
   spawned=backend.request({"cmd":"sandbox","operation":"spawn","side":side,"zone":"creature","slot":0,"code":code})
   var uid:=0
   for unit:Dictionary in spawned.state.players[side].creatures:
    if int(unit.slot)==0:uid=int(unit.uid)
   backend.request({"cmd":"sandbox","operation":"edit_card","uid":uid,"hp":20,"max_hp":30,"s25_life":life})
   var response:Dictionary=backend.request({"cmd":"action","type":"attack","side":0,"source_uid":caster,"target_uid":uid})
   check(response.get("ok",false),actor_name+" actual HEAL attack admitted: "+str(scenario))
   var same:=false
   if response.get("ok",false):
    for unit:Dictionary in response.state.players[side].creatures:
     if int(unit.uid)==uid:same=int(unit.hp)==target.current_hp
   check(same,"real TCG committed HEAL attack and native agree on life/side/shield HP outcome: "+str(scenario))
   manager.free()

func creature_upkeep_goldens(backend:RefCounted,definitions:Array)->void:
 for name:String in ["gg_barkeep","bc_common_bard","bc_minstrel_libby"]:
  var mapping:Dictionary={}
  for row:Dictionary in definitions:
   if row.id==name:mapping=row;break
  for life:int in [0,1,2]:
   var board:=TCGBoardState.new()
   var carrier:=TCGCardInstance.create_from_definition(CardDatabase.get_card(StringName(name)),true)
   carrier.creature_state=Constants.CreatureState.AWAKE;carrier.current_hp=2
   var row:int=Constants.BoardRow.BACK if carrier.definition.card_class==Constants.CardClass.ICON else Constants.BoardRow.FRONT
   board.place_creature(carrier,row as Constants.BoardRow,0,true)
   var target_def:=CardDefinition.new();target_def.hp=30;target_def.attack=0;target_def.speed=1;target_def.living_type=life as Constants.LivingType
   var target:=TCGCardInstance.create_from_definition(target_def,true);target.creature_state=Constants.CreatureState.AWAKE;target.current_hp=10
   board.place_creature(target,Constants.BoardRow.FRONT,1,true)
   TCGUpkeepResolver.run_healing_keywords(board,true,TCGMatchStats.new())
   var deck:Array=[]
   for index in 40:deck.append(int(mapping.code))
   backend.request({"cmd":"start","catalog_id":CATALOG,"decks":[deck,deck],"marks":[5,5],"seed":73,"starting_side":0})
   var spawned:Dictionary=backend.request({"cmd":"sandbox","operation":"spawn","side":0,"zone":"creature","slot":7 if row==Constants.BoardRow.BACK else 0,"code":int(mapping.code)})
   var caster:int=int(spawned.state.players[0].creatures[0].uid)
   backend.request({"cmd":"sandbox","operation":"edit_card","uid":caster,"hp":2,"frozen":999})
   spawned=backend.request({"cmd":"sandbox","operation":"spawn","side":0,"zone":"creature","slot":1,"code":1502})
   var uid:=0
   for unit:Dictionary in spawned.state.players[0].creatures:
    if int(unit.slot)==1:uid=int(unit.uid)
   backend.request({"cmd":"sandbox","operation":"edit_card","uid":uid,"hp":10,"max_hp":30,"s25_life":life,"frozen":999})
   var handoff:Dictionary=backend.request({"cmd":"action","type":"end_turn","side":0})
   check(handoff.get("ok",false),name+" upkeep outgoing handoff")
   var enemy_hand:Array=handoff.state.players[1].hand
   var response:Dictionary=backend.request({"cmd":"action","type":"end_turn","side":1,"discard_uid":int(enemy_hand[0].uid) if enemy_hand.size()==8 else 0})
   check(response.get("ok",false),name+" actual incoming upkeep resolves")
   var actual:Dictionary={};var actual_carrier:Dictionary={}
   for unit:Dictionary in response.state.players[0].creatures:
    if int(unit.uid)==uid:actual=unit
    if int(unit.uid)==caster:actual_carrier=unit
   check(not actual.is_empty() and not actual_carrier.is_empty() and int(actual.hp)==target.current_hp and int(actual_carrier.hp)==carrier.current_hp,name+" actual source/native self and team/adjacent regeneration agree, recipient life="+str(life))

func creature_ward_goldens(backend:RefCounted,definitions:Array)->void:
 for name:String in ["bc_firebreather","gg_barkeep","mg_flame_elemental","mg_frost_elemental","mg_storm_elemental"]:
  var mapping:Dictionary={}
  for row:Dictionary in definitions:
   if row.id==name:mapping=row;break
  var manager:=TCGMatchManager.new();manager.board_state=TCGBoardState.new()
  var def:=CardDefinition.new();def.hp=30;def.attack=3;def.speed=1;def.defense=0
  var source:=TCGCardInstance.create_from_definition(def,true);source.creature_state=Constants.CreatureState.AWAKE
  manager.board_state.place_creature(source,Constants.BoardRow.FRONT,0,true)
  var target:=TCGCardInstance.create_from_definition(CardDatabase.get_card(StringName(name)),false);target.creature_state=Constants.CreatureState.AWAKE
  manager.board_state.place_creature(target,Constants.BoardRow.FRONT,0,false);target.current_shield=target.get_effective_shield()
  manager._resolve_attack(source,target)
  var deck:Array=[]
  for index in 40:deck.append(int(mapping.code))
  backend.request({"cmd":"start","catalog_id":CATALOG,"decks":[deck,deck],"marks":[5,5],"seed":73,"starting_side":0})
  var spawned:Dictionary=backend.request({"cmd":"sandbox","operation":"spawn","side":0,"zone":"creature","slot":0,"code":1502})
  var caster:int=int(spawned.state.players[0].creatures[0].uid)
  backend.request({"cmd":"sandbox","operation":"edit_card","uid":caster,"hp":30,"max_hp":30,"attack":3})
  spawned=backend.request({"cmd":"sandbox","operation":"spawn","side":1,"zone":"creature","slot":0,"code":int(mapping.code)})
  var uid:int=int(spawned.state.players[1].creatures[0].uid)
  var response:Dictionary=backend.request({"cmd":"action","type":"attack","side":0,"source_uid":caster,"target_uid":uid})
  check(response.get("ok",false),name+" native melee ward hit resolves")
  var actual:Dictionary=response.state.players[0].creatures[0]
  print("WARD GOLDEN ",name," actual=",[actual.hp,actual.s25.pips.Fire,actual.s25.pips.Frost,actual.s25.pips.Storm]," source=",[source.current_hp,source.element_stacks])
  check(int(actual.hp)==source.current_hp and int(actual.s25.pips.Fire)==int(source.element_stacks.get(Constants.ElementType.FIRE,0)) and int(actual.s25.pips.Frost)==int(source.element_stacks.get(Constants.ElementType.FROST,0)) and int(actual.s25.pips.Storm)==int(source.element_stacks.get(Constants.ElementType.STORM,0)),name+" source/native actual retaliation HP and guaranteed pips agree")
  manager.free()

func creature_mastery_potion_goldens(backend:RefCounted,definitions:Array)->void:
 var body_code:=0;var potion_code:=0
 for row:Dictionary in definitions:
  if row.id=="gg_line_cook":body_code=int(row.code)
  if row.id=="gg_hearty_mead":potion_code=int(row.code)
 for life:int in [0,1,2]:
  var template:CardDefinition=CardDatabase.get_card(&"gg_line_cook").duplicate(true)
  template.living_type=life as Constants.LivingType
  var original:=TCGCardInstance.create_from_definition(template,true)
  original.current_hp=10;original.max_hp=30
  var potion:=TCGCardInstance.create_from_definition(CardDatabase.get_card(&"gg_hearty_mead"),true)
  check(original.equip_gear(potion),"mastery real source potion equipped, life="+str(life))
  original.apply_consumable_upkeep() # The native equip pulse represents the first source potion tick.
  var expected_initial:int=original.current_hp
  original.apply_consumable_upkeep()
  var expected_upkeep:int=original.current_hp
  var deck:Array=[]
  for index in 40:deck.append(potion_code)
  backend.request({"cmd":"start","catalog_id":CATALOG,"decks":[deck,deck],"marks":[5,5],"seed":73,"starting_side":0})
  var spawned:Dictionary=backend.request({"cmd":"sandbox","operation":"spawn","side":0,"zone":"creature","slot":0,"code":body_code})
  var uid:int=int(spawned.state.players[0].creatures[0].uid)
  backend.request({"cmd":"sandbox","operation":"edit_card","uid":uid,"hp":10,"max_hp":30,"s25_life":life,"frozen":999})
  var funded:Dictionary=backend.request({"cmd":"sandbox","operation":"quanta","side":0,"element":5,"value":50})
  var response:Dictionary=backend.request({"cmd":"action","type":"cast","side":0,"source_uid":int(funded.state.players[0].hand[0].uid),"target_uid":uid})
  check(response.get("ok",false) and int(response.state.players[0].creatures[0].hp)==expected_initial,"mastery source/native immediate potion HP agree, life="+str(life))
  var handoff:Dictionary=backend.request({"cmd":"action","type":"end_turn","side":0})
  var enemy_hand:Array=handoff.state.players[1].hand
  response=backend.request({"cmd":"action","type":"end_turn","side":1,"discard_uid":int(enemy_hand[0].uid) if enemy_hand.size()==8 else 0})
  check(response.get("ok",false) and int(response.state.players[0].creatures[0].hp)==expected_upkeep,"mastery source/native recurring potion HP agree, life="+str(life))

func creature_area_goldens(backend:RefCounted,definitions:Array)->void:
 for actor_name:String in ["bc_dj_ghot","mg_arch_mage_mara","mg_fire_mage_mik","mg_heal_mage_misha","mg_ice_mage_ram"]:
  var mapping:Dictionary={}
  for row:Dictionary in definitions:
   if row.id==actor_name:mapping=row;break
  var scenarios:Array=[[false,0]] if actor_name!="mg_heal_mage_misha" else [[true,0],[false,1],[true,2]]
  for scenario:Array in scenarios:
   var friendly:bool=scenario[0];var life:int=scenario[1]
   var manager:=TCGMatchManager.new();manager.board_state=TCGBoardState.new()
   var source:=TCGCardInstance.create_from_definition(CardDatabase.get_card(StringName(actor_name)),true)
   manager.board_state.place_creature(source,Constants.BoardRow.BACK,0,true);source.creature_state=Constants.CreatureState.AWAKE;source.switch_stance(Constants.Stance.ATTACK)
   check(maxi(1,source.definition.splash_radius)==1,actor_name+" actual source effective splash radius clamps to one")
   var originals:Array[TCGCardInstance]=[]
   for index in 4:
    var def:=CardDefinition.new();def.hp=30;def.attack=0;def.defense=0;def.speed=1;def.living_type=(life if index==0 or life!=2 else 0) as Constants.LivingType
    var target:=TCGCardInstance.create_from_definition(def,friendly);target.creature_state=Constants.CreatureState.AWAKE
    manager.board_state.place_creature(target,Constants.BoardRow.FRONT if index<3 else Constants.BoardRow.BACK,[3,2,4,1][index],friendly)
    target.current_hp=10 if friendly else 30;target.current_shield=0;originals.append(target)
   manager._resolve_attack(source,originals[0])
   var deck:Array=[]
   for index in 40:deck.append(int(mapping.code))
   backend.request({"cmd":"start","catalog_id":CATALOG,"decks":[deck,deck],"marks":[8,8],"seed":73,"starting_side":0})
   var spawned:Dictionary=backend.request({"cmd":"sandbox","operation":"spawn","side":0,"zone":"creature","slot":8,"code":int(mapping.code)})
   var caster:int=int(spawned.state.players[0].creatures[0].uid)
   backend.request({"cmd":"action","type":"stance","side":0,"source_uid":caster,"stance":0})
   var side:=0 if friendly else 1
   var uids:Array[int]=[]
   for slot:int in [0,1,2,7]:
    spawned=backend.request({"cmd":"sandbox","operation":"spawn","side":side,"zone":"creature","slot":slot,"code":1502})
    var uid:=0
    for unit:Dictionary in spawned.state.players[side].creatures:
     if int(unit.slot)==slot:uid=int(unit.uid)
    uids.append(uid)
    backend.request({"cmd":"sandbox","operation":"edit_card","uid":uid,"hp":10 if friendly else 30,"max_hp":30,"s25_life":life if slot==0 or life!=2 else 0,"attack":0})
   var response:Dictionary=backend.request({"cmd":"action","type":"attack","side":0,"source_uid":caster,"target_uid":uids[0]})
   check(response.get("ok",false),actor_name+" actual native splash attack resolves, scenario="+str(scenario))
   var actual:Array[int]=[]
   for uid:int in uids:
    for unit:Dictionary in response.state.players[side].creatures:
     if int(unit.uid)==uid:actual.append(int(unit.hp))
   var expected:Array[int]=[]
   for target:TCGCardInstance in originals:expected.append(target.current_hp)
   if actual!=expected:print("AREA GOLDEN MISMATCH ",actor_name," scenario=",scenario," actual=",actual," source=",expected)
   check(actual==expected,actor_name+" actual source/native primary, same-row neighbours and cross-row HP agree, scenario="+str(scenario))
   manager.free()

func creature_grave_action_goldens(backend:RefCounted,definitions:Array)->void:
 for name:String in ["giant_skeleton","sl_giant_skeleton","sl_skeleton_warrior"]:
  var mapping:Dictionary={}
  for row:Dictionary in definitions:
   if row.id==name:mapping=row;break
  var board:=TCGBoardState.new()
  var corpse:=TCGCardInstance.create_from_definition(CardDatabase.get_card(StringName(name)),true)
  board.move_to_graveyard(corpse)
  var expected_cost:int=GraveyardResolver.restless_bones_cost(board,corpse,true)
  var original:Dictionary=GraveyardResolver.resolve_restless_bones(board,true,corpse,40)
  check(not original.targets_hit.is_empty() and original.targets_hit[0].creature==corpse,name+" actual source Restless Bones returns the selected corpse")
  var deck:Array=[]
  for index in 40:deck.append(int(mapping.code))
  backend.request({"cmd":"start","catalog_id":CATALOG,"decks":[deck,deck],"marks":[2,2],"seed":73,"starting_side":0})
  var spawned:Dictionary=backend.request({"cmd":"sandbox","operation":"spawn","side":0,"zone":"creature","slot":0,"code":int(mapping.code)})
  var uid:int=int(spawned.state.players[0].creatures[0].uid)
  backend.request({"cmd":"sandbox","operation":"s25_destroy","uid":uid})
  backend.request({"cmd":"sandbox","operation":"quanta","side":0,"element":2,"value":40})
  var legal:Dictionary=backend.request({"cmd":"s25_grave_actions"})
  check(legal.get("ok",false) and legal.restless.any(func(row:Dictionary)->bool:return int(row.source_uid)==uid and int(row.cost)==expected_cost),name+" native/source spawn-plus-one quote agrees")
  var response:Dictionary=backend.request({"cmd":"action","side":0,"type":"restless","source_uid":uid})
  check(response.get("ok",false),name+" native exact paid Restless Bones resolves")
  var actual:Dictionary=response.state.players[0].creatures[0]
  check(int(actual.uid)==uid and int(actual.hp)==corpse.current_hp and int(actual.max_hp)==corpse.max_hp and bool(actual.s25.sleeping)==(corpse.creature_state==Constants.CreatureState.SLEEPING) and actual.s25.life=="Undead" and int(response.state.players[0].quanta["2"])==40-expected_cost,name+" actual source/native printed body, life, sleep, exact UID and payment agree")
 for name:String in ["sl_pirate_corsair","sl_pirate_grunt","sl_pirate_hudson","tf_recycler_crow"]:
  var mapping:Dictionary={};var gear_code:=0
  for row:Dictionary in definitions:
   if row.id==name:mapping=row
   if row.id=="mg_flame_staff":gear_code=int(row.code)
  for own:bool in [true,false]:
   var board:=TCGBoardState.new()
   var item:=TCGCardInstance.create_from_definition(CardDatabase.get_card(&"mg_flame_staff"),own)
   board.move_to_graveyard(item)
   var original:Dictionary=GraveyardResolver.resolve_graveyard_recycle(board,true,own,false,item)
   check(not original.targets_hit.is_empty() and board.get_hand(true).has(item) and item.owner_is_player and item.controller_is_player,name+" actual source recycles exact gear from selected grave, own="+str(own))
   var deck:Array=[]
   for index in 40:deck.append(int(mapping.code))
   backend.request({"cmd":"start","catalog_id":CATALOG,"decks":[deck,deck],"marks":[3,3],"seed":73,"starting_side":0})
   var slot:=7 if CardDatabase.get_card(StringName(name)).card_class==Constants.CardClass.ICON else 0
   var spawned:Dictionary=backend.request({"cmd":"sandbox","operation":"spawn","side":0,"zone":"creature","slot":slot,"code":int(mapping.code)})
   var actor:int=int(spawned.state.players[0].creatures[0].uid)
   var side:=0 if own else 1
   spawned=backend.request({"cmd":"sandbox","operation":"spawn","side":side,"zone":"hand","code":gear_code})
   var uid:int=int(spawned.state.players[side].hand[-1].uid)
   backend.request({"cmd":"sandbox","operation":"s25_destroy","uid":uid})
   var legal:Dictionary=backend.request({"cmd":"s25_grave_actions"})
   check(legal.get("ok",false) and legal.recycle.any(func(row:Dictionary)->bool:return int(row.source_uid)==actor and int(row.target_uid)==uid),name+" native quote admits the exact gear and actor")
   var response:Dictionary=backend.request({"cmd":"action","side":0,"type":"recycle","source_uid":actor,"target_uid":uid})
   check(response.get("ok",false),name+" native exact combat Recycle resolves, own="+str(own))
   var found:=false
   for card:Dictionary in response.state.players[0].hand:
    if int(card.uid)==uid:found=int(card.owner)==0
   check(found and int(response.state.players[0].creatures[0].s25.actions_spent)==1,name+" source/native chosen UID and homed ownership agree; native combat budget is spent once")

func creature_lifecycle_goldens(backend:RefCounted,definitions:Array)->void:
 for name:String in ["tf_earth_witch_kat","tf_oak_witch_hannah"]:
  var mapping:Dictionary={}
  for row:Dictionary in definitions:
   if row.id==name:mapping=row;break
  if mapping.is_empty():return
  for stance:int in [Constants.Stance.DEFENSE,Constants.Stance.ATTACK]:
   for amount:int in [1,3,11]:
    var source:=TCGCardInstance.create_from_definition(CardDatabase.get_card(StringName(name)),true)
    source.creature_state=Constants.CreatureState.AWAKE;source.switch_stance(stance)
    source.current_shield=source.get_effective_shield()
    source.take_damage(amount)
    var deck:Array=[]
    for index in 40:deck.append(int(mapping.code))
    backend.request({"cmd":"start","catalog_id":CATALOG,"decks":[deck,deck],"marks":[3,3],"seed":73,"starting_side":0})
    var spawned:Dictionary=backend.request({"cmd":"sandbox","operation":"spawn","side":0,"zone":"creature","slot":7,"code":int(mapping.code)})
    var uid:int=int(spawned.state.players[0].creatures[0].uid)
    if stance==Constants.Stance.ATTACK:backend.request({"cmd":"action","type":"stance","side":0,"source_uid":uid,"stance":0})
    var before:Dictionary=backend.request({"cmd":"state"})
    var preview:Dictionary=backend.request({"cmd":"s25_preview_damage","target_uid":uid,"amount":amount,"element":"MAGIC","attack_type":"SPELL"})
    if maxi(0,int(preview.hp_after))!=maxi(0,source.current_hp) or int(preview.overheal_after)!=source.overheal:print("WARD DETAIL ",name," stance=",stance," amount=",amount," native=",preview," source=",[source.current_hp,source.overheal])
    check(preview.get("ok",false) and maxi(0,int(preview.hp_after))==maxi(0,source.current_hp) and int(preview.overheal_after)==source.overheal,name+" actual source/native first-hit ward HP and growth agree in stance "+str(stance)+" amount="+str(amount))
    check(backend.request({"cmd":"state"})==before,name+" ward preview leaves complete native state unchanged")

func completion_mapping(definitions:Array,name:String)->Dictionary:
 for row:Dictionary in definitions:
  if row.id==name:return row
 return {}
func completion_start(backend:RefCounted,code:int,mark:int=6)->void:
 var deck:Array=[]
 for index in 40:deck.append(code)
 check(backend.request({"cmd":"start","catalog_id":CATALOG,"decks":[deck,deck],"marks":[mark,mark],"seed":73,"starting_side":0}).get("ok",false),"completion golden native starts")
func completion_spawn(backend:RefCounted,code:int,side:int,slot:int)->int:
 var reply:Dictionary=backend.request({"cmd":"sandbox","operation":"spawn","side":side,"zone":"creature","slot":slot,"code":code})
 check(reply.get("ok",false),"completion golden native spawns")
 for body:Dictionary in reply.state.players[side].creatures:
  if int(body.slot)==slot:return int(body.uid)
 return -1
func creature_completion_goldens(backend:RefCounted,definitions:Array)->void:
 var conjurer:Dictionary=completion_mapping(definitions,"mg_conjurer_michael")
 if conjurer.is_empty():return
 for corpse_name:String in ["il_legion_recruit","il_royal_guard","mg_conjurer_michael"]:
  for own:bool in [true,false]:
   var board:=TCGBoardState.new()
   var corpse:=TCGCardInstance.create_from_definition(CardDatabase.get_card(StringName(corpse_name)),own)
   board.move_to_graveyard(corpse)
   var expected:Dictionary=GraveyardResolver.resolve_graveyard_attack(board,true,own,corpse,40)
   var fee:int=TCGDeckMetrics.resurrect_cost(corpse.definition)
   check(not expected.targets_hit.is_empty(),corpse_name+" actual source exact Raise Dead resolves")
   completion_start(backend,int(conjurer.code))
   var actor:int=completion_spawn(backend,int(conjurer.code),0,7)
   var mapping:Dictionary=completion_mapping(definitions,corpse_name)
   var target:int=completion_spawn(backend,int(mapping.code),0 if own else 1,8 if own else 7)
   backend.request({"cmd":"sandbox","operation":"s25_destroy","uid":target})
   backend.request({"cmd":"sandbox","operation":"quanta","side":0,"element":6,"value":40})
   var quotes:Dictionary=backend.request({"cmd":"s25_grave_actions"})
   check(quotes.raise.any(func(row:Dictionary)->bool:return int(row.source_uid)==actor and int(row.target_uid)==target and int(row.cost)==fee),corpse_name+" native/source printed resurrection quote agrees")
   var reply:Dictionary=backend.request({"cmd":"action","type":"raise","side":0,"source_uid":actor,"target_uid":target})
   var actual:Dictionary={}
   for body:Dictionary in reply.state.players[0].creatures:
    if int(body.uid)==target:actual=body
   check(reply.get("ok",false) and not actual.is_empty() and int(actual.hp)==corpse.current_hp and actual.s25.life=="Undead" and bool(actual.s25.sleeping)==(corpse.creature_state==Constants.CreatureState.SLEEPING) and int(reply.state.players[0].quanta["6"])==40-fee,corpse_name+" actual source/native raised body, life, sleep and payment agree; own="+str(own))
 for kind:int in [Constants.LivingType.LIVING,Constants.LivingType.UNDEAD,Constants.LivingType.MECH]:
  var manager:=TCGMatchManager.new();manager.board_state=TCGBoardState.new()
  var caster:=TCGCardInstance.create_from_definition(CardDatabase.get_card(&"mg_spellweaver_jess"),true)
  manager.board_state.place_creature(caster,Constants.BoardRow.BACK,0,true);caster.creature_state=Constants.CreatureState.AWAKE
  var definition:=CardDefinition.new();definition.hp=30;definition.attack=0;definition.defense=0;definition.speed=1;definition.living_type=kind as Constants.LivingType
  var target:=TCGCardInstance.create_from_definition(definition,true);target.creature_state=Constants.CreatureState.AWAKE;target.current_hp=10
  manager.board_state.place_creature(target,Constants.BoardRow.FRONT,0,true)
  target.apply_element_stack(Constants.ElementType.FIRE,3);target.apply_element_stack(Constants.ElementType.FROST,3)
  manager._resolve_attack(caster,target)
  var mapping:Dictionary=completion_mapping(definitions,"mg_spellweaver_jess")
  completion_start(backend,int(mapping.code))
  var actor:int=completion_spawn(backend,int(mapping.code),0,7)
  var uid:int=completion_spawn(backend,1502,0,0)
  backend.request({"cmd":"sandbox","operation":"edit_card","uid":uid,"hp":10,"max_hp":30,"s25_life":kind})
  # Token stripping has committed native cases in Rust. This source/native comparison
  # isolates the no-heal/no-damage branch across life types; native targets here start clean.
  var reply:Dictionary=backend.request({"cmd":"action","type":"attack","side":0,"source_uid":actor,"target_uid":uid})
  var actual:Dictionary=reply.state.players[0].creatures[0]
  for body:Dictionary in reply.state.players[0].creatures:
   if int(body.uid)==uid:actual=body
  check(reply.get("ok",false) and int(actual.hp)==target.current_hp and int(actual.hp)==10,"actual source/native Cleanse does no healing or damage for life="+str(kind))
  check(int(target.element_stacks.get(Constants.ElementType.FIRE,0))==1 and int(target.element_stacks.get(Constants.ElementType.FROST,0))==3,"actual source Cleanse strips two tokens in insertion order, matching native committed token cases")
  manager.free()
 var manager:=TCGMatchManager.new();manager.board_state=TCGBoardState.new()
 var trebuchet:=TCGCardInstance.create_from_definition(CardDatabase.get_card(&"il_imperial_trebuchet"),true)
 manager.board_state.place_creature(trebuchet,Constants.BoardRow.BACK,0,true);trebuchet.creature_state=Constants.CreatureState.AWAKE;trebuchet.switch_stance(Constants.Stance.ATTACK)
 var definition:=CardDefinition.new();definition.hp=30;definition.attack=0;definition.defense=0;definition.speed=1
 var payload:=TCGCardInstance.create_from_definition(definition,true);payload.current_hp=4;payload.creature_state=Constants.CreatureState.AWAKE
 var victim:=TCGCardInstance.create_from_definition(definition,false);victim.creature_state=Constants.CreatureState.AWAKE
 manager.board_state.place_creature(payload,Constants.BoardRow.FRONT,0,true);manager.board_state.place_creature(victim,Constants.BoardRow.FRONT,0,false)
 manager._execute_launch_attack(trebuchet,payload,victim);manager._apply_launch_recoil(trebuchet)
 var mapping:Dictionary=completion_mapping(definitions,"il_imperial_trebuchet")
 completion_start(backend,int(mapping.code),4)
 var actor:int=completion_spawn(backend,int(mapping.code),0,7)
 var body:int=completion_spawn(backend,1502,0,0)
 var foe:int=completion_spawn(backend,1502,1,0)
 backend.request({"cmd":"sandbox","operation":"edit_card","uid":body,"hp":4,"max_hp":30,"attack":0})
 backend.request({"cmd":"sandbox","operation":"edit_card","uid":foe,"hp":30,"max_hp":30,"attack":0})
 backend.request({"cmd":"action","type":"stance","side":0,"source_uid":actor,"stance":0})
 check(backend.request({"cmd":"action","type":"choose_launch","side":0,"source_uid":actor,"payload_uid":body}).get("ok",false),"native Launcher selects exact payload")
 var launched:Dictionary=backend.request({"cmd":"action","type":"launch","side":0,"source_uid":actor,"target_uid":foe})
 check(launched.get("ok",false) and int(launched.state.players[1].creatures[0].hp)==victim.current_hp and int(launched.state.players[0].creatures[0].delayed)==trebuchet.lost_turn_count and manager.board_state.get_graveyard(true).has(payload),"actual source/native Launcher damage, ordinary sacrifice and total two-turn recoil agree")
 manager.free()
 manager=TCGMatchManager.new();manager.board_state=TCGBoardState.new()
 var acrobat:=TCGCardInstance.create_from_definition(CardDatabase.get_card(&"bc_skydancer"),true)
 manager.board_state.place_creature(acrobat,Constants.BoardRow.BACK,0,true);acrobat.creature_state=Constants.CreatureState.AWAKE;acrobat.switch_stance(Constants.Stance.ATTACK)
 victim=TCGCardInstance.create_from_definition(definition,false);victim.current_hp=1;victim.creature_state=Constants.CreatureState.AWAKE
 var rear:=TCGCardInstance.create_from_definition(definition,false);rear.creature_state=Constants.CreatureState.AWAKE
 manager.board_state.place_creature(victim,Constants.BoardRow.FRONT,3,false);manager.board_state.place_creature(rear,Constants.BoardRow.BACK,1,false)
 var source_carry:int=manager.preview_attack(acrobat,victim,false).damage
 manager._resolve_attack(acrobat,victim)
 mapping=completion_mapping(definitions,"bc_skydancer");completion_start(backend,int(mapping.code),1)
 actor=completion_spawn(backend,int(mapping.code),0,7);body=completion_spawn(backend,1502,1,0);foe=completion_spawn(backend,1502,1,7)
 backend.request({"cmd":"sandbox","operation":"edit_card","uid":body,"hp":1,"max_hp":30,"attack":0})
 backend.request({"cmd":"sandbox","operation":"edit_card","uid":foe,"hp":30,"max_hp":30,"attack":0})
 backend.request({"cmd":"action","type":"stance","side":0,"source_uid":actor,"stance":0})
 var momentum:Dictionary=backend.request({"cmd":"action","type":"attack","side":0,"source_uid":actor,"target_uid":body})
 check(momentum.get("ok",false) and int(momentum.state.players[1].creatures[0].hp)==27,"sealed native retains its frozen one-recipient overkill Momentum")
 check(rear.current_hp==30-source_carry,"TCG contact Momentum deliberately retains its separate full-hit rule")
 manager.free()
