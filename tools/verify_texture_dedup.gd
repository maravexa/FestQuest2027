extends Node
const Plan = preload("res://addons/lowres_art/texture_dedup_plan.gd")
var checks := 0
var failures := 0
var snapshots: Dictionary = {}
const ANDROID: PackedStringArray = ["icons_mini", "season_s25", "android", "texture_dedup"]
func check(ok: bool, message: String) -> void:
 checks += 1
 print(("PASS " if ok else "FAIL ") + message)
 if not ok: failures += 1
func write(path: String, bytes: PackedByteArray) -> void:
 DirAccess.make_dir_recursive_absolute(path.get_base_dir())
 var file := FileAccess.open(path, FileAccess.WRITE);file.store_buffer(bytes);file.close()
 snapshots[path] = bytes
func entry(path: String, uid: String, android: String, linux: String) -> void:
 write(path, PackedByteArray([1, 2, 3]))
 var config := ConfigFile.new()
 config.set_value("remap", "importer", "texture");config.set_value("remap", "type", "CompressedTexture2D")
 config.set_value("remap", "uid", uid);config.set_value("remap", "path.etc2", android);config.set_value("remap", "path.s3tc", linux)
 config.set_value("deps", "source_file", path);config.set_value("params", "compress/mode", 2)
 write(path + ".import", config.encode_to_text().to_utf8_buffer())
func _ready() -> void:
 var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
 if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):AudioMgr.request_quit(2);return
 var root := "user://dedup-fixture/"
 var bytes := "GST2".to_utf8_buffer();bytes.resize(64)
 write(root + "a.etc2.ctex", bytes);write(root + "b.etc2.ctex", bytes)
 write(root + "a.s3tc.ctex", bytes)
 var different := bytes.duplicate();different[63] = 1;write(root + "b.s3tc.ctex", different)
 entry(root + "one/a.png", "uid://source_a", root + "a.etc2.ctex", root + "a.s3tc.ctex")
 entry(root + "two/b.png", "uid://source_b", root + "b.etc2.ctex", root + "b.s3tc.ctex")
 var plan := Plan.build([root + "two", root + "one"], ANDROID)
 check(not plan.has("error") and plan.aliases.size() == 2 and plan.shared.size() == 1, "identical target imports are grouped across distinct source paths")
 check(plan.removed.size() == 1 and plan.saved_payload_bytes == bytes.size(), "payload accounting counts one redundant imported texture")
 var a: Dictionary = plan.aliases[root + "one/a.png"]
 var b: Dictionary = plan.aliases[root + "two/b.png"]
 check(a.canonical == root + "a.etc2.ctex" and a.canonical == b.canonical, "canonical choice is deterministic by original source path")
 check(plan == Plan.build([root + "one", root + "two"], ANDROID), "root traversal order cannot change the export plan")
 for row: Dictionary in [a, b]:
  var exported := ConfigFile.new();check(exported.parse(row.import_text) == OK, "exported import metadata parses")
  check(exported.get_value("remap", "uid") == row.uid, "source UIDs are retained independently")
  check(exported.get_value("remap", "path") == row.canonical and not exported.has_section_key("remap", "path.s3tc"), "only the selected canonical target is advertised")
  check(not exported.has_section("deps") and not exported.has_section("params"), "source-only import settings are omitted only from exported metadata")
 var linux := ANDROID.duplicate();linux.remove_at(linux.find("android"));linux.append("linux")
 check(Plan.build([root], linux).aliases.is_empty(), "equal source images cannot merge different target-format bytes")
 check(Plan.build([root], ANDROID, root + "two/*").aliases.is_empty(), "preset exclusions cannot leave a missing canonical dependency")
 check(Plan.enabled(ANDROID) and Plan.enabled(linux), "reviewed explicit Android/Linux profiles opt in")
 check(not Plan.enabled(["icons_mini", "android"]), "unflagged exports keep their existing imports")
 check(not Plan.enabled(["icons_mini", "mini_2d", "android", "texture_dedup"]), "Mini2D stays outside the full-3D deduplication profile")
 check(not Plan.enabled(["tcg_only", "android", "texture_dedup"]), "standalone TCG stays outside this product change")
 # Editing one previously identical target must dissolve the group on the next export.
 write(root + "b.etc2.ctex", different)
 var edited := Plan.build([root], ANDROID)
 check(edited.aliases.is_empty() and edited.saved_payload_bytes == 0, "replacing one intended asset removes only its obsolete sharing")
 check(FileAccess.get_file_as_bytes(root + "a.etc2.ctex") == bytes, "independent original import remains unchanged after replacement")
 for path: String in snapshots:check(FileAccess.get_file_as_bytes(path) == snapshots[path], "source file unchanged: " + path.get_file())
 print("TEXTURE DEDUP: %d checks; %d failures" % [checks, failures])
 AudioMgr.request_quit(0 if failures == 0 else 1)
