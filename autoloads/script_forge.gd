## ScriptForge — owns the player's code-snippet counts and compiled Scripts, and implements
## the compile / decompile rules. Compiled scripts replaced the old pre-made HackDefinition
## hacks: a script is the item the Script Slot equips.
##
## Compile rules (see also CodeSnippet / Constants.RAM_BUDGET_BY_RARITY):
##   • ≥1 firmware, one per device type (LivingType). The set of firmware types is what the
##     script can run on; each firmware's rarity gates the target rarity it can hack.
##   • ≥1 function. The first is the free BASE function; every later function is joined by an
##     AND or OR operator and may carry a NOT (negate) flag.
##   • Each AND/OR-joined function consumes one slot from the matching operator pool
##     (pool size = Σ operator_slots() of placed operators of that kind). Each NOT-tagged
##     function consumes one NOT slot.
##   • An operator may only cover functions whose rarity ≤ the operator's rarity.
##   • RAM total = base + Σ billing groups (an AND/BASE starts a new group billed its full
##     RAM; an OR extends the current group billed at the group's MAX). NOT does not bill.
##     The total may not exceed the device budget (max firmware rarity → RAM_BUDGET_BY_RARITY).
##
## Snippets are consumed on compile but recorded on the CompiledScript, so decompile returns
## every snippet for reuse.
extends Node

@warning_ignore("unused_signal")
signal snippets_changed
@warning_ignore("unused_signal")
signal script_compiled(script: CompiledScript)
@warning_ignore("unused_signal")
signal script_decompiled(script_id: StringName)

## StringName snippet_id → int count (only positive counts are kept).
var _snippet_counts: Dictionary = {}
var _scripts: Array[CompiledScript] = []
var _next_serial: int = 1


# ── Ownership ────────────────────────────────────────────────────────────────

## Grants snippets into the player's pool (the datashard-loot entry point).
func add_snippet(snippet_id: StringName, qty: int = 1) -> void:
	_grant(snippet_id, qty)
	snippets_changed.emit()


func _grant(snippet_id: StringName, qty: int) -> void:
	if qty <= 0:
		return
	_snippet_counts[snippet_id] = _snippet_counts.get(snippet_id, 0) + qty


func _take_snippet(snippet_id: StringName, qty: int) -> bool:
	if get_snippet_count(snippet_id) < qty:
		return false
	_snippet_counts[snippet_id] -= qty
	if _snippet_counts[snippet_id] <= 0:
		_snippet_counts.erase(snippet_id)
	return true


func get_snippet_count(snippet_id: StringName) -> int:
	return _snippet_counts.get(snippet_id, 0)


## All owned snippet ids (every stored id has a positive count).
func get_owned_snippet_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for k: StringName in _snippet_counts.keys():
		ids.append(k)
	return ids


func get_scripts() -> Array[CompiledScript]:
	return _scripts.duplicate()


# ── RAM & budget ─────────────────────────────────────────────────────────────

## Total RAM for an ordered slot list. AND/BASE start a new billing group billed at full
## RAM; OR extends the current group, which is billed at its maximum RAM.
func compute_ram(slots: Array) -> int:
	var total: int = 0
	var group_max: int = 0
	for slot: Dictionary in slots:
		var fn: CodeSnippet = SnippetDatabase.get_snippet(StringName(slot.get("function_id", &"")))
		var cost: int = fn.ram_cost if fn != null else 0
		if String(slot.get("join", "AND")) == "OR":
			group_max = maxi(group_max, cost)
		else:  # BASE or AND closes the previous group and starts a new one
			total += group_max
			group_max = cost
	total += group_max
	return total


## The device RAM budget — the budget of the highest-rarity firmware in the set.
func get_budget(firmware_ids: Array) -> int:
	var best: int = 0
	for fid: StringName in firmware_ids:
		var fw: CodeSnippet = SnippetDatabase.get_snippet(fid)
		if fw != null:
			best = maxi(best, int(Constants.RAM_BUDGET_BY_RARITY.get(fw.rarity, 0)))
	return best


# ── Validation (pure — no mutation) ──────────────────────────────────────────

## Validates a build. Returns {ok: bool, error: String, ram: int, budget: int}. The UI
## calls this for live feedback; compile() calls it before consuming anything.
func validate(firmware_ids: Array, slots: Array, operator_ids: Array) -> Dictionary:
	var result: Dictionary = {"ok": false, "error": "", "ram": 0, "budget": 0}

	# Firmware: at least one, unique device type, all known.
	if firmware_ids.is_empty():
		result.error = "Add at least one firmware."
		return result
	var seen_types: Dictionary = {}
	for fid: StringName in firmware_ids:
		var fw: CodeSnippet = SnippetDatabase.get_snippet(fid)
		if fw == null or fw.snippet_class != CodeSnippet.SnippetClass.FIRMWARE:
			result.error = "Unknown firmware snippet."
			return result
		if seen_types.has(fw.firmware_type):
			result.error = "Only one firmware per device type."
			return result
		seen_types[fw.firmware_type] = true

	# Functions: at least one; the first slot is BASE, the rest AND/OR.
	if slots.is_empty():
		result.error = "Add at least one function."
		return result
	for i: int in slots.size():
		var join: String = String(slots[i].get("join", "AND"))
		if i == 0:
			if join != "BASE":
				result.error = "First function must be the base function."
				return result
		elif join == "BASE":
			result.error = "Only the first function is the base."
			return result
		elif join != "AND" and join != "OR":
			result.error = "Invalid join '%s'." % join
			return result

	# Ownership (multiset of every snippet the build consumes).
	var need: Dictionary = _build_need(firmware_ids, slots, operator_ids)
	for id: StringName in need:
		if get_snippet_count(id) < int(need[id]):
			var s: CodeSnippet = SnippetDatabase.get_snippet(id)
			result.error = "Not enough '%s' snippets." % (s.snippet_name if s != null else String(id))
			return result

	# Operator pools from the placed operators.
	var and_slots: int = 0
	var or_slots: int = 0
	var not_slots: int = 0
	var and_cap: int = -1
	var or_cap: int = -1
	var not_cap: int = -1
	for op: StringName in operator_ids:
		var o: CodeSnippet = SnippetDatabase.get_snippet(op)
		if o == null or o.snippet_class != CodeSnippet.SnippetClass.OPERATOR:
			result.error = "Unknown operator snippet."
			return result
		match o.operator_kind:
			CodeSnippet.OperatorKind.AND:
				and_slots += o.operator_slots()
				and_cap = maxi(and_cap, int(o.rarity))
			CodeSnippet.OperatorKind.OR:
				or_slots += o.operator_slots()
				or_cap = maxi(or_cap, int(o.rarity))
			CodeSnippet.OperatorKind.NOT:
				not_slots += o.operator_slots()
				not_cap = maxi(not_cap, int(o.rarity))

	# Demand from the slots, with the per-operator rarity cap.
	var and_used: int = 0
	var or_used: int = 0
	var not_used: int = 0
	for slot: Dictionary in slots:
		var fn: CodeSnippet = SnippetDatabase.get_snippet(StringName(slot.get("function_id", &"")))
		if fn == null or fn.snippet_class != CodeSnippet.SnippetClass.FUNCTION:
			result.error = "Unknown function in a slot."
			return result
		var join: String = String(slot.get("join", "AND"))
		if join == "AND":
			and_used += 1
			if int(fn.rarity) > and_cap:
				result.error = "AND operator rarity too low for %s." % fn.snippet_name
				return result
		elif join == "OR":
			or_used += 1
			if int(fn.rarity) > or_cap:
				result.error = "OR operator rarity too low for %s." % fn.snippet_name
				return result
		if bool(slot.get("negate", false)):
			not_used += 1
			if int(fn.rarity) > not_cap:
				result.error = "NOT operator rarity too low for %s." % fn.snippet_name
				return result

	if and_used > and_slots:
		result.error = "Need more AND capacity (%d used / %d available)." % [and_used, and_slots]
		return result
	if or_used > or_slots:
		result.error = "Need more OR capacity (%d used / %d available)." % [or_used, or_slots]
		return result
	if not_used > not_slots:
		result.error = "Need more NOT capacity (%d used / %d available)." % [not_used, not_slots]
		return result

	# RAM vs device budget.
	var ram: int = compute_ram(slots)
	var budget: int = get_budget(firmware_ids)
	result.ram = ram
	result.budget = budget
	if ram > budget:
		result.error = "RAM %d exceeds device budget %d." % [ram, budget]
		return result

	result.ok = true
	return result


func _build_need(firmware_ids: Array, slots: Array, operator_ids: Array) -> Dictionary:
	var need: Dictionary = {}
	for fid: StringName in firmware_ids:
		need[fid] = int(need.get(fid, 0)) + 1
	for op: StringName in operator_ids:
		need[op] = int(need.get(op, 0)) + 1
	for slot: Dictionary in slots:
		var fnid: StringName = StringName(slot.get("function_id", &""))
		need[fnid] = int(need.get(fnid, 0)) + 1
	return need


# ── Compile / decompile ──────────────────────────────────────────────────────

## Compiles a build into a CompiledScript, consuming its snippets. Returns
## {ok: bool, error: String, script: CompiledScript}. Nothing is consumed on failure.
func compile(firmware_ids: Array, slots: Array, operator_ids: Array, script_name: String = "") -> Dictionary:
	var v: Dictionary = validate(firmware_ids, slots, operator_ids)
	if not v.ok:
		return {"ok": false, "error": v.error, "script": null}

	var consume: Dictionary = _build_need(firmware_ids, slots, operator_ids)
	for id: StringName in consume:
		_take_snippet(id, int(consume[id]))

	var script: CompiledScript = CompiledScript.new()
	script.script_id = StringName("script_%d" % _next_serial)
	_next_serial += 1
	var trimmed: String = script_name.strip_edges()
	script.script_name = trimmed if trimmed != "" else _auto_name(slots)

	var fw_typed: Array[StringName] = []
	for fid: StringName in firmware_ids:
		fw_typed.append(StringName(fid))
	script.firmware = fw_typed

	var op_typed: Array[StringName] = []
	for op: StringName in operator_ids:
		op_typed.append(StringName(op))
	script.operators = op_typed

	var clean_slots: Array = []
	for slot: Dictionary in slots:
		clean_slots.append({
			"function_id": String(slot.get("function_id", "")),
			"join": String(slot.get("join", "AND")),
			"negate": bool(slot.get("negate", false)),
		})
	script.slots = clean_slots
	script.total_ram = int(v.ram)
	script.display_rarity = _display_rarity(firmware_ids, slots, operator_ids)

	_scripts.append(script)
	snippets_changed.emit()
	script_compiled.emit(script)
	return {"ok": true, "error": "", "script": script}


## Returns every snippet a compiled script consumed and removes the script.
func decompile(script: CompiledScript) -> bool:
	if script == null or not _scripts.has(script):
		return false
	for id: StringName in script.consumed_snippets():
		_grant(id, 1)
	_scripts.erase(script)
	snippets_changed.emit()
	script_decompiled.emit(script.script_id)
	return true


func _auto_name(slots: Array) -> String:
	if slots.is_empty():
		return "Script"
	var fn: CodeSnippet = SnippetDatabase.get_snippet(StringName(slots[0].get("function_id", &"")))
	var base: String = fn.snippet_name if fn != null else "script"
	return "%s script" % base


func _display_rarity(firmware_ids: Array, slots: Array, operator_ids: Array) -> Constants.Rarity:
	var best: int = 0
	for fid: StringName in firmware_ids:
		var fw: CodeSnippet = SnippetDatabase.get_snippet(fid)
		if fw != null:
			best = maxi(best, int(fw.rarity))
	for op: StringName in operator_ids:
		var o: CodeSnippet = SnippetDatabase.get_snippet(op)
		if o != null:
			best = maxi(best, int(o.rarity))
	for slot: Dictionary in slots:
		var fn: CodeSnippet = SnippetDatabase.get_snippet(StringName(slot.get("function_id", &"")))
		if fn != null:
			best = maxi(best, int(fn.rarity))
	return best as Constants.Rarity


# ── Dev helper ───────────────────────────────────────────────────────────────

## Seeds a useful spread of snippets so the Script Forge can be exercised from the Dev Menu
## without grinding datashards. Dev-only entry point (the Systems tab button).
func grant_sample_snippets() -> void:
	var sample: Dictionary = {
		&"fw_bio_8z_exotic": 1, &"fw_meks_86_exotic": 1, &"fw_vira_1_exotic": 1,
		&"fw_bio_8z_common": 2, &"fw_meks_86_common": 1,
		&"fn_burn_self_common": 2, &"fn_shock_self_common": 2, &"fn_stun_self_common": 1,
		&"fn_poison_self_common": 1, &"fn_heal_self_common": 1, &"fn_ping_all_common": 1,
		&"fn_target_ally_common": 1, &"fn_ping_ally_common": 1,
		&"fn_burn_self_rare": 1, &"fn_shock_self_rare": 1,
		&"op_and_common": 2, &"op_and_exotic": 1, &"op_or_rare": 1, &"op_not_exotic": 1,
	}
	for id: StringName in sample:
		_grant(id, int(sample[id]))
	snippets_changed.emit()


# ── Save / load ──────────────────────────────────────────────────────────────

func serialize() -> Dictionary:
	var counts: Dictionary = {}
	for k: StringName in _snippet_counts.keys():
		counts[String(k)] = _snippet_counts[k]
	var scripts: Array = []
	for s: CompiledScript in _scripts:
		scripts.append(s.to_dict())
	return {"snippets": counts, "scripts": scripts, "next_serial": _next_serial}


func deserialize(data: Dictionary) -> void:
	_snippet_counts.clear()
	_scripts.clear()
	var counts: Dictionary = data.get("snippets", {})
	for k: String in counts.keys():
		_snippet_counts[StringName(k)] = int(counts[k])
	for d: Dictionary in data.get("scripts", []):
		_scripts.append(CompiledScript.from_dict(d))
	_next_serial = int(data.get("next_serial", _scripts.size() + 1))
	snippets_changed.emit()
