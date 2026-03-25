# core/mod_registry.gd
class_name ModRegistry
extends Node

## Manages IModHook registrations. Mods register hooks at load time.
## Core systems fire named hooks; each registered mod transforms the payload.
## Never gives mods a scene reference — payload dicts only.
## Input:  IModHook resources registered via register_mod()
## Output: Transformed payload dict returned by fire()
## Deps:   plugin_api/i_mod_hook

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
	var names: Array[StringName] = hook.get_hook_names()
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
	if not _hooks.has(hook_name):
		return result
	for hook: IModHook in _hooks[hook_name]:
		result = hook.on_hook(hook_name, result)
	return result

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
