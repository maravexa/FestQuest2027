extends RefCounted
## Read-only source inventory. This is not the dormant conversion mode or playable season content.
const Codec=preload("res://shared/util/custom_card_codec.gd")
const Legacy=preload("res://mods/iconic_elements/scripts/converted_catalog.gd")
const SLOT_FIELDS:=["attack_ability","defense_ability","passive_ability","gear_ability","special_ability"]
static func inspect(sources:Array)->Dictionary:
 var result:Dictionary={"version":1,"season":"s25","ready_for_play":false,"cards":[],"errors":[],"counts":{"cards":0,"classes":{},"factions":{},"slot_resources":{},"keywords":{}},"legacy_limits":{"omitted_defense_ids":[],"omitted_passive_ids":[],"elemental_fallback_ids":[],"utility_lightning_ids":[],"inferred_gear_ids":[]}}
 var cards:Array[CardDefinition]=[]
 for value:Variant in sources:
  if value is CardDefinition and value.season==Constants.Season.S25:cards.append(value)
 cards.sort_custom(func(a:CardDefinition,b:CardDefinition)->bool:return str(a.id)<str(b.id))
 var seen:Dictionary={};var legacy:=Legacy.new()
 for card:CardDefinition in cards:
  var id:=str(card.id)
  if id.is_empty() or seen.has(id):result.errors.append("Empty or duplicate S25 card identity: "+id);continue
  seen[id]=true
  var row:=Codec.definition_to_json(card,id)
  var slots:Dictionary={}
  for field:String in SLOT_FIELDS:
   var ability:CardAbility=card.get(field)
   if ability==null:continue
   slots[field]=Codec.ability_to_json(ability)
   result.counts.slot_resources[field]=int(result.counts.slot_resources.get(field,0))+1
   var keyword:=str(ability.keyword)
   if not keyword.is_empty():result.counts.keywords[keyword]=int(result.counts.keywords.get(keyword,0))+1
  var primary:=card.get_special_ability() if card.card_class==Constants.CardClass.SPECIAL else card.get_gear_ability() if card.card_class==Constants.CardClass.GEAR else card.attack_ability
  var keyword:=str(primary.keyword) if primary!=null else ""
  var element:=str(Constants.ElementType.find_key(primary.element)) if primary!=null else "PHYSICAL"
  var mapped:=str(legacy.rules.keyword_map.get(keyword,legacy.rules.element_ability.get(element,"none")))
  if card.defense_ability!=null:result.legacy_limits.omitted_defense_ids.append(id)
  if card.passive_ability!=null:result.legacy_limits.omitted_passive_ids.append(id)
  if not keyword.is_empty() and not legacy.rules.keyword_map.has(keyword):result.legacy_limits.elemental_fallback_ids.append(id)
  if card.card_class==Constants.CardClass.SPECIAL and mapped=="none":result.legacy_limits.utility_lightning_ids.append(id)
  if card.card_class==Constants.CardClass.GEAR:result.legacy_limits.inferred_gear_ids.append(id)
  var kind:=str(Constants.CardClass.find_key(card.card_class));var faction:=str(Constants.GuildFaction.find_key(card.faction))
  result.counts.classes[kind]=int(result.counts.classes.get(kind,0))+1
  result.counts.factions[faction]=int(result.counts.factions.get(faction,0))+1
  result.cards.append({"id":id,"source_path":card.resource_path,"source_sha256":FileAccess.get_sha256(card.resource_path) if not card.resource_path.is_empty() else "","definition":row,"slots":slots,"legacy_primary_keyword":keyword,"legacy_primary_mapping":mapped})
 result.counts.cards=result.cards.size()
 result["source_digest"]=JSON.stringify(result.cards).sha256_text()
 return result
