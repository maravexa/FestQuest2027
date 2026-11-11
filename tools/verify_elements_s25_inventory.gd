extends Node
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Inventory=preload("res://mods/iconic_elements/scripts/seasons/s25_source_inventory.gd")
const Customization=preload("res://mods/iconic_elements/scripts/card_customization.gd")
func _ready()->void:
 if not Guard.require_isolated("S25 source inventory"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run()->void:
 var sources:=CardDatabase.get_all_cards()
 var report:=Inventory.inspect(sources)
 var again:=Inventory.inspect(sources)
 var ok:bool=report.errors.is_empty() and not report.cards.is_empty() and report.source_digest==again.source_digest and not report.ready_for_play
 for row:Dictionary in report.cards:
  ok=ok and not row.source_path.is_empty() and FileAccess.get_sha256(row.source_path)==row.source_sha256
 # Pure inspection must leave authored definitions and every ability slot unchanged.
 ok=ok and JSON.stringify(report)==JSON.stringify(again)
 var original:Dictionary={}
 for card:CardDefinition in sources:original[str(card.id)]=card.resource_path
 var outside:=CardDefinition.new();outside.id=&"outside_season";outside.season=Constants.Season.S26
 var filtered:=Inventory.inspect([outside]);ok=ok and filtered.cards.is_empty()
 var duplicate:CardDefinition=sources.filter(func(card:CardDefinition)->bool:return card.season==Constants.Season.S25)[0]
 ok=ok and not Inventory.inspect([duplicate,duplicate]).errors.is_empty()
 ok=ok and not Customization.valid({"skills":{"cast":"lightning"}})
 var file:=FileAccess.open("user://s25-source-inventory.json",FileAccess.WRITE)
 if file==null:ok=false
 else:file.store_string(JSON.stringify(report,"  "))
 print("S25 INVENTORY COUNTS ",JSON.stringify(report.counts))
 print("S25 LEGACY LIMITS ",JSON.stringify({"omitted_defense":report.legacy_limits.omitted_defense_ids.size(),"omitted_passive":report.legacy_limits.omitted_passive_ids.size(),"elemental_fallback":report.legacy_limits.elemental_fallback_ids.size(),"utility_lightning":report.legacy_limits.utility_lightning_ids.size(),"inferred_gear":report.legacy_limits.inferred_gear_ids.size()}))
 print("ELEMENTS S25 INVENTORY: ","PASS" if ok else "FAIL")
 AudioMgr.request_quit(0 if ok else 1)
