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
## Factories return a fresh parentless screen with a zero-argument closed signal.
## The host owns mounting/freeing and delivers close requests on the next idle frame.
func create_route(_mode: String, _config: Dictionary = {}) -> Control: return null
func configure_selector(_selector: Control) -> Array: return [Constants.Season.S25, Constants.Season.S26]
func owns_match_config(_config: Dictionary) -> bool: return false
func create_editor(_view: int, _preselect_card_id: StringName = &"") -> Control: return null

## Validate before changing host visibility or transferring ownership of a factory result.
static func screen_contract_error(screen: Control) -> String:
	if not is_instance_valid(screen): return "returned an unavailable screen"
	if screen.get_parent() != null or screen.is_inside_tree(): return "returned an externally parented screen; return a fresh parentless Control"
	if screen.is_queued_for_deletion(): return "returned a screen queued for deletion"
	if not screen.has_signal("closed"): return "screen is missing the zero-argument closed signal"
	for entry: Dictionary in screen.get_signal_list():
		if entry.name == &"closed" and not entry.args.is_empty():
			return "screen closed signal must have zero arguments"
	return ""

## A rejected externally owned node must never be freed or reparented by this host.
static func release_rejected_screen(screen: Control) -> void:
	if is_instance_valid(screen) and screen.get_parent() == null and not screen.is_inside_tree() and not screen.is_queued_for_deletion():
		screen.free()
