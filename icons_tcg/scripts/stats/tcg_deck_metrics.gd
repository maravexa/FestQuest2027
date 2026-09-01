## TCGDeckMetrics — the shared static card/deck balance-metrics engine: the ONE implementation of
## the formulas behind docs/S25_EXOTIC_BALANCE_AUDIT.md §7 ("Static attribute breakdown"), callable
## live from game UI (deck builder pillar strip, Deck Stats tab, card summary) and delegated to by
## the headless audit tool (tools/tcg_sim/deck_stats.gd), so the in-game numbers and the audit
## report can never drift apart.
##
## Everything is COPY-WEIGHTED (a 5-of contributes 5×) and "creatures" means Icons + Minions, both
## matching the audit. All metrics are static functions of card data only — no board state, no gear
## resolution, no auras — exactly the audit's scope.
##
## The PILLARS table is the deck-identity model distilled from the audit's cross-deck metric
## families: the four stat pools (ATK / SHD / SPD / HP), spawn tempo, and the four keyword-tech
## buckets (Burst / Guard / Aura / Sustain). Pillar COLORS are identity marks only and are never
## the sole channel — every surface that paints a pillar also prints its label (the stat hues the
## game is committed to, red/blue/purple/green, are not fully CVD-separable, so direct labels are
## mandatory wherever these colors appear).
##
## Autoload names are not compile-time globals inside a `--script` main loop (see
## tools/tcg_sim/README.md), and this class must stay loadable from that tool — so it preloads the
## constants scripts directly and takes the card database as a parameter instead of naming the
## CardDatabase autoload.
class_name TCGDeckMetrics
extends RefCounted

const CoreEnums := preload("res://autoloads/constants/core_enums.gd")
const TCGConst := preload("res://autoloads/constants/tcg_constants.gd")

# ---------------------------------------------------------------------------
# Keyword tech buckets (moved verbatim from tools/tcg_sim/deck_stats.gd, which
# now reads them from here — edit these lists in ONE place only)
# ---------------------------------------------------------------------------

## Keywords whose presence answers an incoming attack. Reported as a per-deck coverage count.
const DEFENSIVE_KEYWORDS: Array[StringName] = [
	&"ANTIDOTE", &"CLEANSE", &"RESIST", &"RESIST_ALL", &"RESIST_MELEE", &"RESIST_SPELL", &"DODGE",
	&"PARRY", &"DUELIST", &"FIRE_IMMUNE", &"TRANSMUTATION_WARD", &"HIGH_HEAT",
	&"REFLECT_MELEE", &"ELEMENTAL_WARD", &"BODY_DOUBLE", &"TAUNT", &"MESMERIZE", &"BURROW",
	&"UNTARGETABLE", &"STEALTH_100", &"COLORSHIFT",
]

## Keywords that add damage, reach, or extra swings.
const OFFENSIVE_KEYWORDS: Array[StringName] = [
	&"UNDEAD_BANE", &"BEAST_WHISPERER", &"BOUNTY_HUNTER", &"DIRECT", &"SPLASH",
	&"MOMENTUM", &"LIFESTEAL", &"POISON_BLADES", &"BURN_ON_HIT", &"FURY",
	&"BLOODLUST", &"BONEHUNTER", &"STUN", &"LAUNCHER", &"PICKPOCKET", &"LOOT",
	# DISABLE sits with LOOT and PICKPOCKET: it is gear denial on an attack. SCRAPHUNTER is
	# BONEHUNTER's twin and is counted the same way — the accrued armour is what the metric reads.
	&"DISABLE", &"SCRAPHUNTER",
]

## The only uncapped, linear-in-current-HP scalers in the engine. VITALITY, BODYWEIGHT and
## VITAL_GLUTEN turn HP into attack; HERDSTRIKE turns HP into extra combat sub-turns.
## VITAL_GLUTEN belongs here for the same reason as the other two — it is the half-rate form of
## BODYWEIGHT, and a deck of Bakers and Sliders is exactly as HP-scaled as the metric is meant to
## catch. It was missing while its only carriers were the Gourmet Bakers, so this metric under-read
## Forager's Table; the Sliders' move onto the keyword is what surfaced the gap.
const HP_SCALER_KEYWORDS: Array[StringName] = [
	&"VITALITY", &"HALF_VITALITY", &"BODYWEIGHT", &"VITAL_GLUTEN", &"HERDSTRIKE",
]

## HP/max-HP growth keywords. TRANSMUTATION_WARD is counted here too because it grows the same
## resource, but is paid out per incoming damage source rather than per turn.
const SUSTAIN_KEYWORDS: Array[StringName] = [
	&"TRANSMUTATION_WARD", &"MAX_HEAL", &"REGENERATE", &"FORAGE", &"SCAVENGER",
	&"AURA_FARM", &"MENDING",
]

## Board-wide stat auras resolved by AuraCalculator.
const AURA_KEYWORDS: Array[StringName] = [
	&"VALOR", &"INSPIRE", &"INSPIRATION", &"RALLY", &"COMPANION", &"PACK_LEADER",
	&"FORMATION", &"MAGIC_CIRCLE", &"ENERGY_SIPHON", &"COMMAND", &"FERAL_GUARDIAN",
]

const ALL_ELEMENTS: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]

## Elements ANTIDOTE covers by default when the ability narrows nothing (Constants.ANTIDOTE_ELEMENTS).
const ANTIDOTE_DEFAULT: Array[int] = [
	CoreEnums.ElementType.FIRE, CoreEnums.ElementType.POISON, CoreEnums.ElementType.FROST,
]

# ---------------------------------------------------------------------------
# The Pillar model — the deck-identity axes the balance audit sorts decks by
# ---------------------------------------------------------------------------

## Each pillar: key, short strip label, full name, the dotted analysis path holding its value,
## its mark color, a value format ("int" or "1f"), and a hover tip explaining the number.
const PILLARS: Array[Dictionary] = [
	{"key": "atk", "label": "ATK", "name": "Attack", "path": "stats_all.eff_damage_total",
		"color": Color("#D85656"), "fmt": "int",
		"tip": "Total attack-stance damage across the deck's creatures\n(attack + attack ability modifier, before gear/auras)."},
	{"key": "shd", "label": "SHD", "name": "Shield", "path": "stats_all.eff_shield_total",
		"color": Color("#4488FF"), "fmt": "int",
		"tip": "Total defense-stance shield across the deck's creatures\n(defense + defense ability modifier)."},
	{"key": "spd", "label": "SPD", "name": "Speed", "path": "stats_all.eff_speed_total",
		"color": Color("#AA44FF"), "fmt": "int",
		"tip": "Total effective speed across the deck's creatures\n(speed + attack ability speed modifier)."},
	{"key": "hp", "label": "HP", "name": "Health", "path": "stats_all.hp_total",
		"color": Color("#22CC22"), "fmt": "int",
		"tip": "Total printed HP across the deck's creatures."},
	{"key": "tempo", "label": "TEMPO", "name": "Tempo", "path": "tempo.bodies_per_turn",
		"color": Color("#FFC23B"), "fmt": "1f",
		"tip": "Bodies landable on an average turn at %d spawn points.\nHigher = a wider, faster-deploying deck." % TCGConst.SPAWN_POINTS_PER_TURN},
	{"key": "burst", "label": "BURST", "name": "Offense tech", "path": "keyword_tech_totals.offensive",
		"color": Color("#E8763A"), "fmt": "int",
		"tip": "Cards carrying offensive keywords\n(FURY, LIFESTEAL, SPLASH, STUN, ...)."},
	{"key": "guard", "label": "GUARD", "name": "Defense tech", "path": "keyword_tech_totals.defensive",
		"color": Color("#4FC3F7"), "fmt": "int",
		"tip": "Cards carrying defensive keywords\n(DODGE, RESIST family, PARRY, TAUNT, ...)."},
	{"key": "aura", "label": "AURA", "name": "Auras", "path": "keyword_tech_totals.auras",
		"color": Color("#E87BA4"), "fmt": "int",
		"tip": "Cards carrying board-wide stat auras\n(VALOR, INSPIRE, RALLY, FORMATION, ...)."},
	{"key": "sustain", "label": "SUSTAIN", "name": "Sustain", "path": "keyword_tech_totals.sustain",
		"color": Color("#2FAF8F"), "fmt": "int",
		"tip": "Cards carrying HP-growth / healing keywords\n(REGENERATE, MENDING, AURA_FARM, ...)."},
]

## How the pillars are laid out in the compact deck-panel strip: the four stat pools plus AURA on
## top, the tempo/tech pillars beneath. Two rows of five and four fit a narrow deck column where a
## single row of nine would crush every cell.
const PILLAR_ROWS: Array = [
	["atk", "shd", "spd", "hp", "aura"],
	["burst", "guard", "tempo", "sustain"],
]

## Two-letter element codes, carried on every element_mix() entry for any readout that must name an
## element inside a few pixels. (The pillar strip's ELEMENTS histogram no longer stamps them — it is
## a slim unlabelled bar now, and names its elements in the tooltip.) Two letters because single
## initials collide three ways —
## Fire/Frost, Storm/Shred/Sanguine, Heal/Hex — and a colour-only mark is never allowed to be the
## sole identity channel.
const ELEMENT_CODES: Dictionary = {
	CoreEnums.ElementType.FIRE: "FI", CoreEnums.ElementType.STORM: "ST",
	CoreEnums.ElementType.FROST: "FR", CoreEnums.ElementType.POISON: "PO",
	CoreEnums.ElementType.MAGIC: "MA", CoreEnums.ElementType.PHYSICAL: "PH",
	CoreEnums.ElementType.HEAL: "HL", CoreEnums.ElementType.SANGUINE: "SA",
	CoreEnums.ElementType.HEX: "HX", CoreEnums.ElementType.SHRED: "SH",
}

## The shipped Exotic cohort used to scale pillar meters ("how does this deck sit against the
## tuned S25 Exotic decks"). Cached after the first computation; keyed per card_db instance is
## unnecessary — there is one database per run.
const REFERENCE_DECK_DIR: String = "res://shared/data/decks/exotic/"
static var _reference_ceilings: Array[float] = []
## Cohort analyses, kept so any dotted metric path can be scaled against the same reference decks
## without re-analyzing them per call.
static var _reference_rows: Array[Dictionary] = []
static var _reference_path_ceilings: Dictionary = {}  # dotted path -> float ceiling

# ---------------------------------------------------------------------------
# Entry points
# ---------------------------------------------------------------------------

## Analyzes a working deck given as a (duplicate-bearing) card-id list. Returns the same metric
## row shape as the audit tool's per-deck analysis, plus legality against a temp DeckDefinition.
static func analyze_ids(card_ids: Array, card_db: Object) -> Dictionary:
	var deck: DeckDefinition = DeckDefinition.new()
	var typed: Array[StringName] = []
	for cid: Variant in card_ids:
		typed.append(StringName(str(cid)))
	deck.card_ids = typed
	return analyze_deck("", deck, card_db)

## Analyzes a DeckDefinition into the audit's per-deck metric row. `file_name` is carried through
## for the audit tool's stable output; UI callers can pass "".
static func analyze_deck(file_name: String, deck: DeckDefinition, card_db: Object) -> Dictionary:
	# Resolve every copy. Cards are counted per copy (a 5-of contributes 5×) because that is what
	# the deck actually draws; unique-card metrics are tracked separately alongside.
	var cards: Array[CardDefinition] = []
	var missing: Array[String] = []
	for cid: StringName in deck.card_ids:
		var card: CardDefinition = card_db.get_card(cid)
		if card == null:
			missing.append(String(cid))
			continue
		cards.append(card)

	var copies: Dictionary = {}          # StringName -> int
	for cid: StringName in deck.card_ids:
		copies[cid] = int(copies.get(cid, 0)) + 1

	var by_class: Dictionary = {}        # class int -> copy count
	var by_rarity: Dictionary = {}
	var by_faction: Dictionary = {}
	var living_vec: Array[int] = [0, 0, 0]

	var creatures: Array[CardDefinition] = []
	var gear: Array[CardDefinition] = []
	var specials: Array[CardDefinition] = []

	for card: CardDefinition in cards:
		by_class[card.card_class] = int(by_class.get(card.card_class, 0)) + 1
		by_rarity[card.rarity] = int(by_rarity.get(card.rarity, 0)) + 1
		by_faction[card.faction] = int(by_faction.get(card.faction, 0)) + 1
		match card.card_class:
			TCGConst.CardClass.ICON, TCGConst.CardClass.MINION:
				creatures.append(card)
				living_vec[card.living_type] += 1
			TCGConst.CardClass.GEAR:
				gear.append(card)
			TCGConst.CardClass.SPECIAL:
				specials.append(card)

	var row: Dictionary = {
		"file": file_name,
		"deck_name": deck.deck_name,
		"card_count": deck.card_ids.size(),
		"resolved_count": cards.size(),
		"missing_card_ids": missing,
		"unique_cards": copies.size(),
		"faction": _dominant_faction(by_faction),
		"faction_name": CoreEnums.GUILD_DISPLAY_NAMES.get(_dominant_faction(by_faction), "?"),
		"legality": _legality(deck, card_db),
		"living_vector": {
			"living": living_vec[0], "undead": living_vec[1], "mech": living_vec[2],
			"undead_share": safe_div(living_vec[1], creatures.size()),
		},
	}
	# Merged, not assigned: _composition returns the three sibling sections (composition /
	# rarity_mix / copy_histogram) and they belong at the row's top level like every other section.
	# (Assigning it to a "composition" key instead used to bury the real counts one level deeper at
	# row.composition.composition and leave rarity_mix unreachable.)
	row.merge(_composition(by_class, by_rarity, copies))
	row.merge(_creature_stats(creatures))
	row.merge(_tempo(creatures, gear, specials))
	row.merge(_elements(creatures, specials))
	row.merge(_keywords(cards))
	row.merge(_gear_package(gear))
	row.merge(_specials_package(specials))
	row.merge(_exposure(creatures, living_vec))
	row.merge(_defense_profile(creatures))
	row.merge(_offense_profile(creatures))
	return row

## The nine pillar values of an analysis row, in PILLARS order.
static func pillar_values(row: Dictionary) -> Array[float]:
	var out: Array[float] = []
	for pillar: Dictionary in PILLARS:
		out.append(dig(row, String(pillar["path"])))
	return out

## The deck's ATTACK-element mix as drawable segments — what the deck's creature package actually
## swings with — one entry per element present, sorted by share descending (a percentage histogram
## reads widest-first) and tie-broken by enum order so the layout is stable between equal shares.
##
## Each entry: {element, label, code, color, count, share}. Share is of the deck's creature COUNT,
## not its damage — this answers "how much of the deck is Fire", which is what a composition
## histogram means; damage-weighted element shares live under offense_profile.damage_share_by_element
## and drive the Deck Stats donut instead. Empty for a deck with no creatures.
static func element_mix(row: Dictionary) -> Array[Dictionary]:
	var hist: Dictionary = (row.get("elements", {}) as Dictionary).get("attack_histogram", {})
	var total: float = _sum_values(hist)
	var out: Array[Dictionary] = []
	if total <= 0.0:
		return out
	for key: String in hist:
		var count: int = int(hist[key])
		if count <= 0:
			continue
		var elem: int = int(key)
		out.append({
			"element": elem,
			"label": String(CoreEnums.ElementType.keys()[elem]).capitalize(),
			"code": String(ELEMENT_CODES.get(elem, "??")),
			"color": CoreEnums.ELEMENT_COLORS.get(elem, Color.GRAY) as Color,
			"count": count,
			"share": float(count) / total,
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["count"]) != int(b["count"]):
			return int(a["count"]) > int(b["count"])
		return int(a["element"]) < int(b["element"]))
	return out

## The analyzed shipped Exotic cohort — the tuned reference decks every "how does mine compare"
## scale is measured against. Analyzed once per run and cached.
static func reference_rows(card_db: Object) -> Array[Dictionary]:
	if not _reference_rows.is_empty():
		return _reference_rows
	var rows: Array[Dictionary] = []
	for fname: String in list_deck_files(REFERENCE_DECK_DIR):
		var deck: DeckDefinition = load(REFERENCE_DECK_DIR + fname) as DeckDefinition
		if deck != null:
			rows.append(analyze_deck(fname, deck, card_db))
	_reference_rows = rows
	return _reference_rows

## Per-pillar ceilings from the shipped Exotic cohort (the max value any tuned Exotic deck posts on
## that pillar), used to scale pillar meters and windrose spokes. Computed once and cached; floors
## at 1 so an empty cohort (or a zero-valued pillar) never divides by zero.
static func reference_ceilings(card_db: Object) -> Array[float]:
	if not _reference_ceilings.is_empty():
		return _reference_ceilings
	var ceilings: Array[float] = []
	ceilings.resize(PILLARS.size())
	ceilings.fill(0.0)
	for row: Dictionary in reference_rows(card_db):
		var values: Array[float] = pillar_values(row)
		for i: int in range(values.size()):
			ceilings[i] = maxf(ceilings[i], values[i])
	for i: int in range(ceilings.size()):
		ceilings[i] = maxf(ceilings[i], 1.0)
	_reference_ceilings = ceilings
	return _reference_ceilings

## The shipped Exotic cohort's ceiling for ANY dotted metric path, so a lone headline number (median
## hit, damage per phase, …) can be drawn as a bar with a meaningful full-scale rather than a bar
## that is always full. Cached per path; floored above zero so it is always safe to divide by.
static func reference_ceiling_for(path: String, card_db: Object) -> float:
	if _reference_path_ceilings.has(path):
		return float(_reference_path_ceilings[path])
	var ceiling: float = 0.0
	for row: Dictionary in reference_rows(card_db):
		ceiling = maxf(ceiling, dig(row, path))
	ceiling = maxf(ceiling, 0.0001)
	_reference_path_ceilings[path] = ceiling
	return ceiling

## The sorted .tres file names in a deck directory. Exported builds expose resources as ".remap"
## stubs, so "<name>.tres.remap" is normalized back to "<name>.tres" and de-duplicated (the same
## rule the deck builder's picker uses — without it the list is empty in an export).
static func list_deck_files(dir_path: String) -> PackedStringArray:
	var names: Dictionary = {}
	for fname: String in DirAccess.get_files_at(dir_path):
		if fname.ends_with(".tres"):
			names[fname] = true
		elif fname.ends_with(".tres.remap"):
			names[fname.trim_suffix(".remap")] = true
	var out: PackedStringArray = PackedStringArray(names.keys())
	out.sort()
	return out

# ---------------------------------------------------------------------------
# Deck series colours
# ---------------------------------------------------------------------------

## Two overlaid series need this much perceptual separation (OKLab ΔE ×100) to be told apart at a
## glance. 15 is the project's readability floor for adjacent chart colours; the extra point is
## margin for the translucent windrose fills, which wash colours toward each other where the shapes
## overlap. Kept deliberately close to the floor: every point above it costs another guild pairing
## its real colours, and showing the actual guild colours is the point of this scheme.
const MIN_SERIES_SEPARATION: float = 16.0

## Last-resort series colours, tried in order when neither a faction's own colour nor its ALT can
## separate from the other deck's. Deliberately spread around the wheel.
const CONTRAST_FALLBACKS: Array[Color] = [
	Color("#FFC23B"), Color("#4FC3F7"), Color("#2FAF8F"),
	Color("#E87BA4"), Color("#E8763A"), Color("#B79CFF"),
]

## The colour a faction's deck wears in a chart: its guild fill colour, brightened if it is too dark
## to read on the panel's dark surface (Shadow Legion / Black Banner / MercNet are near-black).
##
## The lift raises HSV *value* and floors saturation rather than lerping toward white. Lerping is
## what the text helper does — correct for a label, wrong here, because it desaturates: it turned
## the Mages Guild's vivid blue and the Bards College's vivid purple into two near-identical
## pastels (ΔE 9.5), which then forced most guild pairings off their own colours and onto generic
## fallbacks. Preserving hue and saturation keeps the guilds telling themselves apart.
static func faction_series_color(faction: int) -> Color:
	var out: Color = CoreEnums.GUILD_FILL_COLORS.get(faction, Color("#9AA7B8"))
	out.v = maxf(out.v, 0.80)
	# Deliberately hue-less guilds (Shadow Legion, Black Banner) stay grey — forcing saturation on
	# them would invent a guild colour that does not exist.
	if out.s > 0.08:
		out.s = maxf(out.s, 0.60)
	return out

## A faction colour's ALT: the same guild identity rotated around the wheel and deepened, used when
## two compared decks' own faction colours are too close — most often when both decks ARE the same
## faction, where the base colours are identical and so the ALT is the only thing standing between
## a guild-vs-itself comparison and a generic fallback colour.
##
## Shifting hue AND value gives the pair two channels of separation, which is what makes this work
## for the hue-less guilds (Shadow Legion, Black Banner) where a rotation alone is a no-op. These
## amounts are the measured minimum that clears MIN_SERIES_SEPARATION for all 20 factions against
## their own base colour (worst case ΔE 18.2), while staying bright enough to read on the dark panel.
static func faction_alt_color(faction: int) -> Color:
	var alt: Color = faction_series_color(faction)
	alt.h = fposmod(alt.h + 0.14, 1.0)
	alt.s = clampf(alt.s * 0.9 + 0.1, 0.0, 1.0)
	alt.v = clampf(alt.v * 0.58, 0.30, 1.0)
	return alt

## Picks the two series colours for a deck comparison, in the order the request asks for: each deck
## wears its own faction colour; if those two are too alike, deck B falls back to its faction's ALT;
## if that is still too alike, B takes whichever fixed contrast colour sits furthest from A.
## Returns [color_a, color_b].
static func deck_series_colors(faction_a: int, faction_b: int) -> Array[Color]:
	var color_a: Color = faction_series_color(faction_a)
	var color_b: Color = faction_series_color(faction_b)
	if ColorUtil.perceptual_distance(color_a, color_b) >= MIN_SERIES_SEPARATION:
		return [color_a, color_b]
	var alt: Color = faction_alt_color(faction_b)
	if ColorUtil.perceptual_distance(color_a, alt) >= MIN_SERIES_SEPARATION:
		return [color_a, alt]
	var best: Color = CONTRAST_FALLBACKS[0]
	var best_distance: float = -1.0
	for candidate: Color in CONTRAST_FALLBACKS:
		var distance: float = ColorUtil.perceptual_distance(color_a, candidate)
		if distance > best_distance:
			best_distance = distance
			best = candidate
	return [color_a, best]

# ---------------------------------------------------------------------------
# Per-card helpers (shared with CardSummaryProfile / the card summary panel)
# ---------------------------------------------------------------------------

## Spawn-point cost of one card — the ONE implementation. TCGCardInstance.get_spawn_cost()
## delegates here so the live engine, the deck builder and the audit tool can never disagree about
## what a card costs.
##
## Bodies: Icons cost 3 (flat), Common minions 1, every other minion 2.
## Support: Gear is 0/1/1 and Specials are 0/0/1 by rarity — cheap, but no longer free, so they
## compete for the turn's points instead of riding along with a body.
static func spawn_cost(card: CardDefinition) -> int:
	match card.card_class:
		TCGConst.CardClass.ICON:
			return TCGConst.SPAWN_COST_ICON
		TCGConst.CardClass.MINION:
			return TCGConst.SPAWN_COST_MINION_COMMON if card.rarity == CoreEnums.Rarity.COMMON \
				else TCGConst.SPAWN_COST_MINION_ODD
		TCGConst.CardClass.GEAR:
			return gear_spawn_cost(card.rarity)
		TCGConst.CardClass.SPECIAL:
			return special_spawn_cost(card.rarity)
		_:
			return 0

## The Gear rarity ladder. Split out so callers holding only a rarity (shop previews, deck-builder
## filters) can price a card without building a CardDefinition.
static func gear_spawn_cost(rarity: int) -> int:
	match rarity:
		CoreEnums.Rarity.COMMON:
			return TCGConst.SPAWN_COST_GEAR_COMMON
		CoreEnums.Rarity.ODD:
			return TCGConst.SPAWN_COST_GEAR_ODD
		_:
			# RARE and EXOTIC share the top rung.
			return TCGConst.SPAWN_COST_GEAR_RARE

## The Special rarity ladder — cheaper than gear at every step, because a Special is the whole
## gameplan of the decks built around it and spawn points are now its only limit.
static func special_spawn_cost(rarity: int) -> int:
	match rarity:
		CoreEnums.Rarity.COMMON:
			return TCGConst.SPAWN_COST_SPECIAL_COMMON
		CoreEnums.Rarity.ODD:
			return TCGConst.SPAWN_COST_SPECIAL_ODD
		_:
			return TCGConst.SPAWN_COST_SPECIAL_RARE

## True when RECRUIT's once-per-turn discount may be spent on this card: Common and Odd MINIONS
## only. Rare/Exotic minions and every Icon pay full price, so RECRUIT accelerates a wide board
## rather than cheapening the expensive bodies.
static func recruit_discount_applies(card: CardDefinition) -> bool:
	if card == null or card.card_class != TCGConst.CardClass.MINION:
		return false
	return card.rarity == CoreEnums.Rarity.COMMON or card.rarity == CoreEnums.Rarity.ODD

## Spawn points to raise `card` from the graveyard: **its spawn cost minus one**, floored at zero.
##
## Raising a body is now cheaper than casting it, not dearer. Against the spawn ladder that lands on
## a clean rarity read — a Common body comes back free (the same "costs nothing to use" tier as a
## potion), an Odd body for 1, and a Rare/Exotic body — which is to say an Icon, at spawn cost 3 —
## for 2. Conjure Minion, GRAVE_ROB and every resurrection special price through this one function,
## so they all move together.
##
## Gear/Specials are not raisable and return 0 — callers gate on card class before charging.
static func resurrect_cost(card: CardDefinition) -> int:
	if card == null:
		return 0
	if card.card_class == TCGConst.CardClass.ICON or card.card_class == TCGConst.CardClass.MINION:
		return maxi(0, spawn_cost(card) - 1)
	return 0

## The card's full keyword set: its own keywords array plus the keyword named by each of its five
## abilities — mirroring TCGCardInstance.has_intrinsic_keyword().
static func card_keyword_set(card: CardDefinition) -> Dictionary:
	var seen: Dictionary = {}
	for kw: StringName in card.keywords:
		seen[kw] = true
	for ab: CardAbility in [card.attack_ability, card.defense_ability, card.passive_ability,
			card.gear_ability, card.special_ability]:
		if ab != null and ab.keyword != &"":
			seen[ab.keyword] = true
	return seen

## Which keyword-tech buckets this card contributes to: bucket key -> Array[String] of the matched
## keywords. Bucket keys match the analysis row's keyword_tech keys plus "hp_scalers".
static func keyword_buckets_for_card(card: CardDefinition) -> Dictionary:
	var seen: Dictionary = card_keyword_set(card)
	var out: Dictionary = {}
	var buckets: Dictionary = {
		"offensive": OFFENSIVE_KEYWORDS, "defensive": DEFENSIVE_KEYWORDS,
		"auras": AURA_KEYWORDS, "sustain": SUSTAIN_KEYWORDS, "hp_scalers": HP_SCALER_KEYWORDS,
	}
	for bucket: String in buckets:
		var matched: Array[String] = []
		for kw: StringName in buckets[bucket]:
			if seen.has(kw):
				matched.append(String(kw))
		if not matched.is_empty():
			out[bucket] = matched
	return out

## Expected element stacks applied per landed attack-stance hit: chance × stacks × the Icon
## double-proc term (0.0 when the attack ability applies no element stacks).
##
## Reads the ELEMENT PROC STANDARD through card.proc_chance_for() rather than the authored
## `elemental_chance`, so this metric matches what the engine rolls. It has to include the double
## term or every Icon under-reports by 50%: an Icon procs 100% for 1 pip and doubles half the time,
## i.e. 1.5 expected pips, not 1.
static func expected_stacks_per_hit(card: CardDefinition) -> float:
	var ab: CardAbility = card.attack_ability
	if ab == null:
		return 0.0
	var chance: int = card.proc_chance_for(ab)
	if chance <= 0:
		return 0.0
	var stacks: float = float(maxi(1, ab.stack_count))
	var double_mult: float = 1.0 + float(card.proc_double_chance_for(ab)) / 100.0
	return (float(chance) / 100.0) * stacks * double_mult

## Share of a hit of size `h` retained behind two stacked 50% resists. Defense reductions are
## per-step ROUNDED UP (DamagePipeline._reduce), so a hit never rounds to nothing: 100% at h=1,
## 50% at h=2, tending to 25% as h grows.
static func two_resist_retention(h: int) -> float:
	if h <= 0:
		return 0.0
	return float(int(ceil(ceil(float(h) * 0.5) * 0.5))) / float(h)

## Fraction of a hit of `element` that survives this creature's mitigation chain, as an exact
## float (no int truncation). Values above 1.0 mean the "hit" is amplified (HEAL vs Undead);
## -1.0 means transmuted into healing (ROTBORN vs POISON). Follows DamagePipeline.defense_modifiers
## order; equipped gear is out of scope (not knowable statically).
static func survival_fraction(card: CardDefinition, element: int, is_melee: bool) -> float:
	var undead: bool = card.living_type == CoreEnums.LivingType.UNDEAD

	# Full immunities and reversals pre-empt the chain (TCGMatchManager steps 7-8c).
	if element == CoreEnums.ElementType.POISON:
		if has_keyword(card, &"ROTBORN"):
			return -1.0  # transmuted into healing
		if undead:
			return 0.0
	if element == CoreEnums.ElementType.FIRE and has_keyword(card, &"FIRE_IMMUNE"):
		return 0.0
	if element == CoreEnums.ElementType.HEAL:
		if undead:
			# Heal reverses into damage vs Undead: ceil(base * 1.5), or ×2 first vs CHEF_MASTERY.
			return 0.0 if has_keyword(card, &"TWILIGHT_WARD") else 1.5
		return 0.0  # heals or no-ops; never damage

	var f: float = 1.0
	if element == CoreEnums.ElementType.FIRE and has_keyword(card, &"HIGH_HEAT"):
		f *= 0.5
	if undead and element == CoreEnums.ElementType.PHYSICAL:
		f *= 0.5
	var resist: CardAbility = find_ability(card, &"RESIST")
	# Element-matched: a RESIST naming MAGIC does nothing at all against a PHYSICAL hit.
	if resist != null and resist.element == element:
		f *= 1.0 - resist.get_resist_fraction()
	var resist_all: CardAbility = find_ability(card, &"RESIST_ALL")
	if resist_all != null:
		f *= 1.0 - resist_all.get_resist_fraction()
	if is_melee:
		var resist_melee: CardAbility = find_ability(card, &"RESIST_MELEE")
		if resist_melee != null:
			f *= 1.0 - resist_melee.get_resist_fraction()
		if has_keyword(card, &"DUELIST") and has_keyword(card, &"PARRY"):
			f *= 0.5
	var antidote: CardAbility = find_ability(card, &"ANTIDOTE")
	if antidote != null:
		var covered: Array = antidote.elemental_resistances
		var elements: Array = ANTIDOTE_DEFAULT if covered.is_empty() else covered
		if element in elements:
			f *= 0.5
	return f

## Finds the first ability on this card whose keyword matches. Definition-level and deliberately
## stance-BLIND: deck metrics rate a card as printed, before it is ever on a board in a stance.
## The runtime counterpart is TCGCardInstance.find_active_ability_with_keyword, which is stance-aware
## — do not use this to answer "is this keyword live right now".
static func find_ability(card: CardDefinition, keyword: StringName) -> CardAbility:
	for ab: CardAbility in [card.attack_ability, card.defense_ability, card.passive_ability,
			card.gear_ability, card.special_ability]:
		if ab != null and ab.keyword == keyword:
			return ab
	return null

static func has_keyword(card: CardDefinition, keyword: StringName) -> bool:
	if keyword in card.keywords:
		return true
	return find_ability(card, keyword) != null

# ---------------------------------------------------------------------------
# Deck sections (ported verbatim from tools/tcg_sim/deck_stats.gd)
# ---------------------------------------------------------------------------

static func _dominant_faction(by_faction: Dictionary) -> int:
	var best: int = -1
	var best_n: int = -1
	for f: int in by_faction:
		if int(by_faction[f]) > best_n:
			best_n = int(by_faction[f])
			best = f
	return best

## Runs the shipped validator plus the deck builder's stricter caps, so a "legal" deck here is one
## a player could actually assemble in the Deck Editor.
static func _legality(deck: DeckDefinition, card_db: Object) -> Dictionary:
	var result: Dictionary = deck.validate(TCGConst.DeckMode.STANDARD, card_db)
	var icons: int = 0
	var minions: int = 0
	for cid: StringName in deck.card_ids:
		var card: CardDefinition = card_db.get_card(cid)
		if card == null:
			continue
		if card.card_class == TCGConst.CardClass.ICON:
			icons += 1
		elif card.card_class == TCGConst.CardClass.MINION:
			minions += 1
	var builder_errors: Array[String] = []
	# Mirrors deck_builder_controller.gd MAX_ICONS / MAX_MINIONS.
	if icons > 6:
		builder_errors.append("%d Icons exceeds the builder cap of 6" % icons)
	if minions > 20:
		builder_errors.append("%d Minions exceeds the builder cap of 20" % minions)
	return {
		"valid": bool(result["valid"]) and builder_errors.is_empty(),
		"errors": result["errors"],
		"builder_errors": builder_errors,
	}

static func _composition(by_class: Dictionary, by_rarity: Dictionary, copies: Dictionary) -> Dictionary:
	var copy_hist: Dictionary = {}  # copies-of-a-card -> how many distinct cards run that many
	for cid: StringName in copies:
		var n: String = str(copies[cid])
		copy_hist[n] = int(copy_hist.get(n, 0)) + 1
	return {
		"composition": {
			"icons": int(by_class.get(TCGConst.CardClass.ICON, 0)),
			"minions": int(by_class.get(TCGConst.CardClass.MINION, 0)),
			"gear": int(by_class.get(TCGConst.CardClass.GEAR, 0)),
			"specials": int(by_class.get(TCGConst.CardClass.SPECIAL, 0)),
		},
		"rarity_mix": {
			"common": int(by_rarity.get(CoreEnums.Rarity.COMMON, 0)),
			"odd": int(by_rarity.get(CoreEnums.Rarity.ODD, 0)),
			"rare": int(by_rarity.get(CoreEnums.Rarity.RARE, 0)),
			"exotic": int(by_rarity.get(CoreEnums.Rarity.EXOTIC, 0)),
		},
		"copy_histogram": copy_hist,
	}

## Copy-weighted creature statlines, both printed and stance-effective. Stance-effective damage is
## `attack + attack_ability.damage_modifier`; stance-effective shield is
## `defense + defense_ability.shield_modifier`. HP-scaler keywords are excluded from the damage
## figure (board-state dependent, not printable) — they are counted under keyword tech.
static func _creature_stats(creatures: Array[CardDefinition]) -> Dictionary:
	var groups: Dictionary = {
		"all": creatures,
		"icons": creatures.filter(func(c: CardDefinition) -> bool: return c.card_class == TCGConst.CardClass.ICON),
		"minions": creatures.filter(func(c: CardDefinition) -> bool: return c.card_class == TCGConst.CardClass.MINION),
	}
	var out: Dictionary = {}
	for key: String in groups:
		var list: Array = groups[key]
		var hp: int = 0
		var atk: int = 0
		var dfn: int = 0
		var spd: int = 0
		var eff_dmg_total: int = 0
		var eff_shd_total: int = 0
		var eff_spd_total: int = 0
		var hit_sizes: Array[int] = []
		for card: CardDefinition in list:
			hp += card.hp
			atk += card.attack
			dfn += card.defense
			spd += card.speed
			var eff_dmg: int = card.attack + (card.attack_ability.damage_modifier if card.attack_ability else 0)
			var eff_shd: int = card.defense + (card.defense_ability.shield_modifier if card.defense_ability else 0)
			var eff_spd: int = card.speed + (card.attack_ability.speed_modifier if card.attack_ability else 0)
			eff_dmg_total += eff_dmg
			eff_shd_total += eff_shd
			eff_spd_total += eff_spd
			hit_sizes.append(eff_dmg)
		var n: int = list.size()
		out["stats_" + key] = {
			"count": n,
			"hp_total": hp, "hp_mean": safe_div(hp, n),
			"attack_total": atk, "attack_mean": safe_div(atk, n),
			"defense_total": dfn, "defense_mean": safe_div(dfn, n),
			"speed_total": spd, "speed_mean": safe_div(spd, n),
			"eff_damage_total": eff_dmg_total, "eff_damage_mean": safe_div(eff_dmg_total, n),
			"eff_shield_total": eff_shd_total, "eff_shield_mean": safe_div(eff_shd_total, n),
			"eff_speed_total": eff_spd_total, "eff_speed_mean": safe_div(eff_spd_total, n),
			# Total damage output per combat phase if every body swung at its effective speed.
			"damage_per_phase": _damage_per_phase(list),
		}
		if key == "all":
			hit_sizes.sort()
			out["hit_size"] = {
				"mean": safe_div(eff_dmg_total, n),
				"median": (float(hit_sizes[n / 2]) if n > 0 else 0.0),
				"min": (hit_sizes[0] if n > 0 else 0),
				"max": (hit_sizes[n - 1] if n > 0 else 0),
				# See two_resist_retention(): the round-up bonus small hits keep behind two stacked
				# 50% resists, averaged over the deck's creatures.
				"two_resist_retention": safe_div(
					hit_sizes.reduce(func(acc: float, h: int) -> float:
						return acc + two_resist_retention(h), 0.0), n),
			}
	return out

## Sum over creatures of (effective attack-stance damage × effective speed) — the deck's raw
## per-phase ceiling if every body were awake, in ATTACK stance, and unblocked.
static func _damage_per_phase(list: Array) -> int:
	var total: int = 0
	for card: CardDefinition in list:
		var dmg: int = card.attack + (card.attack_ability.damage_modifier if card.attack_ability else 0)
		var spd: int = maxi(1, card.speed + (card.attack_ability.speed_modifier if card.attack_ability else 0))
		total += dmg * spd
	return total

## Spawn-point economics. Every class now spends from the same pool of points a turn
## (SPAWN_POINTS_PER_TURN), and unspent points do not carry.
##
## The creature-only figures (total/mean/histogram/turns_to_deploy/bodies_per_turn) keep their
## original meaning so they stay comparable with earlier audit runs — they answer "how long to get
## this deck's bodies down". The support_* figures alongside them price the Gear/Special package,
## and deck_* sums the two: the real number of turns the whole 40 cards costs, which is what the
## support ladder actually changed.
static func _tempo(
	creatures: Array[CardDefinition],
	gear: Array[CardDefinition],
	specials: Array[CardDefinition]
) -> Dictionary:
	var total_cost: int = 0
	var cost_hist: Dictionary = {}
	for card: CardDefinition in creatures:
		var cost: int = spawn_cost(card)
		total_cost += cost
		cost_hist[str(cost)] = int(cost_hist.get(str(cost), 0)) + 1
	var n: int = creatures.size()

	var support_cost: int = 0
	var support_hist: Dictionary = {}
	var support_n: int = gear.size() + specials.size()
	for list: Array in [gear, specials]:
		for card: CardDefinition in list:
			var cost: int = spawn_cost(card)
			support_cost += cost
			support_hist[str(cost)] = int(support_hist.get(str(cost), 0)) + 1

	var deck_cost: int = total_cost + support_cost
	var deck_n: int = n + support_n
	return {
		"tempo": {
			"total_spawn_cost": total_cost,
			"mean_spawn_cost": safe_div(total_cost, n),
			"cost_histogram": cost_hist,
			# Turns of SPAWN_POINTS_PER_TURN needed to deploy the whole creature package.
			"turns_to_deploy": safe_div(total_cost, TCGConst.SPAWN_POINTS_PER_TURN),
			# Bodies landable on an average turn at 3 points.
			"bodies_per_turn": (TCGConst.SPAWN_POINTS_PER_TURN / safe_div(total_cost, n)) if n > 0 and total_cost > 0 else 0.0,
			# Gear + Specials: the tempo tax the support ladder introduced. A deck whose support
			# package is mostly Common still pays ~nothing; a Rare/Exotic-heavy one pays turns.
			"support_spawn_cost": support_cost,
			"mean_support_spawn_cost": safe_div(support_cost, support_n),
			"support_cost_histogram": support_hist,
			# Share of the deck's total point cost spent on support rather than bodies.
			"support_cost_share": safe_div(support_cost, deck_cost),
			# The whole 40-card list, which is what actually competes for the per-turn pool.
			"deck_spawn_cost": deck_cost,
			"mean_deck_spawn_cost": safe_div(deck_cost, deck_n),
			"deck_turns_to_deploy": safe_div(deck_cost, TCGConst.SPAWN_POINTS_PER_TURN),
		}
	}

static func _elements(creatures: Array[CardDefinition], specials: Array[CardDefinition]) -> Dictionary:
	var atk_elem: Dictionary = {}
	var def_elem: Dictionary = {}
	var special_elem: Dictionary = {}
	var atk_type: Dictionary = {}
	# Expected element stacks applied per landed attack-stance hit: chance × stacks.
	var stack_pressure: Dictionary = {}
	var physical_attackers: int = 0
	var melee_attackers: int = 0

	for card: CardDefinition in creatures:
		var ab: CardAbility = card.attack_ability
		var elem: int = ab.element if ab else CoreEnums.ElementType.PHYSICAL
		var atype: int = ab.attack_type if ab else CoreEnums.AttackType.MELEE
		atk_elem[str(elem)] = int(atk_elem.get(str(elem), 0)) + 1
		atk_type[str(atype)] = int(atk_type.get(str(atype), 0)) + 1
		if elem == CoreEnums.ElementType.PHYSICAL:
			physical_attackers += 1
		if atype == CoreEnums.AttackType.MELEE:
			melee_attackers += 1
		var expected: float = expected_stacks_per_hit(card)
		if expected > 0.0:
			stack_pressure[str(elem)] = float(stack_pressure.get(str(elem), 0.0)) + expected
		var dab: CardAbility = card.defense_ability
		var delem: int = dab.element if dab else CoreEnums.ElementType.PHYSICAL
		def_elem[str(delem)] = int(def_elem.get(str(delem), 0)) + 1

	for card: CardDefinition in specials:
		var sab: CardAbility = card.get_special_ability()
		var selem: int = sab.element if sab else CoreEnums.ElementType.PHYSICAL
		special_elem[str(selem)] = int(special_elem.get(str(selem), 0)) + 1

	var n: int = creatures.size()
	return {
		"elements": {
			"attack_histogram": atk_elem,
			"defense_histogram": def_elem,
			"special_histogram": special_elem,
			"expected_stacks_per_hit": stack_pressure,
			"total_stack_pressure": _sum_values(stack_pressure),
		},
		"attack_types": {
			"histogram": atk_type,
			"melee_share": safe_div(melee_attackers, n),
			# Undead bodies innately halve PHYSICAL damage only, so a deck's physical share is
			# exactly its exposure to that resist. RESIST_MELEE / DUELIST key off melee_share.
			"physical_share": safe_div(physical_attackers, n),
		},
	}

## Copy-weighted keyword counts. Mirrors TCGCardInstance.has_intrinsic_keyword(): the card's own
## keywords array plus the keyword named by each of its abilities. Gear keywords count too because
## equipping grants them to the holder.
static func _keywords(cards: Array[CardDefinition]) -> Dictionary:
	var counts: Dictionary = {}
	for card: CardDefinition in cards:
		var seen: Dictionary = card_keyword_set(card)
		for kw: StringName in seen:
			counts[String(kw)] = int(counts.get(String(kw), 0)) + 1

	return {
		"keywords": counts,
		"keyword_tech": {
			"defensive": _count_group(counts, DEFENSIVE_KEYWORDS),
			"offensive": _count_group(counts, OFFENSIVE_KEYWORDS),
			"hp_scalers": _count_group(counts, HP_SCALER_KEYWORDS),
			"sustain": _count_group(counts, SUSTAIN_KEYWORDS),
			"auras": _count_group(counts, AURA_KEYWORDS),
		},
		"keyword_tech_totals": {
			"defensive": _sum_group(counts, DEFENSIVE_KEYWORDS),
			"offensive": _sum_group(counts, OFFENSIVE_KEYWORDS),
			"hp_scalers": _sum_group(counts, HP_SCALER_KEYWORDS),
			"sustain": _sum_group(counts, SUSTAIN_KEYWORDS),
			"auras": _sum_group(counts, AURA_KEYWORDS),
		},
	}

static func _count_group(counts: Dictionary, group: Array[StringName]) -> Dictionary:
	var out: Dictionary = {}
	for kw: StringName in group:
		var n: int = int(counts.get(String(kw), 0))
		if n > 0:
			out[String(kw)] = n
	return out

static func _sum_group(counts: Dictionary, group: Array[StringName]) -> int:
	var total: int = 0
	for kw: StringName in group:
		total += int(counts.get(String(kw), 0))
	return total

## What the gear package can add once equipped. Gear stats bake straight into the holder's
## statline (TCGCardInstance._apply_gear_stat_bonuses), so these sum directly onto the board.
static func _gear_package(gear: Array[CardDefinition]) -> Dictionary:
	var hp: int = 0
	var atk: int = 0
	var dfn: int = 0
	var spd: int = 0
	var potions: int = 0
	var by_subclass: Dictionary = {}
	var elements: Dictionary = {}
	for card: CardDefinition in gear:
		hp += card.hp
		atk += card.attack
		dfn += card.defense
		spd += card.speed
		var sub: String = card.subclass.to_lower()
		by_subclass[sub] = int(by_subclass.get(sub, 0)) + 1
		if sub == "potion":
			potions += 1
		var ab: CardAbility = card.get_gear_ability()
		if ab != null and ab.element != CoreEnums.ElementType.PHYSICAL:
			elements[str(ab.element)] = int(elements.get(str(ab.element), 0)) + 1
	return {
		"gear_package": {
			"count": gear.size(),
			"potions": potions,
			"by_subclass": by_subclass,
			"stat_totals": {"hp": hp, "attack": atk, "defense": dfn, "speed": spd},
			# A non-physical weapon overrides the holder's ATTACK-stance element entirely
			# (TCGCardInstance.get_element_for_stance precedence).
			"element_granting": elements,
		}
	}

static func _specials_package(specials: Array[CardDefinition]) -> Dictionary:
	var by_target: Dictionary = {}
	var dmg: int = 0
	var heal: int = 0
	var splash: int = 0
	for card: CardDefinition in specials:
		by_target[str(card.special_target_type)] = int(by_target.get(str(card.special_target_type), 0)) + 1
		if card.splash_radius > 0:
			splash += 1
		var ab: CardAbility = card.get_special_ability()
		if ab != null:
			if ab.damage_modifier > 0:
				dmg += ab.damage_modifier
			if ab.element == CoreEnums.ElementType.HEAL:
				heal += 1
	return {
		"specials_package": {
			"count": specials.size(),
			"by_target_type": by_target,
			"authored_damage_modifier_total": dmg,
			"heal_specials": heal,
			"splash_specials": splash,
		}
	}

## Two-sided Undead accounting: a deck's Undead count is simultaneously its physical armour and
## its heal liability.
static func _exposure(creatures: Array[CardDefinition], living_vec: Array[int]) -> Dictionary:
	var heal_attackers: int = 0
	var poison_attackers: int = 0
	for card: CardDefinition in creatures:
		var ab: CardAbility = card.attack_ability
		if ab == null:
			continue
		if ab.element == CoreEnums.ElementType.HEAL:
			heal_attackers += 1
		elif ab.element == CoreEnums.ElementType.POISON:
			poison_attackers += 1
	return {
		"exposure": {
			"undead_bodies": living_vec[1],
			# What this deck brings AGAINST an Undead opponent.
			"heal_element_attackers": heal_attackers,
			# Wasted entirely into an Undead opponent (they are poison-immune).
			"poison_element_attackers": poison_attackers,
		}
	}

## Mean dodge chance across the deck's creatures — a flat multiplier on all expected incoming
## damage, independent of element.
static func _mean_dodge(creatures: Array[CardDefinition]) -> float:
	var total: float = 0.0
	for card: CardDefinition in creatures:
		var ab: CardAbility = find_ability(card, &"DODGE")
		if ab != null:
			total += float(ab.get_dodge_pct()) / 100.0
	return safe_div(total, creatures.size())

static func _defense_profile(creatures: Array[CardDefinition]) -> Dictionary:
	var melee: Dictionary = {}
	var ranged: Dictionary = {}
	var resist_coverage: Dictionary = {}
	var immune: Dictionary = {}
	for element: int in ALL_ELEMENTS:
		var m_total: float = 0.0
		var r_total: float = 0.0
		var immune_n: int = 0
		for card: CardDefinition in creatures:
			var mf: float = survival_fraction(card, element, true)
			var rf: float = survival_fraction(card, element, false)
			if mf <= 0.0:
				immune_n += 1
			m_total += maxf(mf, 0.0)
			r_total += maxf(rf, 0.0)
		melee[str(element)] = safe_div(m_total, creatures.size())
		ranged[str(element)] = safe_div(r_total, creatures.size())
		immune[str(element)] = immune_n

	for card: CardDefinition in creatures:
		var resist: CardAbility = find_ability(card, &"RESIST")
		if resist != null:
			var key: String = str(resist.element)
			resist_coverage[key] = int(resist_coverage.get(key, 0)) + 1

	return {
		"defense_profile": {
			"survival_vs_melee": melee,
			"survival_vs_ranged": ranged,
			"immune_bodies": immune,
			# Which elements this deck's element-matched RESIST abilities actually name. A RESIST is
			# worth nothing against any element outside this set.
			"resist_element_coverage": resist_coverage,
			"resist_all_bodies": creatures.filter(func(c: CardDefinition) -> bool: return find_ability(c, &"RESIST_ALL") != null).size(),
			"resist_melee_bodies": creatures.filter(func(c: CardDefinition) -> bool: return find_ability(c, &"RESIST_MELEE") != null).size(),
			"antidote_bodies": creatures.filter(func(c: CardDefinition) -> bool: return find_ability(c, &"ANTIDOTE") != null).size(),
			"mean_dodge": _mean_dodge(creatures),
		}
	}

## Share of the deck's attack-stance damage delivered in each element, and how much of it is melee
## (the only kind RESIST_MELEE and DUELIST answer).
static func _offense_profile(creatures: Array[CardDefinition]) -> Dictionary:
	var by_element: Dictionary = {}
	var melee_damage: int = 0
	var total_damage: int = 0
	for card: CardDefinition in creatures:
		var ab: CardAbility = card.attack_ability
		var element: int = ab.element if ab else CoreEnums.ElementType.PHYSICAL
		var dmg: int = card.attack + (ab.damage_modifier if ab else 0)
		by_element[str(element)] = float(by_element.get(str(element), 0.0)) + float(dmg)
		total_damage += dmg
		if ab == null or ab.attack_type == CoreEnums.AttackType.MELEE:
			melee_damage += dmg
	var shares: Dictionary = {}
	for key: String in by_element:
		shares[key] = safe_div(float(by_element[key]), total_damage)
	return {
		"offense_profile": {
			"damage_by_element": by_element,
			"damage_share_by_element": shares,
			"total_damage": total_damage,
			"melee_damage_share": safe_div(melee_damage, total_damage),
		}
	}

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

## Reads a dotted path ("stats_all.hp_total") out of a nested Dictionary as a float. Returns 0.0
## for any missing segment so a new metric can be added without crashing on older rows.
static func dig(row: Dictionary, path: String) -> float:
	var node: Variant = row
	for part: String in path.split("."):
		if typeof(node) != TYPE_DICTIONARY or not (node as Dictionary).has(part):
			return 0.0
		node = (node as Dictionary)[part]
	return float(node) if typeof(node) in [TYPE_INT, TYPE_FLOAT] else 0.0

static func safe_div(num: float, den: float) -> float:
	return 0.0 if den == 0.0 else num / den

static func _sum_values(d: Dictionary) -> float:
	var total: float = 0.0
	for k: Variant in d:
		total += float(d[k])
	return total

## Formats a pillar value per its PILLARS "fmt" entry ("1f" keeps one decimal, "int" rounds).
static func format_pillar_value(pillar: Dictionary, value: float) -> String:
	if String(pillar.get("fmt", "int")) == "1f":
		return "%.1f" % value
	return str(int(round(value)))
