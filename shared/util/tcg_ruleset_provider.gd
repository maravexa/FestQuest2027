class_name TCGRulesetProvider
extends RefCounted
## Small host-facing boundary. Rules, saves and match state stay in each concrete provider.

func api_version() -> int: return 1
func ruleset_id() -> StringName: return &"core_tcg"
func is_active(_game_context: int = DevCheats.Game.ICONS_MINIONS) -> bool: return true
func display_identity() -> Dictionary: return {"name": "Icons & Minions", "title_words": ["ICONS", "&", "MINIONS"]}
func capabilities() -> Dictionary:
	return {"campaign": true, "quickplay": true, "multiplayer": BuildProfile.has_lan_multiplayer(),
		"collection": true, "deck_editor": true, "shop": true, "onboarding": false, "native_backend": true}
func settings_identity() -> StringName: return &"icons_tcg"
func theme_identity() -> StringName: return &"tcg_menu"
func preset_identity() -> StringName: return &"core_default"
func console_game(game_context: int) -> int: return game_context
func currency_id() -> String: return ""
func ensure_entry(_parent: Node, _resume: Callable = Callable(), _canceled: Callable = Callable()) -> bool: return true
func offer_onboarding(_parent: Node, _intentional_entry: bool = false) -> void: pass
func ensure_profile_cosmetics() -> void: pass
func create_route(_mode: String, _config: Dictionary = {}) -> Control: return null
func configure_selector(_selector: Control) -> Array: return [Constants.Season.S25, Constants.Season.S26]
func owns_match_config(_config: Dictionary) -> bool: return false
func create_editor(_view: int, _preselect_card_id: StringName = &"") -> Control: return null
