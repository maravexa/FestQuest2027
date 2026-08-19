## WikiPanel — the WIKI panel in the DataShard carousel.
## Shows a hierarchical article browser (HomeView) that navigates into individual
## articles (ArticleView). Article unlock is gated by SaveManager.is_wiki_article_unlocked().
##
## Navigation model:
##   HomeView → click article → ArticleView (nav stack depth 1+)
##   ArticleView back → pop nav stack; if empty → HomeView
##   [[link]] click in body → push new article onto nav stack
##
## Search filters HomeView in real time. Locked articles never appear.
class_name WikiPanel
extends Control

## Theme context for this screen's text roles. This screen previously took NO theme at all — it
## kept the engine's default white text inside a cyan device — so it now both attaches roles for
## size and follows CyberDeckThemeMgr for colour, like the rest of the CyberGIRL shell.
const CG_TEXT_CONTEXT: StringName = &"cybergirl"

const WikiArticleViewScene: PackedScene = preload("res://cyber_girl/components/WikiArticleView.tscn")

# ── Node refs ─────────────────────────────────────────────────────────────────
@onready var _search_bar: LineEdit         = $VBox/NavBar/SearchBar
@onready var _nav_back_btn: Button         = $VBox/NavBar/BackButton
@onready var _breadcrumb_label: Label      = $VBox/NavBar/BreadcrumbLabel
@onready var _home_view: VBoxContainer     = $VBox/HomeView
@onready var _category_list: VBoxContainer = $VBox/HomeView/ScrollContainer/CategoryList
@onready var _article_view: Control        = $VBox/ArticleView

# ── Runtime state ─────────────────────────────────────────────────────────────
var _article_view_instance: WikiArticleView = null
var _nav_stack: Array[String] = []   # article_ids; top = current article
var _search_query: String = ""


func _ready() -> void:
	_search_bar.text_changed.connect(_on_search_changed)
	_nav_back_btn.pressed.connect(_on_nav_back_pressed)

	_article_view_instance = WikiArticleViewScene.instantiate() as WikiArticleView
	_article_view.add_child(_article_view_instance)
	_article_view_instance.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_article_view_instance.article_link_activated.connect(_on_article_link_clicked)

	# Connect wiki unlock signal so HomeView updates when a new article unlocks.
	SaveManager.datashard.wiki_article_unlocked.connect(_on_wiki_article_unlocked)

	_apply_text_standard()
	CyberDeckThemeMgr.theme_changed.connect(_apply_text_standard)

	_show_home()


func _exit_tree() -> void:
	if SaveManager.datashard.wiki_article_unlocked.is_connected(_on_wiki_article_unlocked):
		SaveManager.datashard.wiki_article_unlocked.disconnect(_on_wiki_article_unlocked)


# ---------------------------------------------------------------------------
# Navigation
# ---------------------------------------------------------------------------

func _show_home() -> void:
	_nav_stack.clear()
	_home_view.visible = true
	_article_view.visible = false
	_nav_back_btn.disabled = true
	_breadcrumb_label.text = ""
	_rebuild_category_list()


func _navigate_to(article_id: String) -> void:
	var article: WikiArticle = SaveManager.wiki_db.get_article(article_id)
	if article == null:
		push_warning("WikiPanel: article_id '%s' not found in WikiDatabase" % article_id)
		return
	if not SaveManager.is_wiki_article_unlocked(article_id):
		return

	_nav_stack.push_back(article_id)
	_home_view.visible = false
	_article_view.visible = true
	_nav_back_btn.disabled = false
	_update_breadcrumb(article)
	_article_view_instance.render_article(article)


func _on_nav_back_pressed() -> void:
	if _nav_stack.is_empty():
		return
	_nav_stack.pop_back()
	if _nav_stack.is_empty():
		_show_home()
	else:
		var prev_id: String = _nav_stack.back()
		_nav_stack.pop_back()           # _navigate_to will re-push it
		_navigate_to(prev_id)


func _on_article_link_clicked(article_id: String) -> void:
	_navigate_to(article_id)


func _on_wiki_article_unlocked(_article_id: String) -> void:
	if _home_view.visible:
		_rebuild_category_list()


# ---------------------------------------------------------------------------
# HomeView / category list
# ---------------------------------------------------------------------------

func _rebuild_category_list() -> void:
	for child: Node in _category_list.get_children():
		child.queue_free()

	var articles: Array[WikiArticle]
	if _search_query.is_empty():
		articles = SaveManager.wiki_db.get_all_unlocked()
	else:
		articles = SaveManager.wiki_db.search(_search_query)

	if articles.is_empty():
		var empty_lbl: Label = Label.new()
		empty_lbl.text = "No entries found."
		UITextStandard.attach(empty_lbl, UITextStandard.Role.BODY,
			{"color": CyberDeckThemeMgr.get_color(&"dim"), "context": CG_TEXT_CONTEXT})
		_category_list.add_child(empty_lbl)
		return

	# Group by category, preserving sort order returned by the database.
	var categories: Array[String] = []
	var by_category: Dictionary = {}   # category -> Array[WikiArticle]
	for article: WikiArticle in articles:
		var cat: String = article.category if article.category != "" else "Uncategorized"
		if cat not in by_category:
			categories.append(cat)
			by_category[cat] = []
		by_category[cat].append(article)

	for cat: String in categories:
		var typed_articles: Array[WikiArticle] = []
		typed_articles.assign(by_category[cat])
		_add_category_row(cat, typed_articles)


func _add_category_row(category: String, articles: Array[WikiArticle]) -> void:
	var cat_label: Label = Label.new()
	cat_label.text = category
	UITextStandard.attach(cat_label, UITextStandard.Role.SECTION,
		{"color": CyberDeckThemeMgr.get_color(&"dim"), "context": CG_TEXT_CONTEXT})
	_category_list.add_child(cat_label)

	for article: WikiArticle in articles:
		var entry_btn: Button = Button.new()
		entry_btn.text = article.display_name
		UITextStandard.attach(entry_btn, UITextStandard.Role.BODY,
			{"color": CyberDeckThemeMgr.get_color(&"primary"), "context": CG_TEXT_CONTEXT})
		entry_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		entry_btn.flat = true
		var aid: String = article.article_id
		entry_btn.pressed.connect(func() -> void: _navigate_to(aid))
		_category_list.add_child(entry_btn)

	var spacer: Control = Control.new()
	spacer.custom_minimum_size = Vector2(0, 8)
	_category_list.add_child(spacer)


# ---------------------------------------------------------------------------
# Search
# ---------------------------------------------------------------------------

func _on_search_changed(new_text: String) -> void:
	_search_query = new_text.strip_edges()
	if _home_view.visible:
		_rebuild_category_list()


# ---------------------------------------------------------------------------
# Breadcrumb
# ---------------------------------------------------------------------------

func _update_breadcrumb(article: WikiArticle) -> void:
	var parts: Array[String] = []
	if article.category != "":
		parts.append(article.category)
	if article.subcategory != "":
		parts.append(article.subcategory)
	parts.append(article.display_name)
	_breadcrumb_label.text = " > ".join(parts)


## Role sizes + palette colours for the Wiki chrome. The scene authored 30-33 px in default white.
## The category and entry buttons are rebuilt on navigation, so they take their roles where they
## are created (see _make_category_label / the entry button builder) rather than here.
func _apply_text_standard() -> void:
	UITextStandard.attach(_breadcrumb_label, UITextStandard.Role.SUBTITLE,
		{"color": CyberDeckThemeMgr.get_color(&"dim"), "context": CG_TEXT_CONTEXT})
	UITextStandard.attach(_nav_back_btn, UITextStandard.Role.HEADER,
		{"color": CyberDeckThemeMgr.get_color(&"primary"), "context": CG_TEXT_CONTEXT})
	UITextStandard.attach(_search_bar, UITextStandard.Role.BODY,
		{"color": CyberDeckThemeMgr.get_color(&"primary"), "context": CG_TEXT_CONTEXT})
