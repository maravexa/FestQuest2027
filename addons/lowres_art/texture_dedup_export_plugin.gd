@tool
extends EditorExportPlugin
## Original source paths/UIDs remain public; only identical imported bytes are shared.
const Plan = preload("res://addons/lowres_art/texture_dedup_plan.gd")
const MANIFEST := "res://shared/data/texture_dedup.json"
var _plan: Dictionary = {}
var _emitted: Dictionary = {}
var _processed: Dictionary = {}

func _get_name() -> String:
 return "TextureDedupExporter"

func _export_begin(features: PackedStringArray, _debug: bool, _path: String, _flags: int) -> void:
 _plan.clear(); _emitted.clear(); _processed.clear()
 if not Plan.enabled(features): return
 var preset := get_export_preset()
 if preset == null or preset.get_export_filter() != EditorExportPreset.EXPORT_ALL_RESOURCES:
  push_error("Texture deduplication requires the reviewed full-resource Mini3D preset.")
  return
 _plan = Plan.build(Plan.ROOTS, features, preset.get_exclude_filter())
 if _plan.has("error"):
  push_error(str(_plan.error)); _plan.clear(); return
 var public_rows: Dictionary = {}
 for source: String in _plan.aliases:
  var row: Dictionary = _plan.aliases[source].duplicate()
  row.erase("import_text")
  public_rows[source] = row
 add_file(MANIFEST, JSON.stringify({"schema": 1, "aliases": public_rows, "removed": _plan.removed, "saved_payload_bytes": _plan.saved_payload_bytes}, "  ").to_utf8_buffer(), false)
 print("[TextureDedup] %d aliases, %d shared textures, %d redundant payloads; %d bytes saved" % [_plan.aliases.size(), _plan.shared.size(), _plan.removed.size(), _plan.saved_payload_bytes])

func _export_file(path: String, _type: String, _features: PackedStringArray) -> void:
 if _plan.is_empty() or not _plan.aliases.has(path): return
 var row: Dictionary = _plan.aliases[path]
 var canonical: String = row.canonical
 # Let the engine's save proxy generate ordinary/sparse pack metadata for every addition.
 if not _emitted.has(canonical):
  var data := FileAccess.get_file_as_bytes(canonical)
  if Plan._hash(data) != row.sha256:
   push_error("Imported texture changed during export: " + canonical); return
  add_file(canonical, data, false)
  _emitted[canonical] = true
 # Preserve internal ResourceLoader paths as well as original source image paths.
 if row.original != canonical:
  add_file(str(row.original) + ".remap", ("[remap]\npath=" + JSON.stringify(canonical) + "\n").to_utf8_buffer(), false)
 add_file(path + ".import", str(row.import_text).to_utf8_buffer(), false)
 _processed[path] = true
 skip()

func _export_end() -> void:
 if not _plan.is_empty() and _processed.size() != _plan.aliases.size():
  push_error("Texture deduplication did not visit every planned alias; inspect export filters.")
 _plan.clear(); _emitted.clear(); _processed.clear()
