## WikiArticleView — renders a WikiArticle's body_text as BBCode in a RichTextLabel.
## Resolves [[article_id]] link syntax at render time:
##   • Unlocked article → rendered as a [url=article_id]display_name[/url] BBCode link
##   • Locked article   → token removed entirely (no stub, no lock icon)
## Emits article_link_activated(article_id) when a link is clicked.
class_name WikiArticleView
extends Control

## Theme context for this screen's text roles. This screen previously took NO theme at all — it
## kept the engine's default white text inside a cyan device — so it now both attaches roles for
## size and follows CyberDeckThemeMgr for colour, like the rest of the CyberGIRL shell.
const CG_TEXT_CONTEXT: StringName = &"cybergirl"

signal article_link_activated(article_id: String)

@onready var _title_label: Label          = $VBox/TitleLabel
@onready var _meta_label: Label           = $VBox/MetaLabel
@onready var _body: RichTextLabel         = $VBox/ScrollContainer/ArticleBody


func _ready() -> void:
	_body.meta_clicked.connect(_on_meta_clicked)
	_apply_text_standard()
	CyberDeckThemeMgr.theme_changed.connect(_apply_text_standard)


## Role sizes + palette colours. The scene authored 45/28/33 px in default white — a scale shared
## with nothing else in the device, and the one screen that never read as cyan at all.
func _apply_text_standard() -> void:
	UITextStandard.attach(_title_label, UITextStandard.Role.DISPLAY,
		{"color": CyberDeckThemeMgr.get_color(&"primary"), "context": CG_TEXT_CONTEXT})
	UITextStandard.attach(_meta_label, UITextStandard.Role.BODY,
		{"color": CyberDeckThemeMgr.get_color(&"dim"), "context": CG_TEXT_CONTEXT})
	UITextStandard.attach(_body, UITextStandard.Role.BODY,
		{"color": CyberDeckThemeMgr.get_color(&"primary"), "context": CG_TEXT_CONTEXT})


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Renders the given WikiArticle. Call this to display an article.
func render_article(article: WikiArticle) -> void:
	_title_label.text = article.display_name
	_meta_label.text  = "%s  ·  %s" % [article.category, _type_label(article.article_type)]
	_body.bbcode_text = _build_bbcode(article.body_text)


## Clears the view (call before navigating away).
func clear() -> void:
	_title_label.text = ""
	_meta_label.text  = ""
	_body.bbcode_text = ""


# ---------------------------------------------------------------------------
# BBCode builder
# ---------------------------------------------------------------------------

## Converts raw markdown body_text to BBCode for RichTextLabel, resolving [[links]].
func _build_bbcode(body: String) -> String:
	# Resolve [[article_id]] tokens first.
	var result: String = _resolve_links(body)
	# Convert basic markdown to BBCode.
	result = _markdown_to_bbcode(result)
	return result


## Replaces [[article_id]] tokens with BBCode links (if unlocked) or removes them (if locked).
func _resolve_links(text: String) -> String:
	var output: String = ""
	var remaining: String = text
	var open_bracket: String = "[["
	var close_bracket: String = "]]"

	while true:
		var start: int = remaining.find(open_bracket)
		if start == -1:
			output += remaining
			break
		output += remaining.substr(0, start)
		remaining = remaining.substr(start + 2)

		var end: int = remaining.find(close_bracket)
		if end == -1:
			# Malformed — treat rest as plain text.
			output += open_bracket + remaining
			break
		var inner: String = remaining.substr(0, end).strip_edges()
		remaining = remaining.substr(end + 2)

		if SaveManager.is_wiki_article_unlocked(inner):
			var article: WikiArticle = SaveManager.wiki_db.get_article(inner)
			var link_text: String = article.display_name if article != null else inner
			output += "[url=%s]%s[/url]" % [inner, link_text]
		# Locked → omit entirely (no placeholder).

	return output


## Minimal markdown→BBCode: bold, italic, paragraph breaks.
## Keeps it simple — no heading conversion, no lists, no tables.
func _markdown_to_bbcode(text: String) -> String:
	var result: String = text
	# **bold**
	result = _replace_paired(result, "**", "[b]", "[/b]")
	# *italic*
	result = _replace_paired(result, "*", "[i]", "[/i]")
	# Double newline → paragraph break.
	result = result.replace("\n\n", "\n\n")
	return result


func _replace_paired(text: String, delimiter: String, open_tag: String, close_tag: String) -> String:
	var parts: PackedStringArray = text.split(delimiter)
	if parts.size() <= 1:
		return text
	var output: String = ""
	for i: int in range(parts.size()):
		if i == 0:
			output += parts[i]
		elif i % 2 == 1:
			output += open_tag + parts[i] + close_tag
		else:
			output += parts[i]
	return output


# ---------------------------------------------------------------------------
# Signal handlers
# ---------------------------------------------------------------------------

func _on_meta_clicked(meta: Variant) -> void:
	article_link_activated.emit(str(meta))


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _type_label(article_type: Constants.WikiArticleType) -> String:
	match article_type:
		Constants.WikiArticleType.OVERVIEW:  return "OVERVIEW"
		Constants.WikiArticleType.FACTION:   return "FACTION"
		Constants.WikiArticleType.CHARACTER: return "CHARACTER"
		Constants.WikiArticleType.LOCATION:  return "LOCATION"
		Constants.WikiArticleType.ITEM:      return "ITEM"
		Constants.WikiArticleType.STUB:      return "STUB"
	return ""
