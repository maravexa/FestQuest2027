class_name TCGRulesetHost
extends RefCounted
## Explicit reviewed providers. Ordinary pack data cannot auto-register executable UI.
const CORE_PROVIDER := preload("res://shared/util/tcg_core_ruleset_provider.gd")
const OPTIONAL_PROVIDER_PATH := "res://mods/iconic_elements/scripts/ruleset_provider.gd"
const API_VERSION := 1
# Launch-scoped selection, never a persisted mod preference. Cleared by the launcher.
static var launch_identity: StringName = &""
static var _core: TCGRulesetProvider
static var _registrations: Dictionary = {}
static var _bootstrapped := false
static var _next_order := 0

static func core_provider() -> TCGRulesetProvider:
	if _core == null: _core = CORE_PROVIDER.new()
	return _core

static func _bootstrap() -> void:
	if _bootstrapped: return
	_bootstrapped = true
	if BuildProfile.has_mods_menu() and ResourceLoader.exists(OPTIONAL_PROVIDER_PATH):
		register_trusted_path(&"iconic_elements", OPTIONAL_PROVIDER_PATH,
			[DevCheats.Game.ICONS_MINIONS, DevCheats.Game.ICONIC_ELEMENTS])

static func register_trusted_provider(provider: TCGRulesetProvider, contexts: Array, priority := 0) -> bool:
	if not _valid(provider) or not _contexts_valid(contexts): return false
	_bootstrap()
	var id := provider.ruleset_id()
	if id == core_provider().ruleset_id() or _registrations.has(id): return false
	_next_order += 1
	_registrations[id] = {"provider": provider, "path": "", "contexts": contexts.duplicate(), "priority": priority, "order": _next_order}
	return true

## Calling this is product approval of executable code; ModLoader deliberately never calls it.
static func register_trusted_path(id: StringName, path: String, contexts: Array, priority := 0) -> bool:
	if id == &"" or id == &"core_tcg" or _registrations.has(id) or not _contexts_valid(contexts) \
			or not path.begins_with("res://") or not ResourceLoader.exists(path): return false
	_next_order += 1
	_registrations[id] = {"provider": null, "path": path, "contexts": contexts.duplicate(), "priority": priority, "order": _next_order}
	return true

static func unregister_trusted_provider(id: StringName) -> void:
	_registrations.erase(id)

static func registered_identities() -> Array[StringName]:
	_bootstrap()
	var ids: Array[StringName] = [&"core_tcg"]
	for id: StringName in _registrations: ids.append(id)
	return ids

static func _contexts_valid(contexts: Array) -> bool:
	if contexts.is_empty() or contexts.size() > 32: return false
	for context: Variant in contexts:
		if not context is int: return false
	return true

static func _valid(provider: TCGRulesetProvider) -> bool:
	if provider == null or provider.api_version() != API_VERSION or provider.ruleset_id() == &"": return false
	for value: Variant in provider.capabilities().values():
		if not value is bool: return false
	return true

static func _resolve(id: StringName) -> TCGRulesetProvider:
	var registration: Dictionary = _registrations.get(id, {})
	if registration.is_empty(): return null
	if registration.provider == null and not str(registration.path).is_empty():
		var script := load(str(registration.path)) as GDScript
		var candidate: Variant = script.new() if script != null else null
		if candidate is TCGRulesetProvider and _valid(candidate) and candidate.ruleset_id() == id:
			registration.provider = candidate
		else:
			# An invalid reviewed provider is unavailable, never a different rules identity.
			registration.path = ""
	return registration.provider

static func active_provider(game_context: int = DevCheats.Game.ICONS_MINIONS) -> TCGRulesetProvider:
	_bootstrap()
	if launch_identity != &"" and game_context == DevCheats.Game.ICONS_MINIONS:
		return provider_for_identity({"id": launch_identity})
	var candidates: Array = _registrations.keys()
	# Registration order breaks equal priorities, preserving the bundled provider's precedence.
	candidates.sort_custom(func(a: StringName, b: StringName) -> bool:
		if int(_registrations[a].priority) == int(_registrations[b].priority):
			return int(_registrations[a].order) < int(_registrations[b].order)
		return int(_registrations[a].priority) > int(_registrations[b].priority))
	for id: StringName in candidates:
		if game_context not in _registrations[id].contexts: continue
		var provider := _resolve(id)
		if provider != null and provider.is_active(game_context): return provider
	return core_provider()

static func provider_for_identity(identity: Dictionary) -> TCGRulesetProvider:
	_bootstrap()
	var id := StringName(str(identity.get("id", "")))
	if id == &"core_tcg": return core_provider()
	var provider := _resolve(id)
	return provider if provider != null else core_provider()

## Compatibility helper retained for existing detached Elements integrations.
static func _optional_provider() -> TCGRulesetProvider:
	_bootstrap()
	return _resolve(&"iconic_elements")
