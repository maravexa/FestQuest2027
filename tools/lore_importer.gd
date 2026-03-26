## lore_importer.gd — core import logic for the lore pipeline.
## Scans res://shared/data/lore/raw/ for .md and .collection.md files,
## converts them to LoreShard and LoreSet .tres resources, and maintains
## an MD5 fingerprint cache so unchanged files are skipped.
##
## Usage: call run() from the editor plugin or manually for testing.
## Returns: { updated: int, sets_rebuilt: int, skipped: int }
@tool
extends RefCounted

const RAW_DIR: String       = "res://shared/data/lore/raw/"
const SHARDS_DIR: String    = "res://shared/data/lore/shards/"
const SETS_DIR: String      = "res://shared/data/lore/sets/"
const CACHE_PATH: String    = "res://shared/data/lore/.import_cache.json"

const LoreShardScript: Script   = preload("res://shared/data/shards/LoreShard.gd")
const LoreSetScript: Script     = preload("res://shared/data/shards/LoreSet.gd")
const WikiArticleScript: Script = preload("res://shared/data/shards/WikiArticle.gd")

const WIKI_RAW_DIR: String      = "res://shared/data/wiki/"
const WIKI_COMPILED_DIR: String = "res://shared/data/wiki/compiled/"
const WIKI_CACHE_PATH: String   = "res://shared/data/wiki/.import_cache.json"

# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------

func run() -> Dictionary:
	_ensure_dirs()
	var cache: Dictionary = _load_cache()

	var updated: int = 0
	var sets_rebuilt: int = 0
	var skipped: int = 0

	# Track which collection_ids had any shard updated this run.
	var dirty_collections: Dictionary = {}   # collection_id -> true

	# ── Pass 1: process shard files (.md, excluding .collection.md) ──────────
	var shard_files: Array[String] = _list_files(RAW_DIR, ".md", true)
	for file_name: String in shard_files:
		var md5: String = _md5_of_file(RAW_DIR + file_name)
		var cached_entry: Dictionary = cache.get("shards", {}).get(file_name, {})
		if cached_entry.get("md5", "") == md5:
			skipped += 1
			continue

		var result: Dictionary = _process_shard_file(file_name)
		if result.is_empty():
			continue

		var shard_id: String = result["shard_id"]
		var collection_id: String = result["collection_id"]
		var output_path: String = SHARDS_DIR + shard_id + ".tres"

		var err: int = ResourceSaver.save(result["resource"], output_path)
		if err != OK:
			push_warning("LoreImporter: failed to save '%s' (err %d)" % [output_path, err])
			continue

		if not cache.has("shards"):
			cache["shards"] = {}
		cache["shards"][file_name] = {"md5": md5, "output": "shards/%s.tres" % shard_id}
		dirty_collections[collection_id] = true
		updated += 1

	# ── Pass 2: process collection manifests (.collection.md) ────────────────
	var manifest_files: Array[String] = _list_files(RAW_DIR, ".collection.md", false)
	for file_name: String in manifest_files:
		var md5: String = _md5_of_file(RAW_DIR + file_name)
		var cached_entry: Dictionary = cache.get("manifests", {}).get(file_name, {})
		var collection_id: String = file_name.get_basename().get_basename()  # strip .collection.md
		var any_shard_changed: bool = dirty_collections.has(collection_id)

		if cached_entry.get("md5", "") == md5 and not any_shard_changed:
			skipped += 1
			continue

		var result: Dictionary = _process_manifest_file(file_name, collection_id, cache)
		if result.is_empty():
			continue

		var output_path: String = SETS_DIR + collection_id + ".tres"
		var err: int = ResourceSaver.save(result["resource"], output_path)
		if err != OK:
			push_warning("LoreImporter: failed to save set '%s' (err %d)" % [output_path, err])
			continue

		if not cache.has("manifests"):
			cache["manifests"] = {}
		cache["manifests"][file_name] = {"md5": md5, "output": "sets/%s.tres" % collection_id}
		sets_rebuilt += 1

	_save_cache(cache)

	# ── Pass 3: wiki articles ─────────────────────────────────────────────────
	var wiki_updated: int = _import_wiki_articles()

	return {"updated": updated, "sets_rebuilt": sets_rebuilt, "wiki_updated": wiki_updated, "skipped": skipped}


# ---------------------------------------------------------------------------
# Shard file processing
# ---------------------------------------------------------------------------

## Returns a dictionary with keys: shard_id, collection_id, resource (LoreShard).
## Returns empty dict on parse failure.
func _process_shard_file(file_name: String) -> Dictionary:
	var full_path: String = RAW_DIR + file_name
	var raw_text: String = _read_file(full_path)
	if raw_text.is_empty():
		return {}

	var parsed: Dictionary = _parse_frontmatter(raw_text)
	if parsed.is_empty():
		push_warning("LoreImporter: no frontmatter in '%s'" % file_name)
		return {}

	var fm: Dictionary = parsed["frontmatter"]
	var body: String    = parsed["body"]

	var collection_id: String = fm.get("collection_id", "")
	if collection_id.is_empty():
		push_warning("LoreImporter: missing collection_id in '%s'" % file_name)
		return {}

	var sort_index: int = _resolve_sort_index(fm, file_name)
	var shard_id: String = "%s_%d" % [collection_id, sort_index]

	var shard: LoreShard = LoreShardScript.new()
	shard.shard_id     = shard_id
	shard.display_name = fm.get("display_name", shard_id)
	shard.set_id       = collection_id
	shard.content_type = _parse_lore_type(fm.get("lore_type", "RESEARCH_JOURNAL"))
	shard.sort_index   = sort_index
	shard.text_content = body.strip_edges()
	shard.image_path   = fm.get("image_path", "")

	return {"shard_id": shard_id, "collection_id": collection_id, "resource": shard}


# ---------------------------------------------------------------------------
# Manifest file processing
# ---------------------------------------------------------------------------

## Returns a dictionary with key: resource (LoreSet). Empty on failure.
func _process_manifest_file(file_name: String, collection_id: String, cache: Dictionary) -> Dictionary:
	var full_path: String = RAW_DIR + file_name
	var raw_text: String = _read_file(full_path)
	if raw_text.is_empty():
		return {}

	var parsed: Dictionary = _parse_frontmatter(raw_text)
	var fm: Dictionary = {}
	if not parsed.is_empty():
		fm = parsed["frontmatter"]

	# Collect member shards from the output shards directory.
	var member_shards: Array[Dictionary] = _collect_member_shards(collection_id, cache)
	member_shards.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["sort_index"] < b["sort_index"]
	)

	var shard_ids: Array[String] = []
	for member: Dictionary in member_shards:
		shard_ids.append(member["shard_id"])

	var lore_set: LoreSet = LoreSetScript.new()
	lore_set.set_id       = collection_id
	lore_set.display_name = fm.get("display_name", collection_id)
	lore_set.description  = fm.get("description", "")
	lore_set.npc_reward_id = fm.get("npc_reward_id", "")
	lore_set.reward_preview = fm.get("reward_preview", "")
	lore_set.shard_ids    = shard_ids
	lore_set.content_type = _parse_lore_type(fm.get("lore_type", "RESEARCH_JOURNAL"))
	lore_set.grid_cols    = int(fm.get("grid_cols", 1))
	lore_set.grid_rows    = int(fm.get("grid_rows", 1))

	return {"resource": lore_set}


## Scans the shards cache for entries matching collection_id.
func _collect_member_shards(collection_id: String, cache: Dictionary) -> Array[Dictionary]:
	var members: Array[Dictionary] = []
	var shards_cache: Dictionary = cache.get("shards", {})
	for _file_name: String in shards_cache:
		var entry: Dictionary = shards_cache[_file_name]
		var output: String = entry.get("output", "")
		# output is "shards/{shard_id}.tres"
		var stem: String = output.get_file().get_basename()   # e.g. "shorewalkers_elixir_1"
		if stem.begins_with(collection_id + "_"):
			var sort_str: String = stem.substr(collection_id.length() + 1)
			if sort_str.is_valid_int():
				members.append({"shard_id": stem, "sort_index": sort_str.to_int()})
	return members


# ---------------------------------------------------------------------------
# Frontmatter parser
# ---------------------------------------------------------------------------

## Parses YAML-style frontmatter between --- delimiters.
## Returns { frontmatter: Dictionary, body: String } or empty dict on failure.
func _parse_frontmatter(text: String) -> Dictionary:
	var lines: PackedStringArray = text.split("\n")
	if lines.size() < 3 or lines[0].strip_edges() != "---":
		return {}
	var end_line: int = -1
	for i: int in range(1, lines.size()):
		if lines[i].strip_edges() == "---":
			end_line = i
			break
	if end_line == -1:
		return {}

	var fm: Dictionary = {}
	for i: int in range(1, end_line):
		var line: String = lines[i]
		var colon_pos: int = line.find(":")
		if colon_pos == -1:
			continue
		var key: String = line.substr(0, colon_pos).strip_edges()
		var value: String = line.substr(colon_pos + 1).strip_edges()
		# Strip surrounding quotes.
		if (value.begins_with('"') and value.ends_with('"')) \
				or (value.begins_with("'") and value.ends_with("'")):
			value = value.substr(1, value.length() - 2)
		fm[key] = value

	var body_lines: PackedStringArray = lines.slice(end_line + 1)
	var body: String = "\n".join(body_lines)

	return {"frontmatter": fm, "body": body}


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _resolve_sort_index(fm: Dictionary, file_name: String) -> int:
	if fm.has("sort_index") and str(fm["sort_index"]).is_valid_int():
		return int(fm["sort_index"])
	# Parse trailing integer from filename stem.
	var stem: String = file_name.get_basename()
	var i: int = stem.length() - 1
	while i >= 0 and stem[i].is_valid_int():
		i -= 1
	var trailing: String = stem.substr(i + 1)
	if trailing.is_valid_int():
		return trailing.to_int()
	push_warning("LoreImporter: cannot determine sort_index for '%s'; defaulting to 1" % file_name)
	return 1


func _parse_lore_type(raw: String) -> Constants.LoreType:
	match raw.strip_edges().to_upper():
		"RESEARCH_JOURNAL": return Constants.LoreType.RESEARCH_JOURNAL
		"CONCEPT_ART":      return Constants.LoreType.CONCEPT_ART
		"AUDIO_LOG":        return Constants.LoreType.AUDIO_LOG
		"BLUEPRINT":        return Constants.LoreType.BLUEPRINT
		"CORRESPONDENCE":   return Constants.LoreType.CORRESPONDENCE
		"MAP_FRAGMENT":     return Constants.LoreType.MAP_FRAGMENT
	push_warning("LoreImporter: unknown lore_type '%s'; defaulting to RESEARCH_JOURNAL" % raw)
	return Constants.LoreType.RESEARCH_JOURNAL


func _md5_of_file(path: String) -> String:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	var content: String = file.get_as_text()
	file.close()
	return content.md5_text()


func _read_file(path: String) -> String:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("LoreImporter: cannot read '%s'" % path)
		return ""
	var content: String = file.get_as_text()
	file.close()
	return content


## Lists files in dir matching the given suffix. If exclude_suffix is true,
## the suffix match is used as an EXCLUSION filter (for filtering out .collection.md
## when looking for plain .md files).
func _list_files(dir_path: String, suffix: String, exclude_suffix: bool) -> Array[String]:
	var result: Array[String] = []
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return result
	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if not dir.current_is_dir():
			if exclude_suffix:
				# Include .md files that do NOT match the exclusion suffix.
				if file_name.ends_with(".md") and not file_name.ends_with(suffix):
					result.append(file_name)
			else:
				if file_name.ends_with(suffix):
					result.append(file_name)
		file_name = dir.get_next()
	dir.list_dir_end()
	return result


# ---------------------------------------------------------------------------
# Wiki article import pass
# ---------------------------------------------------------------------------

## Scans WIKI_RAW_DIR for *.md files (flat, no subdirs), converts each to a
## WikiArticle .tres in WIKI_COMPILED_DIR, and maintains a separate md5 cache.
## Returns the number of articles updated this run.
func _import_wiki_articles() -> int:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(WIKI_COMPILED_DIR))

	var wiki_cache: Dictionary = _load_wiki_cache()
	var updated: int = 0

	var wiki_files: Array[String] = _list_files(WIKI_RAW_DIR, ".md", false)
	for file_name: String in wiki_files:
		var md5: String = _md5_of_file(WIKI_RAW_DIR + file_name)
		var cached_entry: Dictionary = wiki_cache.get(file_name, {})
		if cached_entry.get("md5", "") == md5:
			continue

		var result: Dictionary = _process_wiki_file(file_name)
		if result.is_empty():
			continue

		var article_id: String = result["article_id"]
		var output_path: String = WIKI_COMPILED_DIR + article_id + ".tres"
		var err: int = ResourceSaver.save(result["resource"], output_path)
		if err != OK:
			push_warning("LoreImporter: failed to save wiki article '%s' (err %d)" % [output_path, err])
			continue

		wiki_cache[file_name] = {"md5": md5, "output": "compiled/%s.tres" % article_id}
		updated += 1

	_save_wiki_cache(wiki_cache)
	print("[LoreImporter] Wiki: %d article(s) updated" % updated)
	return updated


## Parses a wiki .md source file and returns { article_id, resource } or empty on failure.
func _process_wiki_file(file_name: String) -> Dictionary:
	var full_path: String = WIKI_RAW_DIR + file_name
	var raw_text: String = _read_file(full_path)
	if raw_text.is_empty():
		return {}

	var parsed: Dictionary = _parse_frontmatter(raw_text)
	if parsed.is_empty():
		push_warning("LoreImporter: no frontmatter in wiki file '%s'" % file_name)
		return {}

	var fm: Dictionary = parsed["frontmatter"]
	var body: String    = parsed["body"]

	var article_id: String = fm.get("article_id", "")
	if article_id.is_empty():
		push_warning("LoreImporter: missing article_id in wiki file '%s'" % file_name)
		return {}

	var article: WikiArticle = WikiArticleScript.new()
	article.article_id    = article_id
	article.display_name  = fm.get("display_name", article_id)
	article.article_type  = _parse_wiki_type(fm.get("article_type", "OVERVIEW"))
	article.category      = fm.get("category", "")
	article.subcategory   = fm.get("subcategory", "")
	article.sort_priority = int(fm.get("sort_priority", 0))
	article.body_text     = body.strip_edges()   # [[links]] preserved raw

	# Parse tags array from frontmatter: tags: [tag1, tag2, tag3]
	var tags_raw: String = fm.get("tags", "")
	article.tags = _parse_tags(tags_raw)

	return {"article_id": article_id, "resource": article}


func _parse_wiki_type(raw: String) -> Constants.WikiArticleType:
	match raw.strip_edges().to_upper():
		"OVERVIEW":   return Constants.WikiArticleType.OVERVIEW
		"FACTION":    return Constants.WikiArticleType.FACTION
		"CHARACTER":  return Constants.WikiArticleType.CHARACTER
		"LOCATION":   return Constants.WikiArticleType.LOCATION
		"ITEM":       return Constants.WikiArticleType.ITEM
		"STUB":       return Constants.WikiArticleType.STUB
	push_warning("LoreImporter: unknown wiki article_type '%s'; defaulting to OVERVIEW" % raw)
	return Constants.WikiArticleType.OVERVIEW


## Parses a frontmatter tags value of the form "[tag1, tag2, tag3]".
func _parse_tags(raw: String) -> Array[String]:
	var result: Array[String] = []
	var trimmed: String = raw.strip_edges()
	if trimmed.begins_with("[") and trimmed.ends_with("]"):
		trimmed = trimmed.substr(1, trimmed.length() - 2)
	for part: String in trimmed.split(","):
		var tag: String = part.strip_edges()
		if not tag.is_empty():
			result.append(tag)
	return result


func _load_wiki_cache() -> Dictionary:
	if not FileAccess.file_exists(WIKI_CACHE_PATH):
		return {}
	var file: FileAccess = FileAccess.open(WIKI_CACHE_PATH, FileAccess.READ)
	if file == null:
		return {}
	var content: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(content)
	if parsed is Dictionary:
		return parsed
	return {}


func _save_wiki_cache(cache: Dictionary) -> void:
	var file: FileAccess = FileAccess.open(WIKI_CACHE_PATH, FileAccess.WRITE)
	if file == null:
		push_warning("LoreImporter: cannot write wiki cache to '%s'" % WIKI_CACHE_PATH)
		return
	file.store_string(JSON.stringify(cache, "\t"))
	file.close()


func _ensure_dirs() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SHARDS_DIR))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SETS_DIR))


func _load_cache() -> Dictionary:
	if not FileAccess.file_exists(CACHE_PATH):
		return {"shards": {}, "manifests": {}}
	var file: FileAccess = FileAccess.open(CACHE_PATH, FileAccess.READ)
	if file == null:
		return {"shards": {}, "manifests": {}}
	var content: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(content)
	if parsed is Dictionary:
		return parsed
	return {"shards": {}, "manifests": {}}


func _save_cache(cache: Dictionary) -> void:
	var file: FileAccess = FileAccess.open(CACHE_PATH, FileAccess.WRITE)
	if file == null:
		push_warning("LoreImporter: cannot write cache to '%s'" % CACHE_PATH)
		return
	file.store_string(JSON.stringify(cache, "\t"))
	file.close()
