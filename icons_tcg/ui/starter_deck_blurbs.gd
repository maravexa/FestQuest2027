## StarterDeckBlurbs — the pros/cons copy shown beside every starter deck.
##
## Eighteen decks: three PILLAR decks per S25 guild, each the COMMON-tier build of that guild's
## pillar (see Constants.MINION_PILLARS and docs/0.5_BALANCE_AUDIT.md round 52). A starter deck is
## the first thing a new player reads about this game's factions, so the copy has two jobs and they
## pull against each other: it has to say what the deck DOES mechanically, and it has to sound like
## the guild it belongs to.
##
## Rules the copy follows, so a later author can extend it consistently:
##   • The PRO names the deck's actual engine — the keyword or body it wins with — never a mood.
##   • The CON is a real, exploitable weakness a player will meet in their first ten matches, not a
##     softened non-cost. A starter deck the blurb refuses to criticise teaches nothing.
##   • Both are one sentence. This panel sits beside a card grid; it is a signpost, not a manual.
##
## Keyed by the deck's file stem, so the table survives deck renames in the display name.
class_name StarterDeckBlurbs
extends RefCounted

const BLURBS: Dictionary = {
	# ── Imperial Legion — shields, formation, no elemental tricks ────────────────
	"imperial_legion_blades_for_hire": {
		"tagline": "Paid swords, forward line",
		"pro": "Mercenaries hit harder than anything else at this tier and reward you for attacking every single turn.",
		"con": "Nothing here heals or resists, so a deck that stacks poison or burn will grind you down while you swing.",
	},
	"imperial_legion_fury_of_the_empress": {
		"tagline": "Rank and shield",
		"pro": "Recruits are cheap enough to flood the board, and your Icons make every one of them harder to remove.",
		"con": "Individually your soldiers are unremarkable — break up the formation and the deck stops functioning.",
	},
	"imperial_legion_legion_bulwark": {
		"tagline": "Hold the line",
		"pro": "The highest shields in the tier: you can simply refuse to die while the opponent runs out of answers.",
		"con": "You win slowly or not at all, and a shield does nothing against an opponent who ignores your board.",
	},
	# ── Mages Guild — spell damage, AoE, lowest HP in the game ───────────────────
	"mages_guild_elemental_storm": {
		"tagline": "Fire and thunder",
		"pro": "The only real board-wide damage at this tier — one sweep can clear an opponent's whole opening.",
		"con": "Your mages have two health each; anything that reaches them kills them on contact.",
	},
	"mages_guild_arcane_academy": {
		"tagline": "Frost and study",
		"pro": "Frost steals turns rather than health, so fast decks arrive slower and hit fewer times on the way.",
		"con": "You deal very little damage yourself and can stall a game you have no way to close out.",
	},
	"mages_guild_alchemical_chaos": {
		"tagline": "Mixed reagents",
		"pro": "Every element at once, so whatever the opponent resists, something in your hand still gets through.",
		"con": "The deck commits to nothing, and a focused opponent will beat you on their chosen axis.",
	},
	# ── Trashfighters — speed, growth, a hard 4 printed damage ceiling ───────────
	"trashfighters_wild_growth": {
		"tagline": "It gets bigger",
		"pro": "Your creatures grow every turn they survive, and a board left alone becomes unanswerable.",
		"con": "Everything starts small and fragile — you lose outright to anyone who kills it early.",
	},
	"trashfighters_feral_pack": {
		"tagline": "The whole pack",
		"pro": "A wide board of cheap beasts that heal each other and hit above their weight once the wolves arrive.",
		"con": "Every one of them dies to a single sweep, and one board-wide AoE can undo four turns of building.",
	},
	"trashfighters_trashfighters_fury": {
		"tagline": "More swings",
		"pro": "Speed is your currency — your bodies act more often than anyone else's and stack elements fast.",
		"con": "A single stun or frost pip costs you a whole attack, so control decks hurt you more than most.",
	},
	# ── Bards College — flexibility, stance freedom, best-in-class at nothing ────
	"bards_college_bardic_flames": {
		"tagline": "Play with fire",
		"pro": "The most concentrated burn in the tier — damage keeps ticking after your turn ends and the stacks pile up fast.",
		"con": "Two of the six guilds shrug off fire almost entirely, and against them the deck has no plan B.",
	},
	"bards_college_showstoppers": {
		"tagline": "All eyes here",
		"pro": "Firebreathers set the burn while your acrobats dodge and dictate who the enemy is even allowed to hit.",
		"con": "You win on timing rather than force — misread a turn and there is no raw power to fall back on.",
	},
	"bards_college_magical_music": {
		"tagline": "Set the tempo",
		"pro": "Stuns and buffs let you dictate the pace, and your bodies switch stance freely to answer what is in front of them.",
		"con": "You are never the strongest thing on the board and lose any straight fight you fail to manipulate.",
	},
	# ── Gourmet Guild — highest HP, fire resist, sustain, no burst ───────────────
	"gourmet_guild_scrumptious_sizzle": {
		"tagline": "High heat",
		"pro": "Grillers shrug off fire and hit back hard, which makes the whole fire-damage archetype a favourable matchup.",
		"con": "You are slow, and a deck that wins before turn ten never gives your kitchen time to work.",
	},
	# Display name is "Garden Grill"; the key stays the old stem (see the Jolly Bones note below).
	"gourmet_guild_iron_chef": {
		"tagline": "Grown and grilled",
		"pro": "Fire barely scratches your grillers and your foragers regrow what does — almost nothing sticks to this board.",
		"con": "You have very little way to actually close a game, so anyone who out-damages your regrowth just wins the race.",
	},
	"gourmet_guild_foragers_table": {
		"tagline": "Slow and nourishing",
		"pro": "The best sustain in the tier — healing and regeneration mean chip damage simply does not accumulate against you.",
		"con": "You deal the least damage of any starter deck and can lose to a clock you have no way to beat.",
	},
	# ── Shadow Legion — tricks, poison, theft, zero elemental defence ────────────
	"shadow_legion_dark_shadows": {
		"tagline": "Never where you look",
		"pro": "Vampires and skeletons both come back from things that should kill them, and poison finishes what dodge survives.",
		"con": "Dodge is a coin flip, and healing hurts your undead — a support deck can turn its own medicine into removal.",
	},
	"shadow_legion_black_sails": {
		"tagline": "Take what floats",
		"pro": "You steal the opponent's equipment and use it yourself, which swings a game by two cards at once.",
		"con": "Against a deck carrying little gear you have stolen nothing, and your pirates are frail on their own.",
	},
	# Key is the FILE STEM, which is deliberately unchanged: the deck's display name became
	# "Jolly Bones" but renaming the .tres would break every saved deck and audit reference keyed
	# to the old stem for no gain.
	"shadow_legion_death_and_taxes": {
		"tagline": "The crew that came back",
		"pro": "Every body that falls makes your skeletons harder to kill, so a long, bloody game is the one you want.",
		"con": "You start slow and open — nothing has come back yet on turn two, and a fast deck can end it before it does.",
	},
}

## The blurb for one deck file stem, or a neutral placeholder for a deck with no copy yet.
static func for_stem(stem: String) -> Dictionary:
	return BLURBS.get(stem, {
		"tagline": "",
		"pro": "A balanced starting point.",
		"con": "No detailed notes for this deck yet.",
	})
