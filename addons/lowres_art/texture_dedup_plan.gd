extends RefCounted
## Export-only content grouping. Sources and import files are read, never modified.
const FILTER = preload("res://addons/asset_manifest/export_asset_filter.gd")
const ROOTS: PackedStringArray = ["res://shared/data/outfits/", "res://ff27/assets/terrain/", "res://ff27/assets/characters/", "res://shared/3d/bodies/"]

static func enabled(features: PackedStringArray) -> bool:
 return features.has("texture_dedup") and features.has("icons_mini") and not features.has("mini_2d") and (features.has("android") or features.has("linux"))

static func build(roots: PackedStringArray, features: PackedStringArray, excludes: String = "") -> Dictionary:
 var selected := "path.etc2" if features.has("android") else "path.s3tc"
 var groups: Dictionary = {}
 var files: PackedStringArray = []
 for root: String in roots: _collect(root, files)
 files.sort()
 for source: String in files:
  if not FILTER.includes_path(source, features, excludes): continue
  var config := ConfigFile.new()
  if config.load(source + ".import") != OK or config.get_value("remap", "importer", "") != "texture": continue
  var key := selected if config.has_section_key("remap", selected) else "path"
  if not config.has_section_key("remap", key): continue # Other texture types/variants keep their existing exporter.
  var imported: String = config.get_value("remap", key)
  if not imported.ends_with(".ctex"): continue
  var data := FileAccess.get_file_as_bytes(imported)
  if data.size() < 52 or data.slice(0, 4).get_string_from_ascii() != "GST2":
   return {"error": "Unreadable imported texture: " + imported}
  var sha := _hash(data)
  if not groups.has(sha): groups[sha] = []
  var rows: Array = groups[sha]
  if not rows.is_empty() and FileAccess.get_file_as_bytes(rows[0].imported) != data:
   return {"error": "Texture digest collision: " + source}
  rows.append({"source": source, "imported": imported, "sha256": sha, "bytes": data.size(), "uid": str(config.get_value("remap", "uid", ""))})
 var aliases: Dictionary = {}
 var shared: Dictionary = {}
 var removed: Dictionary = {}
 var saved := 0
 for sha: String in groups:
  var rows: Array = groups[sha]
  if rows.size() < 2: continue
  var canonical: String = rows[0].imported
  shared[canonical] = {"sha256": sha, "bytes": rows[0].bytes, "sources": []}
  for row: Dictionary in rows:
   var config := ConfigFile.new()
   if config.load(row.source + ".import") != OK: return {"error": "Import changed while planning: " + row.source}
   for key: String in config.get_section_keys("remap"):
    if key.begins_with("path"): config.erase_section_key("remap", key)
   config.set_value("remap", "path", canonical)
   for section: String in ["deps", "params"]:
    if config.has_section(section): config.erase_section(section)
   aliases[row.source] = {"canonical": canonical, "original": row.imported, "sha256": sha, "uid": row.uid, "import_text": config.encode_to_text()}
   shared[canonical].sources.append(row.source)
   if row.imported != canonical and not removed.has(row.imported):
    removed[row.imported] = canonical
    saved += row.bytes
 return {"aliases": aliases, "shared": shared, "removed": removed, "saved_payload_bytes": saved}

static func _hash(data: PackedByteArray) -> String:
 var context := HashingContext.new()
 context.start(HashingContext.HASH_SHA256)
 context.update(data)
 return context.finish().hex_encode()

static func _collect(root: String, files: PackedStringArray) -> void:
 for filename: String in DirAccess.get_files_at(root):
  if filename.ends_with(".png.import"):
   files.append(root.path_join(filename.trim_suffix(".import")))
 for child: String in DirAccess.get_directories_at(root):
  if not child.begins_with("."): _collect(root.path_join(child), files)
