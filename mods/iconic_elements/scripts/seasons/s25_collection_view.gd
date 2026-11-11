extends PanelContainer
## Season-owned data/actions on the shared catalogue, browser, detail and profile components.
signal closed
const Style=preload("res://mods/iconic_elements/scripts/menu_style.gd")
const Adapter=preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Catalog=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd")
const Policy=preload("res://mods/iconic_elements/scripts/seasons/s25_policy.gd")
const DeckCode=preload("res://mods/iconic_elements/scripts/seasons/s25_deck_code.gd")
const Draft=preload("res://mods/iconic_elements/scripts/seasons/s25_deck_draft.gd")
const Detail=preload("res://mods/iconic_elements/scripts/detail_panel.gd")
const MenuTile=preload("res://mods/iconic_elements/scripts/menu_card_view.gd")
const Bar=preload("res://mods/iconic_elements/scripts/seasons/s25_profile_bar.gd")
const SeasonPopup=preload("res://mods/iconic_elements/scripts/seasons/s25_popup.gd")
var catalog:RefCounted
var collection:RefCounted
var mode:="deck"
var working_deck:Dictionary={}
var _scope:=""
var _draft:RefCounted
var _dirty:=false
var _selected:=""
var _definitions:Dictionary={}
var _shell:Control
var _inventory:CardBrowserController
var _deck_browser:CardBrowserController
var _deck_pane:VBoxContainer
var _detail_pane:VBoxContainer
var _detail:Control
var _search:LineEdit
var _classes:OptionButton
var _factions:OptionButton
var _affinities:OptionButton
var _owned_only:CheckButton
var _title:Label
var _status:Label
var _count:Label
var _owned:Label
var _name:LineEdit
var _marks:OptionButton
var _code:LineEdit
var _save:Button
var _buy:Button
var _sell:Button
var _add:Button
var _remove:Button
var _bar:Control
var _config:Control
var _controls:VBoxContainer
var _preview:Control
func configure(source:RefCounted,data:RefCounted,initial_mode:String="deck")->void:
 catalog=source;collection=data;mode=initial_mode if initial_mode in ["deck","shop","library"] else "deck";_scope=ProfileMgr.get_profile_dir()
 working_deck=_plain_deck(collection.active_deck())
func _plain_deck(value:Dictionary)->Dictionary:
 return {"id":str(value.get("id","")),"name":str(value.get("name","New S25 Deck")),"mark":int(value.get("mark",0)),"cards":value.get("cards",[]).duplicate()}
func _current()->bool:return ProfileMgr.has_profile() and _scope==ProfileMgr.get_profile_dir()
func _ready()->void:
 var gate=preload("res://shared/ui/menu_readiness.gd").begin(self,closed.emit)
 await gate.painted()
 if not is_inside_tree() or is_queued_for_deletion():return
 set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);MenuStyle.apply_black_background(self)
 _draft=Draft.new();var restored:Dictionary=_draft.configure(catalog)
 if restored.get("ok",false) and restored.get("pending",false):
  working_deck=restored.deck.duplicate(true);_dirty=true
  # A prior successful deck save can survive a later failure to clear the draft.
  for saved:Dictionary in collection.deck_entries():
   if _plain_deck(saved)==working_deck:_dirty=false;break
 _shell=preload("res://icons_tcg/ui/deck_shop_shell.gd").new();add_child(_shell);_shell.set_responsive_catalogue_enabled(true)
 _build_filters();_build_inventory();_build_controls();_build_details()
 _bar=Bar.new();_bar.game_context=DevCheats.Game.ICONIC_ELEMENTS;_bar.exit_action=_request_close;_bar.escape_enabled=false
 _bar.show_dev_console_button=false;_bar.wallet_provider=_wallet;_bar.deck_button_action=set_mode.bind("deck");_bar.shop_button_action=set_mode.bind("shop");add_child(_bar)
 ProfileMgr.profile_switched.connect(func(_id:String,_name:String)->void:_profile_changed())
 ProfileMgr.profile_created.connect(func(_name:String)->void:_profile_changed())
 ProfileMgr.profile_deleted.connect(_profile_changed)
 resized.connect(_layout);_layout();set_mode(mode)
 if not restored.get("ok",false):_status.text=str(restored.get("error","The S25 draft was preserved."))
 gate.finish()
func _wallet()->Dictionary:
 var state:Dictionary=collection.state()
 return {"amount":collection.balance(),"score":collection.score(),"history":state.get("history",[])}
func _button(parent:Node,text:String,callback:Callable,color:Color=Style.GOLD)->Button:
 return Style.action_button(parent,text,callback,color,48)
func _build_filters()->void:
 var column:=Style.column(_shell.filter_scroll,10)
 _search=LineEdit.new();_search.placeholder_text="Search S25 cards";column.add_child(_search)
 UITextStandard.attach(_search,UITextStandard.Role.BODY);_search.custom_minimum_size.y=48
 _search.text_changed.connect(func(_value:String)->void:_filter())
 _classes=ThemedDropdown.new()
 for text:String in ["ALL CLASSES","ICONS","MINIONS","GEAR","SPECIALS"]:_classes.add_item(text)
 column.add_child(_classes)
 _factions=ThemedDropdown.new();_factions.add_item("ALL FACTIONS")
 for index in range(1,7):_factions.add_item(Catalog.LABELS[index])
 column.add_child(_factions)
 _affinities=ThemedDropdown.new();_affinities.add_item("ALL COST AFFINITIES")
 for text:String in Adapter.Catalog.ELEMENTS:_affinities.add_item(text)
 column.add_child(_affinities)
 for dropdown:OptionButton in [_classes,_factions,_affinities]:
  dropdown.fit_to_longest_item=false;dropdown.custom_minimum_size.y=48;dropdown.item_selected.connect(func(_value:int)->void:_filter())
 _owned_only=CheckButton.new();_owned_only.text="Owned cards";column.add_child(_owned_only);_owned_only.custom_minimum_size.y=48;_owned_only.toggled.connect(func(_pressed:bool)->void:_filter())
 _button(column,"CARD LIBRARY",set_mode.bind("library"),Color("67d47a"))
func _make_browser(parent:Node,deck:bool=false)->CardBrowserController:
 var browser:CardBrowserController=preload("res://icons_tcg/ui/card_browser.tscn").instantiate()
 browser.set_card_source([]);browser.set_builtin_filters_enabled(false);browser.set_filter_bar_visible(false);browser.set_count_label_visible(false);browser.set_owns_hover_preview(false)
 browser.tile_factory=func()->HandCard:return MenuTile.create(mode=="shop" and not deck,browser.is_stacked())
 browser.set_presentation_provider(func(card:CardDefinition)->Variant:return Adapter.presentation(catalog.cards.get(str(card.id),{}),false))
 browser.copy_count_provider=func(card:CardDefinition)->int:return working_deck.cards.count(str(card.id)) if deck else maxi(1,collection.owned_count(str(card.id)))
 browser.set_grouped(not deck);browser.set_sort("name");browser.size_flags_horizontal=Control.SIZE_EXPAND_FILL;browser.size_flags_vertical=Control.SIZE_EXPAND_FILL
 browser.card_selected.connect(func(card:CardDefinition)->void:_select(str(card.id)))
 browser.card_right_clicked.connect(func(card:CardDefinition)->void:_show_preview(str(card.id)))
 browser.card_double_clicked.connect(func(card:CardDefinition)->void:
  _select(str(card.id))
  if mode=="deck":
   if deck:_remove_card()
   else:_add_card()
  elif mode=="library":_show_preview(str(card.id)))
 parent.add_child(browser)
 if deck:browser.set_target_columns(4)
 else:browser.set_responsive_target_columns(4,168.0)
 return browser
func _definition(id:String)->CardDefinition:
 if not _definitions.has(id):_definitions[id]=Adapter.make_definition(catalog.cards[id],false)
 return _definitions[id]
func _build_inventory()->void:
 _title=Style.label(_shell.inventory_column,"S25 LIBRARY",22)
 UITextStandard.attach(_title,UITextStandard.Role.HEADER)
 _inventory=_make_browser(_shell.inventory_column)
func _build_controls()->void:
 _controls=Style.column(_shell.controls_host,10)
 _name=LineEdit.new();_name.placeholder_text="S25 deck name";_name.custom_minimum_size.y=48;_controls.add_child(_name)
 _name.text_changed.connect(func(value:String)->void:working_deck.name=value;_dirty=true;_update_actions())
 _save=_button(_controls,"SAVE DECK",_save_deck,Color("67d47a"))
 _button(_controls,"CHOOSE SAVED DECK",_choose_saved)
 _button(_controls,"NEW DECK",_new_deck)
 _button(_controls,"CLEAR CARDS",func()->void:working_deck.cards=[];_dirty=true;_refresh_deck(),Color("bf4545"))
 _marks=ThemedDropdown.new();_marks.fit_to_longest_item=false;_marks.custom_minimum_size.y=48
 for text:String in Adapter.Catalog.ELEMENTS:_marks.add_item(text)
 _controls.add_child(_marks);_marks.item_selected.connect(func(index:int)->void:working_deck.mark=index;_dirty=true;_update_actions())
 _code=LineEdit.new();_code.placeholder_text="Season 25 deck code";_code.custom_minimum_size.y=48;_controls.add_child(_code)
 _button(_controls,"IMPORT DECK CODE",_import_code)
 _button(_controls,"COPY DECK CODE",func()->void:
  var encoded:String=DeckCode.encode(catalog,working_deck)
  if encoded.is_empty():_status.text="This deck cannot be encoded yet.";return
  _code.text=encoded;DisplayServer.clipboard_set(encoded);_status.text="Season 25 deck code copied.")
func _build_details()->void:
 _deck_pane=Style.column(_shell.detail_column,8);_deck_pane.size_flags_vertical=Control.SIZE_EXPAND_FILL
 var header=preload("res://shared/ui/unified_deck_bar.gd").new();header.name="S25DeckHeader";header.pressed.connect(_open_config);_deck_pane.add_child(header)
 _deck_browser=_make_browser(_deck_pane,true)
 var actions:=HBoxContainer.new();_deck_pane.add_child(actions)
 _add=_button(actions,"ADD",_add_card,Color("67d47a"));_remove=_button(actions,"REMOVE",_remove_card,Color("bf4545"))
 _count=Style.label(_deck_pane,"",22);_count.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
 _detail_pane=Style.column(_shell.detail_column,8);_detail_pane.size_flags_vertical=Control.SIZE_EXPAND_FILL
 var aspect:=AspectRatioContainer.new();aspect.ratio=5.0/7.0;aspect.stretch_mode=AspectRatioContainer.STRETCH_FIT;aspect.size_flags_vertical=Control.SIZE_EXPAND_FILL;_detail_pane.add_child(aspect)
 _detail=Detail.new();aspect.add_child(_detail)
 _owned=Style.label(_detail_pane,"",20)
 var trade:=HBoxContainer.new();_detail_pane.add_child(trade)
 _buy=_button(trade,"BUY",_buy_card,Color("67d47a"));_sell=_button(trade,"SELL",_sell_card,Color("bf4545"))
 _status=Style.label(_shell.root_column,"",18,Style.MUTED);UITextStandard.attach(_status,UITextStandard.Role.BODY);_status.custom_minimum_size.y=28
func set_mode(next:String)->void:
 if next not in ["deck","shop","library"]:return
 mode=next
 if _inventory==null:return
 _title.text="S25 SHOP" if mode=="shop" else ("S25 DECK BUILDER" if mode=="deck" else "S25 LIBRARY")
 _deck_pane.visible=mode=="deck";_detail_pane.visible=mode!="deck";_buy.get_parent().visible=mode=="shop"
 _controls.visible=mode=="deck";_shell.set_mode(mode=="shop");_shell.set_controls_available(mode=="deck")
 _owned_only.set_pressed_no_signal(mode=="deck")
 _name.text=str(working_deck.name);_marks.select(int(working_deck.mark));_filter();_refresh_deck()
func _filter()->void:
 if _inventory==null:return
 var definitions:Array=[];var term:String=_search.text.strip_edges().to_lower();var classes:Array=["","ICON","MINION","GEAR","SPECIAL"]
 for id:String in catalog.cards:
  var card:Dictionary=catalog.cards[id]
  if not term.is_empty() and not term in (id+" "+str(card.name)+" "+str(card.source_id)).to_lower():continue
  if _classes.selected>0 and card.source_class!=classes[_classes.selected]:continue
  if _factions.selected>0 and int(card.source_faction)!=_factions.selected:continue
  if _affinities.selected>0 and int(card.element)!=_affinities.selected-1:continue
  if _owned_only.button_pressed and collection.owned_count(id)==0:continue
  definitions.append(_definition(id))
 _inventory.set_card_source(definitions);_update_actions()
func _select(id:String)->void:
 if not catalog.cards.has(id):return
 _selected=id;_detail.update_presentation(Adapter.presentation(catalog.cards[id]));_update_actions()
func _refresh_deck()->void:
 if _deck_browser==null:return
 var definitions:Array=[];var seen:Dictionary={}
 for id:String in working_deck.cards:
  if not seen.has(id):definitions.append(_definition(id));seen[id]=true
 _deck_browser.set_card_source(definitions)
 _count.text="%d cards · 30–60 required"%working_deck.cards.size()
 var header:Control=_deck_pane.get_node("S25DeckHeader")
 var portrait:Texture2D=Adapter.card_art(catalog.cards.get(str(working_deck.cards[0]),{})) if not working_deck.cards.is_empty() else null
 header.display(str(working_deck.name),portrait,Adapter.element_text_color(int(working_deck.mark)))
 _update_actions()
func _update_actions()->void:
 if _save==null or _buy==null:return
 var reason:String=collection.validate_owned_deck(working_deck.cards)
 if str(working_deck.name).strip_edges().is_empty():reason="Give this deck a name."
 _save.disabled=not _current() or not reason.is_empty();_save.tooltip_text=reason
 var card:Dictionary=catalog.cards.get(_selected,{})
 var count:int=collection.owned_count(_selected)
 _owned.text="Owned: %d · %s · %s"%[count,str(card.get("source_class","")),str(card.get("faction",""))]
 _buy.text="BUY · %d e"%Policy.buy_price(card) if not card.is_empty() else "BUY"
 _sell.text="SELL · %d e"%Policy.sell_price(card) if not card.is_empty() else "SELL"
 _buy.disabled=not _current() or card.is_empty() or collection.balance()<Policy.buy_price(card)
 _sell.disabled=not _current() or card.is_empty() or count<1
 _add.disabled=not _current() or card.is_empty() or working_deck.cards.size()>=60 or working_deck.cards.count(_selected)>=mini(6,count)
 _remove.disabled=not _current() or _selected not in working_deck.cards
 if _bar!=null:_bar._refresh_doubloon_display()
func _add_card()->void:
 if _add.disabled:return
 working_deck.cards.append(_selected);_dirty=true;_refresh_deck()
func _remove_card()->void:
 if _remove.disabled:return
 working_deck.cards.erase(_selected);_dirty=true;_refresh_deck()
func _buy_card()->void:
 if not _current() or _buy.disabled:return
 if collection.buy(_selected)==OK:_status.text="Added one S25 card to this profile.";_filter()
 else:_status.text=collection.error if not collection.error.is_empty() else "This purchase is unavailable."
 _update_actions()
func _sell_card()->void:
 if not _current() or _sell.disabled:return
 if collection.sell(_selected)==OK:_status.text="Sold one S25 card.";_filter()
 else:_status.text=collection.error if not collection.error.is_empty() else "This sale is unavailable."
 _update_actions()
func _save_deck()->void:
 if not _current() or _save.disabled:return
 var id:String=str(working_deck.id)
 if id.is_empty():id="s25_"+Crypto.new().generate_random_bytes(12).hex_encode()
 var result:int=collection.save_deck(id,str(working_deck.name),int(working_deck.mark),working_deck.cards)
 if result!=OK:_status.text=collection.error if not collection.error.is_empty() else "The S25 deck was not saved.";return
 working_deck=_plain_deck(collection.active_deck());_dirty=false
 _status.text="S25 deck saved." if _draft.write(working_deck,false) else "Deck saved. "+_draft.error
 _refresh_deck()
func _save_draft()->bool:
 if not _dirty:return true
 if not _current() or _draft==null:return false
 var saved:bool=_draft.write(_plain_deck(working_deck),true)
 if not saved and is_instance_valid(_status):_status.text=_draft.error
 return saved
func _new_deck()->void:
 if not _save_draft():return
 working_deck={"id":"","name":"New S25 Deck","mark":0,"cards":[]};_dirty=true;_name.text=working_deck.name;_marks.select(0);_refresh_deck()
func _choose_saved()->void:
 if not _save_draft():return
 if not is_instance_valid(_config):_open_config()
 var entries:Array=[]
 for row:Dictionary in collection.deck_entries():
  entries.append({"key":str(row.id),"label":str(row.name),"name":str(row.name),"deck":row.cards.duplicate(),"mark":int(row.mark),"is_core":false,"group_key":"s25","group_label":"S25","playable":bool(row.valid),"record":_plain_deck(row)})
 _config.open_saved(entries,str(working_deck.id),func(entry:Dictionary)->void:
  working_deck=entry.record.duplicate(true);_dirty=false
  if collection.select_deck(str(working_deck.id))!=OK:_status.text=collection.error
  _close_config();_name.text=str(working_deck.name);_marks.select(int(working_deck.mark));_refresh_deck(),Callable(),"Season 25")
func _open_config()->void:
 if is_instance_valid(_config):return
 _config=preload("res://shared/ui/deck_config_popup.gd").new();add_child(_config);_config.closed.connect(_close_config)
 _controls.reparent(_config.controls);_controls.show();_name.grab_focus.call_deferred()
func _close_config()->void:
 if not is_instance_valid(_config):return
 _controls.reparent(_shell.controls_host);_controls.visible=mode=="deck";_config.queue_free();_config=null
func _import_code()->void:
 var result:Dictionary=DeckCode.decode(catalog,_code.text.strip_edges())
 if not result.get("ok",false):_status.text=str(result.get("error","The S25 code was not imported."));return
 if not _save_draft():return
 working_deck=result.deck.duplicate(true);_dirty=true;_name.text=str(working_deck.name);_marks.select(int(working_deck.mark));_refresh_deck()
 _status.text="S25 deck loaded as a draft. Only owned cards can enter a saved playable deck."
func _show_preview(id:String)->void:
 if not catalog.cards.has(id):return
 if not is_instance_valid(_preview):_preview=preload("res://mods/iconic_elements/scripts/preview_controller.gd").new();add_child(_preview)
 _preview.show_presentation(Adapter.presentation(catalog.cards[id]),get_viewport_rect().get_center())
func _request_close()->void:
 if _save_draft():closed.emit()
func _profile_changed()->void:
 if not _current():closed.emit.call_deferred()
func _layout()->void:
 if _shell!=null:_shell.add_theme_constant_override("margin_top",80 if get_viewport_rect().size.y<700 else int(ProfileBar.BAR_BOTTOM+16))
func _notification(what:int)->void:
 if what in [NOTIFICATION_APPLICATION_PAUSED,NOTIFICATION_APPLICATION_FOCUS_OUT,NOTIFICATION_WM_CLOSE_REQUEST]:_save_draft()
func _unhandled_input(event:InputEvent)->void:
 if event.is_action_pressed("ui_cancel"):
  get_viewport().set_input_as_handled()
  if is_instance_valid(_config):_close_config()
  else:_request_close()
func _exit_tree()->void:_save_draft()
