extends PanelContainer
## Developer playlist front end. Tests run in owned child processes, never in this tree/profile.
const CATALOG_PATH := "res://shared/ui/testing_editor/catalog.json"
const WORKER_PATH := "res://tools/ui_test_worker.py"
var _catalog: Dictionary = {}
var _entries: Array = []
var _filtered: Array = []
var _group: OptionButton
var _search: LineEdit
var _list: ItemList
var _detail: RichTextLabel
var _log: RichTextLabel
var _status: Label
var _play: Button
var _play_group: Button
var _stop: Button
var _evidence: Button
var _worker_pid := -1
var _output := ""
var _poll_elapsed := 0.0
var _last_report: Dictionary = {}
var _available := false

static func supported() -> bool:
 return OS.get_name()=="Linux" and not OS.has_feature("template") and FileAccess.file_exists(ProjectSettings.globalize_path(WORKER_PATH))

static func open_for(host: Node) -> Control:
 for node: Node in host.get_tree().get_nodes_in_group("testing_editor"):
  if node.get_viewport()==host.get_viewport():return node
 var script:=load("res://shared/ui/testing_editor/testing_editor.gd") as GDScript
 var editor:Control=script.new();editor.z_index=1100;editor.process_mode=Node.PROCESS_MODE_ALWAYS
 host.add_child(editor);editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
 return editor

func _ready() -> void:
 add_to_group("testing_editor");set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
 MenuStyle.apply_black_background(self)
 _build();_load_catalog();_filter()
 tree_exiting.connect(_cancel)

func _label(parent: Node, text: String, role: UITextStandard.Role=UITextStandard.Role.BODY) -> Label:
 var label:=Label.new();label.text=text;UITextStandard.attach(label,role,{"context":&"tcg_menu"});parent.add_child(label);return label

func _action(parent: Node, text: String, action: Callable) -> Button:
 var button:=MenuActionButton.make(text,action,{"font_size":20,"min_height":56,"context":&"tcg_menu"})
 parent.add_child(button);return button

func _build() -> void:
 var margin:=MarginContainer.new();margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
 for side:String in ["left","right","top","bottom"]:margin.add_theme_constant_override("margin_"+side,20)
 add_child(margin)
 var column:=VBoxContainer.new();column.add_theme_constant_override("separation",12);margin.add_child(column)
 var header:=HBoxContainer.new();column.add_child(header)
 var title:=_label(header,"TESTING EDITOR",UITextStandard.Role.TITLE);title.size_flags_horizontal=Control.SIZE_EXPAND_FILL
 var close:=_action(header,"CLOSE",queue_free);close.name="TestingEditorClose";close.size_flags_horizontal=Control.SIZE_SHRINK_END
 var filters:=HBoxContainer.new();column.add_child(filters)
 _group=ThemedDropdown.make(&"tcg_menu");_group.custom_minimum_size.x=360;filters.add_child(_group)
 _group.item_selected.connect(func(_index:int):_filter())
 _search=LineEdit.new();_search.placeholder_text="Find a test, scene or group";_search.size_flags_horizontal=Control.SIZE_EXPAND_FILL
 UITextStandard.attach(_search,UITextStandard.Role.BODY,{"base_size":20});filters.add_child(_search);_search.text_changed.connect(func(_text:String):_filter())
 var body:=HBoxContainer.new();body.size_flags_vertical=Control.SIZE_EXPAND_FILL;body.add_theme_constant_override("separation",16);column.add_child(body)
 _list=ItemList.new();_list.size_flags_horizontal=Control.SIZE_EXPAND_FILL;_list.size_flags_vertical=Control.SIZE_EXPAND_FILL;_list.custom_minimum_size.x=380
 UITextStandard.attach(_list,UITextStandard.Role.BODY,{"base_size":20});body.add_child(_list);_list.item_selected.connect(_selected)
 var details:=VBoxContainer.new();details.size_flags_horizontal=Control.SIZE_EXPAND_FILL;details.size_flags_stretch_ratio=1.3;body.add_child(details)
 _detail=RichTextLabel.new();_detail.custom_minimum_size.y=240;_detail.bbcode_enabled=false;_detail.scroll_active=true
 UITextStandard.attach(_detail,UITextStandard.Role.BODY,{"base_size":20});details.add_child(_detail)
 _log=RichTextLabel.new();_log.size_flags_vertical=Control.SIZE_EXPAND_FILL;_log.bbcode_enabled=false;_log.scroll_following=true
 UITextStandard.attach(_log,UITextStandard.Role.CAPTION,{"base_size":18});details.add_child(_log)
 var actions:=HBoxContainer.new();actions.add_theme_constant_override("separation",12);column.add_child(actions)
 _play=_action(actions,"PLAY SELECTED",_play_selected)
 _play_group=_action(actions,"PLAY GROUP",_play_filtered)
 _stop=_action(actions,"STOP",_cancel);_stop.disabled=true
 _evidence=_action(actions,"EVIDENCE",func():
  if not _output.is_empty():OS.shell_open(_output));_evidence.disabled=true
 _status=_label(column,"Loading checks…");_status.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART

func _load_catalog() -> void:
 _available=supported()
 var pinned:=FileAccess.get_file_as_string("res://.godot-version").strip_edges()
 var info:=Engine.get_version_info()
 var version:="%d.%d.%d"%[info.major,info.minor,info.patch]
 if version!=pinned:
  _available=false;_status.text="Use the pinned Godot %s (running %s)."%[pinned,version];return
 var parsed:Variant=JSON.parse_string(FileAccess.get_file_as_string(CATALOG_PATH))
 if not parsed is Dictionary or parsed.get("version")!=1:
  _available=false;_status.text="Test catalogue could not be read.";return
 _catalog=parsed
 if not _catalog_is_current():
  _available=false;_status.text="Catalogue is stale. Run python3 tools/ui_test_catalog.py before playing.";return
 _entries=_catalog.entries
 _group.add_item("All checks (%d)"%_entries.size());_group.set_item_metadata(0,"")
 var groups:Array=[]
 for entry:Dictionary in _entries:
  if entry.group not in groups:groups.append(entry.group)
 groups.sort()
 for group:String in groups:
  _group.add_item(group);_group.set_item_metadata(_group.item_count-1,group)
 _status.text="Select a test or play a filtered group. A separate Godot window shows each fixture." if _available else "Execution requires the Linux source checkout, Python and the full Godot editor executable."

func _catalog_is_current() -> bool:
 for runner:Dictionary in _catalog.get("runners",{}).values():
  if FileAccess.get_sha256(ProjectSettings.globalize_path(str(runner.path)))!=str(runner.sha256):return false
 return not _catalog.get("runners",{}).is_empty()

func _filter() -> void:
 _list.clear();_filtered.clear()
 var group:=str(_group.get_item_metadata(_group.selected)) if _group.selected>=0 else ""
 var query:=_search.text.strip_edges().to_lower()
 for entry:Dictionary in _entries:
  if not group.is_empty() and str(entry.group)!=group:continue
  var haystack:="%s %s %s %s"%[entry.id,entry.group,entry.stages,entry.tags]
  if not query.is_empty() and not haystack.to_lower().contains(query):continue
  _filtered.append(entry);_list.add_item("%s · %s"%[entry.runner.to_upper(),entry.label]);_list.set_item_tooltip(_list.item_count-1,"%s\n%s"%[entry.id,entry.stages])
 if not _filtered.is_empty():_list.select(0);_selected(0)
 else:_detail.text="No matching checks."
 _refresh_actions()

func _selected(index: int) -> void:
 if index<0 or index>=_filtered.size():return
 var entry:Dictionary=_filtered[index]
 _detail.text="%s\n%s\n%d stages (%d scene stages)\n%s\n\n%s"%[entry.id,entry.group,entry.stages.size(),entry.scene_stages,JSON.stringify(entry.stages)+( "\nVisible window required." if bool(entry.get("requires_visible",false)) else ""),str(_catalog.get("conditions",""))]

 if not str(entry.get("prerequisites", "")).is_empty():_detail.text+="\n\n"+str(entry.prerequisites)

func _refresh_actions() -> void:
 var running:=_worker_pid>0
 _play.disabled=not _available or running or _filtered.is_empty()
 _play_group.disabled=_play.disabled;_stop.disabled=not running;_evidence.disabled=_output.is_empty() or not DirAccess.dir_exists_absolute(_output)

func _play_selected() -> void:
 var selected:=_list.get_selected_items()
 if selected.is_empty():return
 _start([str(_filtered[selected[0]].id)])

func _play_filtered() -> void:
 var ids:Array[String]=[]
 for entry:Dictionary in _filtered:ids.append(str(entry.id))
 _start(ids)

func _start(ids: Array) -> void:
 if not _available or _worker_pid>0 or ids.is_empty():return
 if not _catalog_is_current():
  _available=false;_status.text="Catalogue is stale. Regenerate it and reopen the editor.";_refresh_actions();return
 for identity:Variant in ids:
  if not identity is String:_status.text="Invalid test selection.";return
 if DisplayServer.get_name()=="headless":
  for identity:String in ids:
   for entry:Dictionary in _entries:
    if entry.id==identity and bool(entry.get("requires_visible",false)):_status.text="This fixture needs a visible desktop window.";return
 var parent:=ProjectSettings.globalize_path("user://testing_editor/runs")
 if DirAccess.make_dir_recursive_absolute(parent)!=OK:_status.text="Evidence folder could not be created.";return
 _output=parent.path_join("%d-%d"%[Time.get_ticks_usec(),OS.get_process_id()])
 var args:=PackedStringArray([ProjectSettings.globalize_path(WORKER_PATH),"--godot",OS.get_executable_path(),"--output",_output,"--checks"])
 args.append_array(PackedStringArray(ids))
 if DisplayServer.get_name()=="headless":args.append("--headless")
 _worker_pid=OS.create_process("python3",args,false)
 _last_report={};_log.text="";_status.text="Starting %d checks…"%ids.size() if _worker_pid>0 else "Python worker could not start."
 _refresh_actions()

func _cancel() -> void:
 if _worker_pid<=0 or _output.is_empty():return
 # The worker polls this marker and terminates only its owned process group.
 var stop:=FileAccess.open(_output+".stop",FileAccess.WRITE)
 if stop!=null:stop.store_string("cancel\n");_status.text="Stopping the current check; evidence will be retained."

func _process(delta: float) -> void:
 if _worker_pid<=0:return
 _poll_elapsed+=delta
 if _poll_elapsed<.25:return
 _poll_elapsed=0
 var path:=_output.path_join("playlist.json")
 if not FileAccess.file_exists(path):
  if not OS.is_process_running(_worker_pid):_worker_pid=-1;_status.text="Worker exited before producing a report.";_refresh_actions()
  return
 var parsed:Variant=JSON.parse_string(FileAccess.get_file_as_string(path))
 if not parsed is Dictionary:return
 _last_report=parsed
 _status.text="%s · %d/%d checks · %s"%[str(parsed.status).to_upper(),parsed.entries.size(),parsed.selection.size(),str(parsed.current)]
 var transcript:=str(parsed.get("log",""))
 var lines:PackedStringArray=[]
 for result:Dictionary in parsed.entries:lines.append("%s  %s"%[str(result.status).to_upper(),result.id])
 if not transcript.is_empty() and FileAccess.file_exists(transcript):lines.append(FileAccess.get_file_as_string(transcript).right(16000))
 var fixture:=str(parsed.get("fixture_log",""))
 if not fixture.is_empty() and FileAccess.file_exists(fixture):lines.append(FileAccess.get_file_as_string(fixture).right(16000))
 _log.text="\n".join(lines)
 if parsed.status!="running":_worker_pid=-1;_refresh_actions()

func _unhandled_input(event: InputEvent) -> void:
 if event.is_action_pressed(&"ui_cancel"):
  get_viewport().set_input_as_handled();queue_free()
