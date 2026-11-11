extends "res://mods/iconic_elements/scripts/recovery_chunk_store.gd"
## Reuse the Elements family chunk container in an isolated season-owned directory.
func _directory()->String:
 return _profile_dir.path_join("active_sessions").path_join("iconic_elements_s25_chunks").path_join(_session_id)
