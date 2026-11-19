extends PanelContainer
## End-user fighter authoring. Drafts stay detached until an explicit successful save.
signal closed
const Catalog = preload("res://icon_brawl/data/ib_fighter_catalog.gd")
const Library = preload("res://icon_brawl/data/ib_fighter_library.gd")
var draft: Dictionary = {}
var dirty := false
var _page := 0
var _slot := "0:0:0"
var _cue_page := 0
var _cue_kind := "hit_particle"
var _origin := ""
var _loaded_id := ""
var _saved_page := 0
var _body: VBoxContainer
var _status: Label
var _saved: OptionButton
var _match: IBMatchController
var _chrome: MarginContainer
var _dialog: FileDialog
var _roster: Array[CardDefinition] = []
var _page_buttons: Array[Button] = []

static func open_for(host: Node) -> Control:
 var editor: Control = load("res://icon_brawl/scripts/ui/ib_fighter_editor.gd").new()
 host.add_child(editor)
 editor.closed.connect(editor.queue_free)
 preload("res://shared/ui/overlay_host.gd").own(editor)
 return editor

func _unhandled_input(event: InputEvent) -> void:
 if event.is_action_pressed("ui_cancel"):
  get_viewport().set_input_as_handled()
  request_close()

func _ready() -> void:
 set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
 mouse_filter=Control.MOUSE_FILTER_STOP
 MenuStyle.apply_black_background(self)
 _origin=Library.path()
 _roster=IconBrawlSaveManager.unlocked_fighters()
 if not _roster.is_empty():
  draft=Catalog.create(str(_roster[0].id));draft.id=Library.new_id()
 _chrome=MarginContainer.new(); _chrome.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
 for side: String in ["left","right","top","bottom"]: _chrome.add_theme_constant_override("margin_"+side,32)
 add_child(_chrome)
 var column:=VBoxContainer.new(); column.add_theme_constant_override("separation",12); _chrome.add_child(column)
 var heading:=HBoxContainer.new(); column.add_child(heading)
 var title:=EditorWidgets.title_label("FIGHTER EDITOR",Color("e67e22")); title.size_flags_horizontal=Control.SIZE_EXPAND_FILL; heading.add_child(title)
 heading.add_child(_button("Close",request_close))
 var tools:=HBoxContainer.new(); column.add_child(tools)
 _saved=ThemedDropdown.make(&"brawl_menu"); _saved.size_flags_horizontal=Control.SIZE_EXPAND_FILL; _saved.custom_minimum_size.y=64
 tools.add_child(_saved); _saved.item_selected.connect(_load_selected)
 for step: int in [-1,1]:
  var pager:=_button("‹" if step<0 else "›",func():_saved_page+=step;_reload_saved())
  pager.custom_minimum_size.x=64;pager.tooltip_text="Previous saved fighters" if step<0 else "Next saved fighters";tools.add_child(pager)
 tools.add_child(_button("New",func():_guard_replace(_new)))
 var duplicate:=_button("Duplicate",_duplicate);duplicate.custom_minimum_size.x=180;tools.add_child(duplicate)
 var delete:=_button("Delete",_delete);delete.custom_minimum_size.x=160;tools.add_child(delete)
 var tabs:=HBoxContainer.new(); column.add_child(tabs)
 for i: int in 4:
  var button:=_button(["Identity","Moves","Abilities","Effects / Sound"][i],func():_page=i;_cue_page=0;_render())
  button.size_flags_horizontal=Control.SIZE_EXPAND_FILL; tabs.add_child(button); _page_buttons.append(button)
 _body=VBoxContainer.new(); _body.size_flags_vertical=Control.SIZE_EXPAND_FILL; _body.add_theme_constant_override("separation",12); column.add_child(_body)
 _status=EditorWidgets.status_label(); _status.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART; _status.custom_minimum_size.y=64; column.add_child(_status)
 var actions:=HBoxContainer.new(); column.add_child(actions)
 for entry: Array in [["Save Fighter",_save],["Test Fighter",_test],["Import",_import],["Export",_export]]:
  var button:=_button(entry[0],entry[1]); button.size_flags_horizontal=Control.SIZE_EXPAND_FILL; actions.add_child(button)
 _reload_saved(); _render()
 _page_buttons[0].grab_focus()

func _button(text: String, action: Callable) -> Button:
 var button:=Button.new(); button.text=text;button.clip_text=true;button.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
 MenuStyle.style_menu_button(button,28,120,80)
 button.pressed.connect(action)
 return button

func _label(text: String) -> Label:
 var label:=Label.new(); label.text=text
 label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;label.size_flags_horizontal=Control.SIZE_EXPAND_FILL
 UITextStandard.attach(label,UITextStandard.Role.BODY,{"context":&"brawl_menu","base_size":28})
 return label

func _row(text: String, field: Control) -> void:
 var row:=HBoxContainer.new(); _body.add_child(row)
 var label:=_label(text); label.custom_minimum_size.x=240;label.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN;row.add_child(label)
 field.size_flags_horizontal=Control.SIZE_EXPAND_FILL; field.custom_minimum_size.y=64
 if field is LineEdit or field is OptionButton:field.add_theme_font_size_override("font_size",28)
 row.add_child(field)

func _choice(values: Array, selected: String, changed: Callable) -> OptionButton:
 var field:=ThemedDropdown.make(&"brawl_menu")
 for value: Variant in values:
  var label:=str(value).replace("_"," ").capitalize()
  field.add_item(label); field.set_item_metadata(field.item_count-1,str(value))
  if str(value)==selected: field.selected=field.item_count-1
 field.item_selected.connect(func(i: int):changed.call(str(field.get_item_metadata(i))))
 return field

func _set_field(key: String, value: Variant) -> void:
 draft[key]=value; dirty=true
 if _status!=null:_status.text="Unsaved changes · " + str(draft.name)

func _scale(text: String, key: String, target: Dictionary, low: float, high: float) -> void:
 var controls:=HBoxContainer.new()
 var slider:=HSlider.new(); slider.min_value=low; slider.max_value=high; slider.step=0.05; slider.value=float(target[key]); slider.size_flags_horizontal=Control.SIZE_EXPAND_FILL; slider.custom_minimum_size.x=240
 var value:=_label("%.2f×" % slider.value);value.size_flags_horizontal=Control.SIZE_SHRINK_END;value.custom_minimum_size.x=100;controls.add_child(slider);controls.add_child(value)
 slider.value_changed.connect(func(v: float):target[key]=v;dirty=true;value.text="%.2f×" % v)
 _row(text,controls)

func _render() -> void:
 AudioMgr.stop_sfx_owner(get_instance_id())
 for node: Node in _body.get_children(): _body.remove_child(node);node.queue_free()
 for i: int in _page_buttons.size(): _page_buttons[i].modulate=Color.WHITE if i==_page else Color(0.65,0.65,0.65)
 if draft.is_empty(): _body.add_child(_label("Add an owned Icon to your fighter roster first."));return
 match _page:
  0: _identity()
  1: _moves()
  2: _abilities()
  3: _effects()
 _status.text=("Unsaved changes · " if dirty else "")+str(draft.name)+" · Custom fighters play practice matches"
 var warnings:=Catalog.warnings(draft)
 if not warnings.is_empty():_status.text="; ".join(warnings).left(160)

func _identity() -> void:
 var name_field:=LineEdit.new();name_field.text=draft.name;name_field.max_length=64
 name_field.text_changed.connect(func(value: String):_set_field("name",value))
 _row("Fighter name",name_field)
 var source:=ThemedDropdown.make(&"brawl_menu")
 for card: CardDefinition in _roster:
  source.add_item(card.card_name);source.set_item_metadata(source.item_count-1,str(card.id))
  if str(card.id)==str(draft.card_id):source.selected=source.item_count-1
 source.item_selected.connect(func(i: int):_set_field("card_id",source.get_item_metadata(i)))
 _row("Source Icon",source)
 var archetype:=_choice(Catalog.ARCHETYPES.keys(),draft.archetype,func(value: String):
  _confirm("Apply archetype?","This replaces the draft moves and mobility with a complete preset.",func():
   var fresh:=Catalog.create(draft.card_id,value)
   for key: String in ["id","name","color","element"]:fresh[key]=draft[key]
   draft=fresh;dirty=true;_render()))
 _row("Archetype preset",archetype)
 var colors:=HBoxContainer.new()
 for color: String in ["ffffff","ff9999","99bbff","99ffbb","ffdd88","dd99ff"]:
  var button:=_button("✓" if draft.color==color else "",func():_set_field("color",color);_render())
  button.modulate=Color.html(color);colors.add_child(button)
 _row("Model tint",colors)
 _body.add_child(_label("Appearance comes from your source Icon. Tint never changes the collision capsule."))

func _slot_picker() -> void:
 var parts:=_slot.split(":")
 var row:=HBoxContainer.new()
 var labels: Array=[["Ground","Air"],["Weak","Strong","Special"],["Side","Up","Down"]]
 for part: int in 3:
  var field:=ThemedDropdown.make(&"brawl_menu")
  field.size_flags_horizontal=Control.SIZE_EXPAND_FILL;field.custom_minimum_size.y=64
  field.add_theme_font_size_override("font_size",28)
  for label: String in labels[part]:field.add_item(label)
  field.selected=int(parts[part])
  field.item_selected.connect(func(index: int):
   var selected:=_slot.split(":");selected[part]=str(index)
   _slot=":".join(selected);_cue_page=0;_render())
  row.add_child(field)
 _row("Move slot",row)

func _moves() -> void:
 _slot_picker()
 var move: Dictionary=draft.moves[_slot]
 _row("Move preset",_choice(Catalog.allowed(int(_slot.split(":")[1])),move.preset,func(value: String):move.preset=value;dirty=true;_render()))
 _scale("Damage", "damage_scale",move,0.75,1.25)
 _scale("Launch", "launch_scale",move,0.75,1.25)
 var resolved:=Catalog.resolve(draft,_slot)
 _body.add_child(_label("Startup %.0f ms · Active %.0f ms · Recovery %.0f ms" % [resolved.startup*1000,resolved.active*1000,resolved.recovery*1000]))
 _body.add_child(_label("%s · %d hit(s) · Reach %.1f · Radius %.1f" % [resolved.delivery,resolved.hit_count,resolved.reach,resolved.radius]))
 _body.add_child(_label("Test Fighter opens the same definition in Training. Use Show Active Hitboxes / Timing in Pause."))

func _abilities() -> void:
 _row("Passive ability",_choice(Catalog.ABILITIES,draft.ability,func(value: String):_set_field("ability",value)))
 _scale("Run speed", "run_scale",draft,0.9,1.1)
 _scale("Jump height", "jump_scale",draft,0.9,1.1)
 _scale("Weight", "weight_scale",draft,0.9,1.1)
 var elements:=ThemedDropdown.make(&"brawl_menu")
 for id: int in Constants.ElementType.values():
  elements.add_item(str(Constants.ElementType.find_key(id)).capitalize());elements.set_item_metadata(elements.item_count-1,id)
  if id==int(draft.element):elements.selected=elements.item_count-1
 elements.item_selected.connect(func(i: int):_set_field("element",elements.get_item_metadata(i)))
 _row("Special element / palette",elements)
 _body.add_child(_label("Extra jump: +1 jump. Air control: +25%. Shield regen: +3/sec after delay. Meter flow: +2/sec. One passive per fighter."))
 _body.add_child(_label("Element selects presentation; TCG elemental status effects are not applied in Brawl."))

func _effects() -> void:
 _slot_picker()
 _row("Cue",_choice(["cast_particle","hit_particle","cast_sound","hit_sound"],_cue_kind,func(value: String):_cue_kind=value;_cue_page=0;_render()))
 var entries: Array=[{"id":"","name":"Automatic"},{"id":"__none__","name":"None"}]
 var particle:=_cue_kind.ends_with("particle")
 if particle:
  for entry: Dictionary in ParticlePresetLibrary.effective_entries(&"brawl"):
   entries.append({"id":str(entry.preset.preset_id),"name":entry.preset.display_name,"preset":entry.preset})
 else:
  var ids: Array[StringName]=[&"attack_physical",&"attack_fire",&"attack_frost",&"attack_storm",&"shield_break",&"attack_miss"]
  for id: StringName in AudioMgr.sound_ids():
   if id not in ids:ids.append(id)
  for id: StringName in ids:entries.append({"id":str(id),"name":str(id).replace("_"," ").capitalize()})
 var page_count:=maxi(1,ceili(float(entries.size())/6.0));_cue_page=clampi(_cue_page,0,page_count-1)
 var pages:=HBoxContainer.new();_body.add_child(pages)
 pages.add_child(_button("Previous",func():_cue_page=maxi(0,_cue_page-1);_render()))
 pages.add_child(_label("Page %d / %d · %s" % [_cue_page+1,page_count,str(draft.moves[_slot][_cue_kind])]))
 pages.add_child(_button("Next",func():_cue_page=mini(page_count-1,_cue_page+1);_render()))
 var grid:=GridContainer.new();grid.columns=3;grid.size_flags_vertical=Control.SIZE_EXPAND_FILL;_body.add_child(grid)
 for i: int in range(_cue_page*6,mini(entries.size(),(_cue_page+1)*6)):
  var entry: Dictionary=entries[i]
  var button: Button
  if particle:
   button=ParticleProfileButton.new()
   button.configure(StringName(entry.id),entry.name,entry.get("preset"),str(draft.moves[_slot][_cue_kind])==entry.id)
   button.custom_minimum_size=Vector2(180,130)
  else: button=_button(entry.name,func():pass)
  button.size_flags_horizontal=Control.SIZE_EXPAND_FILL;button.size_flags_vertical=Control.SIZE_EXPAND_FILL
  button.pressed.connect(func():
   draft.moves[_slot][_cue_kind]=entry.id;dirty=true
   if not particle:
    AudioMgr.stop_sfx_owner(get_instance_id())
    if entry.id not in ["","__none__"]:AudioMgr.play_sfx(StringName(entry.id),0.0,get_instance_id())
   _status.text="Selected " + entry.name)
  grid.add_child(button)
  if particle: button._caption.add_theme_font_size_override("font_size",28)

func _reload_saved() -> void:
 var all:=Library.definitions()
 var pages:=maxi(1,ceili(float(all.size())/6.0));_saved_page=clampi(_saved_page,0,pages-1)
 _saved.clear();_saved.add_item("Saved fighters · %d / %d" % [_saved_page+1,pages]);_saved.set_item_metadata(0,"")
 for i: int in range(_saved_page*6,mini(all.size(),(_saved_page+1)*6)):
  var data: Dictionary=all[i]
  _saved.add_item(data.name);_saved.set_item_metadata(_saved.item_count-1,data.id)

func _load_selected(index: int) -> void:
 var id:=str(_saved.get_item_metadata(index))
 if id.is_empty():return
 _guard_replace(func():draft=Library.get_definition(id);_loaded_id=id;dirty=false;_render())

func _new() -> void:
 if _roster.is_empty():return
 draft=Catalog.create(str(_roster[0].id));draft.id=Library.new_id();_loaded_id="";dirty=true;_render()

func _duplicate() -> void:
 if draft.is_empty():return
 draft=draft.duplicate(true);draft.id=Library.new_id();_loaded_id="";draft.name=str(draft.name).left(59)+" Copy";dirty=true;_render()

func _delete() -> void:
 if draft.is_empty() or not _same_profile():return
 var id:=str(draft.id)
 _confirm("Delete fighter?","Delete the saved fighter " + str(draft.name) + "?",func():
  if not _same_profile():return
  if Library.erase(id):_new();_reload_saved()
  else:_status.text=Library.last_error)

func _same_profile() -> bool:
 if Library.path()!=_origin or _origin.is_empty():_status.text="Profile changed. Close and reopen the editor.";return false
 return true

func _save() -> void:
 if not _same_profile() or draft.is_empty():return
 var existing:=Library.get_definition(draft.id)
 if not existing.is_empty() and str(draft.id)!=_loaded_id and existing!=draft:
  _confirm("Replace fighter?","Replace saved fighter " + str(existing.name) + "?",_commit_save)
 else:_commit_save()

func _commit_save() -> void:
 if not _same_profile():return
 if Library.save(draft):dirty=false;_loaded_id=str(draft.id);_reload_saved();_status.text="Fighter saved"
 else:_status.text=Library.last_error

func _test() -> void:
 if not _same_profile() or draft.is_empty():return
 var issues:=Catalog.errors(draft)
 if not issues.is_empty():_status.text="; ".join(issues);return
 var owned:=false
 for card: CardDefinition in _roster:
  if str(card.id)==str(draft.card_id):owned=true
 if not owned:_status.text="Unlock the source fighter first";return
 _chrome.hide();AudioMgr.stop_sfx_owner(get_instance_id())
 _match=load("res://icon_brawl/scenes/ib_match.tscn").instantiate();add_child(_match)
 _match.setup({"training":true,"fighter_id":draft.card_id,"opponent_id":draft.card_id,"fighter_definition":draft.duplicate(true)})
 _match.match_finished.connect(func(_stage,_won):_end_test())
 _match.rematch_requested.connect(func(_cfg):_end_test();_test())

func _end_test() -> void:
 if is_instance_valid(_match):
  _match.queue_free()
  AudioMgr.play_music(&"brawl_menu")
 _match=null;_chrome.show();_page_buttons[_page].grab_focus()

func _import() -> void: _file_dialog(false)
func _export() -> void:
 if draft.is_empty():return
 if not Catalog.errors(draft).is_empty():_status.text="Fix fighter fields before exporting";return
 _file_dialog(true)

func _file_dialog(exporting: bool) -> void:
 _dialog=FileDialog.new();_dialog.access=FileDialog.ACCESS_FILESYSTEM;_dialog.file_mode=FileDialog.FILE_MODE_SAVE_FILE if exporting else FileDialog.FILE_MODE_OPEN_FILE
 _dialog.add_filter("*.json","Fighter JSON");_dialog.title="Export Fighter" if exporting else "Import Fighter"
 add_child(_dialog)
 _dialog.file_selected.connect(func(path: String):
  if not _same_profile():return
  if exporting:
   var file:=FileAccess.open(path,FileAccess.WRITE)
   if file==null:_status.text="Cannot export fighter";return
   file.store_string(JSON.stringify(draft,"	"));file.close();_status.text="Fighter exported"
  else:
   var input:=FileAccess.open(path,FileAccess.READ)
   if input==null:_status.text="Cannot read fighter import";return
   if input.get_length()>Library.MAX_BYTES:_status.text="Import too large";return
   var data:=Library.import_json(input.get_as_text())
   if data.is_empty():_status.text=Library.last_error
   else:_guard_replace(func():draft=data;dirty=true;_render()))
 _dialog.file_selected.connect(_dialog.queue_free.unbind(1))
 _dialog.close_requested.connect(_dialog.queue_free)
 _dialog.canceled.connect(_dialog.queue_free)
 _dialog.popup_centered_ratio(0.8)

func _confirm(title: String, text: String, action: Callable) -> void:
 var dialog:=StyledConfirmDialog.new();add_child(dialog)
 dialog.setup(title,text,"Continue","Cancel");dialog.confirmed.connect(action);dialog.popup()

func _guard_replace(action: Callable) -> void:
 if dirty:_confirm("Discard draft changes?","Unsaved fighter changes will be lost.",action)
 else:action.call()

func request_close() -> void:
 if is_instance_valid(_match):_match.handle_back();return
 _guard_replace(func():closed.emit())

func _exit_tree() -> void: AudioMgr.stop_sfx_owner(get_instance_id())
