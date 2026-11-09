## SlotMachineController — post-victory reward slot machine (Campaign only).
##
## Three reels that must match. Each spin rolls TIER_WIN_CHANCE (25% on the graded tiers, 50% on
## Tournament); a winning spin then pays out one of three things — 80% a card of the tier's own
## rarity, 10% a collectable gallery unlock, 10% the tier's "adjacent" slot (a neighbouring rarity,
## or the jackpot at the top of the ladder). Cards come from the *defeated AI's deck*; collectables
## and the jackpot do not. The campaign tier sets how many spins the player gets and which of those
## outcome rows applies.
##
## Each spin is exactly four authored seconds: one second with every reel cycling, two seconds to
## lock the three faces from left to right, then one second holding the completed result.
##
## Driving controller (PostGameController) calls configure() once, then the
## player drives it with the Spin All button. Rewards are surfaced via the
## card_won / finished signals.
class_name SlotMachineController
extends VBoxContainer

## Emitted each time a spin lands a winning match on a CARD. Carries the won card.
signal card_won(card_def: CardDefinition)
## Emitted when a winning spin pays a collectable instead of a card. Carries the gallery art path
## (the `res://` path ConceptArtLibrary uses as an item's identity), or &"" if every collectable is
## already unlocked — the caller decides what to show for a duplicate.
signal collectable_won(art_path: String)
## Emitted when a winning spin pays the jackpot. Carries the doubloons already credited.
signal jackpot_won(doubloons: int)

## Emitted as each reel finishes locking, after its settled face has been painted. Alternate reward
## presenters use the second lock for pair feedback without changing the machine's reward rules.
signal reel_settled(index: int)

## Emitted whenever the available-spin count changes, including initial configuration and a
## rejected custom attempt being restored for Retry.
signal spins_changed(remaining: int)

## Emitted once every available spin has been played.
signal finished()

## Per-spin chance that the three reels match and award SOMETHING, by campaign tier. Tournament
## pays out twice as often as the graded tiers — it costs a whole bracket to reach, and its ten
## spins are the run's payoff. Keys match TIER_SPINS (Rarity 0-3, plus TOURNAMENT_TIER = 4).
const TIER_WIN_CHANCE: Dictionary = {
	0: 0.25,  # COMMON
	1: 0.25,  # ODD
	2: 0.25,  # RARE
	3: 0.25,  # EXOTIC
	4: 0.50,  # TOURNAMENT
}
## Fallback for a caller with no recognised tier (non-campaign entry points).
const DEFAULT_WIN_CHANCE: float = 0.25

# ---------------------------------------------------------------------------
# Winning-spin outcome table
# ---------------------------------------------------------------------------
# A spin that wins pays out ONE of three things. On the four graded tiers the split is:
#   80%  a card of the tier's OWN rarity
#   10%  a collectable (a gallery art unlock — see StatsMgr.unlock_collectable)
#   10%  the "adjacent" slot, which is what differs per tier (ADJACENT_OUTCOMES below)
# TOURNAMENT is the exception: it pays no collectables at all (TIER_COLLECTABLE), so its whole
# 20% remainder is jackpot — 80% Exotic / 20% jackpot. Gallery art is a consolation prize for the
# graded ladder; the run that costs a full bracket pays only cards and coin.
## Chance a winning spin pays the tier's own rarity.
const OUTCOME_SAME_TIER: float = 0.80
## Chance a winning spin pays a collectable, on any tier not listed in TIER_COLLECTABLE.
const OUTCOME_COLLECTABLE: float = 0.10

## Per-tier override of OUTCOME_COLLECTABLE. Only Tournament appears here, at zero.
const TIER_COLLECTABLE: Dictionary = {4: 0.0}

## Chance a winning spin at `tier` pays a collectable. Whatever this does NOT claim falls through
## to that tier's ADJACENT_OUTCOMES rows, which is why the two tables have to be read together —
## the campaign poster advertises both through this same accessor.
static func collectable_chance(tier: int) -> float:
	return float(TIER_COLLECTABLE.get(tier, OUTCOME_COLLECTABLE))

## What the remainder past the own-rarity and collectable bands pays, per tier, as
## [weight, kind, value] rows whose weights are percentage points out of the whole 100.
##   kind "rarity"  → a card of Rarity `value`
##   kind "jackpot" → JACKPOT_DOUBLOONS
## Each row must sum to exactly the remainder its tier leaves — 10 for the graded tiers, 20 for
## Tournament, which spends no points on a collectable.
## COMMON has only one neighbour so it spends the whole 10 there; the graded middle tiers split
## 5/5 between their two neighbours; EXOTIC's upward neighbour is the jackpot rather than a rarity
## that does not exist; TOURNAMENT sits above the ladder entirely and is all jackpot.
const ADJACENT_OUTCOMES: Dictionary = {
	0: [[10, "rarity", 1]],                          # COMMON  → 10% ODD
	1: [[5, "rarity", 0], [5, "rarity", 2]],         # ODD     → 5% COMMON, 5% RARE
	2: [[5, "rarity", 1], [5, "rarity", 3]],         # RARE    → 5% ODD, 5% EXOTIC
	3: [[5, "rarity", 2], [5, "jackpot", 0]],        # EXOTIC  → 5% RARE, 5% JACKPOT
	4: [[20, "jackpot", 0]],                         # TOURNAMENT → 20% JACKPOT (no collectable)
}

## Doubloons paid by a jackpot outcome.
const JACKPOT_DOUBLOONS: int = 1000

## Chance the Tournament bounty's Exotic Icon is still guaranteed to a champion who came up
## through the LOSERS bracket. An undefeated Winners-bracket run is guaranteed it outright.
const LOSERS_BRACKET_GUARANTEE: float = 0.5

## The rarity a tier's "own rarity" card reward draws from. Identity for the graded tiers;
## Tournament is not a rarity, so it pays Exotic — the tier it sits above.
const TIER_OWN_RARITY: Dictionary = {0: 0, 1: 1, 2: 2, 3: 3, 4: 3}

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

## Campaign tier id for the Tournament — one past the Rarity enum (COMMON..EXOTIC = 0..3).
## Used as the key into TIER_SPINS / TIER_WIN_CHANCE / ADJACENT_OUTCOMES for Tournament matches.
const TOURNAMENT_TIER: int = 4

## Animation timing. The first face locks after SPIN_DURATION, the next two one second apart; the
## final face lands at three seconds and RESULT_HOLD completes the four-second default spin.
const SPIN_DURATION: float = 1.0
const LOCK_DURATION: float = 2.0
const REVEAL_GAP: float = LOCK_DURATION / 2.0
const RESULT_HOLD: float = 1.0
const WIN_FLASH_DURATION: float = 0.45
const CYCLE_INTERVAL: float = 0.06
const BLUR_STRENGTH: float = 4.0

## Theme context for the machine's own text, so a per-layer UITextStyle can override it.
const TEXT_CONTEXT: StringName = &"tcg_play"

## Spoils use the same authored square focus crop as profile pictures and battle-board flashes.
const REEL_SIZE: Vector2 = Vector2(168, 168)
## Ceiling on the reel scale for the full-screen post-game victory screen (see PostGameController,
## which fits BOTH axes and clamps to this). Raised from 1.7 when the post-game screen went tabbed:
## the machine then owned the whole width instead of a third of it, and a cap tuned for a third left
## the reels floating in a screen of empty felt. The real bound is the two-axis fit — height binds
## first on any ordinary window — so this only stops a very tall window inflating the reels past the
## point where the art holds up.
const REEL_SCALE_FULL: float = 3.2

## The machine's full height at reel_scale 1.0, in canvas px: the fixed-height spins caption, the
## reel row, their VBox gap, and — unless `with_spin_button` says otherwise — the spin button.
##
## Mirrors exactly what _apply_reel_scale() sizes, and exists so a host can fit the machine to a
## known height budget INSTEAD OF discovering after layout that it did not fit. The post-game
## screen clips its body, so an overflow there is silent.
##
## `with_spin_button` must match the host's `show_spin_button`. A host that drives the spin from its
## own control (the post-game action bar) leaves no button here, and counting one anyway overstates
## the machine's height by a whole touch-floored button — which under-scales the reels and leaves
## exactly the band of empty felt the caller was trying to fill.
static func natural_height(with_spin_button: bool = true) -> float:
	var spin_h: float = float(UITouch.button_height(40)) + 10.0 if with_spin_button else 0.0
	return STATUS_ROW_H + 10.0 + REEL_SIZE.y + spin_h

## The machine's full width at reel_scale 1.0: three reels and the gaps between them. The fixed
## caption now sits above them, freeing the old pair of side gutters for substantially larger
## squares while keeping the reels centred.
static func natural_width() -> float:
	return REEL_SIZE.x * 3.0 + 24.0

## Fixed caption height at scale 1.0. Its short, unwrapped token cannot alter machine geometry as
## the count changes, so the host's fit remains stable throughout a spin sequence.
const STATUS_ROW_H: float = 30.0
const _NEUTRAL_BORDER: Color = Color("#444466")
const _WIN_BORDER: Color = Color("#FFD24A")

## Reel-border colours for the two outcomes that pay no card, and so have no rarity colour to
## settle on: a gallery-art unlock borders white, a jackpot borders Tournament red. The campaign
## poster advertises both by the same colours with no word attached
## (CampaignMainController.COLLECTABLE_COLOR / JACKPOT_COLOR) — keep the two pairs in step.
const COLLECTABLE_BORDER: Color = Color.WHITE

## Tile background behind the collectable-win face. Concept art has no authored focus, so it uses
## the centered identity square crop; this fill is only seen before its texture resolves.
const CONCEPT_FALLBACK_BG: Color = Color("#1A1A26")
const JACKPOT_BORDER: Color = Color("#C0392B")

# Cards from the defeated AI deck — the only source for reel images and rewards. Gallery art appears
# on the reels for exactly one outcome: a collectable win, which lands the piece it just unlocked.
var _pool: Array[CardDefinition] = []

## The bounty season this payout is scoped to (a Constants.Season), or -1 for unscoped. Set by
## configure(); see _season_scoped for what it gates.
var _season: int = -1
var _tier: int = Constants.Rarity.COMMON
var _spins_remaining: int = 0
var _spinning: bool = false
## True once configure() has run. Until then the pool and the spin count are both meaningless, and
## the caption says so rather than reporting a zero it does not actually know yet.
var reward_game_id := "icons_and_minions"
var _configured: bool = false
## Optional host guard for rewards bound to an initiating profile.
var payout_guard: Callable = Callable()
## Optional host eligibility filters. Unset preserves the standard Campaign reward pools.
var reward_card_filter: Callable = Callable()
var reward_art_filter: Callable = Callable()
## Alternate rulesets may supply their own three faces and optional winning card, while sharing
## the reel animation. Unset leaves Campaign tables, RNG ordering and guarantees unchanged.
var custom_spin_provider: Callable = Callable()
## Optional mode-specific frame schedules; omitted keeps other games unchanged.
var spin_timing_profile: Dictionary = {}
var spin_audio_cue: Callable = Callable()
var _spin_mode := "all"
var _reel_audio_generation := 0

func _timing_frames(mode: String) -> Array:
	return spin_timing_profile.get(mode, [])

func spin_once() -> void:
	await _run_spins(false)

func _loop_reel_audio(generation: int) -> void:
	while generation == _reel_audio_generation and is_inside_tree():
		await _wait(6.0 / 21.0)
		if generation == _reel_audio_generation and is_inside_tree():
			_play_spin_cue("reel_loop")

func _play_spin_cue(cue: String) -> void:
	if spin_audio_cue.is_valid():
		spin_audio_cue.call(cue)

var spin_count_override: int = -1
var reward_card_texture: Callable = Callable()
var reward_card_color: Callable = Callable()
## Optional decorative faces for each reel, e.g. symbols beside a card reward.
var reel_face_provider: Callable = Callable()
## Optional fixed caption for hosts with a daily or single-reveal flow.
var status_text_override := ""
## Optional live caption. Evaluated whenever machine state is repainted so alternate reward
## sources can show a currency balance that their atomic spin provider just changed.
var status_text_provider: Callable = Callable()
## Optional overlay parent for the caption. A full-screen host can float it above independently
## centred reels instead of letting the caption participate in this VBox's layout.
var status_overlay_host: Control = null
var _custom_spin_failed := false

## Armed for a Tournament win: the first spin is forced to land a random Exotic Icon (the reward
## that unlocks that Icon in the shop). Consumed after the first spin so later spins roll normally.
## Armed for a Tournament win: one spin is forced to land the bounty poster's Exotic Icon.
## Clearing through the WINNERS bracket arms it outright; coming up through the LOSERS bracket
## arms it only half the time (see LOSERS_BRACKET_GUARANTEE) — the undefeated run is worth more.
var _guarantee_bounty_icon: bool = false

## The Exotic Icon the Tournament bounty poster advertised, guaranteed to the champion.
var _bounty_card_id: StringName = &""

# Per-reel node bundles: {panel, bg, tex, mat, name, style}
var _reels: Array[Dictionary] = []
var _reel_spinning: Array[bool] = [false, false, false]

var _spin_button: Button = null

## Set FALSE by a host that already supplies the heading — the post-game screen's "SPOILS OF WAR"
## column header would otherwise be printed twice. Read by _build_ui(), so it must be assigned
## BEFORE the machine enters the tree.
var show_header: bool = true
## Set FALSE by a host that drives the spin from its OWN control — the post-game screen's action
## bar is a single button that reads SPIN ALL until the spins are gone and CONTINUE after, so a
## second spin button inside the machine is both redundant and skippable (pressing Continue past
## unspent spins was the accident this removed). Read by _build_ui(): assign BEFORE entering the
## tree. The host then drives the machine through spin_all() / has_spins_remaining().
var show_spin_button: bool = true
## Uniform scale on the reel tiles, the spin button and this machine's own text. 1.0 is the
## authored compact size; the full-screen victory screen runs its centre column at REEL_SCALE_FULL
## so the reels fill the third of the screen they now own instead of floating in it.
var reel_scale: float = 1.0

var _status_label: Label = null
var _header_label: Label = null
var _reel_row: HBoxContainer = null
## Holds and centres the reel row.
var _machine_row: HBoxContainer = null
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
	# Skipped when the host prints its own heading above the machine (the post-game screen's
	# "SPOILS OF WAR" column header would otherwise be said twice).
	if show_header:
		_header_label = Label.new()
		_header_label.text = "Spoils of War — Slot Machine"
		_header_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		add_child(_header_label)

	# A fixed-height, unwrapped caption above the reels. Moving it out of the reel row frees both
	# 110px side gutters, letting the square art consume much more of the Spoils tab vertically.
	_status_label = Label.new()
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	if is_instance_valid(status_overlay_host):
		status_overlay_host.add_child(_status_label)
		_status_label.set_anchors_preset(Control.PRESET_CENTER)
	else:
		add_child(_status_label)

	_machine_row = HBoxContainer.new()
	_machine_row.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(_machine_row)

	_reel_row = HBoxContainer.new()
	_reel_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_machine_row.add_child(_reel_row)

	for i: int in range(3):
		var reel: Dictionary = _build_reel()
		_reel_row.add_child(reel["panel"])
		_reels.append(reel)

	# Spin button. Built even when hidden: _apply_reel_scale, configure() and the spin loop all
	# style/label it, and letting them run against a null would fork every one of those paths.
	_spin_button = Button.new()
	_spin_button.text = "Spin All"
	_spin_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_spin_button.pressed.connect(_on_spin_all_pressed)
	_spin_button.visible = show_spin_button
	_style_spin_button()
	add_child(_spin_button)

	_apply_reel_scale()
	# Paint the caption immediately. configure() also calls _update_status(), but a host is free to
	# configure the machine BEFORE it enters the tree — at which point _status_label does not exist
	# yet and that call is lost, leaving the line blank until the first spin repainted it. Running it
	# here means the count is on screen from the first frame however the host orders its calls.
	_update_status()


## Rescales the machine to a new tile scale. Safe to call at any time — it only resizes and
## re-styles the nodes already built, so a mid-spin window resize does not disturb the reels'
## contents. The post-game screen calls this whenever the window (and so its centre column) changes
## width.
func set_reel_scale(p_scale: float) -> void:
	var next: float = maxf(p_scale, 0.5)
	if is_equal_approx(next, reel_scale) and not _reels.is_empty():
		return
	reel_scale = next
	_apply_reel_scale()


## Pushes `reel_scale` onto every sized/styled node. Split out of _build_ui() so the same code
## path serves the initial build and every later rescale.
func _apply_reel_scale() -> void:
	add_theme_constant_override("separation", roundi(10.0 * reel_scale))
	if _reel_row != null:
		_reel_row.add_theme_constant_override("separation", roundi(12.0 * reel_scale))
	if _machine_row != null:
		_machine_row.add_theme_constant_override("separation", roundi(12.0 * reel_scale))
	if _header_label != null:
		UITextStandard.attach(_header_label, UITextStandard.Role.HEADER,
			{"context": TEXT_CONTEXT, "color": Color("#FFD24A"), "scale": reel_scale})
	for reel: Dictionary in _reels:
		var panel: Control = reel["panel"]
		panel.custom_minimum_size = REEL_SIZE * reel_scale
		var star: Label = reel["upgrade_star"]
		star.offset_left = -38.0 * reel_scale; star.offset_top = -38.0 * reel_scale
		star.offset_right = -4.0 * reel_scale; star.offset_bottom = -4.0 * reel_scale
		star.add_theme_font_size_override("font_size", roundi(28*reel_scale))
		var name_label: Label = reel["name"]
		name_label.offset_top = -22.0 * reel_scale
		name_label.offset_right = -42.0 * reel_scale if star.visible else 0.0
		UITextStandard.attach(name_label, UITextStandard.Role.CAPTION,
			{"context": TEXT_CONTEXT, "color": Color.WHITE, "outlined": true, "scale": reel_scale})
	if _spin_button != null:
		_spin_button.custom_minimum_size = Vector2(160.0, UITouch.button_height(40)) * reel_scale
		UITextStandard.attach(_spin_button, UITextStandard.Role.HEADER,
			{"context": TEXT_CONTEXT, "keep_color": true, "scale": reel_scale})
	if _status_label != null:
		_status_label.custom_minimum_size = Vector2(0.0, STATUS_ROW_H * reel_scale)
		UITextStandard.attach(_status_label, UITextStandard.Role.HEADER,
			{"context": TEXT_CONTEXT, "color": Color("#FFD24A"), "scale": reel_scale})

func _build_reel() -> Dictionary:
	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = REEL_SIZE * reel_scale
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
	# The texture assigned below is already an exact square AtlasTexture; scale that crop to the reel.
	tex.stretch_mode = TextureRect.STRETCH_SCALE
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = _blur_shader
	mat.set_shader_parameter("blur_amount", 0.0)
	tex.material = mat
	root.add_child(tex)

	var name_label: Label = Label.new()
	name_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	name_label.clip_text = true
	# Size, caption font and vertical offset all come from _apply_reel_scale().
	root.add_child(name_label)

	var star := Label.new()
	star.name = "UpgradeStar"
	star.text = "★"
	star.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	star.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	star.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	star.mouse_filter = Control.MOUSE_FILTER_IGNORE
	star.add_theme_color_override("font_color", Color("ffd75a"))
	star.add_theme_color_override("font_outline_color", Color.BLACK)
	star.add_theme_constant_override("outline_size", 3)
	star.hide()
	root.add_child(star)
	return {"panel": panel, "bg": bg, "tex": tex, "mat": mat, "name": name_label, "style": style, "upgrade_star": star}

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Loads the defeated AI's deck cards and the campaign tier, resets the reels,
## and arms the Spin All button. Call once before the player interacts.
## `bounty_card_id` is the Exotic Icon the Tournament poster advertised, and `through_losers` says
## whether the champion came up through the Losers bracket. Both are ignored outside Tournament.
func configure(
	opponent_cards: Array,
	tier: int,
	season: int = -1,
	bounty_card_id: StringName = &"",
	through_losers: bool = false
) -> void:
	# `season` scopes every reward to the bounty's own season: an S25 bounty pays out S25 cards, an
	# S26 bounty S26 cards. -1 means "unscoped" (a non-campaign caller), which keeps the old
	# catalogue-wide behaviour.
	_season = season
	_bounty_card_id = bounty_card_id
	_configured = true
	_pool.clear()
	for c: Variant in opponent_cards:
		var card: CardDefinition = c as CardDefinition
		if card != null:
			_pool.append(card)
	_pool = _season_scoped(_pool)
	_tier = tier
	_spins_remaining = spin_count_override if spin_count_override >= 0 else int(TIER_SPINS.get(tier, 1))
	# Clearing the Tournament guarantees the bounty's own Exotic Icon — outright for an undefeated
	# (Winners-bracket) run, on a coin flip for a champion who lost once and came back up through
	# the Losers bracket. A failed coin flip leaves the machine rolling normally, so the Icon is
	# still reachable through an ordinary Exotic-rarity win; it just is not promised.
	_guarantee_bounty_icon = false
	if tier == TOURNAMENT_TIER and not custom_spin_provider.is_valid():
		_guarantee_bounty_icon = (not through_losers) or randf() < LOSERS_BRACKET_GUARANTEE

	# Seed each reel with a random card so it looks like a primed machine.
	for i: int in range(3):
		if reel_face_provider.is_valid():
			_set_reel_face(i, reel_face_provider.call(i), false, true)
		else:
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

## True while this machine still owes the player at least one spin it can actually run. The
## post-game action bar reads it to decide whether its one button says SPIN ALL or CONTINUE.
func show_faces(faces: Array) -> void:
	if faces.size() != 3 or _spinning:
		return
	for index in 3:
		_finalize_reel(index, faces[index], true)


func has_spins_remaining() -> bool:
	return _spins_remaining > 0 and not _pool.is_empty()

## True while a spin sequence is mid-flight (the reels are moving).
func is_spinning() -> bool:
	return _spinning

## Re-reads an alternate reward source's live caption after a presentation milestone such as a
## reel settlement. Currency may already be durably committed while its displayed total is gated.
func refresh_status() -> void:
	_update_status()

## Runs every remaining spin — the public form of the internal button's handler, for a host driving
## the machine from its own control (see show_spin_button). `finished` fires when the last spin has
## resolved.
func spin_all() -> void:
	_on_spin_all_pressed()

func _on_spin_all_pressed() -> void:
	await _run_spins(true)

func _run_spins(all_spins: bool) -> void:
	if _spinning or _spins_remaining <= 0 or _pool.is_empty() or not _can_pay():
		return
	_spin_mode = "all" if all_spins else "manual"
	_spinning = true
	_spin_button.disabled = true
	while _spins_remaining > 0:
		if not _can_pay():
			_spins_remaining = 0
			_update_status()
			break
		_custom_spin_failed = false
		# The caption reports spins still available, so consume this spin as soon as it starts rather
		# than leaving the in-flight spin in the count throughout its animation.
		_spins_remaining -= 1
		_update_status()
		await _do_spin()
		if _custom_spin_failed:
			# Alternate providers can reject a claim before producing reel faces. That attempt never
			# became a spin, so return it to the player for the existing Retry flow.
			_spins_remaining += 1
			_update_status()
			break
		if not all_spins:
			break
	if _spins_remaining == 0 and not spin_timing_profile.is_empty() and all_spins:
		await _wait(3.0 / 21.0)
	_spinning = false
	_spin_button.text = "Retry" if _custom_spin_failed else ("Spin All" if _spins_remaining > 0 else "All Spins Used")
	_spin_button.disabled = not _custom_spin_failed and _spins_remaining <= 0
	finished.emit()

## Runs one spin: blur all reels, then finalize them left → right. Returns when
## the spin's animation has fully resolved.
func _do_spin() -> void:
	if custom_spin_provider.is_valid():
		var spin: Dictionary = custom_spin_provider.call()
		# The provider may atomically change a balance represented by the live status caption.
		_update_status()
		var faces: Array = spin.get("faces", [])
		if faces.size() != 3:
			_custom_spin_failed = true
			return
		await _animate_faces(faces, true)
		# Custom providers commit before animation; these signals only present their receipt.
		if _can_pay():
			if spin.has("art"): collectable_won.emit(str(spin.art))
			if spin.has("jackpot"): jackpot_won.emit(int(spin.jackpot))
		var profile_frames := _timing_frames(_spin_mode)
		if not profile_frames.is_empty():
			var prize: CardDefinition = spin.get("card") as CardDefinition
			if prize != null and _can_pay():
				card_won.emit(prize)
			await _wait(float(profile_frames[3] - profile_frames[2]) / 21.0)
			return
		var prize: CardDefinition = spin.get("card") as CardDefinition
		if prize != null and _can_pay():
			card_won.emit(prize)
			await _flash_win(prize)
			await _wait(RESULT_HOLD - WIN_FLASH_DURATION)
		else:
			await _wait(RESULT_HOLD)
		return
	# A tournament win guarantees the very first spin lands a random Exotic Icon (drawn from the
	# whole catalogue, not the defeated deck). The flag is consumed so later spins roll normally.
	var forced_def: CardDefinition = null
	if _guarantee_bounty_icon:
		_guarantee_bounty_icon = false
		forced_def = _bounty_icon_def()
	var win_chance: float = float(TIER_WIN_CHANCE.get(_tier, DEFAULT_WIN_CHANCE))
	var win: bool = forced_def != null or randf() < win_chance
	# A "face" is either a CardDefinition (a won card, revealed with its rarity border) or a
	# concept-art path String (everything else, revealed with the white gallery border).
	var reel_faces: Array = [null, null, null]
	var win_def: CardDefinition = null
	## The gallery piece a collectable payout will unlock, CHOSEN BEFORE THE SPIN so the reels can
	## reveal the actual prize instead of three unrelated pieces. It is only unlocked after the
	## reveal, below — picking and awarding are deliberately separate so a spin that is never watched
	## to the end cannot bank an unlock.
	var won_art: String = ""
	## True when the settle is a win whose face IS the prize, so the reels caption it — exactly what
	## a card win does with the card's name.
	var caption_faces: bool = false
	# Resolved once here so the reels can SHOW what was won: a card outcome lands the card on all
	# three reels, a collectable lands the gallery piece it is about to unlock, and only a jackpot
	# (which pays doubloons, and so has no image) still dresses the reels with random art.
	var outcome: Dictionary = {"kind": "card"} if forced_def != null else _roll_outcome()
	if win:
		match String(outcome["kind"]):
			"collectable":
				won_art = _pick_collectable()
				if won_art == "":
					# Every collectable is already owned. Still a win — it pays "all found!" — but
					# there is no specific piece to land, so the reels dress as usual.
					reel_faces = _losing_reel_faces()
				else:
					reel_faces = [won_art, won_art, won_art]
					caption_faces = true
			"jackpot":
				reel_faces = _losing_reel_faces()
			_:
				win_def = forced_def if forced_def != null else _pick_card_of_rarity(int(outcome.get("rarity", TIER_OWN_RARITY.get(_tier, 0))))
				if win_def == null:
					win = false  # empty pool — nothing to pay out, treat as a miss
					reel_faces = _losing_reel_faces()
				else:
					reel_faces = [win_def, win_def, win_def]
	else:
		reel_faces = _losing_reel_faces()

	await _animate_faces(reel_faces, caption_faces)

	if not win or not _can_pay():
		await _wait(RESULT_HOLD)
		return
	match String(outcome["kind"]):
		"collectable":
			# The reels already revealed this piece; banking it is what makes it the player's.
			if won_art != "":
				StatsMgr.unlock_collectable(won_art)
			collectable_won.emit(won_art)
			await _flash_outcome(COLLECTABLE_BORDER)
			await _wait(RESULT_HOLD - WIN_FLASH_DURATION)
		"jackpot":
			CurrencyMgr.add_doubloons(JACKPOT_DOUBLOONS, "Reel jackpot", reward_game_id)
			jackpot_won.emit(JACKPOT_DOUBLOONS)
			await _flash_outcome(JACKPOT_BORDER)
			await _wait(RESULT_HOLD - WIN_FLASH_DURATION)
		_:
			if win_def != null:
				if _can_pay(): card_won.emit(win_def)
				await _flash_win(win_def)
				await _wait(RESULT_HOLD - WIN_FLASH_DURATION)
			else:
				await _wait(RESULT_HOLD)

func _animate_faces(faces: Array, caption: bool) -> void:
	for i: int in range(3):
		_reel_spinning[i] = true
		_set_blur(i, true)
		_set_reel_border(i, _NEUTRAL_BORDER)
	var profile_frames := _timing_frames(_spin_mode)
	if not profile_frames.is_empty():
		_reel_audio_generation += 1
		_loop_reel_audio(_reel_audio_generation)
		var previous := 0
		for i in range(3):
			await _wait(float(int(profile_frames[i]) - previous) / 21.0)
			previous = int(profile_frames[i])
			if i == 0:
				_reel_audio_generation += 1
			if i == 2:
				_play_spin_cue("reel_stop")
			_finalize_reel(i, faces[i], caption)
			_play_spin_cue(["reel_lock1", "reel_lock2", "reel_settle"][i])
		return
	await _wait(SPIN_DURATION)
	for i: int in range(3):
		_finalize_reel(i, faces[i], caption)
		if i < 2:
			await _wait(REVEAL_GAP)

## Settles one reel on its face: a CardDefinition (a won card) or a concept-art path (everything
## else). Untyped on purpose — see the comment on reel_faces in _do_spin().
func _finalize_reel(index: int, face: Variant, caption: bool = false) -> void:
	_reel_spinning[index] = false
	_set_blur(index, false)
	if face is CardDefinition:
		_set_reel_card(index, face as CardDefinition, false, true)
	else:
		_set_reel_face(index, face, false, caption)
	reel_settled.emit(index)

## Picks three faces for a spin that pays no card — a loss, a gallery unlock or a jackpot — avoiding
## an accidental 3-way match, which would read as a win the player did not earn.
func _losing_reel_faces() -> Array:
	var a: CardDefinition = _random_pool_card()
	var b: CardDefinition = _random_pool_card()
	var c: CardDefinition = _random_pool_card()
	# If the pool has variety, make sure they are not all identical (which would read as a win the
	# player didn't earn).
	if _distinct_pool_count() > 1:
		var guard: int = 0
		while b == a and guard < 16:
			b = _random_pool_card()
			guard += 1
		guard = 0
		while (c == a and c == b) and guard < 16:
			c = _random_pool_card()
			guard += 1
	return [a, b, c]

# ---------------------------------------------------------------------------
# Reel rendering
# ---------------------------------------------------------------------------

func _on_cycle_tick() -> void:
	for i: int in range(3):
		if _reel_spinning[i]:
			if reel_face_provider.is_valid():
				_set_reel_face(i, reel_face_provider.call(i), true, false)
			else:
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
		texture = card_texture(card)
		bg.color = _fallback_color(card)
	tex.stretch_mode = TextureRect.STRETCH_SCALE
	tex.texture = ArtFocus.make_atlas(texture, card.art_focus) if texture != null else null
	tex.visible = texture != null
	(reel["upgrade_star"] as Label).visible = card != null and bool(card.get_meta("iconic_elements", {}).get("upgraded", false)) and not blurred
	name_label.offset_right = -42.0 * reel_scale if (reel["upgrade_star"] as Label).visible else 0.0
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

## Draws a supplied symbol descriptor or the gallery piece a collectable win just unlocked,
## under the white border that means "gallery art" everywhere else in the game (COLLECTABLE_BORDER,
## and the Campaign poster's matching swatch).
##
## Reached only from _finalize_reel on a collectable payout. The reels idle, spin, lose and pay
## jackpots on CARD art from the defeated deck — concept art on the reels means you won that piece,
## and nothing else. A CardDefinition passed here is handed straight back to _set_reel_card, so the
## dispatch in _finalize_reel stays a one-liner.
func _set_reel_face(index: int, face: Variant, blurred: bool, caption: bool = false) -> void:
	if face is CardDefinition:
		_set_reel_card(index, face as CardDefinition, blurred, false)
		return
	if index < 0 or index >= _reels.size():
		return
	var reel: Dictionary = _reels[index]
	var tex: TextureRect = reel["tex"]
	(reel["upgrade_star"] as Label).hide()
	(reel["name"] as Label).offset_right = 0.0
	if face is Dictionary:
		var texture: Texture2D = face.get("texture") as Texture2D
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tex.texture = texture
		tex.visible = texture != null
		(reel["bg"] as ColorRect).color = face.get("background", CONCEPT_FALLBACK_BG)
		(reel["name"] as Label).text = str(face.get("name", "")) if caption else ""
		(reel["panel"] as Control).tooltip_text = str(face.get("name", ""))
		_set_reel_border(index, _NEUTRAL_BORDER if blurred else face.get("color", COLLECTABLE_BORDER))
		_set_blur(index, blurred)
		return
	tex.stretch_mode = TextureRect.STRETCH_SCALE
	var path: String = String(face)
	var texture: Texture2D = null
	if path != "":
		texture = load(path) as Texture2D
	# Gallery rewards have no authored focus, so use the identity square crop.
	tex.texture = ArtFocus.make_atlas(texture, null) if texture != null else null
	tex.visible = texture != null
	(reel["bg"] as ColorRect).color = CONCEPT_FALLBACK_BG
	# Named, the way a card win names the card — this face IS the prize.
	(reel["name"] as Label).text = ConceptArtLibrary.title_for(path) if (caption and path != "") else ""
	_set_reel_border(index, _NEUTRAL_BORDER if blurred else COLLECTABLE_BORDER)
	_set_blur(index, blurred)


func _set_reel_border(index: int, color: Color) -> void:
	var style: StyleBoxFlat = _reels[index]["style"]
	style.border_color = color

## The rarity color used to border a settled reel/reward: bronze (Common), silver (Odd),
## gold (Rare), purple (Exotic).
func _rarity_border(card: CardDefinition) -> Color:
	if reward_card_color.is_valid():
		return reward_card_color.call(card)
	return Constants.RARITY_COLORS.get(card.rarity, _NEUTRAL_BORDER)

func card_texture(card: CardDefinition) -> Texture2D:
	if reward_card_texture.is_valid():
		return reward_card_texture.call(card)
	return CardDatabase.get_card_texture(card.id)

## Flashes the matched reels gold, then settles them back to the won card's rarity color.
func _flash_win(win_def: CardDefinition) -> void:
	for i: int in range(3):
		_set_reel_border(i, _WIN_BORDER)
	await _wait(WIN_FLASH_DURATION)
	var settled: Color = _rarity_border(win_def)
	for i: int in range(3):
		_set_reel_border(i, settled)

## Flashes the reels gold, then settles all three on a cardless outcome's own colour (white for a
## gallery-art unlock, red for the jackpot) and holds it there. Those spins show three unrelated
## pool cards, so the border is the only thing on the machine that says what was won.
func _flash_outcome(settled: Color) -> void:
	for i: int in range(3):
		_set_reel_border(i, _WIN_BORDER)
	await _wait(WIN_FLASH_DURATION)
	for i: int in range(3):
		_set_reel_border(i, settled)

# ---------------------------------------------------------------------------
# Reward rolls
# ---------------------------------------------------------------------------

## Rolls WHAT a winning spin pays. Returns one of:
##   {"kind": "card", "rarity": int}   — a card of that rarity, drawn from the defeated deck
##   {"kind": "collectable"}           — a gallery art unlock
##   {"kind": "jackpot"}               — JACKPOT_DOUBLOONS
##
## The roll is over the whole 100 points so the table reads exactly as designed: the first 80 are
## the tier's own rarity, the next band its collectable chance (zero on Tournament), and the
## remainder is the tier's ADJACENT rows. A tier missing from the table pays its own rarity
## outright.
func _roll_outcome() -> Dictionary:
	var own_rarity: int = int(TIER_OWN_RARITY.get(_tier, Constants.Rarity.COMMON))
	var coll_chance: float = collectable_chance(_tier)
	var roll: float = randf()
	if roll < OUTCOME_SAME_TIER:
		return {"kind": "card", "rarity": own_rarity}
	if roll < OUTCOME_SAME_TIER + coll_chance:
		return {"kind": "collectable"}
	# Remaining band — walk the tier's adjacent rows by their percentage-point weights.
	var rows: Array = ADJACENT_OUTCOMES.get(_tier, [])
	var pos: float = (roll - OUTCOME_SAME_TIER - coll_chance) * 100.0
	var acc: float = 0.0
	for row: Array in rows:
		acc += float(row[0])
		if pos < acc:
			if String(row[1]) == "jackpot":
				return {"kind": "jackpot"}
			return {"kind": "card", "rarity": int(row[2])}
	return {"kind": "card", "rarity": own_rarity}

## Unlocks one still-locked collectable (a gallery art item) and returns its `res://` path, or ""
## when the player already owns every one. Picks uniformly from what is still locked so a full
## gallery is reached in a predictable number of wins rather than an ever-worsening duplicate grind.
## Chooses a gallery piece this spin could unlock, WITHOUT unlocking it — the caller reveals it on
## the reels first and banks it afterwards (see _do_spin). Empty when every collectable is owned.
func _pick_collectable() -> String:
	var locked: PackedStringArray = StatsMgr.locked_collectables()
	if reward_art_filter.is_valid():
		var allowed := PackedStringArray()
		for path: String in locked:
			if bool(reward_art_filter.call(path)):
				allowed.append(path)
		locked = allowed
	if locked.is_empty():
		return ""
	return locked[randi() % locked.size()]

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

## The card the Tournament bounty poster advertised — the guaranteed prize for clearing the
## bracket. Falls back to a random Exotic Icon when no bounty card was passed (a non-campaign
## caller, or a poster whose card has since left the catalogue), so the guarantee never pays
## nothing. The bounty card is always an EXOTIC ICON by construction: CampaignMainController's
## Tournament profile filter is [EXOTIC, ICON].
func _bounty_icon_def() -> CardDefinition:
	if _bounty_card_id != &"":
		var def: CardDefinition = CardDatabase.get_card(_bounty_card_id)
		if def != null and def.rarity == Constants.Rarity.EXOTIC and def.card_class == Constants.CardClass.ICON and _card_allowed(def):
			return def
	return _random_exotic_icon()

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
	return _card_allowed(card) and (_season < 0 or int(card.season) == _season)

func _card_allowed(card: CardDefinition) -> bool:
	return reward_card_filter.is_null() or bool(reward_card_filter.call(card))

## `cards` narrowed to the payout's season. Falls back to the unfiltered list when the filter would
## empty it: a deck that somehow holds no card of its own season (a hand-authored mix, a mod pack)
## should still pay out something rather than turning the machine into "No Spoils".
func _season_scoped(cards: Array[CardDefinition]) -> Array[CardDefinition]:
	var allowed: Array[CardDefinition] = []
	for card: CardDefinition in cards:
		if _card_allowed(card):
			allowed.append(card)
	if _season < 0:
		return allowed
	var scoped: Array[CardDefinition] = []
	for card: CardDefinition in allowed:
		if _in_season(card):
			scoped.append(card)
	return scoped if not scoped.is_empty() else allowed

func _distinct_pool_count() -> int:
	var ids: Dictionary = {}
	for card: CardDefinition in _pool:
		ids[card.id] = true
	return ids.size()

func _fallback_color(card: CardDefinition) -> Color:
	if reward_card_color.is_valid():
		return _rarity_border(card).darkened(0.45)
	# Tint the bare reel with the card's rarity color so art-less decks still
	# read as distinct cards.
	var base: Color = Constants.RARITY_COLORS.get(card.rarity, Color("#222233"))
	return base.darkened(0.45)

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

## Repaints the caption in the fixed row above the reels. Safe before the UI exists — _build_ui()
## calls it again the moment the label does, so a configure() that lands early is picked up rather
## than lost.
##
## Default states print the same short parenthesised token. The caption used to be a sentence that
## changed length as it changed state ("Spins remaining: 3" → "Out of spins."), which is what let it
## resize the machine; keeping standard readings short means the row never has to move. Alternate
## providers own the stability of their live caption.
func _update_status() -> void:
	spins_changed.emit(_spins_remaining)
	if _status_label == null:
		return
	if status_text_provider.is_valid():
		_status_label.text = str(status_text_provider.call())
		return
	if not status_text_override.is_empty():
		_status_label.text = status_text_override
		return
	if not _configured:
		# Configured is what fills the pool and the spin count; before that there is nothing true to
		# say about either, and printing a zero would be a lie the player sees first.
		_status_label.text = "(SPINS: —)"
		return
	if _pool.is_empty():
		_status_label.text = "(NO SPOILS)"
		return
	_status_label.text = "(SPINS: %d)" % _spins_remaining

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

func _can_pay() -> bool:
	return payout_guard.is_null() or bool(payout_guard.call())
