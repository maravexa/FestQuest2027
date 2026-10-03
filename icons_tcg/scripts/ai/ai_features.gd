## Per-seat AI capability switches used by AIController and the simulator.
## AIPersonality stores feature names; setup parses them once into booleans for scorer hot paths.
## Separate seat configurations permit direct comparisons of AI decision changes.

class_name AIFeatures
extends RefCounted

## The named features. Keep FEATURE_NAMES in step with the bool fields below.
const FEATURE_NAMES: PackedStringArray = ["aoe_combo", "aoe_threat", "mix", "preview_targeting", "counterplay", "turn_undead"]

## Features that "all" does NOT switch on: unvalidated experiments, opt-in by name only.
##
## Every other flag defaults TRUE because it has been swept and adopted, so the field defaults ARE
## the shipped configuration. A flag listed here inverts that contract on purpose — it ships OFF, so
## the game and every existing baseline are bit-identical until someone names it explicitly. Move a
## flag out of this list (and flip its default to true) only once an asymmetric sweep has justified
## it; that promotion is itself a balance change and needs a re-baseline.
const EXPERIMENTAL_FEATURES: PackedStringArray = ["preview_targeting"]

## Re-evaluate Parry trades before every swing; retarget or hold rather than waste a body.
var counterplay: bool = true

## Value conversion for source resistance and disruption of enemy healing.
var turn_undead: bool = true

## AoE volley planning: per-kill valuation of AoE damage previews, the joint multi-AoE volley pass
## (fire sweepers together when the combined volley wipes the board; hold the overkill ones), and
## the splash-scroll kill bonus. See AIPlayScorer._plan_aoe_volley.
var aoe_combo: bool = true

## Incoming-AoE awareness: count the opponent's unspent AoE sweepers (deck-list knowledge — deck +
## hand by card id, never draw order), dampen overextending spawns into a live multi-AoE burst, and
## brace ATTACK-stance bodies back to DEFENSE after combat when the burst would kill them.
## See AIThreatModel and TCGMatchManager._brace_against_aoe.
var aoe_threat: bool = true

## Move mixing: small seeded score jitter among play-phase actions (near-equal plays trade places,
## clear gaps never do) and near-tie combat-target mixing, so the AI sometimes takes the path less
## traveled without ever taking a move it scored as bad. See AIPlayScorer.MIX_JITTER.
var mix: bool = true

## EXPERIMENTAL (see EXPERIMENTAL_FEATURES) — defaults OFF, unlike every other flag here.
##
## Score combat targets by the damage the swing would ACTUALLY land, via AIEvaluator.expected_damage,
## instead of comparing raw `get_effective_attack()` against `hp + shield`. The raw comparison is
## blind to the whole DamagePipeline.defense_modifiers chain (RESIST family, ANTIDOTE,
## immunities), to the attacker's own offensive multipliers (UNDEAD_BANE, BEAST_BANE,
## BOUNTY_HUNTER, DOUBLE_HEALING), and to DODGE — an 80%-dodge target scored identically to a naked
## one. Targeting only: stance selection stays raw-stat based (that blindness is what makes
## PICKPOCKET unmeasurable, and it is a separate change).
var preview_targeting: bool = false


## Parses a personality's ai_features list. "all" turns on every ADOPTED feature (the shipped
## default), "none" or an empty list turns everything off, and an explicit list names exactly what is
## on. Experimental flags are never implied by "all" — they are opt-in by name, and combine with it
## (`all,preview_targeting` is the adopted set plus one experiment, which is the asymmetric-sweep
## candidate configuration).
static func parse(list: PackedStringArray) -> AIFeatures:
	var f: AIFeatures = AIFeatures.new()
	if list.has("all"):
		# Field defaults are the all-on configuration for adopted features; experiments stay off
		# unless separately named alongside "all".
		f.preview_targeting = list.has("preview_targeting")
		return f
	f.aoe_combo = list.has("aoe_combo")
	f.aoe_threat = list.has("aoe_threat")
	f.mix = list.has("mix")
	f.preview_targeting = list.has("preview_targeting")
	f.counterplay = list.has("counterplay")
	f.turn_undead = list.has("turn_undead")
	return f


static func all_on() -> AIFeatures:
	return AIFeatures.new()


static func none() -> AIFeatures:
	return parse(PackedStringArray())
