## AIFeatures — the per-seat AI capability switchboard.
##
## Every AI improvement that changes DECISIONS (not bug fixes) lands behind a named flag here, for
## one reason: docs/0.5_BALANCE_AUDIT.md round 5 proved the balance sweep structurally cannot value
## a symmetric AI change — both seats get smarter at once and every deck delta cancels. The only
## honest instrument is an ASYMMETRIC sweep (one seat with the feature, one without), which needs
## the feature to be switchable per seat. tools/tcg_sim/sim_matches.gd exposes these as
## --features-p1= / --features-p2=; the shipped game runs every feature on (see parse()).
##
## Flags are carried as strings on AIPersonality.ai_features (a Resource-friendly
## PackedStringArray) and parsed once into this bool struct by AIController.setup(), so the
## scorers' hot paths read plain bools.
class_name AIFeatures
extends RefCounted

## The named features. Keep FEATURE_NAMES in step with the bool fields below.
const FEATURE_NAMES: PackedStringArray = ["aoe_combo", "aoe_threat", "mix", "preview_targeting"]

## Features that "all" does NOT switch on: unvalidated experiments, opt-in by name only.
##
## Every other flag defaults TRUE because it has been swept and adopted, so the field defaults ARE
## the shipped configuration. A flag listed here inverts that contract on purpose — it ships OFF, so
## the game and every existing baseline are bit-identical until someone names it explicitly. Move a
## flag out of this list (and flip its default to true) only once an asymmetric sweep has justified
## it; that promotion is itself a balance change and needs a re-baseline.
const EXPERIMENTAL_FEATURES: PackedStringArray = ["preview_targeting"]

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
## blind to the whole DamagePipeline.defense_modifiers chain (RESIST family, HIGH_HEAT, ANTIDOTE,
## immunities), to the attacker's own offensive multipliers (UNDEAD_BANE, BEAST_WHISPERER,
## BOUNTY_HUNTER, CHEF_MASTERY), and to DODGE — an 80%-dodge target scored identically to a naked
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
	return f


static func all_on() -> AIFeatures:
	return AIFeatures.new()


static func none() -> AIFeatures:
	return parse(PackedStringArray())
