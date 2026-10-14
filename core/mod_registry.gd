# core/mod_registry.gd
extends Node

## Manages IModHook registrations. Mods register hooks at load time.
## Core systems fire named hooks; each registered mod transforms the payload.
## Never gives mods a scene reference — payload dicts only.
## Input:  IModHook resources registered via register_mod()
## Output: Transformed payload dict returned by fire()
## Deps:   plugin_api/i_mod_hook

signal hook_rejected(mod_id: StringName, hook_name: StringName, reason: String)
const API_VERSION := 1
const SUPPORTED_HOOKS: Array[StringName] = [&"card_loaded", &"mini_game_result"]

signal mod_registered(mod_id: StringName)
signal mod_unregistered(mod_id: StringName)

## hook_name → Array[IModHook] (in registration order).
var _hooks: Dictionary = {}
## mod_id → Array[StringName] of hook_names it registered.
var _mods: Dictionary = {}

# ---------------------------------------------------------------------------
# Registration
# ---------------------------------------------------------------------------

func register_mod(hook: IModHook) -> void:
	var mod_id: StringName = hook.get_mod_id()
	if mod_id == &"":
		push_warning("ModRegistry.register_mod: hook returned empty mod_id")
		return
	if _mods.has(mod_id):
		push_warning("ModRegistry.register_mod: mod '%s' already registered" % mod_id)
		return
	var names: Array[StringName] = []
	for name: StringName in hook.get_hook_names():
		if name in SUPPORTED_HOOKS and name not in names:
			names.append(name)
		elif name not in SUPPORTED_HOOKS:
			hook_rejected.emit(mod_id, name, "Unsupported extension point")
	for hook_name: StringName in names:
		if not _hooks.has(hook_name):
			_hooks[hook_name] = []
		_hooks[hook_name].append(hook)
	_mods[mod_id] = names
	mod_registered.emit(mod_id)


func unregister_mod(mod_id: StringName) -> void:
	if not _mods.has(mod_id):
		return
	for hook_name: StringName in _mods[mod_id]:
		if _hooks.has(hook_name):
			_hooks[hook_name] = (_hooks[hook_name] as Array).filter(
				func(h: IModHook) -> bool: return h.get_mod_id() != mod_id
			)
	_mods.erase(mod_id)
	mod_unregistered.emit(mod_id)

# ---------------------------------------------------------------------------
# Hook dispatch
# ---------------------------------------------------------------------------

## Fire a named hook, threading payload through all registered mods in order.
## Returns the (possibly transformed) payload. Never returns null.
func fire(hook_name: StringName, payload: Dictionary) -> Dictionary:
	var result: Dictionary = payload.duplicate(true)
	if hook_name != &"card_loaded" or not _card_payload_valid(result):
		return result
	for hook: IModHook in _hooks.get(hook_name, []):
		# Data transforms are restricted to the mod's own authored card definitions.
		if hook.get_mod_id() != StringName(str(result.mod_id)):
			continue
		var candidate: Dictionary = hook.on_hook(hook_name, result.duplicate(true))
		if _card_payload_valid(candidate) and candidate.api_version == result.api_version 				and candidate.mod_id == result.mod_id and candidate.card_id == result.card_id:
			result = candidate.duplicate(true)
		else:
			hook_rejected.emit(hook.get_mod_id(), hook_name, "Invalid result; previous accepted payload retained")
	return result

## Observers receive detached committed outcomes. Return values cannot mutate authority.
func observe(hook_name: StringName, payload: Dictionary) -> bool:
	if hook_name != &"mini_game_result" or (not payload.get("api_version", null) is int or payload.api_version != API_VERSION) 			or not _plain(payload) or not payload.get("qualified", null) is bool:
		return false
	for field: String in ["game_id", "profile_id", "run_id", "outcome"]:
		if not payload.get(field, null) is String or str(payload[field]).is_empty(): return false
	if not payload.get("metrics", null) is Dictionary: return false
	for hook: IModHook in _hooks.get(hook_name, []):
		hook.on_hook(hook_name, payload.duplicate(true))
	return true

func _card_payload_valid(payload: Dictionary) -> bool:
	if payload.size() != 4 or (not payload.get("api_version", null) is int or payload.api_version != API_VERSION) 			or not payload.get("mod_id", null) is String or str(payload.mod_id).is_empty() 			or not payload.get("card_id", null) is String or str(payload.card_id).is_empty(): return false
	var stats: Variant = payload.get("stats")
	if not stats is Dictionary or stats.size() != 4: return false
	for key: String in ["hp", "attack", "defense", "speed"]:
		var value: Variant = stats.get(key)
		if not value is int or int(value) < (1 if key == "hp" else 0) or int(value) > 9999: return false
	return true

func _plain(value: Variant, depth := 0) -> bool:
	if depth > 8: return false
	if value == null or value is bool or value is int: return true
	if value is float: return is_finite(value)
	if value is String: return value.length() <= 512
	if value is Array:
		if value.size() > 512: return false
		for item: Variant in value:
			if not _plain(item, depth + 1): return false
		return true
	if value is Dictionary:
		if value.size() > 64: return false
		for key: Variant in value:
			if not key is String or not _plain(key, depth + 1) or not _plain(value[key], depth + 1): return false
		return true
	return false

# ---------------------------------------------------------------------------
# Query
# ---------------------------------------------------------------------------

func get_registered_mod_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for key: StringName in _mods.keys():
		ids.append(key)
	return ids


func is_registered(mod_id: StringName) -> bool:
	return _mods.has(mod_id)


func has_listeners(hook_name: StringName) -> bool:
	return _hooks.has(hook_name) and not (_hooks[hook_name] as Array).is_empty()
