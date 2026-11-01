extends Node
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
	checks+=1;print("PASS " if ok else "FAIL ",label)
	if not ok:failures+=1
func frames(n:=10)->void:
	for i in n:await get_tree().process_frame
func wait_ready(node:Node)->void:
	var deadline:int=Time.get_ticks_msec()+10000
	while is_instance_valid(node) and not bool(node.get_meta("menu_ready",true)) and Time.get_ticks_msec()<deadline:await get_tree().process_frame
	check(is_instance_valid(node) and bool(node.get_meta("menu_ready",true)),"menu interactive readiness completes")
func _ready()->void:
	if not preload("res://mods/iconic_elements/tests/test_profile_guard.gd").require_isolated("UI45"):AudioMgr.request_quit(2);return
	run.call_deferred()
func run()->void:
	get_window().mode=Window.MODE_WINDOWED;get_window().size=Vector2i(1920,1080);get_window().content_scale_size=Vector2i(1920,1080)
	TCGRulesetHost.launch_identity=&"core_tcg";ProfileMgr.create_profile("UI45 isolated","res://shared/data/decks/s25_starter_decks/trashfighters.tres");DevTools.set_dev_tools_enabled(true)
	var view=load("res://icons_tcg/scenes/deck_builder.tscn").instantiate();add_child(view);await wait_ready(view)
	check(view._inventory_browser.menu_content_ready() and view._deck_grid_browser.menu_content_ready(),"TCG gate waits for visible card widgets")
	check(view._detail_preview==null,"TCG hidden detail popup is not built on entry")
	var preview_card:CardDefinition=view._inventory_browser._visible_cards[0]
	view._on_card_right_clicked(preview_card);await frames(2)
	check(view._detail_preview!=null and view._detail_preview.is_preview_visible(),"TCG first right-click builds and opens detail")
	var popup_id:int=view._detail_preview.get_instance_id()
	view._hide_detail_preview();view._on_card_right_clicked(preview_card);await frames(2)
	check(view._detail_preview.get_instance_id()==popup_id and view._detail_preview.is_preview_visible(),"TCG repeated inspection reuses detail popup")
	view._hide_detail_preview()
	var entries:Array=view._unified_entries();view.queue_free();await frames()
	var picker=load("res://icons_tcg/ui/deck_picker_grid.gd").new();picker.core_filter_enabled=true;picker.show_core=true;picker.edit_enabled=true;picker.size=Vector2(1500,700);add_child(picker);picker.set_entries(entries);await frames(20)
	check(picker._filter_toggle.text.begins_with("Show filters"),"collapsed lazy filter header remains labeled")
	check(picker._virtual_entries.size()==entries.size(),"complete 324-entry model retained")
	check(picker._deck_tiles.size()<32,"324-entry widget pool bounded")
	var bulk:Array=[]
	for i in 2000:
		var entry:Dictionary=entries[i%entries.size()].duplicate();entry.key="fixture-%04d"%i;entry.label="Fixture %04d"%i;bulk.append(entry)
	picker.set_entries(bulk);await frames(20)
	check(picker._virtual_entries.size()==2000,"2000 entry model exact")
	check(picker._deck_tiles.size()<32,"2000 entry widget pool bounded")
	var selected:Array=[];var edited:Array=[]
	picker.entry_picked.connect(func(entry):selected.append(str(entry.key)))
	picker.entry_edit_requested.connect(func(entry):edited.append(str(entry.key)))
	for position in [0,10000,50000,0]:
		picker._scroll.scroll_vertical=position;await frames(12)
		check(picker._deck_tiles.size()<32,"scroll keeps pool bounded")
		var tile:Button=picker._deck_tiles[0];var key:String=str(tile.get_meta("entry").key)
		tile.pressed.emit();tile.get_child(2).pressed.emit()
		check(selected.back()==key and edited.back()==key,"recycled selection and gear use current identity")
	picker._search.text="Fixture 1999";picker._search.text_changed.emit(picker._search.text);await frames()
	check(picker._virtual_entries.size()==1 and str(picker._virtual_entries[0].key)=="fixture-1999","search complete model beyond visible range")
	picker._search.text_submitted.emit(picker._search.text);check(selected.back()=="fixture-1999","Enter selects filtered model")
	picker._search.text="";picker._search.text_changed.emit("");picker._core_toggle.button_pressed=false;await frames()
	check(picker._virtual_entries.all(func(entry):return not bool(entry.get("is_core",false))),"saved-only core filter identity")
	picker.queue_free();await frames(20)
	for extent in [Vector2i(3824,1880),Vector2i(915,412),Vector2i(800,360)]:
		get_window().size=extent;get_window().content_scale_size=Vector2i(1920,1080) if extent.x>1000 else extent
		view=load("res://icons_tcg/scenes/deck_builder.tscn").instantiate();add_child(view);await wait_ready(view);view._open_unified_config(false);await frames()
		view._open_unified_saved(false);await frames();view._unified_config.picker._core_toggle.button_pressed=true;await frames(20)
		check(view._unified_config.picker._deck_tiles.size()<32,"production picker bounded at "+str(extent))
		if DisplayServer.get_name()!="headless":
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(OS.get_environment("PARITY_PCM_DIR").get_base_dir().path_join("picker-%d.png"%extent.x))
		view.queue_free();await frames()
	# Cancellation before construction must not leave a destination after the close.
	view=load("res://icons_tcg/scenes/deck_builder.tscn").instantiate();add_child(view)
	var gate:Node=view.get_child(0)
	check(not bool(view.get_meta("menu_ready",true)),"initial shell not falsely interactive")
	gate._cancel();await frames(20);check(not is_instance_valid(view),"cancel before build retires scene")
	TCGRulesetHost.launch_identity=&"iconic_elements"
	var cat=preload("res://mods/iconic_elements/scripts/catalog.gd").new();cat.rebuild(CardDatabase.get_all_cards())
	var service=preload("res://mods/iconic_elements/scripts/collection_service.gd").new();service.configure(cat);service.choose_starter(6)
	var id:String=cat.cards.keys()[0]
	var first:CardDefinition=service.card_definition(id,false);var second:CardDefinition=service.card_definition(id,false)
	check(first!=second and first.card_name==second.card_name,"cache returns detached equal definitions")
	var old:String=cat.cards[id].name;cat.cards[id].name="Changed cache fixture"
	check(service.card_definition(id,false).card_name=="Changed cache fixture","authored dictionary change invalidates template")
	cat.cards[id].name=old
	var wallet:int=CurrencyMgr.get_balance("electrum") if CurrencyMgr.has_method("get_balance") else 0
	check(service.card_definition(id,false).card_name==old,"authored revert invalidates template")
	TCGRulesetHost.launch_identity=&"iconic_elements"
	var elements=preload("res://mods/iconic_elements/scripts/collection_view.gd").new()
	elements.configure(cat,false);add_child(elements);await wait_ready(elements)
	check(elements._inventory_browser.menu_content_ready() and elements._deck_browser.menu_content_ready(),"Elements gate waits for visible card widgets")
	check(elements._preview==null,"Elements hidden detail popup is not built on entry")
	var inspected:CardDefinition=elements._definition(elements.card_ids[0])
	elements._inventory_browser.card_right_clicked.emit(inspected);await frames(2)
	check(elements._preview!=null and elements._preview.is_preview_visible(),"Elements natural right-click builds and opens detail")
	var elements_popup_id:int=elements._preview.get_instance_id()
	var cancel:=InputEventAction.new();cancel.action="ui_cancel";cancel.pressed=true
	elements._unhandled_input(cancel)
	check(not elements._preview.is_preview_visible() and not elements.is_queued_for_deletion(),"Elements Escape dismisses popup without closing collection")
	elements._inventory_browser.card_right_clicked.emit(inspected);await frames(2)
	check(elements._preview.get_instance_id()==elements_popup_id and elements._preview.is_preview_visible(),"Elements repeated inspection reuses popup")
	elements.queue_free();await frames(5)
	await verify_composition()
	TCGRulesetHost.launch_identity=&"core_tcg"
	var orphan_before:int=int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var staged=load("res://icons_tcg/scenes/deck_builder.tscn").instantiate()
	add_child(staged)
	var deadline:int=Time.get_ticks_msec()+5000
	while staged._nav_bar==null and Time.get_ticks_msec()<deadline:await frames(1)
	check(staged._nav_bar!=null,"reached prepared control stage")
	var prepared:Array[WeakRef]=[]
	for control in [staged._nav_bar,staged._deck_controls_row,staged._editor_controls_row]:
		if control!=null:prepared.append(weakref(control))
	staged.get_child(0)._cancel();await frames(20)
	check(prepared.size()==3 and prepared.all(func(ref):return ref.get_ref()==null),"cancel frees prepared navigation and control groups")
	check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))==orphan_before,"cancel leaves no new orphan controls")
	print("UI45: ",checks," checks, ",failures," failures")
	AudioMgr.request_quit(1 if failures else 0)

func verify_composition()->void:
	var renderer=preload("res://shared/ui/faction_orb_renderer.gd")
	var theme=preload("res://icons_tcg/scripts/faction_theme.gd")
	var requests:Array=[]
	for direction in ["diagonal","diagonal_reverse","horizontal","vertical","radial","square","diamond"]:
		for crop in [false,true]:
			var config:Dictionary=theme.default_faction(0);config.gradient=direction
			requests.append({"config":config,"crop":crop,"texture":renderer.request_texture(config,crop,null)})
	var service=get_tree().root.get_node("FactionOrbCompositor")
	var deadline:int=Time.get_ticks_msec()+15000
	while (service._thread!=null or not service._pending.is_empty()) and Time.get_ticks_msec()<deadline:await frames(1)
	check(service._thread==null and service._pending.is_empty(),"orb queue completes all full-resolution work")
	for record in requests:
		var expected:Texture2D=renderer.make_texture(record.config,record.crop,null)
		check(record.texture.get_width()==256 and record.texture.get_image().get_data()==expected.get_image().get_data(),"async orb exact pixels "+str(record.config.gradient)+" crop="+str(record.crop))
	var strip:=DeckPillarStrip.new();strip.hide();add_child(strip)
	var ids:Array=DeckMgr.get_active_deck().card_ids
	strip.update_from_ids(ids)
	check(strip._pending_update,"hidden strip records latest data without rendering")
	strip.show();await frames(2)
	check(not strip._pending_update,"showing strip renders pending current data")
	strip.hide();strip.update_from_ids([]);strip.update_from_ids(ids);strip.show();await frames(2)
	check(not strip._pending_update and strip._pending_ids==ids,"hidden repeated updates coalesce to latest deck")
	strip.queue_free()
	var held:Texture2D=theme.texture(1)
	check(held==theme.texture(1),"profile orb cache returns stable texture identity")
	ProfileMgr.create_profile("Other completion","res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	check(held!=theme.texture(1),"profile switch invalidates orb identity")
	await frames(180)
	check(service._thread==null and service._pending.is_empty(),"profile-change queued artwork drains")
