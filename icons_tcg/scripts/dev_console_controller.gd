## DevConsoleController — the Developer Console, reached from the Mods submenu. A diegetic
## terminal: a scrolling output log above a command line. Typed cheat commands manipulate the
## live autoloads (currency, Campaign tier unlocks, the card collection) so a fresh profile can
## exercise currency- and progression-gated features without grinding.
##
## Commands (case-insensitive):
##   ilovemoney <amount>   — add <amount> doubloons (copper units) to the purse
##   unlock <tier>         — unlock a Campaign bounty tier: odd | rare | exotic | tournament
##   cardcollector         — add 5 copies of every card to the collection (unlocks all cards)
##   opensesame            — unlock everything: all Season 25 bounty tiers, 5 copies of every
##                           card, 1,000,000 doubloons, and the default decks added to your decks
##   help                  — list the available commands
##   clear                 — clear the output log
##
## Hosted as a child of TCGMainController, which shows/hides its menu and listens for
## back_requested; the console never frees itself or touches the parent layer directly.
class_name DevConsoleController
extends PanelContainer

signal back_requested

## Copies of each card granted by `cardcollector` (and by `opensesame`).
const CARD_COLLECTOR_COPIES: int = 5

## Doubloons (copper units) handed out by `opensesame`.
const OPENSESAME_DOUBLOONS: int = 1000000

## Source tag recorded against cards/currency granted from the console.
const SOURCE: String = "dev_console"

## Campaign tiers `unlock` accepts. "common" is always unlocked, so it is not a target here.
const UNLOCKABLE_TIERS: PackedStringArray = ["odd", "rare", "exotic", "tournament"]

## Directory of default decks `opensesame` copies into the player's saved decks. The Exotic group
## holds one of each themed deck; its Tournament twin carries the same names, so this one folder
## grants every unique default deck exactly once.
const DEFAULT_DECKS_DIR: String = "res://shared/data/decks/exotic/"

var _output: RichTextLabel = null
var _input: LineEdit = null

## Reaches StatsMgr through the scene tree rather than its global autoload identifier — see
## TCGMainController::_stats for the cyclic-dependency rationale. The /root/ lookup resolves at
## runtime; StatsMgr is always registered by the time this console is on screen.
func _stats() -> Node:
	return get_node("/root/StatsMgr")

func _ready() -> void:
	MenuStyle.apply_black_background(self)
	_build_ui()
	_print_welcome()

func _build_ui() -> void:
	# Outer margins frame the screen; the top margin clears the ProfileBar overlay.
	var frame: MarginContainer = MarginContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.add_theme_constant_override("margin_left", 48)
	frame.add_theme_constant_override("margin_right", 48)
	frame.add_theme_constant_override("margin_top", 150)
	frame.add_theme_constant_override("margin_bottom", 48)
	add_child(frame)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 18)
	frame.add_child(column)

	var title: Label = Label.new()
	MenuStyle.style_heading(title, "DEVELOPER CONSOLE", 72)
	column.add_child(title)

	# The scrolling output log sits in a bordered dark panel so it reads as a terminal screen.
	var screen: PanelContainer = PanelContainer.new()
	screen.size_flags_vertical = Control.SIZE_EXPAND_FILL
	screen.add_theme_stylebox_override("panel", _make_screen_style())
	column.add_child(screen)

	_output = RichTextLabel.new()
	_output.bbcode_enabled = true
	_output.scroll_active = true
	_output.scroll_following = true
	_output.selection_enabled = true
	_output.focus_mode = Control.FOCUS_NONE
	_output.add_theme_font_override("normal_font", _mono_font())
	_output.add_theme_font_size_override("normal_font_size", 22)
	screen.add_child(_output)

	# Command line: a green prompt glyph beside the input field.
	var input_row: HBoxContainer = HBoxContainer.new()
	input_row.add_theme_constant_override("separation", 10)
	column.add_child(input_row)

	var prompt: Label = Label.new()
	prompt.text = ">"
	prompt.add_theme_font_override("font", _mono_font())
	prompt.add_theme_font_size_override("font_size", 26)
	prompt.add_theme_color_override("font_color", Color("#5CE65C"))
	prompt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	input_row.add_child(prompt)

	_input = LineEdit.new()
	_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input.placeholder_text = "type a command and press Enter (try: help)"
	_input.caret_blink = true
	_input.add_theme_font_override("font", _mono_font())
	_input.add_theme_font_size_override("font_size", 24)
	_input.text_submitted.connect(_on_command_submitted)
	input_row.add_child(_input)

	var back_btn: Button = Button.new()
	back_btn.text = "BACK"
	MenuStyle.style_menu_button(back_btn)
	MenuStyle.style_back_button(back_btn)
	back_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	back_btn.pressed.connect(func() -> void: back_requested.emit())
	column.add_child(back_btn)

	# Identical top bar (profile left, Shop button right) overlaid on top of the menu.
	add_child(ProfileBar.new())

	# Focus the command line so the player can type immediately.
	_input.call_deferred("grab_focus")

## A monospace system font for the terminal look, falling back to the engine default where no
## monospace family is installed.
func _mono_font() -> Font:
	var font: SystemFont = SystemFont.new()
	font.font_names = PackedStringArray(["monospace", "Courier New", "DejaVu Sans Mono"])
	return font

## Dark, green-bordered panel behind the output log.
func _make_screen_style() -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.06, 0.04, 1.0)
	style.border_color = Color(0.2, 0.45, 0.2, 1.0)
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	return style

# ---------------------------------------------------------------------------
# Command handling
# ---------------------------------------------------------------------------

func _on_command_submitted(text: String) -> void:
	var line: String = text.strip_edges()
	_input.clear()
	if not line.is_empty():
		# Echo the command as the player typed it, behind the prompt.
		_echo("[color=#5CE65C]>[/color] %s" % line)
		_run_command(line)
	# Re-grab focus after the submit settles so the player can keep typing and stringing commands
	# without clicking back into the field. Deferred because grabbing focus synchronously inside
	# text_submitted is undone as the LineEdit finishes processing the Enter this same frame.
	_input.call_deferred("grab_focus")

## Keeps the command line continuously focused: if focus is ever lost (e.g. the player clicked
## elsewhere on the console) the next keypress hands focus straight back so they can just type.
func _unhandled_key_input(event: InputEvent) -> void:
	if _input == null or _input.has_focus():
		return
	var key: InputEventKey = event as InputEventKey
	if key != null and key.pressed:
		_input.grab_focus()

func _run_command(line: String) -> void:
	var parts: PackedStringArray = line.split(" ", false)
	var command: String = parts[0].to_lower()
	var args: PackedStringArray = parts.slice(1)
	match command:
		"ilovemoney":
			_cmd_ilovemoney(args)
		"unlock":
			_cmd_unlock(args)
		"cardcollector":
			_cmd_cardcollector()
		"opensesame":
			_cmd_opensesame()
		"help":
			_cmd_help()
		"clear":
			_output.clear()
		_:
			_error("unknown command '%s'. Type 'help' for the command list." % command)

## ilovemoney <amount> — add <amount> doubloons (in copper units) to the purse.
func _cmd_ilovemoney(args: PackedStringArray) -> void:
	if args.is_empty():
		_error("usage: ilovemoney <amount>")
		return
	if not args[0].is_valid_int():
		_error("'%s' is not a whole number." % args[0])
		return
	var amount: int = args[0].to_int()
	CurrencyMgr.add_doubloons(amount)
	var d: Dictionary = CurrencyMgr.get_doubloons_display()
	_success("added %d doubloons. Balance: %d (%dg %ds %dc)." % [
		amount, CurrencyMgr.get_doubloons_raw(), d["gold"], d["silver"], d["copper"]
	])

## unlock <tier> — unlock a Campaign bounty tier (odd | rare | exotic | tournament).
func _cmd_unlock(args: PackedStringArray) -> void:
	if args.is_empty():
		_error("usage: unlock <%s>" % " | ".join(UNLOCKABLE_TIERS))
		return
	var tier: String = args[0].to_lower()
	if tier not in UNLOCKABLE_TIERS:
		_error("'%s' is not an unlockable tier. Choose: %s." % [tier, ", ".join(UNLOCKABLE_TIERS)])
		return
	_stats().unlock_campaign_tier(tier)
	_success("unlocked the %s Campaign bounty tier." % tier.capitalize())

## cardcollector — add 5 copies of every card to the collection, unlocking all cards.
func _cmd_cardcollector() -> void:
	var granted: int = CardCollectionMgr.grant_all_cards(CARD_COLLECTOR_COPIES, SOURCE)
	_success("unlocked all cards: granted %d copies each of %d cards." % [CARD_COLLECTOR_COPIES, granted])

## opensesame — unlock everything: every Season 25 Campaign bounty tier, 5 copies of every card,
## 1,000,000 doubloons, and the default decks added to the player's saved decks. A one-shot
## "give me the whole game" cheat.
func _cmd_opensesame() -> void:
	for tier: String in UNLOCKABLE_TIERS:
		_stats().unlock_campaign_tier(tier)
	var granted: int = CardCollectionMgr.grant_all_cards(CARD_COLLECTOR_COPIES, SOURCE)
	CurrencyMgr.add_doubloons(OPENSESAME_DOUBLOONS)
	var decks_added: int = _grant_default_decks()
	var d: Dictionary = CurrencyMgr.get_doubloons_display()
	_success("unlocked everything: all Campaign tiers, %d copies each of %d cards, %d default decks, +%d doubloons. Balance: %d (%dg %ds %dc)." % [
		CARD_COLLECTOR_COPIES, granted, decks_added, OPENSESAME_DOUBLOONS,
		CurrencyMgr.get_doubloons_raw(), d["gold"], d["silver"], d["copper"]
	])

## Copies every default deck (the Exotic group) into the player's saved decks so opensesame yields
## a ready-to-play deck list. Each deck is duplicated before being handed to DeckMgr — never the
## shared on-disk resource — and DeckMgr replaces any saved deck of the same name. Returns the
## number of decks added.
func _grant_default_decks() -> int:
	var added: int = 0
	for fname: String in DirAccess.get_files_at(DEFAULT_DECKS_DIR):
		if not fname.ends_with(".tres"):
			continue
		var deck: DeckDefinition = load(DEFAULT_DECKS_DIR + fname) as DeckDefinition
		if deck == null:
			continue
		var copy: DeckDefinition = DeckDefinition.new()
		copy.deck_name = deck.deck_name
		copy.card_ids = deck.card_ids.duplicate()
		DeckMgr.save_deck(copy)
		added += 1
	return added

func _cmd_help() -> void:
	_echo("[color=#9AD8FF]Available commands:[/color]")
	_echo("  [color=#FFD24A]ilovemoney[/color] <amount>   add <amount> doubloons to the purse")
	_echo("  [color=#FFD24A]unlock[/color] <tier>         unlock a Campaign tier: odd | rare | exotic | tournament")
	_echo("  [color=#FFD24A]cardcollector[/color]         add 5 copies of every card (unlock all cards)")
	_echo("  [color=#FFD24A]opensesame[/color]            unlock everything (all tiers, all cards, doubloons, default decks)")
	_echo("  [color=#FFD24A]help[/color]                  show this list")
	_echo("  [color=#FFD24A]clear[/color]                 clear the console")

# ---------------------------------------------------------------------------
# Output helpers
# ---------------------------------------------------------------------------

func _print_welcome() -> void:
	_echo("[color=#5CE65C]FestQuest 2027 — Developer Console[/color]")
	_echo("Type [color=#FFD24A]help[/color] for the command list.")
	_echo("")

func _echo(bbcode: String) -> void:
	_output.append_text(bbcode + "\n")

func _success(message: String) -> void:
	_echo("[color=#5CE65C]OK[/color] %s" % message)

func _error(message: String) -> void:
	_echo("[color=#FF6B6B]ERR[/color] %s" % message)
