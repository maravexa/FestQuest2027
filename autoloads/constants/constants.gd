## Constants — facade autoload that imports domain-specific constant files.
## Each domain file is self-contained and can be toggled on/off per game layer.
## All external code accesses everything through Constants.ENUM_NAME.
## Never duplicate HealEffMatrix elsewhere. (Architecture Invariant #1)
extends Node

# ── Architecture Invariants (Rules 11–15) ────────────────────────────────────
# 11. All currency mutations through CurrencyMgr. Credits → Doubloons exchange
#     enforced at manager level, never in UI code.
# 12. CyberGIRL theme values read from CyberDeckThemeMgr, never hardcoded.
#     CYBER_ color constants in Constants are fallback defaults only.
# 13. Each autoload owns its serialize() -> Dictionary and deserialize(data).
#     SaveManager orchestrates but never reaches into autoload internals.
# 14. Mod types identified by folder: user://mods/cards/, /cosmetics/, /themes/.
#     ModLoader routes to type-specific handlers. The filesystem is the schema.
# 15. NetworkManager is transparent. MatchManager never checks if networked.
# ─────────────────────────────────────────────────────────────────────────────

## Single source of truth for the build number.
const BUILD_VERSION: String = "0.7.4-Alpha"

## Season 26 release switch — the one line that decides whether S26 is a shipped season.
##
## While this is FALSE, Season 26 has no in-play unlock path at all: clearing the Season 25 board
## to the Tournament tier no longer opens it, and its cards, guild filters, bounty board page and
## bracket acts stay hidden exactly like the unreleased Season 27. The only way in is a dev cheat
## (`/vampirates26`, or `/opensesame` which unlocks everything) — enough to keep authoring and
## balance-testing S26 inside a shipped build without exposing it to players.
##
## The reason it is off for 0.4.3-Alpha: S26 card art is 22% complete (55 of 251 cards), so
## unlocking it would hand the player 196 guild-coloured fallback rectangles as the reward for
## finishing Season 25.
##
## Flip to TRUE once the art is finished and the season is balance-tested. That single change
## restores the normal earn-it-by-playing path (StatsMgr.is_s26_campaign_unlocked) with no other
## edit anywhere — the cheat keeps working alongside it.
const S26_RELEASED: bool = false

# ---------------------------------------------------------------------------
# Domain file imports
# ---------------------------------------------------------------------------
const _Core = preload("res://autoloads/constants/core_enums.gd")
const _TCG  = preload("res://autoloads/constants/tcg_constants.gd")
const _OW   = preload("res://autoloads/constants/overworld_constants.gd")
const _Script = preload("res://autoloads/constants/script_constants.gd")
const _TD   = preload("res://autoloads/constants/tower_defense_constants.gd")
# Planned: _RPG (0.5.0), _Stock (0.6.0)

# ---------------------------------------------------------------------------
# Core enums (re-exported from core_enums.gd)
# ---------------------------------------------------------------------------
const LivingType   = _Core.LivingType
const Season       = _Core.Season
const Rarity       = _Core.Rarity
const GuildFaction = _Core.GuildFaction
const ElementType  = _Core.ElementType
const AttackType   = _Core.AttackType
const ATTACK_TYPE_ICON = _Core.ATTACK_TYPE_ICON
const LIVING_TYPE_ICON  = _Core.LIVING_TYPE_ICON
const GEAR_SUBCLASS_ICON = _Core.GEAR_SUBCLASS_ICON
const SPECIAL_SCROLL_ICON = _Core.SPECIAL_SCROLL_ICON
const LoreType          = _Core.LoreType
const WikiArticleType   = _Core.WikiArticleType

# ---------------------------------------------------------------------------
# TCG enums (re-exported from tcg_constants.gd)
# ---------------------------------------------------------------------------
const CardClass         = _TCG.CardClass
const Stance            = _TCG.Stance
const CreatureState     = _TCG.CreatureState
const BoardRow          = _TCG.BoardRow
const TurnPhase         = _TCG.TurnPhase
const DeckMode          = _TCG.DeckMode
const BracketType       = _TCG.BracketType
const AIPersonalityMode = _TCG.AIPersonalityMode

# ---------------------------------------------------------------------------
# Overworld enums (re-exported from overworld_constants.gd)
# ---------------------------------------------------------------------------
const GearSubtype   = _OW.GearSubtype
const DamageType    = _OW.DamageType
const TargetType    = _OW.TargetType
const SpecialTarget = _OW.SpecialTarget

# ---------------------------------------------------------------------------
# Scripts / Script Forge constants (re-exported from script_constants.gd)
# ---------------------------------------------------------------------------
const RAM_BUDGET_BY_RARITY      = _Script.RAM_BUDGET_BY_RARITY
const OPERATOR_SLOTS_BY_RARITY  = _Script.OPERATOR_SLOTS_BY_RARITY

# ---------------------------------------------------------------------------
# Tower-defense / IconsTD tuning (re-exported from tower_defense_constants.gd)
# ---------------------------------------------------------------------------
const TD_RANGE_MELEE_CELLS       = _TD.RANGE_MELEE_CELLS
const TD_RANGE_RANGED_CELLS      = _TD.RANGE_RANGED_CELLS
const TD_RANGE_SPELL_CELLS       = _TD.RANGE_SPELL_CELLS
const TD_DEFENSE_RANGE_MULT      = _TD.DEFENSE_RANGE_MULT
const TD_STANCE_SWITCH_SECONDS = _TD.STANCE_SWITCH_SECONDS
const TD_DEFENSE_DAMAGE_MULT = _TD.DEFENSE_DAMAGE_MULT
const TD_DEFENSE_COOLDOWN_LIMIT = _TD.DEFENSE_COOLDOWN_LIMIT
const TD_MELEE_STUN_SECONDS_ATTACK = _TD.MELEE_STUN_SECONDS_ATTACK
const TD_MELEE_STUN_SECONDS_DEFENSE = _TD.MELEE_STUN_SECONDS_DEFENSE
const TD_MELEE_STUN_RECOVERY_SECONDS = _TD.MELEE_STUN_RECOVERY_SECONDS
const TD_EXECUTION_HP_FRACTION = _TD.EXECUTION_HP_FRACTION
const TD_EXECUTION_DAMAGE_MULT = _TD.EXECUTION_DAMAGE_MULT
const TD_TOWER_MAX_LEVEL         = _TD.TOWER_MAX_LEVEL
const TD_TOWER_XP_TO_NEXT        = _TD.TOWER_XP_TO_NEXT
const TD_TOWER_LEVEL_DAMAGE_BONUS = _TD.TOWER_LEVEL_DAMAGE_BONUS
const TD_TOWER_XP_PER_DAMAGE     = _TD.TOWER_XP_PER_DAMAGE
const TD_TOWER_XP_PER_KILL       = _TD.TOWER_XP_PER_KILL
const TD_BASE_COOLDOWN           = _TD.BASE_COOLDOWN
const TD_COOLDOWN_MULT           = _TD.COOLDOWN_MULT
const TD_SPLASH_FRACTION         = _TD.SPLASH_FRACTION
const TD_SPELL_INHERENT_SPLASH_CELLS = _TD.SPELL_INHERENT_SPLASH_CELLS
const TD_START_ESSENCE           = _TD.START_ESSENCE
const TD_TOWER_COST_BASE         = _TD.TOWER_COST_BASE
const TD_TOWER_COST_STEP         = _TD.TOWER_COST_STEP
const TD_SPECIAL_UNLOCK_BASE     = _TD.SPECIAL_UNLOCK_BASE
const TD_SPECIAL_UNLOCK_STEP     = _TD.SPECIAL_UNLOCK_STEP
const TD_SPECIAL_COOLDOWN_SECONDS = _TD.SPECIAL_COOLDOWN_SECONDS
const TD_EARLY_WAVE_BONUS_PER_CREEP = _TD.EARLY_WAVE_BONUS_PER_CREEP
const TD_EARLY_WAVE_BONUS_CAP      = _TD.EARLY_WAVE_BONUS_CAP
const TD_MINION_KILL_ESSENCE_BASE      = _TD.MINION_KILL_ESSENCE_BASE
const TD_MINION_KILL_ESSENCE_PER_BLOCK = _TD.MINION_KILL_ESSENCE_PER_BLOCK
const TD_ICON_KILL_ESSENCE_BASE        = _TD.ICON_KILL_ESSENCE_BASE
const TD_ICON_KILL_ESSENCE_PER_BLOCK   = _TD.ICON_KILL_ESSENCE_PER_BLOCK
const TD_KILL_ESSENCE_BLOCK_WAVES      = _TD.KILL_ESSENCE_BLOCK_WAVES
const TD_MELEE_STUN_CHANCE_ATTACK   = _TD.MELEE_STUN_CHANCE_ATTACK
const TD_MELEE_STUN_CHANCE_DEFENSE  = _TD.MELEE_STUN_CHANCE_DEFENSE
const TD_RANGED_CRIT_CHANCE_ATTACK  = _TD.RANGED_CRIT_CHANCE_ATTACK
const TD_RANGED_CRIT_CHANCE_DEFENSE = _TD.RANGED_CRIT_CHANCE_DEFENSE
const TD_CRIT_DAMAGE_MULT           = _TD.CRIT_DAMAGE_MULT
const TD_TICK_INTERVAL           = _TD.TICK_INTERVAL

# ---------------------------------------------------------------------------
# Core constants (re-exported from core_enums.gd)
# ---------------------------------------------------------------------------
const HealEffMatrix             = _Core.HealEffMatrix
const COPPER                    = _Core.COPPER
const SILVER                    = _Core.SILVER
const GOLD                      = _Core.GOLD
const MAX_COPIES                = _Core.MAX_COPIES
const MAX_COPIES_MINION         = _Core.MAX_COPIES_MINION
const DATASHARD_CONTENT_RANGES  = _Core.DATASHARD_CONTENT_RANGES
const DATASHARD_EXOTIC_MAX_ITEMS = _Core.DATASHARD_EXOTIC_MAX_ITEMS
const STACKING_ELEMENTS         = _Core.STACKING_ELEMENTS
const ANTIDOTE_ELEMENTS         = _Core.ANTIDOTE_ELEMENTS
const ELEMENT_PIP_NAMES         = _Core.ELEMENT_PIP_NAMES
const ELEMENT_EFFECTS           = _Core.ELEMENT_EFFECTS
const RARITY_COLORS             = _Core.RARITY_COLORS
const STAT_COLORS               = _Core.STAT_COLORS
const MINION_PILLARS            = _Core.MINION_PILLARS
const GUILD_COLORS              = _Core.GUILD_COLORS
const GUILD_ALT_COLORS          = _Core.GUILD_ALT_COLORS
const GUILD_FILL_COLORS         = _Core.GUILD_FILL_COLORS
const GUILD_DISPLAY_NAMES       = _Core.GUILD_DISPLAY_NAMES
const GUILD_SEASON_MAP          = _Core.GUILD_SEASON_MAP
const GUILD_LOAD_ORDER          = _Core.GUILD_LOAD_ORDER
const ELEMENT_COLORS            = _Core.ELEMENT_COLORS
const WIKI_FULL_UNLOCK_DEBUG    = _Core.WIKI_FULL_UNLOCK_DEBUG
const LORE_FULL_UNLOCK_DEBUG    = _Core.LORE_FULL_UNLOCK_DEBUG
const DEBUG_ENCRYPTED_INVENTORY = _Core.DEBUG_ENCRYPTED_INVENTORY

# ---------------------------------------------------------------------------
# TCG constants (re-exported from tcg_constants.gd)
# ---------------------------------------------------------------------------
const FRONT_ROW_SIZE            = _TCG.FRONT_ROW_SIZE
const BACK_ROW_SIZE             = _TCG.BACK_ROW_SIZE
const PLAYER_MAX_HP             = _TCG.PLAYER_MAX_HP
const SPAWN_POINTS_PER_TURN     = _TCG.SPAWN_POINTS_PER_TURN
const MAX_HAND_SIZE             = _TCG.MAX_HAND_SIZE
const DECKOUT_DAMAGE            = _TCG.DECKOUT_DAMAGE
const SPAWN_COST_ICON           = _TCG.SPAWN_COST_ICON
const SPAWN_COST_MINION_ODD     = _TCG.SPAWN_COST_MINION_ODD
const SPAWN_COST_MINION_COMMON  = _TCG.SPAWN_COST_MINION_COMMON
const SPAWN_COST_GEAR_COMMON    = _TCG.SPAWN_COST_GEAR_COMMON
const SPAWN_COST_GEAR_ODD       = _TCG.SPAWN_COST_GEAR_ODD
const SPAWN_COST_GEAR_RARE      = _TCG.SPAWN_COST_GEAR_RARE
const SPAWN_COST_SPECIAL_COMMON = _TCG.SPAWN_COST_SPECIAL_COMMON
const SPAWN_COST_SPECIAL_ODD    = _TCG.SPAWN_COST_SPECIAL_ODD
const SPAWN_COST_SPECIAL_RARE   = _TCG.SPAWN_COST_SPECIAL_RARE
const DESPAWN_SP_PENALTY        = _TCG.DESPAWN_SP_PENALTY
const RESURRECT_COST_ICON       = _TCG.RESURRECT_COST_ICON
const EXOTIC_ICON_UNLOCK_COST   = _TCG.EXOTIC_ICON_UNLOCK_COST
const POTION_DURATION_TURNS     = _TCG.POTION_DURATION_TURNS
const SUMMON_SICKNESS           = _TCG.SUMMON_SICKNESS
const DECK_RULES                = _TCG.DECK_RULES
# Derived from _TCG.KEYWORD_REGISTRY (static vars, not consts) — see tcg_constants.gd.
const KEYWORD_REGISTRY          = _TCG.KEYWORD_REGISTRY
var KEYWORDS: Array[StringName]     = _TCG.KEYWORDS
var ALL_KEYWORDS: Array[StringName] = _TCG.ALL_KEYWORDS

const KEYWORD_ALIASES          = _TCG.KEYWORD_ALIASES

## Keyword validation helpers — prefer these over raw membership tests. They delegate to
## tcg_constants.gd and resolve the retired ids in KEYWORD_ALIASES.
func is_keyword_known(kw: StringName) -> bool:
	return _TCG.is_keyword_known(kw)

func canonical_keyword(kw: StringName) -> StringName:
	return _TCG.canonical_keyword(kw)

const KEYWORD_FAMILIES          = _TCG.KEYWORD_FAMILIES

func keyword_family(kw: StringName) -> StringName:
	return _TCG.keyword_family(kw)

func keyword_param(kw: StringName) -> StringName:
	return _TCG.keyword_param(kw)

func keyword_default(kw: StringName) -> int:
	return _TCG.keyword_default(kw)

func keyword_param_label(kw: StringName) -> String:
	return _TCG.keyword_param_label(kw)

func keyword_is_parametric(kw: StringName) -> bool:
	return _TCG.keyword_is_parametric(kw)

func is_keyword_grantable(kw: StringName) -> bool:
	return _TCG.is_keyword_grantable(kw)

func keyword_rule(kw: StringName) -> String:
	return _TCG.keyword_rule(kw)

func keyword_cost_reduction_class(kw: StringName) -> int:
	return _TCG.keyword_cost_reduction_class(kw)

func keyword_cost_reduction_scope(kw: StringName) -> Dictionary:
	return _TCG.keyword_cost_reduction_scope(kw)

func keywords_in_families(families: Array[StringName]) -> Array[StringName]:
	return _TCG.keywords_in_families(families)

func parametric_keywords() -> Array[StringName]:
	return _TCG.parametric_keywords()

func is_keyword_authorable(kw: StringName) -> bool:
	return _TCG.is_keyword_authorable(kw)

func keyword_status(kw: StringName) -> StringName:
	return _TCG.keyword_status(kw)

## Element-stack naming (re-exported from core_enums.gd). Every player-facing string that applies,
## doubles or blocks a stack takes its noun from here rather than saying "pip" — see
## ELEMENT_PIP_NAMES for why.
func element_pip_label(element: int, count: int) -> String:
	return _Core.element_pip_label(element, count)

func element_pip_noun(element: int) -> String:
	return _Core.element_pip_noun(element)

# ---------------------------------------------------------------------------
# Element proc standard (re-exported from tcg_constants.gd) — how often an attack carrying a status
# element applies that element's stack, derived from card class + rarity rather than authored per
# card. See tcg_constants.gd for the table and the rationale, docs/systems/combat/elements.md for the
# player-facing rule, and TCGCardInstance.get_active_proc() for the one place it is applied.
# ---------------------------------------------------------------------------
const PROC_STANDARD_ELEMENTS        = _TCG.PROC_STANDARD_ELEMENTS
const PROC_STANDARD_EXEMPT_KEYWORDS = _TCG.PROC_STANDARD_EXEMPT_KEYWORDS
const PROC_CHANCE_MINION_COMMON     = _TCG.PROC_CHANCE_MINION_COMMON
const PROC_CHANCE_MINION_ODD        = _TCG.PROC_CHANCE_MINION_ODD
const PROC_CHANCE_ICON              = _TCG.PROC_CHANCE_ICON

func element_proc_is_standardized(element: int, keyword: StringName) -> bool:
	return _TCG.element_proc_is_standardized(element, keyword)

func element_proc_chance_pct(card_class: int, rarity: int) -> int:
	return _TCG.element_proc_chance_pct(card_class, rarity)


# Combat tuning (re-exported from tcg_constants.gd) — balance values for the
# TCG damage pipeline. See tcg_constants.gd for per-constant documentation.
const HEAL_VS_UNDEAD_MULT       = _TCG.HEAL_VS_UNDEAD_MULT
const CHEF_MASTERY_HEAL_MULT    = _TCG.CHEF_MASTERY_HEAL_MULT
const SPLASH_FRACTION           = _TCG.SPLASH_FRACTION
const MAX_DODGE_CHANCE_PCT      = _TCG.MAX_DODGE_CHANCE_PCT
const GEAR_STEAL_CHANCES        = _TCG.GEAR_STEAL_CHANCES
const STORM_TICK_DAMAGE         = _TCG.STORM_TICK_DAMAGE
const BURN_TICK_DAMAGE          = _TCG.BURN_TICK_DAMAGE
const POISON_TICK_DAMAGE        = _TCG.POISON_TICK_DAMAGE
const FROST_ONE_PIP_FREEZE_CHANCE = _TCG.FROST_ONE_PIP_FREEZE_CHANCE
const FROST_GUARANTEED_FREEZE_PIPS = _TCG.FROST_GUARANTEED_FREEZE_PIPS
const MULTI_ATTACK_PROC_MULT     = _TCG.MULTI_ATTACK_PROC_MULT
const MULTI_ATTACK_PROC_THRESHOLD = _TCG.MULTI_ATTACK_PROC_THRESHOLD
const TCG_OPENING_HAND_SIZE     = _TCG.TCG_OPENING_HAND_SIZE
const TCG_MAX_TURNS             = _TCG.TCG_MAX_TURNS

# ---------------------------------------------------------------------------
# Static helper: resolve_heal_multiplier
# Returns the effect multiplier for (effect_type, target_living_type).
# Positive = healing, negative = damage, zero = no effect.
# ---------------------------------------------------------------------------
func resolve_heal_multiplier(effect_type: String, target_living_type: int) -> float:
	if not HealEffMatrix.has(effect_type):
		push_warning("Constants.resolve_heal_multiplier: unknown effect_type '%s'" % effect_type)
		return 0.0
	var row: Vector3 = HealEffMatrix[effect_type]
	match target_living_type:
		LivingType.LIVING:
			return row.x
		LivingType.UNDEAD:
			return row.y
		LivingType.MECH:
			return row.z
		_:
			push_warning("Constants.resolve_heal_multiplier: unknown LivingType %d" % target_living_type)
			return 0.0

# ---------------------------------------------------------------------------
# Attack type icon texture (cached). Returns the melee/ranged glyph texture, or
# null if the attack type has no mapped icon.
# ---------------------------------------------------------------------------
var _attack_type_icon_cache: Dictionary = {}

func get_attack_type_icon(attack_type: int) -> Texture2D:
	if _attack_type_icon_cache.has(attack_type):
		return _attack_type_icon_cache[attack_type]
	var path: String = ATTACK_TYPE_ICON.get(attack_type, "")
	var tex: Texture2D = null
	if path != "":
		tex = load(path) as Texture2D
		if tex == null:
			push_warning("Constants.get_attack_type_icon: failed to load '%s'" % path)
	_attack_type_icon_cache[attack_type] = tex
	return tex

# ---------------------------------------------------------------------------
# Living type icon texture (cached). Returns the Living (heart) / Undead (skull)
# glyph texture, or null for Mech (and any type with no mapped icon).
# ---------------------------------------------------------------------------
var _living_type_icon_cache: Dictionary = {}

func get_living_type_icon(living_type: int) -> Texture2D:
	if _living_type_icon_cache.has(living_type):
		return _living_type_icon_cache[living_type]
	var path: String = LIVING_TYPE_ICON.get(living_type, "")
	var tex: Texture2D = null
	if path != "":
		tex = load(path) as Texture2D
		if tex == null:
			push_warning("Constants.get_living_type_icon: failed to load '%s'" % path)
	elif living_type == LivingType.MECH:
		# No Mech glyph ships on disk, so build one procedurally (a cog) — keeps the Living/Undead/Mech
		# badge family complete on the card detail name line and in the editor's living-type dropdown.
		tex = _generate_mech_icon()
	_living_type_icon_cache[living_type] = tex
	return tex

## Procedurally builds the Mech living-type glyph (a cog) once. Dark ink on transparency so it reads on
## the light-grey badge background exactly like the shipped heart (Living) / skull (Undead) glyphs.
func _generate_mech_icon() -> Texture2D:
	var size: int = 64
	var img: Image = Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c: Vector2 = Vector2(size, size) * 0.5
	var r_teeth: float = size * 0.46
	var r_body: float = size * 0.34
	var r_hole: float = size * 0.13
	var tooth_count: int = 8
	var ink: Color = Color(0.12, 0.13, 0.16, 1.0)
	for y: int in size:
		for x: int in size:
			var p: Vector2 = Vector2(float(x) + 0.5, float(y) + 0.5) - c
			var d: float = p.length()
			if d <= r_hole:
				continue  # center hole stays transparent
			var inside: bool = d <= r_body
			if not inside and d <= r_teeth:
				# Tooth band: opaque only over the middle ~52% of each evenly spaced angular segment.
				var seg: float = TAU / float(tooth_count)
				var within: float = fposmod(atan2(p.y, p.x), seg) / seg
				if absf(within - 0.5) <= 0.26:
					inside = true
			if inside:
				img.set_pixel(x, y, ink)
	return ImageTexture.create_from_image(img)

# ---------------------------------------------------------------------------
# Card detail name-line badge (cached). Resolves the glyph shown at the far right
# of the card name in the detail preview:
#   GEAR    → icon by subclass (weapon/sword, amulet, shield, armor, potion)
#   SPECIAL with the "Scroll" subclass → scroll glyph
#   everything else (creatures, other specials) → Living/Undead glyph by living
#     type (Mech, and any unmapped subclass, resolve to null → no badge)
# subclass match is case-insensitive.
# ---------------------------------------------------------------------------
var _badge_icon_cache: Dictionary = {}

func get_card_detail_badge_icon(card_class: int, subclass: String, living_type: int) -> Texture2D:
	var key: String = subclass.strip_edges().to_lower()
	if card_class == CardClass.GEAR:
		return _load_badge_icon(GEAR_SUBCLASS_ICON.get(key, ""))
	if card_class == CardClass.SPECIAL and key == "scroll":
		return _load_badge_icon(SPECIAL_SCROLL_ICON)
	return get_living_type_icon(living_type)

func _load_badge_icon(path: String) -> Texture2D:
	if path == "":
		return null
	if _badge_icon_cache.has(path):
		return _badge_icon_cache[path]
	var tex: Texture2D = load(path) as Texture2D
	if tex == null:
		push_warning("Constants._load_badge_icon: failed to load '%s'" % path)
	_badge_icon_cache[path] = tex
	return tex
