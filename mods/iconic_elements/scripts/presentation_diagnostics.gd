extends RefCounted
## Bounded, local evidence. No credentials, audio capture or network delivery.
static var records: Array[Dictionary] = []
static func record(kind: String, context: Dictionary) -> void:
	var entry := context.duplicate(true)
	entry["kind"] = kind
	entry["ticks_ms"] = Time.get_ticks_msec()
	records.append(entry)
	if records.size() > 256: records.pop_front()
static func save() -> void:
	var file := FileAccess.open("user://elements-presentation-diagnostic.json", FileAccess.WRITE)
	if file != null: file.store_string(JSON.stringify(records, "  "))
