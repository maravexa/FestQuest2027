extends RefCounted
## Profile-writing checks must never run against the player's normal user:// tree.

static func require_isolated(label: String) -> bool:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if not isolated.is_empty() and OS.get_user_data_dir().begins_with(isolated + "/"):
		return true
	push_error("%s requires an isolated TCG_CONTRACT_USER_ROOT; use tools/run_tcg_contract_checks.py." % label)
	return false
