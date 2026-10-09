class_name TCGRulesetHost
extends RefCounted
## Resolves supported engines without making shared consumers know optional mod paths.

const CORE_PROVIDER := preload("res://shared/util/tcg_core_ruleset_provider.gd")
const OPTIONAL_PROVIDER_PATH := "res://mods/iconic_elements/scripts/ruleset_provider.gd"
static var _core: TCGRulesetProvider
static var _optional: TCGRulesetProvider

static func core_provider() -> TCGRulesetProvider:
	if _core == null: _core = CORE_PROVIDER.new()
	return _core

static func active_provider(game_context: int = DevCheats.Game.ICONS_MINIONS) -> TCGRulesetProvider:
	if game_context not in [DevCheats.Game.ICONS_MINIONS, DevCheats.Game.ICONIC_ELEMENTS]: return core_provider()
	var provider := _optional_provider()
	return provider if provider != null and provider.is_active(game_context) else core_provider()

static func provider_for_identity(identity: Dictionary) -> TCGRulesetProvider:
	var provider := _optional_provider()
	if provider != null and provider.ruleset_id() == StringName(str(identity.get("id", ""))): return provider
	return core_provider()

static func _optional_provider() -> TCGRulesetProvider:
	if _optional != null: return _optional
	if not BuildProfile.has_mods_menu() or not ResourceLoader.exists(OPTIONAL_PROVIDER_PATH): return null
	var script := load(OPTIONAL_PROVIDER_PATH) as GDScript
	if script != null: _optional = script.new()
	return _optional
