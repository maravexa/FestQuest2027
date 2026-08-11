## SlotMachineController — post-victory reward slot machine (Campaign only).
##
## Three reels that must match. Each spin: roll a 42% win chance; on a win the
## reels land on a single card pulled from the *defeated AI's deck*, and that card
## is emitted as a reward. The campaign tier sets how many spins the player gets
## and the rarity distribution of any cards won.
##
## Reels start showing a random card from the pool, blur while spinning, then
## finalize left → right with a half-second gap between each — about one second
## per spin.
##
## Driving controller (PostGameController) calls configure() once, then the
## player drives it with the Spin All button. Rewards are surfaced via the
## card_won / finished signals.
class_name SlotMachineController
extends VBoxContainer

## Emitted each time a spin lands a winning match. Carries the won card.
signal card_won(card_def: CardDefinition)

## Emitted once every available spin has been played.
signal finished()

## Per-spin chance that the three reels match and award a card.
const WIN_CHANCE: float = 0.42

## Number of spins granted per campaign tier. Keys are Rarity enum values
## (COMMON=0, ODD=1, RARE=2, EXOTIC=3) written as literals so this stays a valid
## compile-time constant (autoload member access isn't allowed in const exprs).
## TOURNAMENT_TIER (4) sits past the Rarity enum as the Campaign's top tier.
const TIER_SPINS: Dictionary = {
	0: 1,   # COMMON
	1: 2,   # ODD
	2: 3,   # RARE
	3: 5,   # EXOTIC
	4: 10,  # TOURNAMENT
}

## Rarity reward weights per tier, indexed [COMMON, ODD, RARE, EXOTIC] (percent).
## Index order matches the Rarity enum so the rolled index *is* the rarity value.
## Weights are relative — _roll_rarity normalizes by their sum — so a row need not
## total exactly 100.
const TIER_RARITY_WEIGHTS: Dictionary = {
	0: [90, 10, 0, 0],    # COMMON tier
	1: [40, 50, 10, 0],   # ODD tier
	2: [9, 40, 50, 1],    # RARE tier
	3: [0, 25, 50, 25],   # EXOTIC tier
	4: [0, 25, 25, 50],   # TOURNAMENT tier
}

## Campaign tier id for the Tournament — one past the Rarity enum (COMMON..EXOTIC = 0..3).
## Used as the key into TIER_SPINS / TIER_RARITY_WEIGHTS for Tournament matches.
const TOURNAMENT_TIER: int = 4

## Animation timing.
const SPIN_LEADIN: float = 0.3    # all reels blur+cycle before the first reveal
const REVEAL_GAP: float = 0.5     # delay between each reel finalizing
const CYCLE_INTERVAL: float = 0.06
const BLUR_STRENGTH: float = 4.0

const REEL_SIZE: Vector2 = Vector2(120, 168)
const _NEUTRAL_BORDER: Color = Color("#444466")
const _WIN_BORDER: Color = Color("#FFD24A")

# Cards from the defeated AI deck — the only source for reel images and rewards.
var _pool: Array[CardDefinition] = []

## The bounty season this payout is scoped to (a Constants.Season), or -1 for unscoped. Set by
## configure(); see _season_scoped for what it gates.
var _season: int = -1
var _tier: int = Constants.Rarity.COMMON
var _spins_remaining: int = 0
var _spinning: bool = false

## Armed for a Tournament win: the first spin is forced to land a random Exotic Icon (the reward
## that unlocks that Icon in the shop). Consumed after the first spin so later spins roll normally.
var _guarantee_exotic_icon: bool = false

# Per-reel node bundles: {panel, bg, tex, mat, name, style}
var _reels: Array[Dictionary] = []
var _reel_spinning: Array[bool] = [false, false, false]

var _spin_button: Button = null
var _status_label: Label = null
var _cycle_timer: Timer = null
var _blur_shader: Shader = null

func _ready() -> void:
	_blur_shader = load("res://icons_tcg/ui/slot_reel_blur.gdshader") as Shader
	_build_ui()
	_cycle_timer = Timer.new()
	_cycle_timer.wait_time = CYCLE_INTERVAL
	_cycle_timer.one_shot = false
	_cycle_timer.timeout.connect(_on_cycle_tick)
	add_child(_cycle_timer)
	_cycle_timer.start()

func _build_ui() -> void:
	add_theme_constant_override("separation", 10)

	var header: Label = Label.new()
	header.text = "Spoils of War — Slot Machine"
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.add_theme_font_size_override("font_size", 16)
	header.add_theme_color_override("font_color", Color("#FFD24A"))
	add_child(header)

	# Reel row.
	var reel_row: HBoxContainer = HBoxContainer.new()
	reel_row.alignment = BoxContainer.ALIGNMENT_CENTER
	reel_row.add_theme_constant_override("separation", 12)
	add_child(reel_row)

	for i: int in range(3):
		var reel: Dictionary = _build_reel()
		reel_row.add_child(reel["panel"])
		_reels.append(reel)

	# Spin button.
	_spin_button = Button.new()
	_spin_button.text = "Spin All"
	_spin_button.custom_minimum_size = Vector2(160, 40)
	_spin_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_spin_button.pressed.connect(_on_spin_all_pressed)
	_style_spin_button()
	add_child(_spin_button)

	_status_label = Label.new()
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.add_theme_font_size_override("font_size", 12)
	_status_label.add_theme_color_override("font_color", Color(0.8, 0.8, 0.85))
	add_child(_status_label)

func _build_reel() -> Dictionary:
	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = REEL_SIZE
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color("#0E0E16")
	style.set_border_width_all(3)
	style.border_color = _NEUTRAL_BORDER
	style.set_corner_radius_all(6)
	panel.add_theme_stylebox_override("panel", style)

	# Non-container root so the layered children can use anchors freely.
	var root: Control = Control.new()
	root.clip_contents = true
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_child(root)

	var bg: ColorRect = ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color("#222233")
	root.add_child(bg)

	var tex: TextureRect = TextureRect.new()
	tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = _blur_shader
	mat.set_shader_parameter("blur_amount", 0.0)
	tex.material = mat
	root.add_child(tex)

	var name_label: Label = Label.new()
	name_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	name_label.offset_top = -22.0
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.add_theme_font_size_override("font_size", 10)
	name_label.add_theme_color_override("font_color", Color.WHITE)
	name_label.add_theme_constant_override("outline_size", 3)
	name_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	root.add_child(name_label)

	return {"panel": panel, "bg": bg, "tex": tex, "mat": mat, "name": name_label, "style": style}

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Loads the defeated AI's deck cards and the campaign tier, resets the reels,
## and arms the Spin All button. Call once before the player interacts.
func configure(opponent_cards: Array, tier: int, season: int = -1) -> void:
	# `season` scopes every reward to the bounty's own season: an S25 bounty pays out S25 cards, an
	# S26 bounty S26 cards. -1 means "unscoped" (a non-campaign caller), which keeps the old
	# catalogue-wide behaviour.
	_season = season
	_pool.clear()
	for c: Variant in opponent_cards:
		var card: CardDefinition = c as CardDefinition
		if card != null:
			_pool.append(card)
	_pool = _season_scoped(_pool)
	_tier = tier
	_spins_remaining = int(TIER_SPINS.get(tier, 1))
	# Winning a tournament guarantees one random Exotic Icon on the first spin.
	_guarantee_exotic_icon = tier == TOURNAMENT_TIER

	# Seed each reel with a random card so it looks like a primed machine.
	for i: int in range(3):
		_set_reel_card(i, _random_pool_card(), false, false)

	if _pool.is_empty():
		_spin_button.disabled = true
		_spin_button.text = "No Spoils"
	else:
		_spin_button.disabled = false
	_update_status()

# ---------------------------------------------------------------------------
# Spin loop
# ---------------------------------------------------------------------------

func _on_spin_all_pressed() -> void:
	if _spinning or _spins_remaining <= 0 or _pool.is_empty():
		return
	_spinning = true
	_spin_button.disabled = true
	while _spins_remaining > 0:
		await _do_spin()
		_spins_remaining -= 1
		_update_status()
	_spinning = false
	_spin_button.text = "All Spins Used"
	finished.emit()

## Runs one spin: blur all reels, then finalize them left → right. Returns when
## the spin's animation has fully resolved.
func _do_spin() -> void:
	# A tournament win guarantees the very first spin lands a random Exotic Icon (drawn from the
	# whole catalogue, not the defeated deck). The flag is consumed so later spins roll normally.
	var forced_def: CardDefinition = null
	if _guarantee_exotic_icon:
		_guarantee_exotic_icon = false
		forced_def = _random_exotic_icon()
	var win: bool = forced_def != null or (randf() < WIN_CHANCE and not _pool.is_empty())
	var reel_defs: Array[CardDefinition] = [null, null, null]
	var win_def: CardDefinition = null
	if win:
		win_def = forced_def if forced_def != null else _pick_card_of_rarity(_roll_rarity())
		reel_defs = [win_def, win_def, win_def]
	else:
		reel_defs = _losing_reel_defs()

	# Start all reels spinning (blurred + cycling).
	for i: int in range(3):
		_reel_spinning[i] = true
		_set_blur(i, true)
		_set_reel_border(i, _NEUTRAL_BORDER)
	await _wait(SPIN_LEADIN)

	# Finalize left → right with a gap between each.
	for i: int in range(3):
		_finalize_reel(i, reel_defs[i])
		if i < 2:
			await _wait(REVEAL_GAP)

	if win and win_def != null:
		await _flash_win(win_def)
		card_won.emit(win_def)

func _finalize_reel(index: int, card: CardDefinition) -> void:
	_reel_spinning[index] = false
	_set_blur(index, false)
	_set_reel_card(index, card, false, true)

## Picks three reel cards for a losing spin, avoiding an accidental 3-way match.
func _losing_reel_defs() -> Array[CardDefinition]:
	var a: CardDefinition = _random_pool_card()
	var b: CardDefinition = _random_pool_card()
	var c: CardDefinition = _random_pool_card()
	# If the pool has variety, make sure they are not all identical (which would
	# read as a win the player didn't earn).
	if _distinct_pool_count() > 1:
		var guard: int = 0
		while b == a and guard < 16:
			b = _random_pool_card()
			guard += 1
		guard = 0
		while (c == a and c == b) and guard < 16:
			c = _random_pool_card()
			guard += 1
	var defs: Array[CardDefinition] = [a, b, c]
	return defs

# ---------------------------------------------------------------------------
# Reel rendering
# ---------------------------------------------------------------------------

func _on_cycle_tick() -> void:
	for i: int in range(3):
		if _reel_spinning[i]:
			_set_reel_card(i, _random_pool_card(), true, false)

## Sets a reel's artwork/fallback color. blurred toggles the blur shader;
## show_name controls the caption (hidden while spinning).
func _set_reel_card(index: int, card: CardDefinition, blurred: bool, show_name: bool) -> void:
	if index < 0 or index >= _reels.size():
		return
	var reel: Dictionary = _reels[index]
	var tex: TextureRect = reel["tex"]
	var bg: ColorRect = reel["bg"]
	var name_label: Label = reel["name"]
	var texture: Texture2D = null
	if card != null:
		texture = CardDatabase.get_card_texture(card.id)
		bg.color = _fallback_color(card)
	tex.texture = texture
	tex.visible = texture != null
	name_label.text = card.card_name if (card != null and show_name) else ""
	# A settled reel borders its card in the rarity color (bronze/silver/gold/purple);
	# while blurred-and-cycling it stays neutral, since the image is a passing blur.
	if card != null and not blurred:
		_set_reel_border(index, _rarity_border(card))
	elif blurred:
		_set_reel_border(index, _NEUTRAL_BORDER)
	_set_blur(index, blurred)

func _set_blur(index: int, blurred: bool) -> void:
	var mat: ShaderMaterial = _reels[index]["mat"]
	mat.set_shader_parameter("blur_amount", BLUR_STRENGTH if blurred else 0.0)

func _set_reel_border(index: int, color: Color) -> void:
	var style: StyleBoxFlat = _reels[index]["style"]
	style.border_color = color

## The rarity color used to border a settled reel/reward: bronze (Common), silver (Odd),
## gold (Rare), purple (Exotic).
func _rarity_border(card: CardDefinition) -> Color:
	return Constants.RARITY_COLORS.get(card.rarity, _NEUTRAL_BORDER)

## Flashes the matched reels gold, then settles them back to the won card's rarity color.
func _flash_win(win_def: CardDefinition) -> void:
	for i: int in range(3):
		_set_reel_border(i, _WIN_BORDER)
	await _wait(0.45)
	var settled: Color = _rarity_border(win_def)
	for i: int in range(3):
		_set_reel_border(i, settled)

# ---------------------------------------------------------------------------
# Reward rolls
# ---------------------------------------------------------------------------

## Rolls a reward rarity from the current tier's weight table. Returns a Rarity
## enum value (the table index maps directly onto the enum).
func _roll_rarity() -> int:
	var weights: Array = TIER_RARITY_WEIGHTS.get(_tier, [100, 0, 0, 0])
	var total: int = 0
	for w: int in weights:
		total += w
	if total <= 0:
		return Constants.Rarity.COMMON
	var roll: int = randi() % total
	var acc: int = 0
	for idx: int in range(weights.size()):
		acc += int(weights[idx])
		if roll < acc:
			return idx
	return Constants.Rarity.COMMON

## Returns a card of the requested rarity from the defeated deck. If the deck has
## none of that rarity, the reward still comes from the deck (any card), so the
## player always wins "a card from the deck they defeated".
func _pick_card_of_rarity(rarity: int) -> CardDefinition:
	var matches: Array[CardDefinition] = []
	for card: CardDefinition in _pool:
		if int(card.rarity) == rarity:
			matches.append(card)
	if matches.is_empty():
		return _random_pool_card()
	return matches[randi() % matches.size()]

func _random_pool_card() -> CardDefinition:
	if _pool.is_empty():
		return null
	return _pool[randi() % _pool.size()]

## A random Exotic Icon from THIS SEASON's catalogue, preferring ones the player doesn't own yet so
## a tournament reward keeps expanding the collection. Returns null if the season defines no Exotic
## Icons. Independent of the defeated deck — the guaranteed tournament reward isn't drawn from it.
##
## The season scope is the whole point: this used to walk the entire catalogue, so winning the
## SEASON 25 Tournament could hand out a Season 26 Exotic Icon — a card from a season the player may
## not have reached, arriving through a door that was never meant to open it.
func _random_exotic_icon() -> CardDefinition:
	var all_icons: Array[CardDefinition] = []
	var unowned: Array[CardDefinition] = []
	for card: CardDefinition in CardDatabase.get_all_cards():
		if card.rarity == Constants.Rarity.EXOTIC and card.card_class == Constants.CardClass.ICON:
			if not _in_season(card):
				continue
			all_icons.append(card)
			if not CardCollectionMgr.has_card(card.id):
				unowned.append(card)
	var icon_pool: Array[CardDefinition] = unowned if not unowned.is_empty() else all_icons
	if icon_pool.is_empty():
		return null
	return icon_pool[randi() % icon_pool.size()]

## True when `card` belongs to the payout's season — or always, when unscoped.
func _in_season(card: CardDefinition) -> bool:
	return _season < 0 or int(card.season) == _season

## `cards` narrowed to the payout's season. Falls back to the unfiltered list when the filter would
## empty it: a deck that somehow holds no card of its own season (a hand-authored mix, a mod pack)
## should still pay out something rather than turning the machine into "No Spoils".
func _season_scoped(cards: Array[CardDefinition]) -> Array[CardDefinition]:
	if _season < 0:
		return cards
	var scoped: Array[CardDefinition] = []
	for card: CardDefinition in cards:
		if _in_season(card):
			scoped.append(card)
	return scoped if not scoped.is_empty() else cards

func _distinct_pool_count() -> int:
	var ids: Dictionary = {}
	for card: CardDefinition in _pool:
		ids[card.id] = true
	return ids.size()

func _fallback_color(card: CardDefinition) -> Color:
	# Tint the bare reel with the card's rarity color so art-less decks still
	# read as distinct cards.
	var base: Color = Constants.RARITY_COLORS.get(card.rarity, Color("#222233"))
	return base.darkened(0.45)

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _update_status() -> void:
	if _pool.is_empty():
		_status_label.text = "The defeated deck left no spoils to spin for."
		return
	if _spins_remaining > 0:
		_status_label.text = "Spins remaining: %d" % _spins_remaining
	else:
		_status_label.text = "Out of spins."

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout

func _style_spin_button() -> void:
	var normal: StyleBoxFlat = StyleBoxFlat.new()
	normal.bg_color = Color("#2E7D32")
	normal.set_corner_radius_all(6)
	normal.set_content_margin_all(6)
	var hover: StyleBoxFlat = normal.duplicate()
	hover.bg_color = Color("#3C9A40")
	var pressed: StyleBoxFlat = normal.duplicate()
	pressed.bg_color = Color("#1F5E22")
	var disabled: StyleBoxFlat = normal.duplicate()
	disabled.bg_color = Color("#3A3A44")
	_spin_button.add_theme_stylebox_override("normal", normal)
	_spin_button.add_theme_stylebox_override("hover", hover)
	_spin_button.add_theme_stylebox_override("pressed", pressed)
	_spin_button.add_theme_stylebox_override("disabled", disabled)
	_spin_button.add_theme_color_override("font_color", Color.WHITE)
	_spin_button.add_theme_color_override("font_hover_color", Color.WHITE)
	_spin_button.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.5))
