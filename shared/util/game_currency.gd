extends RefCounted
static func for_context(context: int) -> Dictionary:
	if context == 5:
		CurrencyMgr.register_currency("iconic_elements:electrum", {"name": "Electrum", "symbol_overlay": "e"})
		return {"game_id": "iconic_elements", "currency_id": "iconic_elements:electrum", "currency_label": "Electrum", "currency_icon": "", "symbol_overlay": "e"}
	for info: Dictionary in PluginLoader.get_ui_descriptors(false):
		if int(info.dev_game_context) == context:
			if str(info.currency_id) not in ["doubloons", "credits"]:
				CurrencyMgr.register_currency(info.currency_id, {"name": info.currency_label, "icon_path": info.currency_icon})
			return info
	return {"game_id": "icons_and_minions", "currency_id": "doubloons", "currency_label": "Doubloons", "currency_icon": ""}
static func games_for(id: String) -> Array:
	var games: Array = []
	for info: Dictionary in PluginLoader.get_ui_descriptors(false):
		if info.currency_id == id: games.append(str(info.game_id))
	if id == "iconic_elements:electrum": games.append("iconic_elements")
	if id == "credits": games.append("ff27")
	return games
