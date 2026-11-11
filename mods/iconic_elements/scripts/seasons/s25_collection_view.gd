extends "res://mods/iconic_elements/scripts/collection_view.gd"
## Shared Classic Deck/Shop behavior; only sealed season data and persistence vary.
const SeasonCode=preload("res://mods/iconic_elements/scripts/seasons/s25_deck_code.gd")
const SeasonDraft=preload("res://mods/iconic_elements/scripts/seasons/s25_deck_draft.gd")
var collection:RefCounted
var mode:="deck"
var _initial_mode:="deck"
var _season_draft:RefCounted
func configure(source, data = null, initial_mode="deck")->void:
 collection=data;mode=initial_mode;_initial_mode=initial_mode
 currency_id=collection.CURRENCY_ID;supports_upgrades=false;allow_rule_editing=false;allow_portrait_editing=false;mark_choices=range(0,13)
 type_keys=["ICON","MINION","GEAR","SPECIAL","RESOURCE"]
 type_labels=["ICONS","MINIONS","GEAR","SPECIALS","PILLARS"]
 var bridge=preload("res://mods/iconic_elements/scripts/seasons/s25_collection_adapter.gd").new(source,data)
 super.configure(source,mode!="deck",bridge)
 _season_draft=SeasonDraft.new()
func _ready()->void:
 await super._ready()
 if is_inside_tree() and _initial_mode=="library":set_mode("library")
func _make_profile_bar()->ProfileBar:
 var bar=preload("res://mods/iconic_elements/scripts/seasons/s25_profile_bar.gd").new()
 bar.wallet_provider=func()->Dictionary:return {"amount":collection.balance(),"score":collection.score(),"history":collection.state().get("history",[])}
 return bar
func _filter_kind(card:Dictionary)->String:return str(card.get("source_class",""))
func _build_controls()->void:
 super._build_controls()
 _code_edit.placeholder_text="Season 25 deck code";_code_edit.tooltip_text="S25 codes include the mark and sealed content identity."
func _switch_mode(is_shop:bool)->void:
 mode="shop" if is_shop else "deck"
 super._switch_mode(is_shop)
 _upgrade_tab.hide();_upgrade.hide();_upgraded_button.hide();_all_shop_cards_button.hide();_edit_button.hide()
 if mode=="library":_buy.hide();_sell.hide();_buy_tab.hide();_sell_tab.hide()
func set_mode(next:String)->void:
 mode=next
 if _inventory_browser==null:return
 _switch_mode(next!="deck")
 mode=next
 if mode=="library":
  _buy.hide();_sell.hide();_buy_tab.hide();_sell_tab.hide();_filter_cards()
func _filtered_card_ids()->Array[String]:
 var previous:bool=shop_mode
 if mode=="library":shop_mode=false
 var result:Array[String]=super._filtered_card_ids()
 shop_mode=previous;return result
func _plain_deck()->Dictionary:
 return {"id":str(working_deck.get("id","")),"name":str(working_deck.name),"mark":int(working_deck.mark),"cards":working_deck.cards.duplicate()}
func _copy_code()->void:
 var code:String=SeasonCode.encode(catalog,_plain_deck())
 if code.is_empty():_status.text="Save a legal S25 deck before copying its code.";return
 _code_edit.text=code;DisplayServer.clipboard_set(code);_status.text="Season 25 deck code copied."
func _import_code()->void:
 var decoded:Dictionary=SeasonCode.decode(catalog,_code_edit.text.strip_edges())
 if not decoded.get("ok",false):_status.text=str(decoded.get("error","Invalid code."));return
 _load_working_deck(decoded.deck);_dirty=true;_refresh_deck()
func _save_deck()->void:
 if service.save_deck(working_deck)!=OK:_status.text=service.error;return
 working_deck=service.active_deck();_dirty=false
 if not _season_draft.write(_plain_deck(),false):_status.text=_season_draft.error;return
 _status.text="Deck saved.";_refresh_picker();_refresh_deck()
func _autosave_deck()->bool:
 if not _dirty or _season_draft==null:return true
 if _profile_scope!=ProfileMgr.get_profile_dir():return false
 if service.validate_deck(working_deck).is_empty():
  if service.save_deck(working_deck)!=OK:return false
  working_deck=service.active_deck();_dirty=false
  return _season_draft.write(_plain_deck(),false)
 return _season_draft.write(_plain_deck())
func _restore_draft()->void:
 if shop_mode:return
 var restored:Dictionary=_season_draft.configure(catalog)
 if restored.get("ok",false) and restored.get("pending",false):_load_working_deck(restored.deck,false);_dirty=true

func _sync_dev_shop_filter()->void:
 super._sync_dev_shop_filter()
 if _all_shop_cards_button!=null:_all_shop_cards_button.hide()

func _ensure_deck_content()->void:
 super._ensure_deck_content()
 _deck_picker.catalog_label="S25"
func _open_saved_config()->void:
 if not is_instance_valid(_config_popup):_open_deck_config()
 var entries:Array=[]
 for entry:Dictionary in _deck_picker._catalog_entries():
  var saved:Dictionary=entry.duplicate();saved.is_core=false;entries.append(saved)
 _config_popup.open_saved(entries,str(_deck_picker.selected),_select_config_deck,_edit_config_deck,"S25")
func _apply_shop_scope()->void:
 super._apply_shop_scope()
 if _upgraded_button!=null:_upgraded_button.hide()
 if _upgrade_tab!=null:_upgrade_tab.hide()
 if _upgrade!=null:_upgrade.hide()
 if _edit_button!=null:_edit_button.hide()
