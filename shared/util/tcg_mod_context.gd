class_name TCGModContext
extends RefCounted
## Compatibility facade for established callers; provider implementations own host behavior.

const ELEMENTS_ID := "iconic_elements"
const ELEMENTS_ROOT := "res://mods/iconic_elements/"

static func active_provider(game_context: int = DevCheats.Game.ICONS_MINIONS) -> TCGRulesetProvider:
	return TCGRulesetHost.active_provider(game_context)

static func elements_enabled(game_context: int = DevCheats.Game.ICONS_MINIONS) -> bool:
	return active_provider(game_context).ruleset_id() == StringName(ELEMENTS_ID)

static func effective_game(game_context: int) -> int:
	return active_provider(game_context).console_game(game_context)

static func elements_catalog() -> RefCounted:
	var provider := active_provider()
	return provider.catalog() if provider.has_method("catalog") else null

static func ensure_elements_profile_cosmetics() -> void:
	active_provider().ensure_profile_cosmetics()

static func ensure_elements_starter(parent: Node, resume: Callable = Callable(), canceled: Callable = Callable()) -> bool:
	if not elements_enabled():
		if canceled.is_valid(): canceled.call_deferred()
		return false
	return active_provider().ensure_entry(parent, resume, canceled)

static func offer_elements_starter(parent: Node, intentional_entry: bool = false) -> void:
	if elements_enabled(): active_provider().offer_onboarding(parent, intentional_entry)

static func currency_id(game_context: int = DevCheats.Game.ICONS_MINIONS) -> String:
	return active_provider(game_context).currency_id()
