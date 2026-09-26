## TCGCardInstance — a runtime card with mutable state.
## Wraps an immutable CardDefinition with current HP, shields, element stacks,
## equipped gear, creature state, stance, and owner/controller tracking.
class_name TCGCardInstance
extends RefCounted

## The immutable card template this instance is based on.
var definition: CardDefinition = null

# ---------------------------------------------------------------------------
# Stats
# ---------------------------------------------------------------------------

var current_hp: int = 0
var max_hp: int = 0
var current_attack: int = 0
var current_defense: int = 0
var current_speed: int = 0
var current_shield: int = 0  ## Shield buffer, absorbs damage before HP
var base_shield: int = 0     ## Resets to this each draw phase

## Exact pre-rounding SHD ratio carried across consecutive stance flips. A visible 2/5 becomes
## ceil(40% of 7) = 3/7 in DEFENSE, then returns to 2/5 instead of ratcheting upward from the rounded
## 3/7. Any damage, regeneration, aura-cap change, or other shield mutation makes the expected
## current/cap pair stop matching and the next flip takes a fresh ratio from the live values.
var _stance_shield_ratio_num: int = -1
var _stance_shield_ratio_den: int = 1
var _stance_shield_expected_current: int = -1
var _stance_shield_expected_capacity: int = -1

# ---------------------------------------------------------------------------
# Creature state
# ---------------------------------------------------------------------------

var creature_state: Constants.CreatureState = Constants.CreatureState.PORTAL
var stance: Constants.Stance = Constants.Stance.DEFENSE
var turns_until_active: int = 0

# ---------------------------------------------------------------------------
# Ownership
# ---------------------------------------------------------------------------

var is_stolen: bool = false
var owner_is_player: bool = true
var controller_is_player: bool = true
var board_row: Constants.BoardRow = Constants.BoardRow.FRONT

## Set once when this creature's death is folded into match statistics, so the same death is
## never double-counted across the multiple paths that can route through _handle_creature_death
## (combat, splash, momentum, reflect, sacrifice, end-of-phase cleanup).
var slain_counted: bool = false

# ---------------------------------------------------------------------------
# Element stacks
# ---------------------------------------------------------------------------

## {Constants.ElementType: int} — only for STACKING_ELEMENTS
var element_stacks: Dictionary = {}

# ---------------------------------------------------------------------------
# Painted Sirens colour mechanics (RESIST_LAST_ELEMENT / COPY_ELEMENT_ON_HIT)
# ---------------------------------------------------------------------------

## RESIST_LAST_ELEMENT (passive ability): the last element that landed an attack on this creature, or -1 when
## none yet. DamagePipeline.defense_modifiers reads it to grant 50% resistance to a repeated
## element; TCGMatchManager records it on the commit path ONLY (never the side-effect-free preview),
## so the first hit of a new element lands full and only repeats are resisted. Plain int (a
## Constants.ElementType value) so -1 can mark "unset".
var colorshift_last_hit_element: int = -1

## TAUNT_ON_HIT: the creature that has transfixed this one, or null. A mesmerized creature must spend
## its attacks on its mesmerizer for as long as that creature is still a legal target — the rule
## itself lives in TCGBoardState.get_valid_targets(), the single place every attacker (player, AI
## and preview alike) asks what it may hit, so nothing here reads this field.
##
## Set by TCGMatchManager step 14c when a TAUNT_ON_HIT carrier lands a hit, and cleared when the
## mesmerizer dies, leaves the board, or fixates somebody else. A HARD reference: a creature that
## dies is moved to the graveyard rather than freed, and get_valid_targets re-validates the
## reference on every read, so a stale one is dropped rather than followed.
var mesmerized_by: TCGCardInstance = null

## COPY_ELEMENT_ON_HIT (defense ability): an element stolen from a target that overrides BOTH stance elements
## (attack and defense) until the next COPY_ELEMENT_ON_HIT hit overwrites it. -1 = no steal active. Read at the top
## of get_element_for_stance so the stolen affinity survives stance flips and gear swaps.
var lure_element_override: int = -1

# ---------------------------------------------------------------------------
# Gear slots — each holds a TCGCardInstance (gear card) or null
# ---------------------------------------------------------------------------

var equipped_weapon: TCGCardInstance = null
var equipped_shield_gear: TCGCardInstance = null
var equipped_armor: TCGCardInstance = null
var equipped_amulet: TCGCardInstance = null
var equipped_consumable: TCGCardInstance = null
var gear_equipped_this_turn: bool = false    ## 1 permanent gear per creature per turn
var consumable_used_this_turn: bool = false   ## 1 consumable per creature per turn

## Rounds remaining before equipped_consumable expires, or 0 when no potion is equipped.
## Card-facing turns (rounds), NOT the doubled game-turns that `buffs` uses: ticked once per
## round by TCGMatchManager._execute_end_phase for the side whose turn is about to begin, on
## the same upkeep pass as element-stack decay. Set to Constants.POTION_DURATION_TURNS on equip.
var consumable_turns_remaining: int = 0

# ---------------------------------------------------------------------------
# Combat phase tracking
# ---------------------------------------------------------------------------

var combat_turns_remaining: int = 0  ## Set from speed stat at start of COMBAT phase
var _combat_turns_set: bool = false  ## True after stance is committed on first attack
var turns_on_board: int = 0  ## Incremented each draw phase for STEALTH_100 tracking

# ---------------------------------------------------------------------------
# Dodge buff (from special cards granting temporary dodge)
# ---------------------------------------------------------------------------

var dodge_buff_active: bool = false
var dodge_buff_chance: float = 0.0
var dodge_buff_turns: int = 0
## Display name of the card that most recently applied a dodge buff, for the preview's Active
## Effects column. "" when unknown. Never read by combat logic.
var dodge_buff_source: String = ""
## Where that dodge source sits relative to this creature — an EffectSource kind constant
## (Self / Ally / Enemy / Special / Gear / Element). Display-only, like dodge_buff_source.
var dodge_buff_source_kind: String = ""

# Damage-resistance buff (from special cards granting temporary resistance to ALL damage
# types, e.g. Arcane Barrier). Reduces incoming attack and special/splash damage by a
# percentage, honoured in both the direct-attack pipeline and resolve_incoming_damage.
var damage_resist_buff_active: bool = false
var damage_resist_buff_pct: float = 0.0
var damage_resist_buff_turns: int = 0
## Display name of the card that most recently applied a resistance buff. Display-only, like
## dodge_buff_source.
var damage_resist_buff_source: String = ""
## EffectSource kind for that resistance source. Display-only.
var damage_resist_buff_source_kind: String = ""

# ---------------------------------------------------------------------------
# Runtime keyword grants
# ---------------------------------------------------------------------------

## Keywords granted to this creature at RUN TIME, `{StringName -> int ticks remaining}`, where
## PERMANENT_KEYWORD_GRANT means "until something revokes it". Folded into has_keyword() on top of
## the printed set and the aura set.
##
## Before this existed a card could only get a keyword from its definition, its gear or a
## BROADCAST-family aura, so every temporary keyword effect had to grow its own parallel system:
## apply_dodge_buff() and apply_damage_resist_buff() are each a bespoke set of fields with their own
## tick, dispel and display handling, and HEAL_IMMUNE had to ship as a broadcast aura purely
## because a targeted grant did not exist. Those two are the intended first customers of this
## channel, but they are deliberately NOT migrated yet — they carry a magnitude (a chance, a
## percentage) that this channel does not model, so folding them in is its own change.
##
## Deliberately kept OUT of the per-stance printed-keyword cache: that cache means exactly "printed
## on the card and its gear", is keyed by stance, and is invalidated only by gear mutations. Grants
## are OR-ed in at query time instead, so granting or expiring one needs no invalidation and can
## never corrupt the cache.
var temp_keywords: Dictionary = {}

## Duration meaning "never expires on its own" in temp_keywords.
const PERMANENT_KEYWORD_GRANT: int = -1

# ---------------------------------------------------------------------------
# Buffs & status
# ---------------------------------------------------------------------------

## Array of {id: StringName, stat: String, amount: int, turns_remaining: int, source: String,
## source_kind: String}
## `turns_remaining` is in DOUBLED game-turns (see apply_buff); `source` is the display name of
## the card that applied it and `source_kind` an EffectSource kind constant, or "" — both are
## display-only, never read by combat logic.
var buffs: Array[Dictionary] = []
## Side-wide timed Special effects currently covering this creature. Unlike `buffs`, these belong
## to the BOARD: dispel cannot permanently remove them, leaving the board removes them, and a newly
## placed creature receives every still-live effect for its side. Each entry is one aura and owns
## an `effects` array of `{stat, amount}` rows plus the board aura's exact half-turn countdown.
var board_aura_effects: Array[Dictionary] = []
var is_stunned: bool = false
## Display name + EffectSource kind of whatever inflicted the current stun (a special card, an
## on-hit STUN proc, a LAUNCHER's own recoil). Cleared with the stun. Display-only.
var stun_source: String = ""
var stun_source_kind: String = ""
## Display name + EffectSource kind of whatever froze this creature (FROST stacks, a freeze proc).
## Cleared with the freeze. Display-only.
var frozen_source: String = ""
var frozen_source_kind: String = ""

## Feast of Champions' remaining owner-upkeep HEAL pulses. Unlike a stat buff this has an active
## payload: Living creatures heal, Mechs ignore it, and Undead take 150% true damage. The cast
## resolves pulse one immediately and stores the remaining two here.
var feast_heal_amount: int = 0
var feast_heal_turns: int = 0
var feast_heal_source: String = ""
var feast_heal_source_kind: String = ""

## Recurring damage applied by Specials, stored per source so overlapping casts stack independently.
## Entries count owner upkeeps rather than doubled game-turns. Noxmist is the first carrier.
var damage_over_time_effects: Array[Dictionary] = []

## Runtime living-type override (used by Necromancy / Grave Robbing to convert a
## creature to UNDEAD without touching the immutable CardDefinition).
var _living_type_overridden: bool = false
var current_living_type: Constants.LivingType = Constants.LivingType.LIVING
var is_frozen: bool = false
## LAUNCHER: turns remaining where this creature cannot attack (2 after a launch fire).
## Decremented once per end phase for the owning player's creatures.
var lost_turn_count: int = 0

## FERAL_VENGEANCE (Mama Trash Cat's "Feral Vengeance"). Two counters rather than one, because the
## keyword pays out on the turn AFTER the deaths that earned it:
##   vengeance_pending — allies slain since the last payout, banked and not yet spendable.
##   vengeance_attack  — the bonus currently live, added to effective attack and spent this turn.
## arm_vengeance() moves pending → live at the top of the carrier's turn; clear_vengeance() zeroes
## the live half at the end of it. A single counter would either pay out mid-turn (after
## commit_combat_turns had already fixed the count, so the turns would be unspendable) or carry
## indefinitely — neither is "for the next turn".
var vengeance_pending: int = 0
var vengeance_attack: int = 0
## Display name + EffectSource kind of the ability banking the vengeance, for the Active Effects row.
var vengeance_source: String = ""
var vengeance_source_kind: String = ""

## Permanent combat bonuses from kill triggers (BLOODLUST, OVERSHIELD_ON_DEATH).
## Added to effective stats in get_effective_attack() / get_effective_shield().
## Persist through aura recalculation, stance changes, and shield resets.
var bonus_attack: int = 0
var bonus_shield: int = 0
## Display name + EffectSource kind of the keyword that granted each kill bonus (normally the
## creature's own Bloodlust / Bonehunter ability, or the gear granting it). Set by add_kill_bonus();
## display-only, never read by combat logic.
var bonus_attack_source: String = ""
var bonus_attack_source_kind: String = ""
var bonus_shield_source: String = ""
var bonus_shield_source_kind: String = ""

## OVERSHIELD — bone armour (OVERSHIELD_ON_DEATH). The amount by which this creature's shield CAP is raised
## above get_effective_shield(), and the thing that makes the keyword self-limiting.
##
## It is NOT part of get_effective_shield(): the card's printed maximum never grows. What it does is
## let current_shield sit above that maximum and, crucially, it is **eroded by damage and never
## restored**. reset_shields() hands back `effective + overshield`, so the regular buffer refills
## every turn exactly as it always did while the bone armour only ever comes back by harvesting
## another corpse.
##
## Why it is not simply `bonus_shield` (the BLOODLUST-style permanent stat bonus it used to be):
## raising the MAX meant reset_shields() refilled the whole stack every single turn, so an
## unanswered Bonehunter grew without limit and chipping at it accomplished nothing — it was back at
## full next upkeep. As a decaying cap extension the same board of corpses still makes it enormous,
## but every point of damage that lands is a point it does not get back. Round 36 measures this.
##
## Damage eats the bone armour FIRST (see _absorb_shield): it is the outer layer, and if it were
## consumed last the self-refilling regular buffer would shield it from ever being whittled at all,
## which is the exact defect this replaced.
var overshield: int = 0
## Display name + EffectSource kind of what granted the overshield. Display-only, like the
## bonus_* sources above.
var overshield_source: String = ""
var overshield_source_kind: String = ""

## OVERHEAL — the HP mirror of `overshield`, and the same contract: the amount by which current_hp
## is allowed to sit ABOVE max_hp, granted by the cap-growth keywords (MAX_HEAL, OVERHEAL_PER_TURN).
##
## max_hp itself stays pinned at what the card was printed with (plus gear and stat buffs, which are
## permanent identity rather than accrual). Overheal is eroded by damage and **never healed back**:
## `heal_up_to_max()` tops the creature up to max_hp and no further, so a point of overheal that gets
## chipped off only returns by growing the cap again.
##
## In ordinary play this changes less than the overshield rework did — nothing refills HP each turn,
## so a raised max and an overheal look the same until something removes them. It exists so that
## "reduce HP to the maximum if it is above it" is a well-defined operation, which is what DISPEL
## needs (see dispel_to_spawn_state).
var overheal: int = 0

## Multiply banking (the Deer Herd's MAX_HEAL growth): 1 when the carrier spent none of its combat
## actions during its own turn, otherwise 0. Banked by TCGUpkeepResolver.bank_multiply_turns and paid
## out (then zeroed) at the next upkeep. Transient accrual, never serialized — a corpse or recalled
## card does not carry it (see clear_combat_status).
var multiply_banked: int = 0
## Display name + EffectSource kind of what granted the overheal. Display-only.
var overheal_source: String = ""
var overheal_source_kind: String = ""

# ---------------------------------------------------------------------------
# Aura / board awareness — recalculated each board refresh
# ---------------------------------------------------------------------------

## Cached aura stat bonuses from friendly sources. Updated by update_aura_bonuses().
var _cached_aura_bonuses: Dictionary = {"damage": 0, "shield": 0, "speed": 0}
## Keywords granted to this creature by friendly BROADCAST auras (Crescent Academy Professors).
## Recomputed every aura refresh; reported by has_keyword() but NOT has_intrinsic_keyword(), so a
## granted keyword can drive combat yet never feeds another aura (no recursion).
var _cached_aura_keywords: Array[StringName] = []
## The ABILITIES behind those grants (one per broadcasting ally, de-duplicated by keyword), so a
## granted keyword can be read with its parameter and element — see find_active_ability_with_keyword.
var _cached_aura_abilities: Array[CardAbility] = []

## True if at least one other friendly creature exists. Used by UNTARGETABLE_UNTIL_LAST.
var _has_friendly_allies: bool = false

## FIRE's suppression budget for THIS turn: HP of healing still to be blocked, refilled from the
## creature's FIRE pips at the top of its controller's turn (TCGMatchManager DRAW step 2, beside
## reset_shields — the two element suppressions are siblings and are armed together).
##
## A BUDGET rather than a per-heal tax, so several small heals in one turn are blocked by the same
## total a single big one would be — and so the HP bar's forecast, which sums the upkeep's sources
## and subtracts the pips once, is exactly what lands however the engine happens to split the payout.
var heal_suppression_remaining: int = 0

## HP this creature will regain at its next upkeep — DISPLAY-ONLY, and board-derived, so it is
## refreshed by TCGBoardState.refresh_all_auras alongside the aura cache rather than computed on
## read (a CardSlot sees one instance and cannot ask about the MENDING singer three squares away).
## The authority is TCGUpkeepResolver.project_upkeep_heal; nothing in the engine reads this back.
var projected_upkeep_heal: int = 0
## Display-only SHD total expected after the next owner upkeep under this match's stance rate.
var projected_upkeep_shield: int = 0

## DOUBLE_ABILITY — true while this creature's active-stance ability numbers are doubled for the
## current round. Rolled ONCE per turn by roll_spellweave(), called from the DRAW phase before
## shields reset, so every reader of it (both stat getters, the element-stack proc, CLEANSE) sees
## one consistent answer for the whole round and none of them has to roll.
##
## Rolling per-turn rather than per-cast is deliberate: get_effective_attack() and
## get_effective_shield() are documented as pure reads that "touch no state and cache nothing"
## (see get_attack_in_stance), and the AI and the card preview both call them freely. A roll inside
## either would make the displayed number disagree with the number the swing actually used.
var spellweave_active: bool = false

# ---------------------------------------------------------------------------
# LAN multiplayer (display-only reconstruction)
# ---------------------------------------------------------------------------

## Stable per-match network id, assigned lazily by the authoritative host when this instance
## is first serialized into a snapshot. 0 = unassigned. Lets a viewer's relayed action refer
## back to the exact board creature the host knows. Never used in single-player.
var net_id: int = 0

## When true, this is a display-only instance rebuilt on a viewer (client/spectator) from a
## host snapshot — NOT an authoritative engine instance. The effective-stat getters and
## can_attack() short-circuit to the authoritative values the host sent, so the viewer renders
## exactly what the host computed instead of re-deriving from base stats + auras (which it
## cannot do faithfully without the hidden full board). Always false on the host and in
## single-player, so the live engine is completely unaffected.
var net_display: bool = false
var net_attack: int = 0      ## Authoritative effective attack (display mode)
var net_shield: int = 0      ## Authoritative effective shield (display mode)
var net_speed: int = 0       ## Authoritative effective speed (display mode)
var net_can_attack: bool = false  ## Authoritative can_attack() (display mode)
var net_can_surface: bool = false  ## Authoritative can_surface_to_attack() (display mode)
var net_spawn_cost: int = -1      ## Authoritative turn price for a revealed hand card

# ---------------------------------------------------------------------------
# Factory
# ---------------------------------------------------------------------------

## Creates a new TCGCardInstance from a CardDefinition.
static func create_from_definition(card_def: CardDefinition, is_player: bool) -> TCGCardInstance:
	var inst: TCGCardInstance = TCGCardInstance.new()
	inst.definition = card_def
	inst.current_hp = card_def.hp
	inst.max_hp = card_def.hp
	inst.current_attack = card_def.attack
	inst.current_defense = card_def.defense
	inst.current_speed = card_def.speed
	inst.base_shield = card_def.defense
	inst.current_shield = inst.base_shield
	inst.owner_is_player = is_player
	inst.controller_is_player = is_player
	inst.current_living_type = card_def.living_type

	# Summoning sickness based on card class. Icons and Minions both sit out a single turn
	# (SLEEPING → AWAKE); only a sickness of 2+ uses the face-down PORTAL state.
	var sickness: int = Constants.SUMMON_SICKNESS.get(card_def.card_class, 1)
	inst.turns_until_active = sickness
	if sickness >= 2:
		inst.creature_state = Constants.CreatureState.PORTAL
	else:
		inst.creature_state = Constants.CreatureState.SLEEPING

	# HASTE: bypass summoning sickness — creature enters play in AWAKE state
	var has_haste: bool = (&"HASTE" in card_def.keywords)
	if not has_haste and card_def.passive_ability != null:
		has_haste = card_def.passive_ability.keyword == &"HASTE"
	if has_haste:
		inst.creature_state = Constants.CreatureState.AWAKE
		inst.turns_until_active = 0

	# All creatures spawn in defense stance — player must right-click to go offensive
	inst.stance = Constants.Stance.DEFENSE
	# Sync current_shield immediately so defense_ability.shield_modifier takes effect on spawn,
	# not deferred until the next upkeep's reset_shields() call.
	inst.current_shield = inst.get_effective_shield()

	return inst

# ---------------------------------------------------------------------------
# State progression
# ---------------------------------------------------------------------------

## Advances creature state toward AWAKE. Returns the new state.
func advance_state() -> Constants.CreatureState:
	if creature_state == Constants.CreatureState.AWAKE:
		return creature_state
	turns_until_active -= 1
	if turns_until_active <= 0:
		creature_state = Constants.CreatureState.AWAKE
	elif creature_state == Constants.CreatureState.PORTAL:
		creature_state = Constants.CreatureState.SLEEPING
	return creature_state

## Clears per-turn flags for gear and consumable usage.
func reset_turn_flags() -> void:
	gear_equipped_this_turn = false
	consumable_used_this_turn = false

## DOUBLE_ABILITY — rolls this round's doubling for a carrier. Called from the DRAW phase BEFORE
## reset_shields(), so a successful weave is already reflected in the shield the creature resets to.
## A non-carrier is always cleared to false, so losing the keyword mid-match (e.g. a DISPEL that
## strips it, or a stolen gear that granted it) cannot leave a stale doubling latched on.
func roll_spellweave() -> void:
	if not has_keyword(&"DOUBLE_ABILITY"):
		spellweave_active = false
		return
	spellweave_active = randi() % 100 < get_keyword_pct(&"DOUBLE_ABILITY")

## Resets current_shield at the start of each turn — to whatever projected_shield() says the buffer
## comes back to. Split into the two so the board's SHIELD bar can mark the cells that are about to
## refill using the exact number the reset will use, rather than a second guess at it.
func reset_shields() -> void:
	current_shield = projected_shield()


## Restores part of the ordinary shield pool without recreating spent overshield. STORM keeps its
## existing identity by lowering the reachable recharge target. Returns the amount actually gained.
func regenerate_shields(amount: int) -> int:
	if amount <= 0:
		return 0
	var target: int = maxi(0, get_effective_shield() + overshield \
		- element_stacks.get(Constants.ElementType.STORM, 0))
	var gained: int = mini(amount, maxi(target - current_shield, 0))
	current_shield += gained
	return gained

func shield_after_regeneration(amount: int) -> int:
	var target: int = maxi(0, get_effective_shield() + overshield \
		- element_stacks.get(Constants.ElementType.STORM, 0))
	return current_shield + mini(maxi(amount, 0), maxi(target - current_shield, 0))


## The shield this creature will hold after its next upkeep reset: the effective maximum, PLUS
## whatever OVERSHIELD_ON_DEATH overshield has not been chewed through yet, MINUS one point per STORM pip —
## and never less than the buffer it already has.
##
## STORM is the shield-breaker, and blocking the RECHARGE is where that identity actually bites. Its
## tick already grinds the buffer down, but a shield that refills to full every upkeep regardless
## meant the grinding reset each turn and a storm deck could never get ahead of a braced defender.
## Three pips on a 4-shield body now means it comes back to 1, not 4.
##
## Floored at 0 and clamped up to `current_shield`: a creature holding more shield than the reset
## would grant keeps it (only damage takes shield away), and heavy storm cannot drive the buffer
## negative — it just stops the refill.
func projected_shield() -> int:
	var target: int = get_effective_shield() + overshield \
		- element_stacks.get(Constants.ElementType.STORM, 0)
	return maxi(current_shield, maxi(target, 0))

## Sets combat_turns_remaining from base speed as an initial estimate.
## The actual count is recalculated on the first attack once stance is committed.
func prepare_for_combat() -> void:
	combat_turns_remaining = get_effective_speed()
	_combat_turns_set = false
	_committed_turn_total = 0

## The sub-turn count committed at this creature's first swing of the phase. Kept only so the number
## SPENT so far stays derivable (`_committed_turn_total - combat_turns_remaining`) after the count
## has been decremented — which is what recommit_combat_turns_for_stance() needs to re-derive a
## remainder for a new stance without ever handing back a turn that was already used.
var _committed_turn_total: int = 0

## On a creature's first attack of the COMBAT phase, lock in its combat sub-turn count from
## effective speed now that stance is committed (prepare_for_combat ran before stance was final).
## No-op once set for the phase. Replaces the three-line _combat_turns_set boilerplate that was
## inlined at every attack entry point in the match manager.
func commit_combat_turns() -> void:
	if not _combat_turns_set:
		_combat_turns_set = true
		combat_turns_remaining = get_effective_speed()
		_committed_turn_total = combat_turns_remaining

## Re-derives the remaining sub-turns for the stance the creature is holding NOW, after it has
## already swung this phase. Call it immediately after a post-commit stance flip.
##
## commit_combat_turns() fixes the count from the speed of the stance the creature swung in, which is
## why flipping stance afterwards used to be forbidden outright: a Harlequin Jo who committed 2 turns
## from her ATTACK-stance Split Kick (+1 SPD) would otherwise carry both into DEFENSE, where she only
## earns 1. This re-derives instead of forbidding — turns ALREADY SPENT are preserved and the
## remainder is recomputed against the new stance's effective speed:
##
##     spent     = committed total - what is left
##     remaining = max(effective speed in the new stance - spent, 0)
##
## So Jo, having swung once of two, braces with 0 left (1 - 1) and gives up her second swing for the
## shield; an equal-speed creature that swung once of two keeps its second swing, which now lands at
## DEFENSE damage. No creature can ever end up holding a turn its current stance does not earn, and
## the operation is its own inverse — flipping back re-derives from the same `spent`.
##
## Does NOT touch _combat_turns_set: the creature has still acted this phase, and the caller's own
## "are there turns left" gate is what stops a fully spent body from flipping for a free shield.
func recommit_combat_turns_for_stance() -> void:
	if not _combat_turns_set:
		return
	var spent: int = _committed_turn_total - combat_turns_remaining
	combat_turns_remaining = maxi(get_effective_speed() - spent, 0)
	_committed_turn_total = spent + combat_turns_remaining

## The SPEED number to PAINT on a board card: attacks left this turn once the creature has swung,
## its full effective speed before that. Attacking spends a sub-turn, and the player needs to see
## that count come down — a 3-speed body that has swung twice should read "1", not "3".
##
## Deliberately a DISPLAY value rather than a change to get_effective_speed(): the effective stat
## feeds control taxes and AI decisions, while this value counts attacks already spent in the live
## combat phase. The stat is untouched; only the number on the card follows the attacks.
func get_display_speed() -> int:
	return combat_turns_remaining if _combat_turns_set else get_effective_speed()

## True once the creature has committed to an action this COMBAT phase (every action path
## calls commit_combat_turns() before resolving). Read by the AI combat loop to tell a
## creature's first activation from a follow-up sub-turn — a surfaced UNTARGETABLE creature dives
## back under only AFTER it has landed a swing, never instead of one.
func has_acted_this_combat() -> bool:
	return _combat_turns_set

## Switches stance to the given value.
## Normalizes current_shield to the same percentage of the new stance's capacity, rounded up.
## Stance changes therefore never act as shield regeneration: an empty pool stays empty, while
## 2/5 SHD switching to a +2 SHD defense stance becomes ceil(40% of 7) = 3/7.
func switch_stance(new_stance: Constants.Stance) -> void:
	if stance == new_stance:
		return
	var old_effective: int = get_effective_shield()
	var old_capacity: int = old_effective + overshield
	var ratio_num: int = clampi(current_shield, 0, old_capacity)
	var ratio_den: int = maxi(old_capacity, 1)
	if current_shield == _stance_shield_expected_current \
			and old_capacity == _stance_shield_expected_capacity \
			and _stance_shield_ratio_num >= 0:
		ratio_num = _stance_shield_ratio_num
		ratio_den = _stance_shield_ratio_den
	stance = new_stance
	var new_effective: int = get_effective_shield()
	var new_capacity: int = new_effective + overshield
	current_shield = clampi(ceili(float(ratio_num) * float(new_capacity) / float(ratio_den)),
		0, new_capacity)
	_stance_shield_ratio_num = ratio_num
	_stance_shield_ratio_den = ratio_den
	_stance_shield_expected_current = current_shield
	_stance_shield_expected_capacity = new_capacity
	# NOTE: switch_stance emits NO signals. It is a plain property assignment only.

# ---------------------------------------------------------------------------
# Effective stats (include gear, stance, element stacks)
# ---------------------------------------------------------------------------

## Effective attack = base(+gear already applied) + attack_ability modifier (ATTACK stance only) - hex_stacks + aura bonuses + bonus_attack + ATTACK_PLUS_HP (current_hp, ATTACK stance only). Floor at 0.
## ATTACK_EQUALS_HP (the Trashfighter Sliders) REPLACES the printed base attack with current HP in ATTACK
## stance — see _bodyweight_base() — instead of adding to it the way ATTACK_PLUS_HP does.
func get_effective_attack() -> int:
	if net_display:
		return net_attack
	var total: int = _bodyweight_base()  # base already includes gear bonuses from _apply_gear_stat_bonuses
	# Stance ability modifier — ONLY when in attack stance.
	# AMPLIFY (Tutelage) exception: on a Scholar's attack ability the damage_modifier is the
	# tutelage GRANT (how much of a stat the empowered ally gains), not bonus self-damage, so it is
	# NOT added here — a Scholar attacking an enemy hits for its base attack only. See
	# TCGMatchManager._resolve_research_attack.
	if stance == Constants.Stance.ATTACK:
		if definition != null and definition.attack_ability != null \
				and definition.attack_ability.keyword != &"EMPOWER_ICON":
			total += definition.attack_ability.damage_modifier
			# DOUBLE_ABILITY: the ability modifier lands twice this round. Only the ability's own
			# number doubles — gear, auras and the printed base are untouched, so the keyword
			# scales what the spell does rather than everything the caster is holding.
			if spellweave_active:
				total += definition.attack_ability.damage_modifier
	# Spell-damage potion (e.g. Magic Potion): grants its gear ability's damage_modifier as bonus
	# attack while the holder attacks with the SPELL type in EITHER stance. Unlike a flat potion
	# stat boost (baked into current_attack at equip time), this bonus is conditional on the active
	# attack type, so it is recomputed here every time effective attack is read. get_active_attack_type()
	# already resolves the active stance's ability, so a SPELL defense ability qualifies too. Melee/ranged
	# attackers holding the same potion get nothing.
	if equipped_consumable != null \
			and get_active_attack_type() == Constants.AttackType.SPELL:
		var consumable_def: CardDefinition = equipped_consumable.definition
		if consumable_def != null:
			var consumable_ability: CardAbility = consumable_def.get_gear_ability()
			if consumable_ability != null \
					and consumable_ability.attack_type == Constants.AttackType.SPELL \
					and consumable_ability.damage_modifier > 0:
				total += consumable_ability.damage_modifier
	# Hex stacks reduce attack
	total -= element_stacks.get(Constants.ElementType.HEX, 0)
	# Aura bonuses from friendly sources (VALOR, RALLY, COMPANION, ATTACK_PER_MAGE, ATTACK_PER_CASTER).
	# These are passive damage buffs, independent of the stance ability, so they apply in BOTH
	# stances — the base attack stat is also shown in defense stance; only the attack_ability
	# damage modifier (above) is gated to ATTACK stance. A VALOR printed on an attack ability
	# (Empress Rachel's) is stance-gated at the broadcaster, so AuraCalculator zeroes it when its
	# carrier is not in ATTACK stance.
	total += _cached_aura_bonuses.get("damage", 0)
	# Permanent kill-trigger bonus (BLOODLUST)
	total += bonus_attack
	# FERAL_VENGEANCE: temporary damage for the next turn, earned when friendly creatures die.
	total += vengeance_attack
	# The ADDITIVE half of the HP→damage family (ATTACK stance only; see _bodyweight_base for the
	# replacing half and the full 2x2):
	#   ATTACK_PLUS_HP      — +1 damage per current HP.
	#   ATTACK_PLUS_HALF_HP — +1 damage per TWO current HP, rounded down (the Trashfighter Sliders).
	# Both are skipped entirely under ATTACK_EQUALS_HP or ATTACK_EQUALS_HALF_HP, which have already spent current
	# HP as the BASE — a card carrying an adder alongside a replacer would otherwise count its HP
	# twice. ATTACK_PLUS_HP wins over ATTACK_PLUS_HALF_HP on a card that somehow prints both, since it is the
	# strictly larger term; this mirrors ATTACK_EQUALS_HP winning over ATTACK_EQUALS_HALF_HP below.
	if stance == Constants.Stance.ATTACK \
			and not has_keyword(&"ATTACK_EQUALS_HP") and not has_keyword(&"ATTACK_EQUALS_HALF_HP"):
		if has_keyword(&"ATTACK_PLUS_HP"):
			total += current_hp
		elif has_keyword(&"ATTACK_PLUS_HALF_HP"):
			total += current_hp / 2  # integer division — rounds down, as the keyword specifies
	return maxi(total, 0)

## The starting value of get_effective_attack(): normally `current_attack`, but two keywords REPLACE
## the PRINTED attack stat (definition.attack) with a function of current HP in ATTACK stance.
## These are the REPLACING half of the HP→damage family; ATTACK_PLUS_HP and ATTACK_PLUS_HALF_HP are the ADDING
## half and are applied in get_effective_attack() above, which skips them whenever either keyword
## here is present so HP is never counted twice.
##
##   ATTACK_EQUALS_HP    (Deer Herd)            — printed attack becomes current HP.
##   ATTACK_EQUALS_HALF_HP  (Bakers)               — printed attack becomes current HP / 2, rounded DOWN.
##
## ATTACK_EQUALS_HP's original carriers, the Trashfighter Sliders, moved to ATTACK_PLUS_HALF_HP's additive half
## rate; the Trashfighter Deer Herd now carries it on its "Trample" attack ability, pairing the
## keyword with MAX_HEAL so the herd's per-turn growth IS its damage growth.
##
## Both preserve every runtime modifier already folded into current_attack — equipped gear,
## temporary buffs, AMPLIFY grants — as a delta on top, so a Baker still gets full value from a
## weapon; only its own printed attack is displaced. ATTACK_EQUALS_HP wins if a card somehow carries both,
## since it is the strictly larger term.
##
## DEFENSE stance is untouched: a Slider or a Baker in DEFENSE swings for its printed attack as
## always. Contrast ATTACK_PLUS_HP, which ADDS current HP to the
## base rather than replacing it, and therefore stacks with neither.
func _bodyweight_base() -> int:
	if stance != Constants.Stance.ATTACK:
		return current_attack
	var hp_base: int = -1
	if has_keyword(&"ATTACK_EQUALS_HP"):
		hp_base = current_hp
	elif has_keyword(&"ATTACK_EQUALS_HALF_HP"):
		hp_base = current_hp / 2  # integer division — rounds down, as the keyword specifies
	if hp_base < 0:
		return current_attack
	var printed: int = definition.attack if definition != null else 0
	return hp_base + (current_attack - printed)

## Effective shield = the maximum/reset value: base_shield (defense + gear bonuses) +
## defense_ability modifier (DEFENSE stance only) - shred_stacks + bonus_shield. Floor at 0.
## This is the value shields reset to at the start of each turn, BEFORE any OVERSHIELD_ON_DEATH overshield is
## added back on top — the bone armour deliberately does not raise this printed maximum.
## Use current_shield to read the actual remaining buffer (depletes as damage is taken).
func get_effective_shield() -> int:
	if net_display:
		return net_shield
	var total: int = base_shield  # base defense + gear bonuses (baked in at equip time)
	# Stance ability modifier — ONLY when in defense stance
	if stance == Constants.Stance.DEFENSE:
		if definition != null and definition.defense_ability != null:
			total += definition.defense_ability.shield_modifier
			# DOUBLE_ABILITY — mirrors the attack-stance doubling in get_effective_attack().
			if spellweave_active:
				total += definition.defense_ability.shield_modifier
	# Shred stacks reduce shield. (SHIELD_BREAK used to be read HERE, doubling the SHRED penalty on
	# the creature CARRYING it — the Grill Fork's wearer paid for its own keyword and stripped
	# nothing. It is an attacker's on-hit keyword now; see TCGMatchManager._resolve_attack.)
	var shred_stacks: int = element_stacks.get(Constants.ElementType.SHRED, 0)
	total -= shred_stacks
	# Aura bonuses from friendly sources (INSPIRATION, FORMATION, etc.)
	total += _cached_aura_bonuses.get("shield", 0)
	# Permanent kill-trigger bonus (OVERSHIELD_ON_DEATH)
	total += bonus_shield
	return maxi(total, 0)

## Effective attack / shield as they WOULD read in `target_stance`, leaving the card's actual stance
## untouched. Drives the card detail panel's "(AS/DF)" stat pairs, which show what a creature hits
## and blocks for in EACH stance so the player can weigh flipping it.
##
## Implemented by swapping `stance` across the read rather than re-deriving the stance-gated terms
## (attack_ability.damage_modifier, ATTACK_PLUS_HP, defense_ability.shield_modifier) at the call site: a
## second copy of that logic would silently drift from the real one the moment a keyword is added.
## Safe because both getters are pure reads — they touch no state and cache nothing — and the swap
## is restored before returning, within one synchronous call.
func get_attack_in_stance(target_stance: int) -> int:
	var saved: int = stance
	stance = target_stance
	var value: int = get_effective_attack()
	stance = saved
	return value


func get_shield_in_stance(target_stance: int) -> int:
	var saved: int = stance
	stance = target_stance
	var value: int = get_effective_shield()
	stance = saved
	return value



## Speed the creature would have in `target_stance`, including that stance ability's speed_modifier
## (and everything else get_effective_speed folds in — auras, FURY, frost). The detail panel prints
## both, so a card whose ability changes its speed — Mama Trash Cat's Frenzy is +1 in ATTACK — reads
## as "2 / 1" beside the DMG and SHD pairs instead of as one number that silently means "right now".
func get_speed_in_stance(target_stance: int) -> int:
	var saved: int = stance
	stance = target_stance
	var value: int = get_effective_speed()
	stance = saved
	return value


## Returns the CardAbility that drives the creature's current stance.
## ATTACK stance → attack_ability; DEFENSE stance → defense_ability.
## Falls back to attack_ability if the active stance's ability is null.
func get_active_ability() -> CardAbility:
	match stance:
		Constants.Stance.ATTACK:
			if definition != null and definition.attack_ability != null:
				return definition.attack_ability
		Constants.Stance.DEFENSE:
			if definition != null and definition.defense_ability != null:
				return definition.defense_ability
	if definition != null:
		return definition.attack_ability
	return null

## Returns the ability that would drive the creature's attack in `p_stance` (independent of the
## stance it is actually in). Mirrors get_active_ability's fallback to attack_ability.
func get_ability_for_stance(p_stance: Constants.Stance) -> CardAbility:
	if definition == null:
		return null
	if p_stance == Constants.Stance.DEFENSE and definition.defense_ability != null:
		return definition.defense_ability
	return definition.attack_ability

## The ability that SUPPLIES the creature's current attack element — the equipped weapon's gear
## ability when it is overriding (the same condition get_element_for_stance applies), otherwise the
## active-stance ability. Null only when the creature has no ability at all.
##
## This exists because the element and the PROC that rides on it were read from two different
## places: the element came from the weapon, while `elemental_chance` / `stack_count` were read off
## the creature's own ability. A weapon that authored a chance therefore did nothing with it — the
## engine asked the wielder instead — which is why Resonance Grenade's "100%" storm proc had never
## fired on a holder whose own ability rolls 0.
##
## A COPY_ELEMENT_ON_HIT-stolen element has no ability behind it at all, so it falls through to the stance ability,
## as does every creature with no weapon.
func get_element_source_ability(p_stance: Constants.Stance) -> CardAbility:
	if lure_element_override < 0 and p_stance == Constants.Stance.ATTACK and equipped_weapon != null:
		var weapon_def: CardDefinition = equipped_weapon.definition
		if weapon_def != null:
			var weapon_ability: CardAbility = weapon_def.get_gear_ability()
			if weapon_ability != null \
					and weapon_ability.element != Constants.ElementType.PHYSICAL \
					and weapon_ability.element != Constants.ElementType.NONE:
				return weapon_ability
	return get_ability_for_stance(p_stance)


## Proc chance (0-100), stack count, and double-proc chance for the element this creature is
## currently attacking with.
##
## The chance is the HIGHER of the wielder's own ability and the ability that supplied the element,
## because both rules have to keep working: a Mages Guild staff supplies FIRE and leaves the chance
## to the mage holding it (every shipped staff authors no chance at all), while a weapon that DOES
## author one — Resonance Grenade — must be able to proc in the hands of a fighter who has none.
## Taking the max means equipping gear can never make a creature's own proc worse than it was
## bare-handed.
##
## THE ELEMENT PROC STANDARD is applied here and nowhere else. For the creature's OWN ability the
## authored `elemental_chance` is IGNORED and replaced by the value its card class and rarity earn
## (Constants.element_proc_chance_pct): 50% for a Common Minion, 100% for an Odd-or-better Minion,
## 100% for an Icon — which additionally rolls `double_chance` to apply twice the pips. Gear keeps
## its authored number, so the max rule above still lets a weapon out-proc its wielder.
##
## Only abilities carrying a STATUS element are governed, and STUN abilities are exempt (their
## number is a stun probability, not a pip chance) — see Constants.element_proc_is_standardized.
## Everything else falls through to the authored value exactly as before.
##
## `double_chance` is REPORTED, not rolled: this is a pure read of stored state, like every other
## getter here, and the randomness belongs at the resolution site (TCGMatchManager step 10) beside
## DOUBLE_ABILITY's pip doubling.
func get_active_proc() -> Dictionary:
	var stance_ability: CardAbility = get_active_ability()
	var element_ability: CardAbility = get_element_source_ability(stance)
	var chance: int = 0
	for ability: CardAbility in [stance_ability, element_ability]:
		if ability == null:
			continue
		# The standard governs the creature's own ability only. `element_ability` is a GEAR ability
		# whenever it differs from the stance ability, and gear is not a Minion or an Icon.
		var is_own: bool = ability == stance_ability
		chance = maxi(chance, _standardized_proc_chance(ability) if is_own else ability.elemental_chance)

	# PIPS ARE ADDITIVE, AND AFFINITY IS THE REWARD.
	#
	# This used to be maxi() across the two abilities, which made an element weapon worth nothing to
	# a creature that already applied as many pips of its own — a Flame Staff on Fire Mage Mik was
	# pure damage and zero burn. Now the weapon's stack_count ADDS, but only on top of pips the
	# wielder was already applying IN THE SAME ELEMENT:
	#
	#   fire creature + fire staff  -> its own pips + the staff's  (1 -> 2, an Icon's 2 -> 3)
	#   other creature + fire staff -> the staff's alone           (flat 1)
	#
	# So matching a weapon to a caster's own element is strictly better than bolting it onto whoever
	# is holding a free slot, which is the affinity incentive the elemental guilds are built around.
	var stacks: int = 1
	if element_ability != null and element_ability != stance_ability:
		var own_stacks: int = 0
		if stance_ability != null and stance_ability.element == element_ability.element:
			own_stacks = stance_ability.stack_count
		stacks = maxi(1, own_stacks + element_ability.stack_count)
	elif stance_ability != null:
		stacks = maxi(1, stance_ability.stack_count)
	return {"chance": chance, "stacks": stacks, "double_chance": _standardized_proc_double_chance(stance_ability)}

## This creature's proc chance for one of its OWN abilities. Delegates to the definition so the
## engine and every UI that prints the number read the same implementation.
func _standardized_proc_chance(ability: CardAbility) -> int:
	if definition == null:
		return ability.elemental_chance
	return definition.proc_chance_for(ability)

## Chance (0-100) that this creature's landed proc applies double pips — Icons only, and only for an
## ability the standard actually governs.
func _standardized_proc_double_chance(ability: CardAbility) -> int:
	if ability == null or definition == null:
		return 0
	return definition.proc_double_chance_for(ability)


## Returns the element the creature would attack with in `p_stance`, weapon override included:
## an equipped weapon with a non-PHYSICAL element replaces the creature's natural element in
## ATTACK stance. This is the ONE place the "what element does this creature hit with" rule lives —
## get_active_element() is just this evaluated for the live stance. Anything that asks "is this a
## healer / a fire attacker right now?" must go through here so a gear swap or a stance flip is
## reflected immediately rather than reading the printed card.
func get_element_for_stance(p_stance: Constants.Stance) -> Constants.ElementType:
	# COPY_ELEMENT_ON_HIT: a stolen element overrides everything in BOTH stances — the siren's whole affinity
	# becomes what it last copied off a target. Highest precedence, above weapon and ability.
	if lure_element_override >= 0:
		return lure_element_override as Constants.ElementType
	if p_stance == Constants.Stance.ATTACK and equipped_weapon != null:
		var weapon_def: CardDefinition = equipped_weapon.definition
		if weapon_def != null:
			var weapon_ability: CardAbility = weapon_def.get_gear_ability()
			if weapon_ability != null \
					and weapon_ability.element != Constants.ElementType.PHYSICAL \
					and weapon_ability.element != Constants.ElementType.NONE:
				return weapon_ability.element
	var ability: CardAbility = get_ability_for_stance(p_stance)
	if ability != null:
		return ability.element
	return Constants.ElementType.PHYSICAL

## Returns the element the creature attacks with given its current stance.
## If a weapon with a non-PHYSICAL element is equipped and the creature is in ATTACK stance,
## the weapon's element overrides the creature's natural element.
func get_active_element() -> Constants.ElementType:
	return get_element_for_stance(stance)

## True when the creature's attack in its CURRENT stance is a heal (HEAL element, gear included).
## The live "is it healing right now?" question — a fire staff on a healer makes this false, a heal
## staff on a fighter makes it true.
func attacks_with_heal() -> bool:
	return get_active_element() == Constants.ElementType.HEAL

## True when EITHER stance would attack with the HEAL element right now (gear included). The
## "is this creature a healer?" question, used where the player may still flip stance to reach the
## heal — capability, not the live attack.
func can_heal_in_any_stance() -> bool:
	return get_element_for_stance(Constants.Stance.ATTACK) == Constants.ElementType.HEAL \
		or get_element_for_stance(Constants.Stance.DEFENSE) == Constants.ElementType.HEAL

## Returns the attack type the creature uses given its current stance.
##
## An equipped WEAPON retypes its bearer's swing: both the RANGED keyword ("the bearer's attacks
## become ranged") and a weapon ability's own non-melee attack_type ("attacks are ranged" on the
## Imperial Bow and the knives) override the stance ability. That override is the whole point of the
## card — it is what takes the bearer out of every melee-only gate downstream: PARRY and
## PARRY retaliation, PIP_MELEE, STUN_MELEE, RESIST_MELEE's melee half and MOMENTUM's
## melee chains all read this through TCGMatchManager._is_melee_attack().
##
## Only the weapon slot retypes. Other slots declare an attack_type as a CONDITION on the holder,
## not a grant — the Magic Potion's SPELL is "pay out while the bearer casts", and letting it retype
## would make it satisfy its own condition (see get_effective_attack).
func get_active_attack_type() -> Constants.AttackType:
	if has_keyword(&"RANGED"):
		return Constants.AttackType.RANGED
	if equipped_weapon != null and equipped_weapon.definition != null:
		var weapon_ability: CardAbility = equipped_weapon.definition.get_gear_ability()
		if weapon_ability != null and weapon_ability.attack_type != Constants.AttackType.MELEE:
			return weapon_ability.attack_type
	var ability: CardAbility = get_active_ability()
	if ability != null:
		return ability.attack_type
	return Constants.AttackType.MELEE

## Effective speed = base + active-stance speed modifier + aura bonuses
## + HERDSTRIKE (+current_hp), floored at 1, then - FROST stacks, floored at 0.
## FROST is a passive per-stack SPEED debuff — each frost pip removes one combat sub-turn,
## mirroring how HEX reduces effective attack and SHRED reduces effective shield. Only frost can
## push a creature to 0 (the non-frost floor stays at 1, so negative speed modifiers behave as
## before). Separately, EffectElements rolls the one-turn freeze at upkeep from stack depth: 50%
## with one pip and guaranteed with two or more.
func get_effective_speed() -> int:
	if net_display:
		return net_speed
	# A printed 0 uses the game's one-action baseline. Start from that baseline before adding positive
	# modifiers so a real +1 SPD buff raises a default creature from one action to two instead of
	# disappearing into the final floor.
	var total: int = maxi(current_speed, 1)
	if stance == Constants.Stance.ATTACK:
		if definition != null and definition.attack_ability != null:
			total += definition.attack_ability.speed_modifier
	elif stance == Constants.Stance.DEFENSE:
		if definition != null and definition.defense_ability != null:
			total += definition.defense_ability.speed_modifier
	# Aura bonuses (speed auras from future keywords)
	total += _cached_aura_bonuses.get("speed", 0)
	# HERDSTRIKE: authored combat turns per current HP (evaluated at first-attack time)
	if has_keyword(&"HERDSTRIKE"):
		total += current_hp * get_keyword_count(&"HERDSTRIKE")
	# Modifier speed never drops a creature below one combat turn — preserves the historical floor
	# for negative stance/gear speed modifiers (e.g. the Undertow tattoo's -2 SPD).
	total = maxi(total, 1)
	# The two TURN TAXES, applied below the floor because they are the only things allowed to take a
	# creature's whole combat away. Both are counted in COMBAT SUB-TURNS, which is the rule that
	# makes speed the deck-level answer to control:
	#
	#   FROST            one sub-turn per pip, mirroring HEX→attack / SHRED→shield.
	#   lost_turn_count  one sub-turn per turn of stun (proc stuns, stun specials, LAUNCHER recoil).
	#
	# Stun used to be a FLAG that switched attacking off wholesale in _is_combat_ready() — a 1-turn
	# stun cost a 1-speed body one swing and a 3-speed body all three, so the faster the creature the
	# more a single stun was worth. Taxing sub-turns instead means a 2-speed creature under a 1-turn
	# stun still swings once, and a deck that buys speed is buying its way out of control. Frost
	# already worked this way; this is stun catching up to it.
	total -= element_stacks.get(Constants.ElementType.FROST, 0)
	total -= lost_turn_count
	return maxi(total, 0)

## Effective max HP = stored max_hp + health_modifier from the active stance ability.
## Gear-granted HP (base stat + gear ability health_modifier) is already baked into max_hp
## at equip time, so only the stance ability's modifier is added dynamically here.
func get_effective_max_hp() -> int:
	var total: int = max_hp
	if stance == Constants.Stance.ATTACK:
		if definition != null and definition.attack_ability != null:
			total += definition.attack_ability.health_modifier
	elif stance == Constants.Stance.DEFENSE:
		if definition != null and definition.defense_ability != null:
			total += definition.defense_ability.health_modifier
	return maxi(total, 1)

# ---------------------------------------------------------------------------
# Damage
# ---------------------------------------------------------------------------

## Applies damage — shields absorb first, then HP.
## Returns {shield_absorbed: int, hp_lost: int, killed: bool, overkill: int, total_damage: int}.
func take_damage(amount: int) -> Dictionary:
	# UNTARGETABLE_UNTIL_LAST: invulnerable while any other friendly creature exists
	if has_keyword(&"UNTARGETABLE_UNTIL_LAST") and _has_friendly_allies:
		return {"shield_absorbed": 0, "hp_lost": 0, "killed": false, "overkill": 0, "total_damage": 0}
	if amount <= 0:
		return {"shield_absorbed": 0, "hp_lost": 0, "killed": false, "overkill": 0, "total_damage": 0}
	amount = _apply_transmutation_ward(amount)
	if amount <= 0:
		return {"shield_absorbed": 0, "hp_lost": 0, "killed": false, "overkill": 0, "total_damage": 0}
	# current_shield is the actual remaining buffer — absorb from it directly
	var shield_absorbed: int = _absorb_shield(amount)
	var remaining: int = amount - shield_absorbed
	var hp_lost: int = _lose_hp(remaining)
	var overkill: int = maxi(0, remaining - hp_lost)
	return {
		"shield_absorbed": shield_absorbed,
		"hp_lost": hp_lost,
		"killed": current_hp <= 0,
		"overkill": overkill,
		"total_damage": amount,
	}

## Applies true damage bypassing shields (for poison).
## Returns {hp_lost: int, killed: bool, shield_absorbed: int}.
func take_true_damage(amount: int) -> Dictionary:
	if amount <= 0:
		return {"hp_lost": 0, "killed": false, "shield_absorbed": 0}
	amount = _apply_transmutation_ward(amount)
	if amount <= 0:
		return {"hp_lost": 0, "killed": false, "shield_absorbed": 0}
	var hp_lost: int = _lose_hp(amount)
	return {
		"hp_lost": hp_lost,
		"killed": current_hp <= 0,
		"shield_absorbed": 0,
	}

## HEAL_ON_DMG — the witch turns part of every blow into her own growth: ONE point of every
## incoming damage source becomes 1 HP instead of 1 damage. Returns the damage left to apply.
##
## It lives in the two damage funnels (take_damage / take_true_damage) rather than in the resistance
## pipeline because "every damage source" means exactly that — attacks, splash, specials, poison and
## element ticks all arrive here, and only some of them pass through DamagePipeline. The cost is
## that the hover preview, which computes expected damage without applying it, reads the ward
## through transmutation_ward_conversion() instead of getting it for free.
##
## The gained point goes through resolve_max_heal(), which is what makes this a GROWTH mechanic and
## not just mitigation: at full HP the point raises max HP instead of being wasted, so a warded
## creature whose shield is holding gets permanently bigger. That call also routes through the
## shared Living-type matrix (Invariant #1), which is why the conversion is skipped outright for a
## creature healing cannot help — an UNDEAD ward-carrier would otherwise take damage from its own
## ward, and resolve_max_heal()'s negative branch calls take_true_damage(), which would re-enter
## this function.
func _apply_transmutation_ward(amount: int) -> int:
	var converted: int = transmutation_ward_conversion(amount)
	if converted <= 0:
		return amount
	resolve_max_heal(converted)
	return amount - converted


## How much of `amount` this creature's HEAL_ON_DMG converts into HP — 1 point, or 0 when it
## has no ward, takes no damage, or is of a Living type that heals for nothing (Mech) or is harmed
## by healing (Undead). Pure: the hover preview calls it to show the reduced number.
func transmutation_ward_conversion(amount: int) -> int:
	if amount <= 0 or not has_keyword(&"HEAL_ON_DMG"):
		return 0
	var conversion: int = mini(amount, get_keyword_count(&"HEAL_ON_DMG"))
	if HealResolver.resolve_heal(conversion, get_effective_living_type()) <= 0:
		return 0
	return conversion


## Applies this creature's elemental resistances/immunities to an incoming raw
## damage value and returns {"damage": int, "immune": bool, optionally "heal": int}.
## Mirrors the resistance steps of the direct-attack pipeline (undead
## physical, RESIST keyword, ANTIDOTE) plus full immunities (UNDEAD vs poison,
## FIRE_IMMUNE vs fire) so that special-card and SPLASH damage honour the same
## reductions as a normal attack. immune=true means the element is fully negated
## and the caller should apply NO damage, stacks, or procs — except ROTBORN vs
## poison, which is immune to the DAMAGE but returns a positive "heal" amount the
## caller should restore as HP instead.
## Reductions are applied step-wise with int truncation to match the pipeline.
## is_melee tells the helper whether the incoming hit is a melee creature attack — only then does a
## melee-type RESIST (Tall Stage, see below) reduce it. Specials / splash / ranged attacks pass the
## default false, so a melee resist never touches them.
## attack_type is the attacker's Constants.AttackType, or -1 when the damage has no attack behind it
## (a special, the tower-defense reuse). Elemental RESIST coverage is exact; attack_type is used only
## by the dedicated RESIST_MELEE, RESIST_RANGED, and RESIST_SPELL steps.
func resolve_incoming_damage(attack_element: Constants.ElementType, raw_damage: int, is_melee: bool = false, attack_type: int = -1) -> Dictionary:
	if raw_damage <= 0:
		return {"damage": maxi(0, raw_damage), "immune": false}
	# Poison: ROTBORN transmutes it into healing (the "heal" field tells damage callers how much HP
	# to restore instead); other UNDEAD and creatures with a poison-covering ANTIDOTE are immune.
	if attack_element == Constants.ElementType.POISON:
		if transmutes_poison():
			return {"damage": 0, "immune": true, "heal": raw_damage}
		if is_immune_to_poison():
			return {"damage": 0, "immune": true, "heal": 0}
	# Full immunities
	if has_keyword(&"FIRE_IMMUNE") and attack_element == Constants.ElementType.FIRE:
		return {"damage": 0, "immune": true}
	# Resistance chain — shared with the commit path via DamagePipeline. This
	# silent context discards the keyword event strings.
	var scratch_events: Array[Dictionary] = []
	var resolved: Dictionary = DamagePipeline.defense_modifiers(self, attack_element, raw_damage, is_melee, scratch_events, attack_type)
	return {"damage": int(resolved["damage"]), "immune": false}

# ---------------------------------------------------------------------------
# ANTIDOTE scope
# ---------------------------------------------------------------------------

## The elements this creature's ANTIDOTE keyword covers for 50% non-Poison damage reduction and
## full stack immunity (apply_element_stack below). Poison damage itself is always fully immune
## while ANTIDOTE is live. Empty when the creature has no ANTIDOTE at all.
##
## The default is the classic trio (Constants.ANTIDOTE_ELEMENTS: Fire / Poison / Frost). A card may
## NARROW that set by listing the elements it resists on the ANTIDOTE ability's `elemental_resistances`
## — e.g. the Mages Guild alchemists' "Antidote" resists Poison only. Data-driven so a mod/card can
## scope the keyword without a second keyword id, and so gear granting ANTIDOTE is honoured too
## (find_active_ability_with_keyword searches live abilities AND equipped gear).
##
## The lookup is stance-aware like every other keyword read since 0.6.2. It always agreed with the
## has_keyword() guard above it in practice — that guard is stance-aware too, so a defense-slot
## ANTIDOTE already returned empty while attacking — but reading the parameter through a blind
## finder meant two different notions of "has" sat one line apart. Now there is one.
func get_antidote_elements() -> Array[Constants.ElementType]:
	var empty: Array[Constants.ElementType] = []
	if not has_keyword(&"ANTIDOTE"):
		return empty
	var ability: CardAbility = find_active_ability_with_keyword(&"ANTIDOTE")
	if ability != null and not ability.elemental_resistances.is_empty():
		return ability.elemental_resistances
	return Constants.ANTIDOTE_ELEMENTS

## True when ANTIDOTE on this creature covers `element` (full Poison immunity, otherwise 50%
## damage reduction, plus stack immunity).
func resists_element_via_antidote(element: Constants.ElementType) -> bool:
	return element in get_antidote_elements()

# ---------------------------------------------------------------------------
# Element stacks
# ---------------------------------------------------------------------------

## Applies element stacks. Only valid for STACKING_ELEMENTS.
## SHRED also immediately drains the current shield buffer by the stack count,
## mirroring how HEX reduces get_effective_attack() inline on every attack.
## ANTIDOTE blocks the stacks of every element it covers (see get_antidote_elements) entirely —
## the creature "resists" them — so no DoT or freeze ever accrues from those elements, whatever
## the source.
func apply_element_stack(element: Constants.ElementType, count: int) -> void:
	if element not in Constants.STACKING_ELEMENTS:
		return
	if resists_element_via_antidote(element):
		return
	# UNDEAD never accrue poison — they are immune (poison only affects the living). ROTBORN
	# is excluded by is_immune_to_poison() so it keeps the stack and heals from it on tick.
	if element == Constants.ElementType.POISON and is_immune_to_poison():
		return
	element_stacks[element] = element_stacks.get(element, 0) + count
	if element == Constants.ElementType.SHRED:
		current_shield = maxi(0, current_shield - count)

## Decays all element stacks by 1, removing at 0.
func decay_element_stacks() -> void:
	var to_remove: Array[Constants.ElementType] = []
	for element: Constants.ElementType in element_stacks:
		element_stacks[element] -= 1
		if element_stacks[element] <= 0:
			to_remove.append(element)
	for element: Constants.ElementType in to_remove:
		element_stacks.erase(element)

# ---------------------------------------------------------------------------
# Buffs
# ---------------------------------------------------------------------------

## Applies a temporary stat buff (positive) or debuff (negative).
## `turns` is expressed in card-facing turns (one full round, i.e. one turn per player).
## A round is two game-turns and buffs tick once per game-turn (in END phase, both sides),
## so the stored duration is doubled: a card that reads "for 1 turn" persists through the
## caster's turn AND the opponent's following turn. Card text stays "1 turn"; the engine
## doubles it. See apply_dodge_buff for the same convention.
## `source_name` is the display name of the card that applied the buff and `source_kind` an
## EffectSource kind constant, purely so the preview's Active Effects column can say WHICH card is
## responsible and how it relates to this creature ("(Shield Wall : Special)"). Both optional — ""
## renders as a generic label with no attribution line, and no caller breaks by omitting them.
func apply_buff(stat: String, amount: int, turns: int, source_name: String = "", source_kind: String = "") -> void:
	var buff: Dictionary = {
		"id": &"buff_%d" % (randi() % 999999),
		"stat": stat,
		"amount": amount,
		"turns_remaining": turns * 2,
		"source": source_name,
		"source_kind": source_kind,
	}
	buffs.append(buff)
	_apply_stat_modifier(stat, amount)

## Applies one board-owned aura snapshot. The board supplies a stable id and removes the same entry
## when the aura expires or this creature leaves its side; storing exact ticks prevents a late spawn
## from receiving a freshly rounded/full duration.
func apply_board_aura(aura: Dictionary) -> void:
	var aura_id: String = str(aura.get("id", ""))
	if aura_id.is_empty():
		return
	remove_board_aura(aura_id)
	var copy: Dictionary = aura.duplicate(true)
	board_aura_effects.append(copy)
	for raw: Variant in copy.get("effects", []):
		var effect: Dictionary = raw as Dictionary
		var stat: String = str(effect.get("stat", ""))
		if stat in ["attack", "defense", "speed", "hp", "shield"]:
			_apply_stat_modifier(stat, int(effect.get("amount", 0)))

## Converts the resolver's just-applied creature-local buff into a board-owned contribution without
## changing the numeric stat a second time. This keeps cast-time targets and late arrivals on the
## same dispel/expiry contract while preserving the resolver's target telemetry.
func adopt_board_aura(aura: Dictionary) -> void:
	var aura_id: String = str(aura.get("id", ""))
	if aura_id.is_empty():
		return
	var has_persistent_effect: bool = false
	for raw: Variant in aura.get("effects", []):
		var effect: Dictionary = raw as Dictionary
		var stat: String = str(effect.get("stat", ""))
		var amount: int = int(effect.get("amount", 0))
		if stat in ["attack", "defense", "speed", "hp", "shield"]:
			has_persistent_effect = true
			for i: int in range(buffs.size() - 1, -1, -1):
				if str(buffs[i].get("source", "")) == str(aura.get("source", "")) \
						and str(buffs[i].get("stat", "")) == stat \
						and int(buffs[i].get("amount", 0)) == amount:
					buffs.remove_at(i) # modifier stays applied; the board aura owns its reversal now
					break
		elif stat == "dodge":
			has_persistent_effect = true
			dodge_buff_chance = maxf(0.0, dodge_buff_chance - float(amount) / 100.0)
			if is_zero_approx(dodge_buff_chance):
				dodge_buff_active = false
				dodge_buff_turns = 0
				dodge_buff_source = ""
				dodge_buff_source_kind = ""
		elif stat == "resist":
			has_persistent_effect = true
			if damage_resist_buff_source == str(aura.get("source", "")):
				damage_resist_buff_active = false
				damage_resist_buff_pct = 0.0
				damage_resist_buff_turns = 0
				damage_resist_buff_source = ""
				damage_resist_buff_source_kind = ""
	if has_persistent_effect:
		board_aura_effects.append(aura.duplicate(true))

func remove_board_aura(aura_id: String) -> void:
	for i: int in range(board_aura_effects.size() - 1, -1, -1):
		var aura: Dictionary = board_aura_effects[i]
		if str(aura.get("id", "")) != aura_id:
			continue
		for raw: Variant in aura.get("effects", []):
			var effect: Dictionary = raw as Dictionary
			var stat: String = str(effect.get("stat", ""))
			if stat in ["attack", "defense", "speed", "hp", "shield"]:
				_remove_stat_modifier(stat, int(effect.get("amount", 0)))
		board_aura_effects.remove_at(i)

func set_board_aura_ticks(aura_id: String, ticks_remaining: int) -> void:
	for i: int in range(board_aura_effects.size()):
		if str(board_aura_effects[i].get("id", "")) == aura_id:
			board_aura_effects[i]["ticks_remaining"] = ticks_remaining
			return

func clear_board_auras() -> void:
	for i: int in range(board_aura_effects.size() - 1, -1, -1):
		remove_board_aura(str(board_aura_effects[i].get("id", "")))

func get_board_aura_dodge_chance() -> float:
	var chance: float = 0.0
	for aura: Dictionary in board_aura_effects:
		for raw: Variant in aura.get("effects", []):
			var effect: Dictionary = raw as Dictionary
			if str(effect.get("stat", "")) == "dodge":
				chance += float(effect.get("amount", 0)) / 100.0
	return chance

func get_board_aura_damage_resist_pct() -> float:
	var pct: float = 0.0
	for aura: Dictionary in board_aura_effects:
		for raw: Variant in aura.get("effects", []):
			var effect: Dictionary = raw as Dictionary
			if str(effect.get("stat", "")) == "resist":
				pct = maxf(pct, float(effect.get("amount", 0)) / 100.0)
	return pct

## Applies a PERMANENT stat buff (AMPLIFY / Tutelage). Unlike apply_buff this is never tracked in
## `buffs` and never ticked down — the increase persists for the rest of the match and ACCUMULATES as
## Scholars keep empowering the creature (the deck's "weak early, overpowered late" arc). It reuses
## _apply_stat_modifier so the stat plumbing matches temporary buffs exactly (defense syncs the
## display stat + base/current shield; hp raises max HP and tops up current). Valid stats:
## "attack", "defense", "speed", "hp" (and "shield").
func apply_permanent_buff(stat: String, amount: int) -> void:
	if amount == 0:
		return
	_apply_stat_modifier(stat, amount)

## Decrements turn counters on all buffs and removes expired ones.
func tick_buffs() -> void:
	var expired: Array[int] = []
	for i: int in range(buffs.size()):
		buffs[i]["turns_remaining"] -= 1
		if buffs[i]["turns_remaining"] <= 0:
			expired.append(i)
	expired.reverse()
	for idx: int in expired:
		_remove_stat_modifier(buffs[idx]["stat"], buffs[idx]["amount"])
		buffs.remove_at(idx)

	# Tick dodge buff
	if dodge_buff_active:
		dodge_buff_turns -= 1
		if dodge_buff_turns <= 0:
			dodge_buff_active = false
			dodge_buff_chance = 0.0
			dodge_buff_source = ""
			dodge_buff_source_kind = ""

	# Tick damage-resistance buff
	if damage_resist_buff_active:
		damage_resist_buff_turns -= 1
		if damage_resist_buff_turns <= 0:
			damage_resist_buff_active = false
			damage_resist_buff_pct = 0.0
			damage_resist_buff_source = ""
			damage_resist_buff_source_kind = ""

	# Tick timed keyword grants. Permanent grants (PERMANENT_KEYWORD_GRANT) are skipped, so they
	# survive until something revokes them. Collected first because erasing while iterating a
	# Dictionary's keys is not safe.
	if not temp_keywords.is_empty():
		var expired_keywords: Array[StringName] = []
		for kw: StringName in temp_keywords:
			var remaining: int = int(temp_keywords[kw])
			if remaining == PERMANENT_KEYWORD_GRANT:
				continue
			remaining -= 1
			if remaining <= 0:
				expired_keywords.append(kw)
			else:
				temp_keywords[kw] = remaining
		for kw: StringName in expired_keywords:
			temp_keywords.erase(kw)

## Total chance (0.0–1.0) to dodge an incoming attack. DODGE is fully ADDITIVE and stacks from
## every source at once: each printed DODGE ability on the card, each equipped gear granting DODGE
## (a Ring of Shadows on a Shadow Assassin is 30% + 30%, not 30%), and every active temporary dodge
## buff (apply_dodge_buff accumulates rather than replacing). Capped at Constants.MAX_DODGE_CHANCE_PCT
## (80%) — the pool carries enough dodge sources to reach 100% on one body, and an unhittable
## creature is not a ceiling, it is a hole. This is the ONLY place the cap is applied; both
## consumers (TCGMatchManager step 2 and EffectMomentum._check_dodge) read it through here.
##
## Note this deliberately uses the find_ALL variant: the single-match finder returns the FIRST live
## ability and would silently drop every DODGE source after it.
func get_dodge_chance() -> float:
	var chance: float = 0.0
	for dodge_ability: CardAbility in find_all_active_abilities_with_keyword(&"DODGE"):
		chance += float(dodge_ability.get_dodge_pct()) / 100.0
	if dodge_buff_active:
		chance += dodge_buff_chance
	chance += get_board_aura_dodge_chance()
	return minf(float(Constants.MAX_DODGE_CHANCE_PCT) / 100.0, chance)

## Total chance (0.0–1.0) that this creature's attack STUNS its target. Like DODGE above, STUN is
## fully ADDITIVE across every source: the creature's own printed STUN ability plus each equipped
## gear granting it. A Light Whip is "+50% chance to stun", not "50% chance to stun" — hung on a
## body that already stuns at 50% it reaches 100%, and on a body with none it is the whole 50%.
##
## It used to read through the single-match finder, which returns only the FIRST match: a stunning
## creature that picked up a stunning weapon got the creature's number and the gear did nothing,
## which made every stun-granting weapon a dead slot on exactly the creatures that wanted it.
##
## Capped at 100% and floored at 0. Unlike DODGE there is no sub-100 ceiling: a guaranteed stun is
## still answerable — the target keeps its shields, its retaliation and its own turn after the lost
## one — whereas a guaranteed dodge is unhittable.
func get_stun_chance() -> float:
	var chance: float = 0.0
	for stun_ability: CardAbility in find_all_active_abilities_with_keyword(&"STUN"):
		chance += float(stun_ability.get_stun_pct()) / 100.0
	return clampf(chance, 0.0, 1.0)

## This creature's OWN ability slots carrying `keyword`, filtered to the slots that are live in its
## current stance: the passive slot always, plus whichever of attack/defense matches `stance`.
##
## Gear is deliberately NOT filtered, and neither is the passive slot. Both are always live: gear has
## no stance (a worn RESIST_ALL corset must not switch off when its wearer braces) and a passive is
## the card's standing identity. Only the two combat slots are conditional, and only ever on the
## stance that owns them.
##
## Mirrors the semantics TCGUpkeepResolver.find_active_keyword_ability already proves out for the
## upkeep keywords.
##
## SINCE 0.6.2 THIS IS THE ONLY KEYWORD-LOOKUP PATH. The stance-blind finders that used to sit above
## are deleted, so no read can bypass the contract: whether a keyword is live is answered here and in
## has_printed_stance_keyword(), which agree by construction. The last bypasses removed were ANTIDOTE
## (get_antidote_elements) and TCGMatchManager's _find_keyword_ability forwarder, which fed
## POISON_BLADES, PIP_MELEE, STUN_MELEE and the AUTO_BRACE auto-brace.
##
## Authoring consequence worth knowing: a keyword only reads true in the stance whose slot prints it,
## so a keyword that must be read while ATTACKING cannot live on the defense slot. Put anything that
## has to be always-on — transition rules, standing immunities — on the passive slot.
func _own_slots_for_stance(keyword: StringName, out: Array[CardAbility]) -> void:
	if definition == null:
		return
	if definition.passive_ability != null and definition.passive_ability.keyword == keyword:
		out.append(definition.passive_ability)
	var stance_slot: CardAbility = definition.attack_ability if stance == Constants.Stance.ATTACK \
		else definition.defense_ability
	if stance_slot != null and stance_slot.keyword == keyword:
		out.append(stance_slot)

## The FIRST live match, own slots first then gear, in that relative order. Use the find_all variant
## for parameters that must add up across sources.
func find_active_ability_with_keyword(keyword: StringName) -> CardAbility:
	var own: Array[CardAbility] = []
	_own_slots_for_stance(keyword, own)
	if not own.is_empty():
		return own[0]
	for gear: Variant in [equipped_weapon, equipped_shield_gear, equipped_armor, equipped_amulet]:
		var gear_card: TCGCardInstance = gear as TCGCardInstance
		if gear_card == null or gear_card.definition == null:
			continue
		for ability: Variant in [gear_card.definition.get_gear_ability(), gear_card.definition.defense_ability, gear_card.definition.passive_ability]:
			var ab: CardAbility = ability as CardAbility
			if ab != null and ab.keyword == keyword:
				return ab
	for granted: CardAbility in _cached_aura_abilities:
		if granted.keyword == keyword:
			return granted
	return null

## The authored whole-number magnitude of a live keyword. Registry defaults preserve old cards whose
## ability predates keyword_value; a bare/top-level grant also resolves to that same default.
func get_keyword_count(keyword: StringName) -> int:
	var ability: CardAbility = find_active_ability_with_keyword(keyword)
	return ability.get_keyword_count(Constants.keyword_default(keyword)) \
		if ability != null else Constants.keyword_default(keyword)

## Percentage twin of get_keyword_count(), in whole 0-100 authoring units.
func get_keyword_pct(keyword: StringName) -> int:
	var ability: CardAbility = find_active_ability_with_keyword(keyword)
	return ability.get_keyword_pct(Constants.keyword_default(keyword)) \
		if ability != null else Constants.keyword_default(keyword)

## EVERY live match, for the additive parameters (DODGE, STUN) and for RESIST's first-that-covers
## scan. Same slot rules as the single-match finder above, plus the abilities friendly BROADCAST
## carriers are granting this creature (see _cached_aura_abilities) — which is what lets a
## PARAMETERISED keyword be broadcast: Headmistress Mara's FIRE RESIST reaches her allies with its
## element and percentage attached, not just its id.
func find_all_active_abilities_with_keyword(keyword: StringName) -> Array[CardAbility]:
	var found: Array[CardAbility] = []
	_own_slots_for_stance(keyword, found)
	for gear: Variant in [equipped_weapon, equipped_shield_gear, equipped_armor, equipped_amulet]:
		var gear_card: TCGCardInstance = gear as TCGCardInstance
		if gear_card == null or gear_card.definition == null:
			continue
		for ability: Variant in [gear_card.definition.get_gear_ability(), gear_card.definition.defense_ability, gear_card.definition.passive_ability]:
			var ab: CardAbility = ability as CardAbility
			if ab != null and ab.keyword == keyword:
				found.append(ab)
	for granted: CardAbility in _cached_aura_abilities:
		if granted.keyword == keyword:
			found.append(granted)
	return found

## The fraction (0.0-1.0) by which this creature's live RESIST reduces damage of `element` — the
## first covering resist, exactly as DamagePipeline.defense_modifiers picks it, with no attack
## type. Read by the END-phase ticks (EffectElements): a creature that resists an element resists
## that element's burn / storm / poison ticks too, which is what "takes 50% less FIRE damage"
## has to mean. (The retired HIGH_HEAT keyword halved burn ticks by itself; this is its rule
## generalised to every element a RESIST can name.)
func element_resist_fraction(element: Constants.ElementType) -> float:
	for candidate: CardAbility in find_all_active_abilities_with_keyword(&"RESIST"):
		if DamagePipeline.ability_resists(candidate, element, -1):
			return candidate.get_resist_fraction()
	return 0.0

## Applies a temporary dodge chance buff. Dodge stacks additively with the DODGE ability
## and other dodge buffs. Duration takes the longest of current vs new.
## `turns` is in card-facing turns; like apply_buff, the dodge counter ticks once per
## game-turn (both sides) so the stored duration is doubled to cover a full round.
## `source_name`/`source_kind` name the card responsible, for the preview's Active Effects column.
## Because chance accumulates and the duration takes the max, the fields hold the MOST RECENT
## applier — with two overlapping dodge sources the displayed total is right but only the latest
## is named.
func apply_dodge_buff(chance: float, turns: int, source_name: String = "", source_kind: String = "") -> void:
	dodge_buff_active = true
	dodge_buff_chance += chance
	dodge_buff_turns = maxi(dodge_buff_turns, turns * 2)
	if source_name != "":
		dodge_buff_source = source_name
		dodge_buff_source_kind = source_kind

## Applies a temporary all-damage resistance buff (e.g. Arcane Barrier's 50% resistance to all
## damage types). Takes the strongest pct and longest duration if reapplied. Like apply_buff,
## the counter ticks once per game-turn (both sides) so the stored duration is doubled to cover
## a full round.
## `source_name`/`source_kind` name the card responsible; like apply_dodge_buff they keep the most recent.
func apply_damage_resist_buff(pct: float, turns: int, source_name: String = "", source_kind: String = "") -> void:
	damage_resist_buff_active = true
	damage_resist_buff_pct = maxf(damage_resist_buff_pct, pct)
	damage_resist_buff_turns = maxi(damage_resist_buff_turns, turns * 2)
	if source_name != "":
		damage_resist_buff_source = source_name
		damage_resist_buff_source_kind = source_kind

## The active temporary damage-resistance fraction (0.0–1.0); 0.0 when no buff is active.
func get_damage_resist_pct() -> float:
	var temporary: float = damage_resist_buff_pct if damage_resist_buff_active else 0.0
	return maxf(temporary, get_board_aura_damage_resist_pct())

## Removes all active temporary buffs and reverses their stat effects.
## Also clears dodge, resistance, and recurring Feast effects. Used by dispel/reset effects.
func clear_all_buffs() -> void:
	for buff: Dictionary in buffs:
		_remove_stat_modifier(buff["stat"], buff["amount"])
	buffs.clear()
	dodge_buff_active = false
	dodge_buff_chance = 0.0
	dodge_buff_turns = 0
	dodge_buff_source = ""
	dodge_buff_source_kind = ""
	damage_resist_buff_active = false
	damage_resist_buff_pct = 0.0
	damage_resist_buff_turns = 0
	damage_resist_buff_source = ""
	damage_resist_buff_source_kind = ""
	feast_heal_amount = 0
	feast_heal_turns = 0
	feast_heal_source = ""
	feast_heal_source_kind = ""
	damage_over_time_effects.clear()
	# Run-time keyword grants are temporary effects too, so a Mass Dispel strips them with the rest.
	# What the card PRINTS is untouched, here as everywhere.
	temp_keywords.clear()

# ---------------------------------------------------------------------------
# Status (stun / freeze) — with source attribution
# ---------------------------------------------------------------------------

## Stuns this creature for `turns` combat sub-turns, and records what did it so the preview's Active
## Effects column can attribute the status ("(Ring Toss : Special)"). `turns` ADDS to
## lost_turn_count, which get_effective_speed() spends as a sub-turn tax.
##
## The default is 1, not 0. A stun with no turns on it used to mean "set the flag and let the end
## phase clear it", which worked only because _is_combat_ready() treated the flag as a total lock;
## now that the count is the whole mechanism, a zero-turn stun would be a no-op. Every proc stun
## (the STUN keyword, the PHYSICAL stun chance, BEACON) is therefore a ONE-turn stun, which is what
## it always effectively was against the 1-speed bodies it was tuned on.
##
## The same deduction is taken off combat_turns_remaining immediately, because a stun landing in the
## middle of the victim's OWN turn (a BEACON firing at the creature attacking it) has to bite now —
## the count for this turn was committed before the stun existed. It cannot double-dip: a stun landing
## on any other turn hits a count that prepare_for_combat() overwrites from effective speed before
## the creature next acts.
##
## Direct `is_stunned = true` assignment still works (IconsTD and the sandbox editor use it) — it
## simply leaves the status unattributed and, in this engine, mechanically inert.
func apply_stun(source_name: String = "", source_kind: String = "", turns: int = 1) -> void:
	is_stunned = true
	stun_source = source_name
	stun_source_kind = source_kind
	if turns > 0:
		lost_turn_count += turns
		combat_turns_remaining = maxi(combat_turns_remaining - turns, 0)

## Clears the stun flag and its attribution. Does NOT touch lost_turn_count — the end phase owns
## that counter and calls this only once it has run out.
func clear_stun() -> void:
	is_stunned = false
	stun_source = ""
	stun_source_kind = ""

## Freezes this creature and records what froze it (FROST stacks, a freeze proc).
func apply_freeze(source_name: String = "", source_kind: String = "") -> void:
	is_frozen = true
	frozen_source = source_name
	frozen_source_kind = source_kind

## Clears the freeze flag and its attribution.
func clear_freeze() -> void:
	is_frozen = false
	frozen_source = ""
	frozen_source_kind = ""

## FERAL_VENGEANCE — banks attack for the next turn when a friendly creature dies. Called by
## TCGMatchManager._handle_creature_death for every living carrier on the dead creature's OWN side.
## Banked, not granted: see the vengeance_pending declaration for why the payout is deferred a turn.
func record_ally_slain(source_name: String = "", source_kind: String = "", amount: int = 1) -> void:
	vengeance_pending += amount
	vengeance_source = source_name
	vengeance_source_kind = source_kind

## Moves banked vengeance to the live half. Called once at the top of the carrier's own turn, BEFORE
## prepare_for_combat() derives combat_turns_remaining from effective speed — otherwise the bonus
## would be a turn late every time.
func arm_vengeance() -> void:
	if vengeance_pending <= 0:
		return
	vengeance_attack += vengeance_pending
	vengeance_pending = 0

## Spends the live vengeance at the end of the carrier's turn. The bonus is a single turn's fury, not
## a permanent stat — a cat that banks eight deaths gets eight extra swings ONCE.
func clear_vengeance() -> void:
	vengeance_attack = 0
	if vengeance_pending <= 0:
		vengeance_source = ""
		vengeance_source_kind = ""

## Wipes every transient combat status this creature picked up in play and returns it to the state a
## freshly spawned copy would be in: no element stacks, no temporary buffs, no stun or freeze, no
## lost turns, DEFENSE stance, and shields refilled to their effective maximum.
##
## Called at BOTH ends of the death → resurrection round trip:
##   - when a creature enters the graveyard, so a corpse carries none of the state that killed it
##   - when one is raised back onto the board, which also covers cards that reached the graveyard
##     without dying (the battle sandbox moves creatures there directly)
##
## Stance is reset BEFORE reset_shields() on purpose: get_effective_shield() adds the defense
## ability's shield_modifier only in DEFENSE stance, so refilling first would bank an ATTACK-stance
## shield on a creature that is about to stand in defense.
##
## What it deliberately does NOT touch: permanent progress and identity — max HP, gear and the
## base_shield/current_attack bonuses baked in at equip time, BLOODLUST/OVERSHIELD_ON_DEATH kill bonuses,
## ownership, and the living-type override (the raising special decides whether the creature comes
## back UNDEAD).
func clear_combat_status() -> void:
	element_stacks.clear()
	clear_all_buffs()
	clear_stun()
	clear_freeze()
	lost_turn_count = 0
	multiply_banked = 0
	# Accrual buffers go too: bone armour and overheal are things this body picked up in play, not
	# identity, and a corpse must not carry them back onto the board. Cleared BEFORE reset_shields(),
	# which now hands back `effective + overshield`.
	overshield = 0
	overshield_source = ""
	overshield_source_kind = ""
	overheal = 0
	overheal_source = ""
	overheal_source_kind = ""
	stance = Constants.Stance.DEFENSE
	reset_shields()

## DISPEL — returns this creature to its SPAWN CONDITIONS in place, without healing it.
##
## The caller strips and re-homes the gear first (it needs the board to send it to the graveyard);
## everything else is here. What happens:
##
##   • every transient effect the board put on it is cleared — temporary stat buffs, the dodge and
##     damage-resist buffs, stun, freeze, lost turns, and a COPY_ELEMENT_ON_HIT-stolen element;
##   • **element stacks are NOT touched.** DISPEL is "everything but stacks"; stacks belong to
##     CLEANSE, which is the effect that subtracts them. That split is deliberate and is what keeps
##     the four removal effects distinct from one another:
##       RECALL  — creature and everything it holds go back to hand
##       CLEANSE — subtract element stacks
##       DISPEL  — subtract gear, over-stats and temporary buffs
##       MASS RESET — respawn a board: all of the above, gear to hand, and stats restored
##     It also removes the anti-synergy round 38 measured at −0.9 on the Mages Guild, where a
##     stacking guild's own removal spell wiped its own burn, frost and poison off the board.
##   • the accrued kill-trigger bonuses (BLOODLUST damage, OVERSHIELD_ON_DEATH shield) are wiped;
##   • DMG, SPD, DEF and max HP are reset to the printed values — ALWAYS, up or down;
##   • HP and SHIELD are clamped DOWN to their maximum if they are above it, and otherwise left
##     exactly where they are. **Dispel never heals.** A creature at 2 of 6 HP stays at 2.
##
## Overheal and overshield are what "above the maximum" means here, and clearing them is the whole
## reason those two buffers exist as explicit fields: before them, cap growth was indistinguishable
## from a printed stat and there was nothing well-defined for a dispel to take back.
##
## Deliberately NOT touched, because none of it is a board effect: stance (a dispel does not
## un-commit an attacker mid-combat), summoning sickness / creature_state (it does not put an awake
## Icon back to sleep), turns_on_board (BROADCAST progress), ownership, and the living-type override.
## Aura bonuses are not cleared either — they are derived from the board every refresh, so they
## would simply reappear on the next one; a dispel removes what was DONE to the creature, not who
## is standing next to it.
func dispel_to_spawn_state() -> void:
	var hp_before_dispel: int = current_hp
	var shield_before_dispel: int = current_shield
	# element_stacks deliberately untouched — that is CLEANSE's effect, see the note above.
	clear_all_buffs()
	clear_stun()
	clear_freeze()
	lost_turn_count = 0
	lure_element_override = -1
	bonus_attack = 0
	bonus_attack_source = ""
	bonus_attack_source_kind = ""
	bonus_shield = 0
	bonus_shield_source = ""
	bonus_shield_source_kind = ""
	overheal = 0
	overheal_source = ""
	overheal_source_kind = ""
	overshield = 0
	overshield_source = ""
	overshield_source_kind = ""
	if definition != null:
		current_attack = definition.attack
		current_speed = definition.speed
		current_defense = definition.defense
		base_shield = definition.defense
		max_hp = definition.hp
	# Board auras are side conditions, so a dispel cannot switch them off. Rebuild their stat layer
	# over the printed baseline without treating the rebuild as healing or shield regeneration.
	for aura: Dictionary in board_aura_effects:
		for raw: Variant in aura.get("effects", []):
			var effect: Dictionary = raw as Dictionary
			var stat: String = str(effect.get("stat", ""))
			if stat in ["attack", "defense", "speed", "hp", "shield"]:
				_apply_stat_modifier(stat, int(effect.get("amount", 0)))
	invalidate_printed_keywords()
	# Clamp DOWN only — never restore. The buffers above are already zero, so the caps are the
	# printed ones.
	current_hp = mini(hp_before_dispel, max_hp)
	current_shield = mini(shield_before_dispel, get_effective_shield())

## MASS RESET — respawns this creature in place: everything a DISPEL takes, plus the element stacks,
## plus a full restore, plus summoning sickness. The card's contract is "as if we recalled it and
## instantly respawned it", so it ends up exactly as it would if it had just been played:
##
##   • DISPEL's whole reset (gear already removed by the caller, buffs / stun / freeze / lost turns /
##     COPY_ELEMENT_ON_HIT cleared, kill accruals wiped, DMG / SPD / DEF / max HP back to printed, over-stats gone);
##   • element stacks cleared — a respawned body is a NEW body, so unlike a plain DISPEL nothing
##     carries over;
##   • HP and SHIELD restored to their printed maxima. This is the half that makes the effect a
##     recovery play on your own board: dispel clamps down and never heals, a respawn arrives whole;
##   • the living-type override dropped, so a Grave-Robbed body reverts to what it was printed as;
##   • summoning sickness reimposed, exactly as RECALL does it. This is the price: a reset board
##     cannot act on the turn it reforms.
##
## Gear is NOT touched here — the caller returns it to hand (TCGBoardState.reset_creature), which is
## what separates a reset from a dispel: a dispel DESTROYS gear, a reset hands it back.
func respawn_to_spawn_state() -> void:
	dispel_to_spawn_state()
	element_stacks.clear()
	_living_type_overridden = false
	current_hp = max_hp
	current_shield = get_effective_shield()
	var sickness: int = Constants.SUMMON_SICKNESS.get(definition.card_class, 1) if definition != null else 1
	turns_until_active = sickness
	creature_state = Constants.CreatureState.PORTAL if sickness >= 2 else Constants.CreatureState.SLEEPING

# ---------------------------------------------------------------------------
# Kill-trigger bonuses — with source attribution
# ---------------------------------------------------------------------------

## Adds a permanent kill-trigger bonus ("attack" for BLOODLUST, "shield" for OVERSHIELD_ON_DEATH) and records
## what granted it, so the preview can show "(Bloodlust : Self)". Unknown stats are ignored.
## `source_name`/`source_kind` are display-only strings — resolve them with
## EffectSource.describe_keyword_source(), which is where the "which ability was that?" search lives
## (kept out of this class so TCGCardInstance never has to reference EffectSource).
## Takes `amount` out of the shield buffer and returns how much was actually absorbed, eroding the
## OVERSHIELD_ON_DEATH overshield first. The ONE place current_shield is reduced by damage, so no damage path
## can absorb without also whittling the bone armour — the two damage entry points (take_damage and
## the multiplier-split path) both route through here.
func _absorb_shield(amount: int) -> int:
	var absorbed: int = mini(current_shield, maxi(0, amount))
	current_shield -= absorbed
	overshield = maxi(0, overshield - absorbed)
	return absorbed

## Takes `amount` off HP and returns how much was actually lost, eroding OVERHEAL first. The ONE
## place current_hp is reduced by damage, so no damage path can bypass the erosion — all three
## entry points (take_damage, the multiplier-split path, take_true_damage) route through here.
## Deliberately allows current_hp to go <= 0: the callers decide what a kill means.
func _lose_hp(amount: int) -> int:
	if amount <= 0:
		return 0
	overheal = maxi(0, overheal - amount)
	var lost: int = mini(amount, maxi(0, current_hp))
	current_hp -= amount
	return lost

## Heals up to `amount`, capped at max_hp, and returns the HP actually restored.
##
## NEVER reduces current_hp. That is the whole reason this exists: the eight call sites it replaced
## all wrote `current_hp = mini(current_hp + x, max_hp)`, which silently STRIPS overheal from a
## creature sitting above its maximum — a lifesteal proc would have deleted a Deer Herd's accrued
## cap growth. Healing does not restore overheal, but it must not take it either.
func heal_up_to_max(amount: int) -> int:
	if amount <= 0:
		return 0
	var healed: int = mini(amount, maxi(0, max_hp - current_hp))
	# FIRE's half of the element pair: a burning creature's healing is suppressed, one HP per pip,
	# spent from this turn's budget. Applied here because this is the ONE door every heal in the
	# game goes through — upkeep keywords, heal attacks, potions, lifesteal, soul reaper — so a
	# burn cannot be healed around by picking a different source.
	if heal_suppression_remaining > 0 and healed > 0:
		var blocked: int = mini(heal_suppression_remaining, healed)
		heal_suppression_remaining -= blocked
		healed -= blocked
	current_hp += healed
	return healed


## Arms this turn's FIRE heal-suppression budget. The mirror of reset_shields(), called from the
## same DRAW step: one refills the shield that storm has been holding down, the other refills the
## allowance fire is about to spend against healing.
func reset_heal_suppression() -> void:
	heal_suppression_remaining = element_stacks.get(Constants.ElementType.FIRE, 0)

## Grants overheal: raises current_hp above max_hp without raising the printed maximum.
## The HP counterpart of add_overshield(); used by the cap-growth keywords (MAX_HEAL, OVERHEAL_PER_TURN).
func add_overheal(amount: int, source_name: String = "", source_kind: String = "") -> void:
	if amount <= 0:
		return
	overheal += amount
	current_hp += amount
	overheal_source = source_name
	overheal_source_kind = source_kind


## Arms a recurring HEAL pulse for this creature's next `turns` owner upkeeps. Reapplication keeps
## the stronger heal and longer duration, matching the strongest-wins rule used by resistance buffs.
func apply_feast_heal(amount: int, turns: int, source_name: String = "", source_kind: String = "") -> void:
	if amount <= 0 or turns <= 0:
		return
	feast_heal_amount = maxi(feast_heal_amount, amount)
	feast_heal_turns = maxi(feast_heal_turns, turns)
	if source_name != "":
		feast_heal_source = source_name
		feast_heal_source_kind = source_kind


## Resolves one Feast HEAL pulse through the Living-type contract. Returns a uniform event shape so
## the immediate special hit and later upkeep ticks use the same arithmetic.
func resolve_feast_heal(amount: int = -1) -> Dictionary:
	var pulse: int = feast_heal_amount if amount < 0 else amount
	var out: Dictionary = {"healed": 0, "damaged": 0, "result": {}}
	if pulse <= 0 or not is_alive():
		return out
	if is_undead():
		var damage: int = int(ceil(float(pulse) * Constants.HEAL_VS_UNDEAD_MULT))
		var damage_result: Dictionary = take_true_damage(damage)
		damage_result["total_damage"] = damage
		damage_result["element"] = Constants.ElementType.HEAL
		out["damaged"] = damage
		out["result"] = damage_result
	elif can_heal():
		out["healed"] = heal_up_to_max(pulse)
	return out


## Spends one stored owner-upkeep pulse and clears its attribution when the third pulse is done.
func tick_feast_heal() -> Dictionary:
	var out: Dictionary = resolve_feast_heal()
	if feast_heal_turns > 0:
		feast_heal_turns -= 1
	if feast_heal_turns <= 0:
		feast_heal_amount = 0
		feast_heal_source = ""
		feast_heal_source_kind = ""
	return out


func apply_damage_over_time(
	element: Constants.ElementType,
	amount: int,
	turns: int,
	source_name: String = "",
	source_kind: String = "",
	attack_type: Constants.AttackType = Constants.AttackType.SPELL
) -> void:
	if amount <= 0 or turns <= 0:
		return
	damage_over_time_effects.append({
		"element": int(element), "amount": amount, "turns_remaining": turns,
		"attack_type": int(attack_type), "source": source_name, "source_kind": source_kind,
	})


## Resolves every stored Special-damage pulse at owner upkeep. Poison is true damage after its
## element/type resistance chain, so it bypasses shields while retaining immunity/transmutation.
func tick_damage_over_time() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var expired: Array[int] = []
	for i: int in range(damage_over_time_effects.size()):
		var effect: Dictionary = damage_over_time_effects[i]
		var element: Constants.ElementType = int(effect.get("element", Constants.ElementType.PHYSICAL))
		var amount: int = int(effect.get("amount", 0))
		var attack_type: Constants.AttackType = int(effect.get("attack_type", Constants.AttackType.SPELL))
		var event: Dictionary = {
			"element": element, "healed": 0, "damaged": 0, "result": {},
			"source": str(effect.get("source", "")),
			"source_kind": str(effect.get("source_kind", "")),
		}
		if is_alive() and amount > 0:
			var resolved: Dictionary = resolve_incoming_damage(
				element, amount, attack_type == Constants.AttackType.MELEE, attack_type)
			if resolved.get("heal", 0) > 0:
				event["healed"] = heal_up_to_max(int(resolved["heal"]))
			elif not resolved.get("immune", false):
				var resolved_amount: int = int(resolved.get("damage", 0))
				var damage_result: Dictionary = take_true_damage(resolved_amount) \
					if element == Constants.ElementType.POISON else take_damage(resolved_amount)
				damage_result["element"] = element
				event["damaged"] = int(damage_result.get("hp_lost", 0))
				event["result"] = damage_result
		out.append(event)
		effect["turns_remaining"] = int(effect.get("turns_remaining", 0)) - 1
		damage_over_time_effects[i] = effect
		if int(effect["turns_remaining"]) <= 0:
			expired.append(i)
	expired.reverse()
	for idx: int in expired:
		damage_over_time_effects.remove_at(idx)
	return out

## The ceiling current_hp may sit at right now — the printed maximum plus surviving overheal.
## Every site that used to clamp current_hp down to max_hp must clamp to this instead, or it will
## shave overheal that only damage is allowed to remove.
func get_hp_cap() -> int:
	return max_hp + overheal

## Grants OVERSHIELD_ON_DEATH bone armour: raises the shield CAP and the buffer together, without touching the
## printed maximum. See the `overshield` declaration for why this is not add_kill_bonus("shield").
func add_overshield(amount: int, source_name: String = "", source_kind: String = "") -> void:
	if amount <= 0:
		return
	overshield += amount
	current_shield += amount
	overshield_source = source_name
	overshield_source_kind = source_kind

func add_kill_bonus(stat: String, amount: int, source_name: String = "", source_kind: String = "") -> void:
	match stat:
		"attack":
			bonus_attack += amount
			bonus_attack_source = source_name
			bonus_attack_source_kind = source_kind
		"shield":
			bonus_shield += amount
			bonus_shield_source = source_name
			bonus_shield_source_kind = source_kind

# ---------------------------------------------------------------------------
# Equipped-gear lifecycle (strip / potion expiry)
# ---------------------------------------------------------------------------

## Removes a specific gear card from its slot and reverses the stat bonuses.
## Returns true if the gear was found and stripped.
func strip_gear(gear_card: TCGCardInstance) -> bool:
	var removed: bool = false
	if equipped_weapon == gear_card:
		equipped_weapon = null
		removed = true
	elif equipped_shield_gear == gear_card:
		equipped_shield_gear = null
		removed = true
	elif equipped_armor == gear_card:
		equipped_armor = null
		removed = true
	elif equipped_amulet == gear_card:
		equipped_amulet = null
		removed = true
	if removed:
		_reverse_gear_stat_bonuses(gear_card)
		invalidate_printed_keywords()
	return removed

## DISABLE_GEAR — the piece of the TARGET's gear this creature's controller has chosen to wreck on its
## next connecting attack. Set by the UI when a human commits a swing with a DISABLE_GEAR carrier and
## consumed (and cleared) by TCGMatchManager._resolve_disable, which falls back to its own
## best-piece policy whenever this is null or no longer equipped on the creature actually hit.
## Never serialized: it is a within-turn intent, not board state.
var disable_gear_choice: TCGCardInstance = null

## Removes the equipped potion and reverses its stat bonuses, returning the removed card
## (or null when no potion is equipped). The CALLER is responsible for graveyarding it.
## Potions are deliberately not reachable through strip_gear() — that path is for the four
## permanent slots that PICKPOCKET and gear-steal enumerate.
## POISON stacks and MAX_HEAL healing applied on equip are NOT undone; they are effects on
## the holder rather than reversible stat bonuses (see _reverse_gear_stat_bonuses).
func expire_consumable() -> TCGCardInstance:
	consumable_turns_remaining = 0
	if equipped_consumable == null:
		return null
	var expired: TCGCardInstance = equipped_consumable
	equipped_consumable = null
	_reverse_gear_stat_bonuses(expired)
	invalidate_printed_keywords()
	return expired

## Ticks the equipped potion down by one round. Returns the potion card if it expired on
## this tick (its stat bonuses are already reversed), otherwise null.
## Called once per round from the end phase for the side whose turn is about to begin.
func tick_consumable() -> TCGCardInstance:
	if equipped_consumable == null or consumable_turns_remaining <= 0:
		return null
	consumable_turns_remaining -= 1
	if consumable_turns_remaining > 0:
		return null
	return expire_consumable()

## Fires the equipped potion's PER-TURN ability effect (poison pips / heal / max-heal).
## Called once at equip and once on every tick that does NOT expire the potion, so a potion procs
## exactly Constants.POTION_DURATION_TURNS times. TCGMatchManager._proc_consumable_upkeep drives it
## and turns the result into signals — this method emits nothing itself.
##
## Returns {} when there is no potion or it has no recurring effect. Otherwise:
##   {kind: &"poison", amount: int, stacks: int}   stacks = the holder's new POISON total
##   {kind: &"heal"|&"max_heal", amount: int, healed: int, damaged: int}
## `healed`/`damaged` are what actually landed after the Living-type matrix, so a heal potion on an
## undead holder reports damage instead.
func apply_consumable_upkeep() -> Dictionary:
	if equipped_consumable == null:
		return {}
	var effect: Dictionary = PotionEffect.per_turn_effect(equipped_consumable.definition)
	if effect.is_empty():
		return {}
	var amount: int = int(effect["amount"])

	match effect["kind"]:
		PotionEffect.KIND_POISON:
			# apply_element_stack self-guards ANTIDOTE coverage and undead poison immunity, so the
			# stack total may be unchanged — report whatever it actually is.
			apply_element_stack(Constants.ElementType.POISON, amount)
			return {
				"kind": PotionEffect.KIND_POISON,
				"amount": amount,
				"stacks": element_stacks.get(Constants.ElementType.POISON, 0),
			}
		PotionEffect.KIND_MAX_HEAL:
			# Same Living-type matrix as a plain heal — Hearty Mead burns an undead drinker.
			var mh: Dictionary = resolve_max_heal(_chef_mastery_scaled(amount))
			return {
				"kind": PotionEffect.KIND_MAX_HEAL,
				"amount": amount,
				"healed": int(mh["healed"]),
				"damaged": int(mh["damaged"]),
				"max_hp_gained": int(mh["max_hp_gained"]),
			}
		PotionEffect.KIND_HEAL:
			# Invariant #1: all healing goes through the shared matrix, so a heal potion damages an
			# undead holder and does nothing to a Mech. get_effective_living_type() (not
			# definition.living_type) so a Necromancy override is honoured — note the upkeep
			# resolver's healing keywords still read the raw definition type.
			var effective: int = HealResolver.resolve_heal(amount, get_effective_living_type())
			if effective > 0:
				var before: int = current_hp
				current_hp = mini(current_hp + effective, max_hp)
				var restored: int = current_hp - before
				# Since 0.5.10 the surplus OVERHEALS instead of being discarded: a Health Potion on
				# a full-HP drinker still pays its tick, as the eroding buffer OVERHEAL_PER_TURN and the
				# overflowing foragers already grant. Same add_overheal contract — damage erodes it,
				# healing never refills it.
				var over: int = effective - restored
				if over > 0:
					add_overheal(over, "Health Potion", EffectSource.GEAR)
				return {"kind": PotionEffect.KIND_HEAL, "amount": amount,
					"healed": restored, "damaged": 0, "overheal": over}
			if effective < 0:
				take_true_damage(-effective)
				return {"kind": PotionEffect.KIND_HEAL, "amount": amount, "healed": 0, "damaged": -effective}
			return {"kind": PotionEffect.KIND_HEAL, "amount": amount, "healed": 0, "damaged": 0}
	return {}

# ---------------------------------------------------------------------------
# Queries
# ---------------------------------------------------------------------------

## Returns true if the creature can attack this combat sub-turn.
func can_attack() -> bool:
	if net_display:
		return net_can_attack
	# UNTARGETABLE (e.g. Scraphopper's Burrow on the defense_ability): a burrowed creature cannot
	# attack while it stays in DEFENSE stance. Switching to ATTACK stance deactivates the
	# stance-gated keyword and lets it surface and strike again.
	if has_active_stance_keyword(&"UNTARGETABLE"):
		return false
	return _is_combat_ready()

## True when the creature meets every attack precondition EXCEPT for any stance-gated keyword:
## it is awake, still has combat sub-turns, and is not frozen. Shared by can_attack() and
## can_surface_to_attack() so the two never drift.
func _is_combat_ready() -> bool:
	# is_stunned is deliberately NOT tested here. A stun is a PARTIAL tax: its bite is a sub-turn
	# deduction inside get_effective_speed(), and combat_turns_remaining is derived from that — so a
	# creature with turns left has genuinely earned them, stun or no stun, and a creature the tax has
	# driven to zero already answers false on the count alone. Testing the flag as well is what made
	# every stun an all-or-nothing lock regardless of speed.
	#
	# is_frozen IS tested because a successful Frost upkeep roll is a total, one-turn lock, not a
	# partial tax. The flag is raised before stacks decay; at one pip that decay removes the speed tax
	# entirely, so leaving it to the post-decay sub-turn count would erase the successful 50% roll.
	# The flag is the authority on a total lock; the count cannot contradict it.
	if is_frozen:
		return false
	return (creature_state == Constants.CreatureState.AWAKE
		and combat_turns_remaining > 0)

## True when an active stance-gated UNTARGETABLE is the ONLY thing keeping this creature from attacking,
## so toggling to ATTACK stance would surface it and let it strike this sub-turn (e.g. a Scraphopper
## burrowed in DEFENSE stance). Used so combat isn't skipped — and the creature stays highlighted as
## selectable — when the player can still release a burrow and re-engage.
func can_surface_to_attack() -> bool:
	if net_display:
		return net_can_surface
	if can_attack():
		return false
	if not has_active_stance_keyword(&"UNTARGETABLE"):
		return false
	return _is_combat_ready()

## True when the creature has a combat action available this sub-turn: it can attack outright, or it
## can shed a stance-gated UNTARGETABLE to surface and attack. This is the gate combat-phase entry,
## highlighting, and end-of-combat checks use so a board of only burrowed creatures still gets a
## combat phase (the player can surface them) instead of being skipped.
func can_act_in_combat() -> bool:
	return can_attack() or can_surface_to_attack()

## Returns true if this creature can be targeted by attacks, specials, or gear.
func can_be_targeted() -> bool:
	return can_be_targeted_by(not owner_is_player)


## The allegiance-aware form, and the one every targeting flow should call. Takes the ACTOR's side.
##
## Everything below UNTARGETABLE is one-sided or not, exactly as is_targetable_by() decides: a
## spawning ICON is reachable by its own player and not by the opponent. STEALTH_100 and UNTARGETABLE_UNTIL_LAST
## stay two-sided — they describe a creature that is hard to SEE, which its own side never is.
func can_be_targeted_by(by_is_player: bool) -> bool:
	if creature_state == Constants.CreatureState.PORTAL:
		return false
	if not is_targetable_by(by_is_player):
		return false
	# STEALTH_100 / UNTARGETABLE_UNTIL_LAST hide a creature from the enemy only; its controller can always aim
	# its own gear and buffs at it.
	if by_is_player != owner_is_player:
		# UNTARGETABLE_UNTIL_LAST: untargetable while any other friendly creature exists
		if has_keyword(&"UNTARGETABLE_UNTIL_LAST") and _has_friendly_allies:
			return false
	return true

## Returns true while this creature cannot be targeted by attacks, specials, or gear.
## Three sources:
##  - the UNTARGETABLE keyword (stance-aware; a top-level or class UNTARGETABLE always applies,
##    an attack/defense-ability one only applies in its stance);
##  - the UNTARGETABLE keyword (stance-aware; e.g. Scraphopper's Burrow on the defense_ability, so it
##    only applies in DEFENSE stance — UNTARGETABLE also blocks attacking, see can_attack()); and
##  - Icons during summoning sickness: an Icon is untargetable until it is AWAKE (one SLEEPING
##    turn, the same one-turn sickness a Minion serves), so opponents can't snipe it on the turn
##    it lands. Minions stay targetable while sleeping.
func is_untargetable() -> bool:
	return not is_targetable_by(not owner_is_player)


## True while this creature is SPAWNING — the turn it was played, before it may act. True for both
## card classes: it is what the SPAWNING plate on the card is drawn from, and being unable to act is
## the half of the state that has never depended on class.
func is_spawning() -> bool:
	return creature_state == Constants.CreatureState.SLEEPING


## True while this creature is spawning AND that spawn hides it from the enemy — ICONS only.
##
## An Icon is the deck's centrepiece and costs a turn of tempo to land, so it gets the turn it needs
## to arrive: it cannot be attacked or hit by a hostile special, but its own side can gear, heal and
## buff it immediately. That asymmetry is the point — summoning sickness restricts what the Icon can
## DO, it is not a wall its own player has to wait out.
##
## MINIONS are deliberately excluded. A front-rank minion played this turn is still a meat shield,
## and taking that away would have removed the cheapest answer in the game to an incoming swing.
## They spawn, they show the plate, they cannot act — and they can be hit exactly as before.
func is_spawn_protected() -> bool:
	return is_spawning() and definition.card_class == Constants.CardClass.ICON


## Untargetable to EVERYONE, its own side included: the keywords that remove a creature from the
## board entirely, plus an Icon that has not stepped out of its portal yet.
func _has_hard_untargetable() -> bool:
	# Stance-aware: a creature printing it on its defense ability is hidden only while braced. The
	# same read also blocks its own attacks (see can_attack) — the two halves of one contract, so
	# a creature nothing can touch cannot swing from behind that cover. (BURROW, the Trashfighter
	# spelling of exactly this, was folded into UNTARGETABLE in the 2026-09 audit.)
	if has_active_stance_keyword(&"UNTARGETABLE"):
		return true
	# An Icon still face-down in its portal is not on the board yet — nothing reaches it.
	return definition.card_class == Constants.CardClass.ICON \
		and creature_state == Constants.CreatureState.PORTAL


## Whether the side named by [by_is_player] may aim at this creature right now — an attack, a
## special, a piece of gear, a heal.
##
## Pass the ACTOR's side, not the target's. This is the allegiance-aware form and the one every
## targeting check should use; is_untargetable() is the enemy's view of the same question, kept for
## display code and for callers that genuinely mean "hidden from the opponent".
func is_targetable_by(by_is_player: bool) -> bool:
	if _has_hard_untargetable():
		return false
	if is_spawn_protected():
		return by_is_player == owner_is_player
	return true

## Returns true if the card still has positive HP.
func is_alive() -> bool:
	return current_hp > 0

## Returns true if this creature is undead.
## Respects runtime living_type override (e.g. from Necromancy / Grave Robbing).
func is_undead() -> bool:
	if _living_type_overridden:
		return current_living_type == Constants.LivingType.UNDEAD
	return definition.living_type == Constants.LivingType.UNDEAD

## Returns the creature's effective living type, respecting runtime overrides
## (e.g. Necromancy / Grave Robbing). Use for heal/repair matrix lookups.
func get_effective_living_type() -> Constants.LivingType:
	if _living_type_overridden:
		return current_living_type
	return definition.living_type

## Returns true if this creature can receive healing (not undead).
func can_heal() -> bool:
	return not is_undead()

## ROTBORN creatures transmute incoming poison into healing instead of taking damage.
## Takes precedence over the undead immunity below — an undead ROTBORN heals rather than
## ignoring poison.
func transmutes_poison() -> bool:
	return has_keyword(&"ROTBORN")

## UNDEAD creatures and creatures with live ANTIDOTE are wholly immune to poison. ROTBORN is
## excluded from the undead arm because it heals from poison rather than ignoring it; an
## independently granted ANTIDOTE still blocks poison before a stack can accrue.
func is_immune_to_poison() -> bool:
	return (is_undead() and not has_keyword(&"ROTBORN")) \
		or has_keyword(&"ANTIDOTE")

## THE keyword read. True when this keyword is LIVE on the card right now — printed on a slot whose
## stance the creature is currently holding, or granted by a friendly BROADCAST aura.
##
## Which slot a keyword is printed on is what decides when it is live:
##
##   attack_ability   → only while the creature holds ATTACK stance
##   defense_ability  → only while it holds DEFENSE stance
##   passive_ability  → always
##   top-level array  → always, but ONLY when no ability slot also carries it (see below)
##   equipped GEAR    → always (gear has no stance — see _gear_grants)
##
## The top-level `keywords` array is authored as an INDEX, not a second grant: 110 of the shipped
## cards list their ability's keyword there as well (Empress Rachel prints VALOR on her attack
## ability and again in the array). Treating that copy as an always-on grant is what made every
## stance gate inert — Mages splashed in DEFENSE stance, PARRY countered in ATTACK stance, and the
## damage auras never switched off. So a slot assignment WINS over the bare index, and the index only
## grants on its own when no slot claims the keyword.
##
## Use has_intrinsic_keyword() for the stance-BLIND question ("is this printed on the card at all") —
## deck metrics, UI listings, and the activated-action eligibility checks that let the player select a
## creature and then pick the stance they want to act in.
##
## AuraCalculator must never call this for the RECEIVER's own keywords, only for a broadcaster's, so
## a granted keyword can never feed another aura (no recursion / runaway stacking).
func has_keyword(keyword: StringName) -> bool:
	if has_printed_stance_keyword(keyword):
		return true
	# is_empty() before has(): this is one of the hottest reads in the engine, and the dictionary is
	# empty on every creature that has never been granted anything — which today is all of them.
	# Hashing the StringName for a guaranteed miss measured ~2.5% of sweep time.
	if not temp_keywords.is_empty() and temp_keywords.has(keyword):
		return true
	return keyword in _cached_aura_keywords


## Snapshot of every keyword currently live on this creature: stance-gated printed/gear keywords,
## run-time grants, and received aura keywords. Intended for telemetry and UI inspection; gameplay
## should keep using has_keyword() for a single hot-path lookup.
func get_active_keywords() -> Array[StringName]:
	var keyword_set: Dictionary = (_build_printed_kw_set(stance) as Dictionary).duplicate()
	for keyword: StringName in temp_keywords:
		keyword_set[keyword] = true
	for keyword: StringName in _cached_aura_keywords:
		keyword_set[keyword] = true
	var out: Array[StringName] = []
	for keyword: Variant in keyword_set:
		if StringName(keyword) != &"":
			out.append(StringName(keyword))
	out.sort()
	return out


## Grants `keyword` at run time for `turns` of this creature's turns, or permanently when `turns`
## is left at 0. Re-granting keeps the LONGER of the two durations, and a permanent grant is never
## downgraded to a timed one — the same "strongest wins" rule apply_dodge_buff() uses.
##
## Duration is stored in ticks, and tick_buffs() runs once per side turn, so a turn is two ticks —
## matching the `turns * 2` convention the dodge and resist buffs already use.
func grant_keyword(keyword: StringName, turns: int = 0) -> void:
	if keyword == &"":
		return
	if turns <= 0:
		temp_keywords[keyword] = PERMANENT_KEYWORD_GRANT
		return
	var existing: int = int(temp_keywords.get(keyword, 0))
	if existing == PERMANENT_KEYWORD_GRANT:
		return
	temp_keywords[keyword] = maxi(existing, turns * 2)


## Removes a run-time grant. Never touches what the card has PRINTED — a creature that prints
## TAUNT still taunts after this, which is why DISABLE_GEAR and DISPEL cannot be built on it alone.
func revoke_keyword(keyword: StringName) -> void:
	temp_keywords.erase(keyword)


## True when `keyword` is currently GRANTED at run time, ignoring what is printed or aura-fed.
## For the ordinary "does this creature have the keyword" question use has_keyword().
func has_granted_keyword(keyword: StringName) -> bool:
	return temp_keywords.has(keyword)

## Stance-aware but aura-BLIND: the keyword as PRINTED on this card and its equipped gear, gated by
## the stance it is holding, with no BROADCAST grant folded in.
##
## This is the read AuraCalculator uses for a BROADCASTER. It needs both halves: aura-blind so a
## granted keyword can never feed another aura (no recursion / runaway stacking), and stance-aware so
## a damage aura printed on an attack ability actually switches off when its carrier braces. Reading
## broadcasters stance-blind is what left VALOR permanently on.
func has_printed_stance_keyword(keyword: StringName) -> bool:
	return has_printed_keyword_in_stance(keyword, stance)


## The printed-keyword query for an explicit stance without mutating the creature. Used by planners
## that must ask whether a stance flip would release a keyword before committing that flip.
func has_printed_keyword_in_stance(keyword: StringName, p_stance: Constants.Stance) -> bool:
	var kw_set: Variant = _printed_kw_cache[p_stance]
	if kw_set == null:
		kw_set = _build_printed_kw_set(p_stance)
		_printed_kw_cache[p_stance] = kw_set
	return kw_set.has(keyword)


## Lazy per-stance cache of the printed-keyword SET behind has_printed_stance_keyword(). The set
## depends only on the definition (fixed for the creature's lifetime) and the four permanent gear
## slots, so it is built once per stance and invalidated on any gear mutation — every mutation path
## (equip_gear / strip_gear / expire_consumable, plus the raw slot nulling in
## TCGMatchManager._resolve_loot) calls invalidate_printed_keywords(). Indexed by Stance
## (ATTACK = 0, DEFENSE = 1); an entry is null until first queried in that stance.
var _printed_kw_cache: Array = [null, null]


## Drops both stance sets. MUST be called by anything that changes what this creature has printed:
## equipping, stripping or expiring gear. Stance changes need no invalidation — the cache is keyed
## by stance.
func invalidate_printed_keywords() -> void:
	_printed_kw_cache[0] = null
	_printed_kw_cache[1] = null


## Builds the exact set of keywords has_printed_stance_keyword() answers true for in `p_stance`,
## mirroring _stance_slots_grant + _gear_grants:
##   • a keyword printed on either combat slot is CLAIMED by the slots — granted only in the slot's
##     stance, and the top-level index copy is never consulted for it;
##   • unclaimed passive-slot and index keywords are granted in both stances;
##   • equipped gear's keywords are granted in both stances, except UNTARGETABLE: Shadow Cloak
##     deliberately follows Scraphopper's Burrow and hides its wearer only in DEFENSE stance.
func _build_printed_kw_set(p_stance: Constants.Stance) -> Dictionary:
	var out: Dictionary = {}
	if definition != null:
		var atk_kw: StringName = definition.attack_ability.keyword if definition.attack_ability != null else &""
		var def_kw: StringName = definition.defense_ability.keyword if definition.defense_ability != null else &""
		if p_stance == Constants.Stance.ATTACK and atk_kw != &"":
			out[atk_kw] = true
		if p_stance == Constants.Stance.DEFENSE and def_kw != &"":
			out[def_kw] = true
		if definition.passive_ability != null:
			var passive_kw: StringName = definition.passive_ability.keyword
			if passive_kw != &"" and passive_kw != atk_kw and passive_kw != def_kw:
				out[passive_kw] = true
		for kw: StringName in definition.keywords:
			if kw != atk_kw and kw != def_kw:
				out[kw] = true
	for gear: Variant in [equipped_weapon, equipped_shield_gear, equipped_armor, equipped_amulet]:
		var gear_card: TCGCardInstance = gear as TCGCardInstance
		if gear_card == null:
			continue
		var gear_def: CardDefinition = gear_card.definition
		for kw: StringName in gear_def.keywords:
			if kw != &"UNTARGETABLE" or p_stance == Constants.Stance.DEFENSE:
				out[kw] = true
		var ga: CardAbility = gear_def.get_gear_ability()
		if ga != null and ga.keyword != &"" \
				and (ga.keyword != &"UNTARGETABLE" or p_stance == Constants.Stance.DEFENSE):
			out[ga.keyword] = true
		if gear_def.defense_ability != null and gear_def.defense_ability.keyword != &"" \
				and (gear_def.defense_ability.keyword != &"UNTARGETABLE" \
				or p_stance == Constants.Stance.DEFENSE):
			out[gear_def.defense_ability.keyword] = true
		if gear_def.passive_ability != null and gear_def.passive_ability.keyword != &"" \
				and (gear_def.passive_ability.keyword != &"UNTARGETABLE" \
				or p_stance == Constants.Stance.DEFENSE):
			out[gear_def.passive_ability.keyword] = true
	return out

## Stance-BLIND: true if the keyword is printed anywhere on the card, its abilities or its gear,
## whatever stance it is holding. Excludes BROADCAST-granted keywords by design (see has_keyword).
##
## This is the "does the card do this at all" question. Combat must NOT use it — see has_keyword —
## but it is the right read for anything that describes a card rather than resolving it, and for the
## activated actions (RAISE_DEAD / RECYCLE / REUSE / LAUNCHER) the player commits a stance to as part
## of using them.
func has_intrinsic_keyword(keyword: StringName) -> bool:
	if keyword in definition.keywords:
		return true
	if definition.attack_ability and definition.attack_ability.keyword == keyword:
		return true
	if definition.defense_ability and definition.defense_ability.keyword == keyword:
		return true
	if definition.passive_ability and definition.passive_ability.keyword == keyword:
		return true
	# This remains stance-blind even for Shadow Cloak: it answers what the card prints, not whether
	# the gear's Burrow-like protection is active in the wearer's current stance.
	return _gear_grants(keyword, false)

## Kept as the name the per-turn upkeep keywords (MAX_HEAL / REGENERATE / REGENERATE_ADJACENT / OVERHEAL_PER_TURN /
## MENDING) and the UNTARGETABLE / UNTARGETABLE checks call. It used to be the ONLY stance-aware read while
## has_keyword() was stance-blind; now that has_keyword() is the stance gate, the two are the same
## question and this forwards. Prefer has_keyword() in new code.
func has_active_stance_keyword(keyword: StringName) -> bool:
	return has_keyword(keyword)

## Resolves a CREATURE definition's slots against this creature's current stance, per the table in
## has_keyword.
func _stance_slots_grant(def: CardDefinition, keyword: StringName) -> bool:
	if def == null:
		return false
	var on_attack: bool = def.attack_ability != null and def.attack_ability.keyword == keyword
	var on_defense: bool = def.defense_ability != null and def.defense_ability.keyword == keyword
	if on_attack or on_defense:
		# A slot claims it — the stance decides, and the top-level index copy is not consulted.
		return (on_attack and stance == Constants.Stance.ATTACK) \
			or (on_defense and stance == Constants.Stance.DEFENSE)
	if def.passive_ability != null and def.passive_ability.keyword == keyword:
		return true
	return keyword in def.keywords

## Keywords from equipped gear. Normally NOT stance-gated: a piece of gear has exactly one
## ability slot (`gear_ability`), which is its whole printing rather than an ATTACK-stance half, and
## what sits there is overwhelmingly a worn property — FIRE_IMMUNE on Seth's Amulet, ROTBORN on the
## Rotborn Amulet, RESIST_ALL on the Rainbow Corset, PIP_MELEE on the Scrap Shield. Treating
## that slot as the wearer's attack stance would switch every one of them off the moment its holder
## braced, which is the opposite of what armour is for. UNTARGETABLE is the one explicit exception:
## Shadow Cloak uses Scraphopper's Burrow contract and protects its wearer only while in DEFENSE.
## `stance_aware=false` preserves has_intrinsic_keyword()'s printed-anywhere query.
func _gear_grants(keyword: StringName, stance_aware: bool = true) -> bool:
	if stance_aware and keyword == &"UNTARGETABLE" and stance != Constants.Stance.DEFENSE:
		return false
	for gear: Variant in [equipped_weapon, equipped_shield_gear, equipped_armor, equipped_amulet]:
		var gear_card: TCGCardInstance = gear as TCGCardInstance
		if gear_card == null:
			continue
		var gear_def: CardDefinition = gear_card.definition
		if keyword in gear_def.keywords:
			return true
		var ga: CardAbility = gear_def.get_gear_ability()
		if ga != null and ga.keyword == keyword:
			return true
		if gear_def.defense_ability != null and gear_def.defense_ability.keyword == keyword:
			return true
		if gear_def.passive_ability != null and gear_def.passive_ability.keyword == keyword:
			return true
	return false

## Recalculates and caches aura stat bonuses from all friendly sources on the board.
## Call this every time board state changes (creature spawned, killed, or moved).
## `pre` is an optional AuraCalculator.compute_broadcasts() result for this creature's side; the
## full-board refresh passes it so the side-wide broadcast walk runs once per side instead of once
## per creature. Callers without one get identical results from the per-creature path.
func update_aura_bonuses(board_state: TCGBoardState, is_player: bool, pre: Dictionary = {}) -> void:
	if pre.is_empty():
		_cached_aura_bonuses = AuraCalculator.get_aura_bonuses(self, board_state, is_player)
		_cached_aura_abilities = AuraCalculator.get_aura_abilities(self, board_state, is_player)
	else:
		_cached_aura_bonuses = AuraCalculator.get_aura_bonuses_batched(self, board_state, is_player, pre)
		_cached_aura_abilities = AuraCalculator.get_aura_abilities_batched(self, pre)
	_cached_aura_keywords = []
	for granted: CardAbility in _cached_aura_abilities:
		if granted.keyword not in _cached_aura_keywords:
			_cached_aura_keywords.append(granted.keyword)

## Updates board awareness flags (e.g., whether other friendly creatures exist).
## Call this every time board state changes, alongside update_aura_bonuses().
func update_board_awareness(board_state: TCGBoardState, is_player: bool) -> void:
	if not has_keyword(&"UNTARGETABLE_UNTIL_LAST"):
		return
	_has_friendly_allies = false
	for ally: TCGCardInstance in board_state.get_all_creatures(is_player):
		if ally != self:
			_has_friendly_allies = true
			break

## Returns the spawn-point cost to play this card this turn — for Gear and Specials as well as
## bodies, since every class now spends from the same per-turn pool. Delegates to TCGDeckMetrics so
## the engine, the deck builder's tempo metrics and the headless audit all price a card identically.
func get_spawn_cost() -> int:
	if definition == null:
		return 0
	if net_display and net_spawn_cost >= 0:
		return net_spawn_cost
	return TCGDeckMetrics.spawn_cost(definition)

# ---------------------------------------------------------------------------
# Gear
# ---------------------------------------------------------------------------

## True when a gear card occupies the consumable (potion) slot rather than one of the four
## permanent slots. Central so the stringly-typed subclass test lives in one place.
static func is_consumable_gear(gear_def: CardDefinition) -> bool:
	return gear_def != null and gear_def.subclass.to_lower() == "potion"

## True while this creature can accept `gear_card`.
##
## The per-turn allowances are GONE: spawn points are the only limit on how much gear is played in
## a turn, so a creature may take as many pieces as its controller can pay for. The
## gear_equipped_this_turn / consumable_used_this_turn flags are still written and still reset each
## turn — the UI and the AI read them to show "already geared this turn" — but they no longer
## refuse an equip.
##
## What remains is a validity check, not a budget: a null card and an unknown gear subclass are
## never equippable. Slot OCCUPANCY is deliberately not a rejection — equipping into an occupied
## slot replaces its old card through TCGMatchManager's discard transaction.
func can_equip_gear(gear_card: TCGCardInstance) -> bool:
	if gear_card == null or gear_card.definition == null:
		return false
	return gear_card.definition.subclass.to_lower() in ["weapon", "shield", "armor", "amulet", "potion"]

## The card currently occupying the slot `gear_card` would use, or null when that slot is empty.
## This is the shared answer used by the manager transaction, both battle UIs, and the AI — keeping
## replacement prompts and authoritative equip behavior on the same stringly-authored subclass map.
func get_gear_in_slot_for(gear_card: TCGCardInstance) -> TCGCardInstance:
	if not can_equip_gear(gear_card):
		return null
	match gear_card.definition.subclass.to_lower():
		"weapon":
			return equipped_weapon
		"shield":
			return equipped_shield_gear
		"armor":
			return equipped_armor
		"amulet":
			return equipped_amulet
		"potion":
			return equipped_consumable
	return null

## Equips a gear card to the appropriate slot. Returns true on success.
func equip_gear(gear_card: TCGCardInstance) -> bool:
	if not can_equip_gear(gear_card):
		return false

	var subtype_str: String = gear_card.definition.subclass.to_lower()
	# Resolved once through the shared helper so the slot dispatch and the allowance spent below
	# can never disagree about what counts as a potion.
	var is_potion: bool = is_consumable_gear(gear_card.definition)
	var success: bool = false

	if subtype_str == "weapon" and equipped_weapon == null:
		equipped_weapon = gear_card
		success = true
	elif subtype_str == "shield" and equipped_shield_gear == null:
		equipped_shield_gear = gear_card
		success = true
	elif subtype_str == "armor" and equipped_armor == null:
		equipped_armor = gear_card
		success = true
	elif subtype_str == "amulet" and equipped_amulet == null:
		equipped_amulet = gear_card
		success = true
	elif is_potion:
		equipped_consumable = gear_card
		consumable_turns_remaining = Constants.POTION_DURATION_TURNS
		success = true

	if success:
		# Spend the matching allowance only — a potion never blocks a weapon, and vice versa.
		if is_potion:
			consumable_used_this_turn = true
		else:
			gear_equipped_this_turn = true
		_apply_gear_stat_bonuses(gear_card)
		invalidate_printed_keywords()
	return success

# ---------------------------------------------------------------------------
# Internals
# ---------------------------------------------------------------------------

func _apply_stat_modifier(stat: String, amount: int) -> void:
	match stat:
		"attack":
			current_attack += amount
		"defense":
			# Defense IS the shield — sync both the display stat and the actual shield buffer.
			# Without this, defense buffs/debuffs from abilities would have no combat effect.
			current_defense += amount
			base_shield += amount
			current_shield += amount
		"speed":
			# Most cards author speed=0 and receive the rules-level one-action floor. Normalize that
			# implicit baseline before a positive modifier so +1 SPD actually means one extra action.
			current_speed = maxi(current_speed, 1) + amount if amount > 0 else current_speed + amount
		"hp":
			current_hp += amount
			max_hp += amount
		"shield":
			base_shield += amount
			current_shield += amount

func _remove_stat_modifier(stat: String, amount: int) -> void:
	match stat:
		"attack":
			current_attack -= amount
		"defense":
			# Mirror of _apply_stat_modifier: keep current_defense and base_shield in sync.
			current_defense -= amount
			base_shield = maxi(base_shield - amount, 0)
			current_shield = mini(current_shield, base_shield)
		"speed":
			current_speed -= amount
		"hp":
			max_hp -= amount
			current_hp = mini(current_hp, get_hp_cap())
		"shield":
			base_shield -= amount
			current_shield = mini(current_shield, base_shield)

## Reverses stat bonuses that were applied when a gear card was equipped.
## Mirror of _apply_gear_stat_bonuses — called by strip_gear() when gear is stolen mid-combat.
func _reverse_gear_stat_bonuses(gear_card: TCGCardInstance) -> void:
	var def: CardDefinition = gear_card.definition
	current_attack -= def.attack
	current_speed -= def.speed
	if def.defense != 0:
		base_shield -= def.defense
		current_shield = mini(current_shield, base_shield)
	if def.hp != 0:
		max_hp -= def.hp
		current_hp = mini(current_hp, get_hp_cap())
	var ga: CardAbility = def.get_gear_ability()
	if ga != null and ga.health_modifier != 0:
		max_hp -= ga.health_modifier
		current_hp = mini(current_hp, get_hp_cap())
	# POISON stacks applied on equip are an effect on the holder, not a reversible stat bonus.
	current_attack = maxi(current_attack, 0)
	current_speed = maxi(current_speed, 0)
	base_shield = maxi(base_shield, 0)
	current_shield = maxi(current_shield, 0)
	max_hp = maxi(max_hp, 1)

## Applies a gear card's STATIC stat bonuses to this creature. The gear's Stats section
## (HP / Attack / Defense / Speed) plus the ability's health_modifier are the source of truth for
## the boost, and _reverse_gear_stat_bonuses is their exact mirror.
##
## For POTIONS this is the whole equip-time story: their ability effects (POISON / HEAL / MAX_HEAL)
## are PER-TURN and run through apply_consumable_upkeep() instead, so they are deliberately skipped
## here. Permanent gear keeps its original one-shot ability effects untouched.
func _apply_gear_stat_bonuses(gear_card: TCGCardInstance) -> void:
	var def: CardDefinition = gear_card.definition
	current_attack += def.attack
	current_speed += def.speed
	if def.defense != 0:
		base_shield += def.defense
		current_shield += def.defense
	if def.hp != 0:
		max_hp += def.hp
		current_hp += def.hp
	var ga: CardAbility = def.get_gear_ability()
	if ga == null:
		return
	# A gear ability carrying health_modifier raises max HP on top of the base stat. Part of the
	# static block for every gear type — _reverse_gear_stat_bonuses undoes it.
	if ga.health_modifier != 0:
		max_hp += ga.health_modifier
		current_hp += ga.health_modifier
	# Potions stop here: PotionEffect.per_turn_effect() owns the rest, applied once per turn.
	if is_consumable_gear(def):
		return
	# Permanent gear only, unchanged: a POISON-element piece applies a flat stack count to its
	# wearer, and a MAX_HEAL piece heals on equip. apply_element_stack() self-guards undead
	# immunity; ROTBORN wearers still accrue the stack and transmute it to healing on each tick.
	if ga.element == Constants.ElementType.POISON and ga.damage_modifier > 0:
		apply_element_stack(Constants.ElementType.POISON, ga.damage_modifier)
	elif ga.keyword == &"MAX_HEAL" and ga.damage_modifier > 0:
		resolve_max_heal(_chef_mastery_scaled(ga.damage_modifier))

## DOUBLE_HEALING (Healing Mastery) doubles healing this creature receives. Applied by the CALLER
## before resolve_max_heal so each max-heal source keeps its own rule: the gear/potion variants
## double, the MAX_HEAL upkeep keyword never has.
func _chef_mastery_scaled(amount: int) -> int:
	return amount * Constants.CHEF_MASTERY_HEAL_MULT if has_keyword(&"DOUBLE_HEALING") else amount

## Applies a "max heal" worth `potency` through the shared Living-type matrix (Invariant #1):
##   Living — heals up to `potency`, or raises max HP by it when already at full HP.
##   Undead — the heal burns for that much TRUE damage. The max-HP branch is a reward for a heal
##            that LANDED and has no negative mirror, so it never applies to an undead holder.
##   Mech   — nothing at all.
##
## Public because two callers share it, each supplying its own potency: the MAX_HEAL upkeep keyword
## heals to full (potency = missing HP, floored at 1 so a creature already at full still has
## something to grow its cap with), while gear and potions heal a fixed amount. One matrix, one
## place — this used to be the last healing path in the TCG that bypassed HealResolver entirely.
##
## Returns {healed, damaged, max_hp_gained}. `healed` is HP actually restored, so cap growth is
## reported separately and does not count toward healing stats.
func resolve_max_heal(potency: int) -> Dictionary:
	var effective: int = HealResolver.resolve_heal(potency, get_effective_living_type())
	if effective == 0:
		return {"healed": 0, "damaged": 0, "max_hp_gained": 0}
	if effective < 0:
		take_true_damage(-effective)
		return {"healed": 0, "damaged": -effective, "max_hp_gained": 0}
	# At (or above) the cap the growth becomes OVERHEAL rather than a bigger printed maximum — the
	# same contract OVERSHIELD_ON_DEATH's bone armour follows. `max_hp_gained` keeps its name and meaning for
	# every caller and the stats screen: it is still "cap growth, not healing".
	if current_hp >= max_hp:
		add_overheal(effective)
		return {"healed": 0, "damaged": 0, "max_hp_gained": effective}
	return {"healed": heal_up_to_max(effective), "damaged": 0, "max_hp_gained": 0}

# ---------------------------------------------------------------------------
# LAN multiplayer serialization (the authoritative -> viewer card_view contract)
# ---------------------------------------------------------------------------

## Serializes this creature into the Variant-safe `card_view` dictionary the host streams to
## viewers (see net_match_bridge.gd SNAPSHOT SCHEMA). All values are plain ints/strings/dicts so
## the high-level RPC can marshal them. The effective (post-stance/gear/aura) stats are sent so
## the viewer never has to recompute them. `inst_id` is the stable per-match network id the host
## assigned to this instance.
func to_net_view(inst_id: int) -> Dictionary:
	var elements: Dictionary = {}
	for element: Constants.ElementType in element_stacks:
		elements[int(element)] = int(element_stacks[element])
	# All FIVE slots including the consumable — from_net_view re-slots by subclass, so the potion
	# rides the same list. Its countdown travels separately as `potion_turns` since a card id
	# alone can't carry it.
	var gear_ids: Array = []
	for gear: Variant in [equipped_weapon, equipped_shield_gear, equipped_armor, equipped_amulet, equipped_consumable]:
		var gear_card: TCGCardInstance = gear as TCGCardInstance
		if gear_card != null and gear_card.definition != null:
			gear_ids.append(String(gear_card.definition.id))
	return {
		"inst": inst_id,
		"card_id": String(definition.id) if definition != null else "",
		"hp": current_hp,
		"max_hp": max_hp,
		"atk": get_effective_attack(),
		"shield": current_shield,
		"speed": get_effective_speed(),
		"stance": int(stance),
		"state": int(creature_state),
		"can_act": can_attack(),
		"can_surface": can_surface_to_attack(),
		# Status flags are presentation state as well as rules state. Viewers receive the already
		# reduced effective speed above, but CardSlot needs these fields to paint the same STUNNED /
		# FROZEN plate and CardPreviewController needs the attribution shown by the campaign UI.
		"stunned": is_stunned,
		"stun_turns": lost_turn_count,
		"stun_source": stun_source,
		"stun_source_kind": stun_source_kind,
		"frozen": is_frozen,
		"frozen_source": frozen_source,
		"frozen_source_kind": frozen_source_kind,
		"elements": elements,
		"gear": gear_ids,
		"potion_turns": consumable_turns_remaining,
		"feast_heal": feast_heal_amount,
		"feast_turns": feast_heal_turns,
		"feast_source": feast_heal_source,
		"damage_over_time": damage_over_time_effects.duplicate(true),
		"board_auras": board_aura_effects.duplicate(true),
	}

## Rebuilds a DISPLAY-ONLY instance from a `card_view` dictionary on a viewer. The result is not
## a live engine instance: its effective-stat getters short-circuit (net_display) to the
## authoritative values the host sent, so it renders exactly what the host computed. Returns null
## if the card_view's card_id can't be resolved through CardDatabase (every peer has the same DB).
static func from_net_view(view: Dictionary, owner_is_player_side: bool) -> TCGCardInstance:
	var card_id: StringName = StringName(String(view.get("card_id", "")))
	var card_def: CardDefinition = CardDatabase.get_card(card_id)
	if card_def == null:
		push_warning("TCGCardInstance.from_net_view: unknown card_id '%s'" % card_id)
		return null
	var inst: TCGCardInstance = TCGCardInstance.new()
	inst.definition = card_def
	inst.net_display = true
	inst.net_id = int(view.get("inst", 0))
	inst.current_hp = int(view.get("hp", 0))
	inst.max_hp = int(view.get("max_hp", inst.current_hp))
	inst.net_attack = int(view.get("atk", 0))
	inst.current_attack = inst.net_attack
	inst.current_shield = int(view.get("shield", 0))
	inst.net_shield = inst.current_shield
	inst.base_shield = inst.current_shield
	inst.net_speed = int(view.get("speed", 0))
	inst.current_speed = inst.net_speed
	inst.stance = view.get("stance", Constants.Stance.DEFENSE)
	inst.creature_state = view.get("state", Constants.CreatureState.AWAKE)
	inst.net_can_attack = bool(view.get("can_act", false))
	inst.net_can_surface = bool(view.get("can_surface", false))
	inst.net_spawn_cost = int(view.get("spawn_cost", -1))
	inst.is_stunned = bool(view.get("stunned", false))
	inst.lost_turn_count = int(view.get("stun_turns", 0))
	inst.stun_source = String(view.get("stun_source", ""))
	inst.stun_source_kind = String(view.get("stun_source_kind", ""))
	inst.is_frozen = bool(view.get("frozen", false))
	inst.frozen_source = String(view.get("frozen_source", ""))
	inst.frozen_source_kind = String(view.get("frozen_source_kind", ""))
	inst.owner_is_player = owner_is_player_side
	inst.controller_is_player = owner_is_player_side
	inst.current_living_type = card_def.living_type
	var elements: Dictionary = view.get("elements", {})
	for key: Variant in elements:
		inst.element_stacks[int(key)] = int(elements[key])
	# Best-effort gear reconstruction for the slot icon — display only, no stat math applied
	# (the authoritative atk/shield/speed already include gear). Slot by subclass.
	for gear_id: Variant in view.get("gear", []):
		var gear_def: CardDefinition = CardDatabase.get_card(StringName(String(gear_id)))
		if gear_def == null:
			continue
		var gear_inst: TCGCardInstance = TCGCardInstance.new()
		gear_inst.definition = gear_def
		gear_inst.net_display = true
		match gear_def.subclass.to_lower():
			"weapon":
				inst.equipped_weapon = gear_inst
			"shield":
				inst.equipped_shield_gear = gear_inst
			"armor":
				inst.equipped_armor = gear_inst
			"amulet":
				inst.equipped_amulet = gear_inst
			"potion":
				inst.equipped_consumable = gear_inst
	# Rounds left on the potion, so the viewer's preview shows the same countdown badge the host
	# does. Display only: the viewer never runs the end phase, so this is never ticked locally —
	# each snapshot restamps it. Defaults to 0 for pre-potion_turns snapshots.
	inst.consumable_turns_remaining = int(view.get("potion_turns", 0))
	inst.feast_heal_amount = int(view.get("feast_heal", 0))
	inst.feast_heal_turns = int(view.get("feast_turns", 0))
	inst.feast_heal_source = String(view.get("feast_source", ""))
	inst.feast_heal_source_kind = EffectSource.SPECIAL if inst.feast_heal_source != "" else ""
	inst.damage_over_time_effects = (view.get("damage_over_time", []) as Array).duplicate(true)
	inst.board_aura_effects = (view.get("board_auras", []) as Array).duplicate(true)
	return inst
