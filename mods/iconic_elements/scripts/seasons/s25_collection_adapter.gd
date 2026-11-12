extends RefCounted
## S25 persistence behind the Classic collection component's service interface.
const Adapter=preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Policy=preload("res://mods/iconic_elements/scripts/seasons/s25_policy.gd")
var catalog:RefCounted
var collection:RefCounted
var error:String:
 get:return collection.error
func _init(source:RefCounted,data:RefCounted)->void:catalog=source;collection=data
func _deck(value:Dictionary)->Dictionary:
 var result:=value.duplicate(true)
 if result.is_empty():return result
 if str(result.get("portrait_card_id","")) not in result.cards:result.portrait_card_id=Adapter.deck_portrait_id(catalog.cards,result.cards)
 return result
func active_deck()->Dictionary:return _deck(collection.active_deck())
func saved_decks()->Array[Dictionary]:
 var result:Array[Dictionary]=[]
 for deck:Dictionary in collection.deck_entries():result.append(_deck(deck))
 return result
func owned_count(id:String)->int:return collection.owned_count(id)
func card_definition(id:String,include_art:=true,_read_only:=false)->CardDefinition:
 var result:CardDefinition=Adapter.make_definition(catalog.cards[id],include_art)
 result.faction=int(catalog.cards[id].element);result.set_meta("season_label","S25")
 return result
func menu_definition_snapshot()->Dictionary:return {}
func deck_picker_entry(source:Dictionary,label:String="")->Dictionary:
 return collection.deck_picker_entry(source,label)
func deck_entries()->Array:
 var result:Array=[]
 for deck:Dictionary in saved_decks():result.append(deck_picker_entry(deck))
 return result
func validate_deck(deck:Dictionary,require_owned:=true)->String:
 return collection.validate_owned_deck(deck.get("cards",[])) if require_owned else catalog.validate_deck(deck.get("cards",[]))
func save_deck(deck:Dictionary)->Error:
 var id:String=str(deck.get("id",""))
 if id.is_empty():id="s25_deck_"+Crypto.new().generate_random_bytes(12).hex_encode()
 return collection.save_deck(id,str(deck.name),int(deck.mark),deck.cards)
func set_active_deck(id:String)->Error:return collection.select_deck(id)
func set_identity(id:String,mark:int,_portrait:String)->Error:
 for deck:Dictionary in collection.deck_entries():
  if deck.id==id:return collection.save_deck(id,str(deck.name),mark,deck.cards)
 return ERR_INVALID_PARAMETER
func missing_cards(deck:Dictionary)->Dictionary:
 var result:Dictionary={}
 var counts:Dictionary=collection.count_cards(deck.get("cards",[]))
 for id:String in counts:
  var missing:int=int(counts[id])-owned_count(id)
  if missing>0:result[id]=missing
 return result
func ownership_shortfall_summary(deck:Dictionary)->String:return collection.validate_owned_deck(deck.get("cards",[]))
func card_price(id:String)->int:return Policy.buy_price(catalog.cards.get(id,{}))
func can_purchase(id:String)->bool:return card_price(id)>0
func purchase(id:String,amount:int=1)->Error:return collection.buy(id,amount)
func sell_price(id:String)->int:return Policy.sell_price(catalog.cards.get(id,{}))
func sellable_count(id:String)->int:
 if sell_price(id)<=0:return 0
 var reserved:int=0
 for deck:Dictionary in collection.deck_entries():reserved=maxi(reserved,deck.cards.count(id))
 return maxi(0,owned_count(id)-reserved)
func sell_unavailable_reason(_id:String)->String:return "Keep copies used by your saved decks."
func sell_warning(_id:String)->String:return ""
func sell(id:String)->Error:return collection.sell(id)
func level_unlocked(_level:int)->bool:return false
func upgrade_card(_id:String)->Error:return ERR_UNAVAILABLE
func _valid_saved_deck(deck:Dictionary)->bool:return catalog.validate_deck(deck.get("cards",[]),false).is_empty()
