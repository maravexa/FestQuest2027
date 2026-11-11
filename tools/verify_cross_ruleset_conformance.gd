extends Node
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const SettingsEditor = preload("res://mods/iconic_elements/scripts/card_settings_editor.gd")
var checks := 0
var failures := 0
var captures := ""
func check(value: bool, label: String) -> void:
	checks += 1
	print(("PASS " if value else "FAIL ") + label)
	if not value: failures += 1
func frames(count: int = 8) -> void:
	for index in count: await get_tree().process_frame
func shot(label: String) -> void:
	if captures.is_empty() or DisplayServer.get_name()=="headless": return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(captures.path_join(label+".png"))
func _ready() -> void:
	var root := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root+"/"):
		AudioMgr.request_quit(2); return
	captures=OS.get_environment("TCG_CONFORMANCE_CAPTURE_DIR")
	run.call_deferred()
func run() -> void:
	TCGRulesetHost.launch_identity=&"core_tcg"
	ProfileMgr.create_profile("Cross ruleset editor", "res://icons_tcg/data/test/test_player_deck.tres")
	var editor=load("res://icons_tcg/scenes/card_editor.tscn").instantiate(); add_child(editor); await frames(30)
	var card:=CardDefinition.new();card.card_name="Conformance sentinel";card.attack_ability=CardAbility.new()
	card.attack_ability.set_meta("editor_source_json",{"future_ability":"retained"});card.attack_ability.overheals=true;card.attack_ability.sound_effect_id=&"missing_future_sound"
	editor._load_core_card_for_editing(card);await frames()
	check(editor._atk_data.overheals.button_pressed,"production TCG form loads authored mechanics")
	editor._apply_all_fields()
	check(CustomCardCodec.ability_to_json(editor._preview_definition.attack_ability).future_ability=="retained" and editor._preview_definition.attack_ability.sound_effect_id==&"missing_future_sound","editing retains unknown data and missing asset references")
	for extent in [Vector2i(1280,720),Vector2i(1920,1080),Vector2i(1024,600),Vector2i(1024,768)]:
		get_window().size=extent;get_window().content_scale_size=Vector2i(1920,1080);await frames(15)
		for mode in [0,1,3]:
			editor._workspace.section_selected.emit(mode);await frames(12)
			var bounds:=get_viewport().get_visible_rect()
			check(editor._workspace.form.size.x>150 and editor._workspace.form.get_global_rect().end.x<=bounds.end.x+1,"TCG usable form within production canvas "+str(extent)+" section "+str(mode))
			if mode==1:
				for repeat in 3: editor._asset_grid._build();await frames(2)
				var current := true
				for cell: Dictionary in editor._asset_grid._cells:
					current = current and is_instance_valid(cell.button) and editor._asset_grid._grid.is_ancestor_of(cell.button)
				check(current,"recycled asset cells belong to current grid")
			var physical_scale:=float(get_window().size.y)/bounds.size.y
			for control: Node in editor._workspace._toolbar.get_children():
				if control is Button:check(control.get_theme_font_size("font_size")*physical_scale>=11.9,"shared toolbar obeys physical text floor")
			if mode==3:check(editor._atk_data.element.size.y>=48,"TCG touch/controller field dimensions")
			await shot("tcg-%dx%d-section%d"%[extent.x,extent.y,mode])
	editor._remember_editor_snapshot();editor._name_input.text="Unsaved draft";editor._apply_all_fields();editor._request_editor_close();await frames()
	var dialog: StyledConfirmDialog
	for child: Node in editor.get_children():
		if child is StyledConfirmDialog:dialog=child
	check(dialog!=null,"dirty production editor asks before discarding")
	if dialog!=null:dialog.canceled.emit();await frames()
	check(editor._preview_definition.card_name=="Unsaved draft","cancel retains actual editor draft")
	editor.queue_free();await frames()
	var catalog:=Catalog.new();catalog.load_customizations();catalog.rebuild(CardDatabase.get_all_cards())
	var id: String="etg_v_1908"
	var elements:=SettingsEditor.new();elements.configure(catalog,id);add_child(elements);await frames(25)
	check(elements._shell.get_script()==preload("res://shared/ui/editor_workspace.gd"),"Elements uses same workspace with separate rules adapter")
	for extent in [Vector2i(1280,720),Vector2i(1920,1080),Vector2i(1024,600),Vector2i(1024,768)]:
		get_window().size=extent;await frames(15)
		for section in [0,1,2]:
			elements._show_section(section);await frames()
			var bounds:=get_viewport().get_visible_rect()
			check(elements._shell.form.size.x>150 and elements._shell.form.get_global_rect().end.x<=bounds.end.x+1,"Elements form within production canvas "+str(extent)+" section "+str(section))
			await shot("elements-%dx%d-section%d"%[extent.x,extent.y,section])
	elements.queue_free();await frames()
	for scope: StringName in [&"icons_mini", &"icons_and_minions", &"iconic_elements"]:
		TCGRulesetHost.launch_identity=&"iconic_elements" if scope==&"iconic_elements" else &"core_tcg"
		if scope==&"iconic_elements":
			var service=preload("res://mods/iconic_elements/scripts/collection_service.gd").new()
			service.configure(TCGModContext.elements_catalog())
			check(service.choose_starter(6)==OK,"fixture completes required native onboarding before inspecting Mods")
			check(ModLoader.create_modpack("Conformance Native Tuning",scope)=="conformance_native_tuning","fixture creates a real native child for scoped Mods review")
		var host: Control=load("res://icons_mini/scenes/mini_main.tscn" if scope==&"icons_mini" else "res://icons_tcg/scenes/tcg_main.tscn").instantiate()
		add_child(host);await frames(20);host._show_mods();await frames(10)
		var mods: UnifiedMods=host._mods_instance
		check(mods!=null and mods.game_id==scope,"actual menu opens the owning Mods scope "+str(scope))
		if scope==&"iconic_elements":
			var listed: Array=mods._mod_indicators.map(func(pair: Array):return str(pair[0]))
			listed.sort()
			check(listed==["conformance_native_tuning","iconic_elements_s25"],"actual native Mods shows its authored S25 and local tuning children, excluding itself and siblings")
		for extent in [Vector2i(1280,720),Vector2i(1024,600),Vector2i(1024,768)]:
			get_window().size=extent;await frames(12)
			check(mods.size.x>=get_viewport().get_visible_rect().size.x-1 and get_viewport().get_visible_rect().encloses(mods._create_btn.get_global_rect()) and mods._create_btn.size.y>=48 and mods._create_btn.focus_mode==Control.FOCUS_ALL,"scoped Mods actions fit and retain controller focus "+str(scope)+str(extent))
			await shot("mods-%s-%dx%d"%[scope,extent.x,extent.y])
		host.queue_free();await frames()

	print("CROSS RULESET CONFORMANCE: %d checks; %d failures"%[checks,failures])
	AudioMgr.request_quit(0 if failures==0 else 1)
