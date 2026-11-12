extends RefCounted
## Compose installed data through the existing customization API. Recovery continues
## to freeze effective changes; replay never consults the currently installed pack set.
const Overlay = preload("res://mods/iconic_elements/scripts/customization_overlay.gd")
const Customization = preload("res://mods/iconic_elements/scripts/card_customization.gd")

static func rebuild(catalog: RefCounted, sources: Array) -> Dictionary:
	catalog.rebuild(sources)
	var result:=apply(catalog)
	if ModLoader.is_mod_enabled("iconic_elements_s25"): catalog.enable_season_inventory()
	return result

static func apply(catalog: RefCounted) -> Dictionary:
	var loader: Node = Engine.get_main_loop().root.get_node_or_null("ModLoader")
	var diagnostics := {}
	var owners := {}
	var combined := {}
	if loader == null: return {"diagnostics": diagnostics, "owners": owners}
	var packs: Array[Dictionary] = loader.get_mods_for_game(&"iconic_elements")
	packs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a.mod_id) < str(b.mod_id))
	for pack: Dictionary in packs:
		if not bool(pack.get("enabled", false)): continue
		var path: String = str(pack.path).path_join("elements_overlay.json")
		if not FileAccess.file_exists(path): continue
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null or file.get_length() > Overlay.MAX_BYTES:
			diagnostics[pack.mod_id] = "Overlay is unreadable or exceeds its size bound."
			continue
		var checked := Overlay.parse(file.get_as_text(), catalog.original_definitions(), catalog.REVISION)
		file.close()
		if int(checked.error) != OK:
			diagnostics[pack.mod_id] = checked.message
			continue
		var conflict := false
		for id: String in checked.cards:
			for field: String in checked.cards[id]:
				if owners.get(id, {}).has(field): conflict = true
		if conflict:
			diagnostics[pack.mod_id] = "A previous pack owns a requested card field; this overlay was not applied."
			continue
		for id: String in checked.cards:
			if not combined.has(id): combined[id] = {}; owners[id] = {}
			for field: String in checked.cards[id]:
				combined[id][field] = checked.cards[id][field]
				owners[id][field] = str(pack.mod_id)
	for id: String in combined:
		var changes: Dictionary = combined[id].duplicate(true)
		changes.merge(catalog.customizations.get(id, {}), true)
		Customization.apply(catalog.cards[id], changes)
		catalog.cards[id]["mod_override"] = changes
	if not combined.is_empty():
		catalog._descriptions.clear()
		catalog._abilities.clear()
		catalog.enrich_descriptions()
	for id: String in diagnostics:loader.report_content_issue(id,str(diagnostics[id]))
	return {"diagnostics": diagnostics, "owners": owners}

## Save only validated portable data into an existing writable child pack. Never
## choose a destination from text or overwrite corrupt/future installed data.
static func save_pack(catalog: RefCounted, mod_id: String, text: String, expected_scope: String) -> Dictionary:
	if expected_scope.is_empty() or expected_scope!=ProfileMgr.get_profile_dir():return {"error":ERR_UNAUTHORIZED,"message":"The profile changed. Reopen Mod Overlay."}
	var checked:=Overlay.parse(text,catalog.original_definitions(),catalog.REVISION)
	if checked.error!=OK:return checked
	var destination:=""
	for pack: Dictionary in ModLoader.get_writable_modpacks(&"iconic_elements"):
		if pack.mod_id==mod_id:destination=str(pack.path).path_join("elements_overlay.json")
	if destination.is_empty() or not destination.begins_with("user://mods/") or ".." in destination.split("/"):return {"error":ERR_UNAUTHORIZED,"message":"Choose a writable Iconic Elements tuning pack."}
	if FileAccess.file_exists(destination):
		var file:=FileAccess.open(destination,FileAccess.READ)
		if file==null or file.get_length()>Overlay.MAX_BYTES:return {"error":ERR_FILE_CORRUPT,"message":"Existing overlay cannot be read; file preserved."}
		var previous:=Overlay.parse(file.get_as_text(),catalog.original_definitions(),catalog.REVISION);file.close()
		if previous.error!=OK:return {"error":ERR_FILE_CORRUPT,"message":"Existing overlay is unsupported or corrupt; file preserved."}
	var error:=preload("res://shared/util/profile_json.gd").write(destination,JSON.parse_string(text))
	if error!=OK:return {"error":error,"message":"Could not save the tuning pack. Previous file retained."}
	ModLoader.reload_mod(mod_id)
	return {"error":OK,"message":"Validated overlay saved to the tuning pack."}
