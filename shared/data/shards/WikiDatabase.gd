## WikiDatabase — companion to SaveManager, NOT a separate autoload.
## Instantiated and owned by SaveManager. Access via SaveManager.wiki_db.
##
## Loads all WikiArticle .tres resources from res://shared/data/wiki/compiled/ on startup.
## All query methods respect SaveManager.is_wiki_article_unlocked(), which handles
## the WIKI_FULL_UNLOCK_DEBUG flag and the default-unlocked list automatically.
class_name WikiDatabase
extends RefCounted

const COMPILED_DIR := "res://shared/data/wiki/compiled/"

var _articles: Dictionary = {}   # article_id (String) -> WikiArticle


# ---------------------------------------------------------------------------
# Startup load
# ---------------------------------------------------------------------------

## Scans COMPILED_DIR and loads all WikiArticle .tres resources into memory.
## Called once by SaveManager._ready(). Safe to call again to hot-reload.
func load_all() -> void:
	_articles.clear()
	# ResourceLibrary rather than a bare .tres filter: exported builds list these as
	# `<name>.tres.remap`, so the filter matched nothing and the wiki came back empty.
	for path: String in ResourceLibrary.list_resource_paths(COMPILED_DIR):
		var article: WikiArticle = load(path) as WikiArticle
		if article != null and article.article_id != "":
			_articles[article.article_id] = article


# ---------------------------------------------------------------------------
# Queries
# ---------------------------------------------------------------------------

## Returns the WikiArticle with the given id, or null if not found.
func get_article(article_id: String) -> WikiArticle:
	return _articles.get(article_id, null)


## Returns all article_ids currently in the database (locked + unlocked).
func get_all_article_ids() -> Array[String]:
	var ids: Array[String] = []
	for id: String in _articles:
		ids.append(id)
	return ids


## Returns all unlocked WikiArticles, sorted by sort_priority within each category.
func get_all_unlocked() -> Array[WikiArticle]:
	var result: Array[WikiArticle] = []
	for id: String in _articles:
		if SaveManager.is_wiki_article_unlocked(id):
			result.append(_articles[id])
	result.sort_custom(func(a: WikiArticle, b: WikiArticle) -> bool:
		if a.category != b.category:
			return a.category < b.category
		return a.sort_priority < b.sort_priority
	)
	return result


## Returns unlocked articles in the given top-level category, sorted by sort_priority.
func get_by_category(category: String) -> Array[WikiArticle]:
	var result: Array[WikiArticle] = []
	for id: String in _articles:
		if SaveManager.is_wiki_article_unlocked(id) and _articles[id].category == category:
			result.append(_articles[id])
	result.sort_custom(func(a: WikiArticle, b: WikiArticle) -> bool:
		return a.sort_priority < b.sort_priority
	)
	return result


## Returns unlocked articles whose display_name or tags contain the query string.
## Case-insensitive. Locked articles never appear in search results.
func search(query: String) -> Array[WikiArticle]:
	var result: Array[WikiArticle] = []
	var q: String = query.to_lower().strip_edges()
	if q.is_empty():
		return result
	for id: String in _articles:
		if not SaveManager.is_wiki_article_unlocked(id):
			continue
		var article: WikiArticle = _articles[id]
		if article.display_name.to_lower().contains(q):
			result.append(article)
			continue
		for tag: String in article.tags:
			if tag.to_lower().contains(q):
				result.append(article)
				break
	return result


## Returns the sorted list of unique top-level categories among unlocked articles.
func get_categories() -> Array[String]:
	var cat_set: Dictionary = {}
	for id: String in _articles:
		if SaveManager.is_wiki_article_unlocked(id):
			cat_set[_articles[id].category] = true
	var cats: Array[String] = []
	for cat: String in cat_set:
		cats.append(cat)
	cats.sort()
	return cats
