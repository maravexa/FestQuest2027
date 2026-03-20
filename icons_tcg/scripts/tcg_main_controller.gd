## TCGMainController — entry point menu for Icons TCG launched through the CyberGIRL.
## Attached to icons_tcg/scenes/tcg_main.tscn.
##
## Back-navigation contract:
##   - Implements setup(context: Dictionary) — called by GameLayerMgr after instantiation.
##   - Uses GameLayerMgr.pop_layer() to go back — never queue_free() itself.
##   - Never directly references the parent layer — communicates via signals or autoloads only.
class_name TCGMainController
extends Control

const BRACKET_SELECTOR_PATH: String = "res://icons_tcg/scenes/bracket_selector.tscn"

## Context passed by GameLayerMgr when this scene was pushed.
var context: Dictionary = {}

## Season filter extracted from context.
var season_filter: Array = [Constants.Season.S25, Constants.Season.S26, Constants.Season.S27]

@onready var _deck_builder_btn: Button = $VBoxContainer/DeckBuilderButton
@onready var _quickplay_btn: Button = $VBoxContainer/QuickplayButton
@onready var _brackets_btn: Button = $VBoxContainer/BracketsButton
@onready var _back_btn: Button = $VBoxContainer/BackButton

func _ready() -> void:
	_deck_builder_btn.pressed.connect(_on_deck_builder_pressed)
	_quickplay_btn.pressed.connect(_on_quickplay_pressed)
	_brackets_btn.pressed.connect(_on_brackets_pressed)
	_back_btn.pressed.connect(_on_back_pressed)

## Called by GameLayerMgr immediately after instantiation.
func setup(ctx: Dictionary) -> void:
	context = ctx
	if ctx.has("season_filter"):
		season_filter = ctx["season_filter"]

# ---------------------------------------------------------------------------
# Button handlers
# ---------------------------------------------------------------------------

func _on_deck_builder_pressed() -> void:
	push_warning("TCGMainController: Deck Builder is coming in a future phase")

func _on_quickplay_pressed() -> void:
	# Load a default player deck for quickplay (test deck fallback for Phase 5).
	var player_deck: DeckDefinition = load("res://icons_tcg/data/test/test_player_deck.tres")
	if player_deck == null:
		push_warning("TCGMainController: no player deck found for quickplay")
		return

	# Pick a random casual opponent from available season-filtered cards.
	var casual_context: Dictionary = {
		"season_filter": season_filter,
		"mode": "quickplay",
		"player_deck": player_deck,
	}
	# For now, push the bracket selector in quickplay mode so the flow is testable.
	# Full casual match integration comes in a later phase.
	push_warning("TCGMainController: Quickplay will launch directly in a future phase — use Brackets for now")

func _on_brackets_pressed() -> void:
	var bracket_context: Dictionary = {
		"season_filter": season_filter,
		"mode": "bracket",
	}
	GameLayerMgr.push_layer(BRACKET_SELECTOR_PATH, bracket_context)

func _on_back_pressed() -> void:
	GameLayerMgr.pop_layer()
