## TutorialLevels — the static roster of the Campaign board's five Tutorial lessons
## ("Icons 101"), each a short scripted match that teaches one slice of the game.
##
## One lesson = one entry in LEVELS:
##   - a hand-authored, WAVE-ORDERED opponent deck (shared/data/decks/tutorial/*.tres).
##     Tutorial decks deliberately ignore the standard deck limits (size, copy caps, Icon
##     minimums) — they are teaching scripts, not legal decks — which is fine because
##     DeckDefinition.validate() only gates the player-facing deck builder, never an AI deck.
##     The match engine plays them UNSHUFFLED (TCGMatchManager.scripted_opponent_deck), so the
##     list order IS the draw order and each deck reads top-to-bottom as its waves.
##   - the AI's constraints: every lesson pins the AI's identity square to AI_HP (20 — a fifth
##     of the normal 100, so a lesson wraps up quickly), and Basic Gameplay additionally caps
##     the AI at 2 minion spawns per turn so a first match stays readable.
##   - the popup hint script: full-screen TutorialPopup explainers fired by TutorialDirector
##     when their trigger condition first occurs in the match (see the `when` table below).
##
## Hint `when` trigger types (evaluated by TutorialDirector against live match signals):
##   match_start          — the match began (intro popups)
##   player_ready_attack  — first player turn with an AWAKE attacker and enemies on the board
##   enemy_board_empty    — player turn, the AI has no creatures left, player has an attacker
##   enemy_spawn          — the AI spawned any card in `cards`
##   element_applied      — the first stack of `element` landed on any creature
##   special_played       — any card in `cards` was cast (omit `cards` for the first special of any kind)
##   stance_change        — a creature in `cards` changed stance (burrow surfacing/diving); optional
##                          `side` ("player" / "ai") and `stance` narrow it further
##   parry                — any parry / counterdamage retaliation resolved
##   stun                 — a creature was stunned (attack procs), or a `cards` special was cast
##   momentum             — a MOMENTUM overkill chain resolved
##   multi_attack         — an AI creature attacked a second time in one turn (SPD)
##   gear_equipped        — gear reached a creature; `gear` filters by slot, e.g.
##                          ["weapon"] / ["armor","shield","amulet"] / ["potion"]
##   splash               — a splash hit spilled onto a neighbour
##   dodge                — an attack was evaded outright
##   resisted             — an attack was blunted by resistance, or shrugged off as IMMUNE
##   heal                 — any healing landed (heal attack, splash heal, potion tick)
##
## Several hints MAY share one trigger: _fire_matching queues every unfired match, in script order,
## and the player reads them back to back. That is how a follow-up hint ("…and here is the counter")
## is hung off the same event as the hint it answers.
##
## Popup body text is plain prose: stat tokens (`+1 DMG`, `3 HP`) and element words (`FIRE`,
## `Poison`) are coloured at render time by CardTextMarkup, and the `{MELEE}` / `{RANGED}` /
## `{SPELL}` tokens expand to the matching attack-type icon + word (TutorialPopup).
##
## The optional `demo` block drives the popup's embedded mini board (TutorialDemoBoard): ranks of
## five real CardSlots looping a scripted beat of the real mechanic like an animated gif.
##
##   two-rank (default)   `enemy` → "e0".."e4",  `ally` → "a0".."a4"
##   three-rank           set `enemy_face: true`. Adds the enemy BACK rank above the other two:
##                        `enemy_back` → "b0","b1","b3","b4", with a real IdentitySquare in the
##                        centre cell addressed as "eface". `face_hp` / `face_max_hp` set its bar,
##                        `face_guild` its colours, `face_profile` a card id for its picture and
##                        `face_name` its bottom strip.
##
## The `highlight` step paints a slot the way the real board does while the player is choosing:
## `kind: "selected"` is the pale-yellow ring a clicked attacker wears, `"valid_target"` the red
## ring on what it may hit, `"attackable"` the slot's own attack indicator. `kind: "none"` clears
## one slot; a `highlight` step with no `at` clears every slot at once.
class_name TutorialLevels
extends RefCounted

const DECK_DIR: String = "res://shared/data/decks/tutorial/"

## Identity-square HP every tutorial AI plays at (PLAYER_MAX_HP is 100 in a real match).
const AI_HP: int = 20

## Flat doubloon purse for clearing a lesson. Deliberately a FIXED number rather than the campaign's
## rolled-and-multiplied reward: a lesson is not a bounty, its trainer deck is a teaching script, and
## a payout that scaled with the beating you gave a tutorial would be the best doubloon rate in the
## game. Five is pocket change — enough that finishing Icons 101 is not literally unpaid, small
## enough that nobody farms it. Paid once per WIN (a replay of a cleared lesson pays again, which is
## the same rule quickplay follows); the reels stay shut either way, see
## CardBattleController._show_post_game.
const COMPLETION_DOUBLOONS: int = 5

const LEVELS: Array[Dictionary] = [
	{
		"id": "tutorial_1",
		"label": "Basics",
		"title": "Basic Gameplay",
		"blurb": "Spawn minions, trade blows, strike the enemy player",
		"deck_path": DECK_DIR + "tutorial_1_basic_training.tres",
		"guild": Constants.GuildFaction.IMPERIAL_LEGION,
		"profile_card_id": &"il_legion_recruit",
		"ai_mode": Constants.AIPersonalityMode.ALL_IN,
		"ai_max_spawns_per_turn": 2,
		"hints": [
			{
				"id": "t1_welcome",
				"when": {"type": "match_start"},
				"title": "WELCOME TO THE TABLE",
				"body": "Each turn you refresh [b]4 Spawn Points[/b] and your hand refills to 7 cards.\nPlaying a card spends SP — a Common minion costs 1, so you can flood the board early.\nMinions spawn ASLEEP and wake on your next turn. The FRONT row protects the BACK row.\nThe Imperial Legion opponent will only field two minions a turn — take your time and explore.",
				"demo": {
					"caption": "Spawn minions from your hand into the front row.",
					"enemy": [{"slot": 1, "card": &"il_huntress"}],
					"ally": [],
					"steps": [
						{"do": "spawn", "at": "a1", "card": &"il_legion_recruit", "t": 1.2},
						{"do": "float", "at": "a1", "text": "-1 SP", "color": "#FFC23B"},
						{"do": "spawn", "at": "a3", "card": &"il_huntress", "t": 1.2},
						{"do": "float", "at": "a3", "text": "-1 SP", "color": "#FFC23B"},
						{"do": "caption", "text": "They sleep for one turn, then wake ready to fight.", "t": 1.4},
						{"do": "wake", "at": "a1"},
						{"do": "wake", "at": "a3", "t": 1.4},
					],
				},
			},
			{
				"id": "t1_attack",
				"when": {"type": "player_ready_attack"},
				"title": "ATTACK THE ENEMY",
				"body": "Click one of your AWAKE creatures — it lights up YELLOW — then click an enemy to strike it. Legal targets are ringed in RED.\nEach creature attacks once per turn (more if it has SPD), so work along your line one body at a time.\n{MELEE} melee, {RANGED} ranged and {SPELL} spell attacks all spend the same single attack.",
				"demo": {
					# Three separate attackers taking one swing each, rather than one creature swinging
					# three times: a new player reading the old loop saw the same card hit over and over
					# with nothing between the blows, and read it as "attacking is automatic". Each turn
					# here is a full click-cycle — pick up an attacker (yellow), choose a target (red),
					# strike, put it down — so the demo teaches the INTERACTION, not just the damage.
					"caption": "Click an attacker — it lights up yellow.",
					"enemy": [{"slot": 2, "card": &"il_legion_recruit", "hp": 6}],
					"ally": [
						{"slot": 1, "card": &"il_huntress"},
						{"slot": 2, "card": &"il_huntress"},
						{"slot": 3, "card": &"il_huntress"},
					],
					"steps": [
						{"do": "highlight", "at": "a1", "kind": "selected", "t": 0.9},
						{"do": "caption", "text": "Then click the enemy you want it to hit.", "t": 0.2},
						{"do": "highlight", "at": "e2", "kind": "valid_target", "t": 0.9},
						{"do": "attack", "from": "a1", "to": "e2", "dmg": 2, "element": Constants.ElementType.PHYSICAL, "attack_type": Constants.AttackType.RANGED, "t": 1.1},
						{"do": "highlight", "t": 0.6},

						{"do": "caption", "text": "That one has swung. Pick up the next.", "t": 0.2},
						{"do": "highlight", "at": "a2", "kind": "selected", "t": 0.9},
						{"do": "highlight", "at": "e2", "kind": "valid_target", "t": 0.9},
						{"do": "attack", "from": "a2", "to": "e2", "dmg": 2, "element": Constants.ElementType.PHYSICAL, "attack_type": Constants.AttackType.RANGED, "t": 1.1},
						{"do": "highlight", "t": 0.6},

						{"do": "highlight", "at": "a3", "kind": "selected", "t": 0.9},
						{"do": "highlight", "at": "e2", "kind": "valid_target", "t": 0.9},
						{"do": "attack", "from": "a3", "to": "e2", "dmg": 2, "element": Constants.ElementType.PHYSICAL, "attack_type": Constants.AttackType.RANGED, "t": 1.1},
						{"do": "highlight", "t": 0.3},
						{"do": "kill", "at": "e2", "t": 1.2},
						{"do": "caption", "text": "Three attackers, one swing each.", "t": 1.4},
					],
				},
			},
			{
				"id": "t1_face",
				"when": {"type": "enemy_board_empty"},
				"title": "STRIKE THE PLAYER",
				"body": "The enemy board is EMPTY — nothing stands between you and their player square.\nIt sits in the middle of their BACK rank, behind where their creatures stand. Click an attacker, then click that square to deal damage straight to the opponent.\nDrop them to [b]0 HP[/b] to win. This trainer starts at only 20 HP — finish them!",
				"demo": {
					# Three ranks, so the player square is shown WHERE IT ACTUALLY IS: your line at the
					# bottom, their (now empty) line above it, and their back rank on top with the
					# square in the centre of five. The old two-rank demo hung a red "TRAINER" tile off
					# the right-hand end of the enemy row, which is nowhere on the real board.
					"caption": "Their line is gone — the square behind it is open.",
					"enemy": [],
					"ally": [{"slot": 1, "card": &"il_legion_recruit"}, {"slot": 3, "card": &"il_huntress"}],
					"enemy_face": true,
					"face_hp": 20,
					"face_max_hp": 20,
					"face_guild": Constants.GuildFaction.IMPERIAL_LEGION,
					"face_profile": &"il_legion_recruit",
					"steps": [
						{"do": "highlight", "at": "a1", "kind": "selected", "t": 0.9},
						{"do": "attack", "from": "a1", "to": "eface", "dmg": 2, "element": Constants.ElementType.PHYSICAL, "attack_type": Constants.AttackType.MELEE, "t": 1.2},
						{"do": "highlight", "t": 0.4},
						{"do": "highlight", "at": "a3", "kind": "selected", "t": 0.9},
						{"do": "attack", "from": "a3", "to": "eface", "dmg": 2, "element": Constants.ElementType.PHYSICAL, "attack_type": Constants.AttackType.RANGED, "t": 1.2},
						{"do": "highlight", "t": 0.4},
						{"do": "caption", "text": "0 HP = victory.", "t": 1.4},
					],
				},
			},
			{
				"id": "t1_stance",
				"when": {"type": "stance_change"},
				"title": "STANCES",
				"body": "A creature just changed STANCE. Flip any of yours as often as you like — right-click it, or press and hold on a touchscreen.\n[b]ATTACK[/b] stands the card upright and turns on its attack ability — usually more DMG, sometimes +SPD.\n[b]DEFENSE[/b] lays it flat and turns on its defense ability — usually [b]+SHD[/b], sometimes a keyword like UNTARGETABLE or PARRY.\nThe card face shows both: the stat pair on a card preview reads attack-stance / defense-stance, so you can see the trade before you take it. Shields refill every turn, so a body you are not swinging with should almost always be braced.",
				"demo": {
					"caption": "ATTACK stance: upright, hitting for its full DMG.",
					"enemy": [{"slot": 2, "card": &"sl_pirate_grunt"}],
					"ally": [{"slot": 2, "card": &"il_huntress", "stance": Constants.Stance.ATTACK}],
					"steps": [
						{"do": "attack", "from": "a2", "to": "e2", "dmg": 2, "element": Constants.ElementType.PHYSICAL, "attack_type": Constants.AttackType.RANGED, "t": 1.3},
						{"do": "caption", "text": "{STANCE}: it braces instead.", "t": 0.9},
						{"do": "stance", "at": "a2", "stance": Constants.Stance.DEFENSE, "t": 0.9},
						{"do": "shield", "at": "a2", "delta": 1, "float": "+1 SHD", "color": "#4488FF", "t": 1.3},
						{"do": "attack", "from": "e2", "to": "a2", "dmg": 2, "element": Constants.ElementType.PHYSICAL, "attack_type": Constants.AttackType.MELEE, "t": 1.2},
						{"do": "caption", "text": "The shield ate the first point of it.", "t": 1.4},
					],
				},
			},
			{
				"id": "t1_gear",
				"when": {"type": "gear_equipped", "gear": ["armor", "shield", "amulet"]},
				"title": "GEAR: ARMOR, SHIELDS & AMULETS",
				"body": "GEAR cards attach to a creature you already have on the board — click the gear in hand, then click the body to wear it. Gear costs Spawn Points like anything else, and it stays on until the creature dies.\nEach creature has [b]one slot of each kind[/b], so a body can carry a weapon AND armour AND a shield AND an amulet at once — but never two shields.\n• [b]ARMOR[/b] and [b]SHIELDS[/b] mostly add HP and [b]+SHD[/b] — raw staying power.\n• [b]AMULETS[/b] are the odd slot: they usually grant a KEYWORD rather than a number, which is how a plain minion picks up an ability it was never printed with.\nGear dies with its wearer, and some guilds can steal it — think about which body you are investing in.",
				"demo": {
					"caption": "Click the gear, then the creature that should wear it.",
					"enemy": [],
					"ally": [{"slot": 2, "card": &"il_legion_recruit", "stance": Constants.Stance.DEFENSE}],
					"steps": [
						{"do": "highlight", "at": "a2", "kind": "gear_valid", "t": 1.0},
						{"do": "float", "at": "a2", "text": "IMPERIAL ARMOR", "color": "#CCCCCC", "t": 1.0},
						{"do": "hp", "at": "a2", "delta": 2, "max": true, "float": "+2 HP", "t": 1.0},
						{"do": "shield", "at": "a2", "delta": 1, "float": "+1 SHD", "color": "#4488FF", "t": 1.2},
						{"do": "caption", "text": "A different slot, so it stacks on top.", "t": 0.8},
						{"do": "float", "at": "a2", "text": "AMULET OF THE EMPRESS", "color": "#CCCCCC", "t": 1.0},
						{"do": "buff", "at": "a2", "stat": "attack", "delta": 1, "float": "+1 DMG", "t": 1.0},
						{"do": "highlight", "t": 1.2},
					],
				},
			},
			{
				"id": "t1_potion",
				"when": {"type": "gear_equipped", "gear": ["potion"]},
				"title": "GEAR: POTIONS",
				"body": "POTIONS are gear with a fuse. They ride their own slot — a creature can drink one WITHOUT giving up its weapon, armour, shield or amulet — and they fire every turn while they last, then expire and go to the graveyard.\nThat makes them the cheapest way to fix a problem RIGHT NOW: a health potion heals its holder each turn, a stamina potion buys SPD, a magic potion feeds a caster.\nBecause they expire, a potion is tempo, not investment. Drink it on the body that is winning you this turn, not the one you hope survives to turn six.",
				"demo": {
					"caption": "A potion sits in its own slot and ticks each turn.",
					"enemy": [],
					"ally": [{"slot": 2, "card": &"il_royal_guard", "hp": 6}],
					"steps": [
						{"do": "hp", "at": "a2", "delta": -4, "float": "-4", "t": 1.0},
						{"do": "float", "at": "a2", "text": "HEALTH POTION", "color": "#CCCCCC", "t": 1.0},
						{"do": "heal", "at": "a2", "amount": 2, "t": 1.1},
						{"do": "caption", "text": "…and again next turn.", "t": 0.7},
						{"do": "heal", "at": "a2", "amount": 2, "t": 1.1},
						{"do": "float", "at": "a2", "text": "EXPIRED", "color": "#AAB2BD", "t": 1.4},
					],
				},
			},
		],
	},
	{
		"id": "tutorial_2",
		"label": "Elements",
		"title": "Elemental Damage",
		"blurb": "Fire, Frost and Storm — stacks that keep hurting",
		"deck_path": DECK_DIR + "tutorial_2_elements.tres",
		"guild": Constants.GuildFaction.MAGES_GUILD,
		"profile_card_id": &"mg_flame_elemental",
		"ai_mode": Constants.AIPersonalityMode.ALL_IN,
		"ai_max_spawns_per_turn": -1,
		"hints": [
			{
				"id": "t2_intro",
				"when": {"type": "match_start"},
				"title": "ELEMENTAL DAMAGE",
				"body": "The Mages Guild fights in three colours, one wave at a time: FIRE, then FROST, then STORM.\nElemental hits can leave [b]stacks[/b] on a creature — the coloured pips along its card's bottom edge.\nStacks act on their own every round and fade one pip at a time. Watch what each colour does to you.",
			},
			{
				"id": "t2_fire",
				"when": {"type": "element_applied", "element": Constants.ElementType.FIRE},
				"title": "BURNED",
				"body": "A FIRE stack just landed. Burn does two things, and the second is the one that kills:\n• [b]-1 HP[/b] per pip every round, on its own.\n• [b]-1 HP of HEALING[/b] per pip, every turn. A burning creature cannot be patched up — three pips eat the first 3 HP of every heal you spend on it.\nSo do NOT try to heal through a burn. Put the fire out by outlasting the pips (they fade one per round), or kill the mages before they can re-light it.",
				"demo": {
					"caption": "Fire keeps burning after the hit lands.",
					"enemy": [{"slot": 2, "card": &"mg_flame_elemental"}],
					"ally": [{"slot": 1, "card": &"il_legion_recruit"}, {"slot": 3, "card": &"mg_heal_mage_misha"}],
					"steps": [
						{"do": "attack", "from": "e2", "to": "a1", "dmg": 3, "element": Constants.ElementType.FIRE, "attack_type": Constants.AttackType.SPELL, "t": 1.3},
						{"do": "stacks", "at": "a1", "element": Constants.ElementType.FIRE, "count": 2, "t": 1.2},
						{"do": "caption", "text": "Next round: the burn ticks on its own.", "t": 1.1},
						{"do": "hp", "at": "a1", "delta": -2, "float": "-2", "color_element": Constants.ElementType.FIRE, "t": 1.3},
						{"do": "caption", "text": "…and healing it back does not work.", "t": 0.9},
						{"do": "attack", "from": "a3", "to": "a1", "dmg": 2, "element": Constants.ElementType.HEAL, "attack_type": Constants.AttackType.SPELL, "t": 0.5},
						{"do": "float", "at": "a1", "text": "BURNED — 2 BLOCKED", "color_element": Constants.ElementType.FIRE, "t": 1.6},
						{"do": "stacks", "at": "a1", "element": Constants.ElementType.FIRE, "count": -1, "t": 1.2},
					],
				},
			},
			{
				"id": "t2_frost",
				"when": {"type": "element_applied", "element": Constants.ElementType.FROST},
				"title": "CHILLED",
				"body": "A FROST stack just landed. Chilled creatures lose [b]-1 SPD[/b] per frost pip — fewer attacks each turn.\nAt upkeep, [b]1 frost pip has a 50% chance to FREEZE[/b] the creature for that turn; [b]2 or more pips always freeze[/b].\nBlizzard deals 2 {SPELL} spell damage to your whole board and chills everyone twice.",
				"demo": {
					"caption": "Frost slows, then freezes.",
					"enemy": [{"slot": 2, "card": &"mg_frost_elemental"}],
					"ally": [{"slot": 2, "card": &"il_huntress"}],
					"steps": [
						{"do": "attack", "from": "e2", "to": "a2", "dmg": 3, "element": Constants.ElementType.FROST, "attack_type": Constants.AttackType.SPELL, "t": 1.3},
						{"do": "stacks", "at": "a2", "element": Constants.ElementType.FROST, "count": 1, "t": 1.0},
						{"do": "float", "at": "a2", "text": "-1 SPD", "color": "#B47CFF", "t": 1.2},
						{"do": "stacks", "at": "a2", "element": Constants.ElementType.FROST, "count": 1, "t": 1.0},
						{"do": "stun", "at": "a2", "float": "FROZEN", "t": 1.5},
						{"do": "unstun", "at": "a2"},
					],
				},
			},
			{
				"id": "t2_storm",
				"when": {"type": "element_applied", "element": Constants.ElementType.STORM},
				"title": "SHOCKED",
				"body": "A STORM stack just landed. Storm is FIRE's mirror — the same two things, aimed at your SHIELD instead of your health:\n• [b]-1 HP[/b] per pip every round, spent against SHD shields first.\n• [b]-1 SHD of RECHARGE[/b] per pip. Shields refill every turn — but not while you are shocked. Three pips on a 4-shield body bring it back to [b]1[/b], not 4.\nThat is why bracing does not answer storm: the shield you raise is ground down and then not given back. Kill the mages, or fight through it out of DEFENSE stance.",
				"demo": {
					"caption": "Shock grinds shields down before HP.",
					"enemy": [{"slot": 2, "card": &"mg_storm_elemental"}],
					"ally": [{"slot": 2, "card": &"il_royal_guard", "stance": Constants.Stance.DEFENSE}],
					"steps": [
						{"do": "attack", "from": "e2", "to": "a2", "dmg": 3, "element": Constants.ElementType.STORM, "attack_type": Constants.AttackType.SPELL, "t": 1.3},
						{"do": "stacks", "at": "a2", "element": Constants.ElementType.STORM, "count": 2, "t": 1.2},
						{"do": "caption", "text": "Next round: the shock hits the shield first.", "t": 1.1},
						{"do": "shield", "at": "a2", "delta": -2, "float": "-2 SHD", "t": 1.4},
						{"do": "caption", "text": "And next upkeep it does not all come back.", "t": 0.9},
						{"do": "float", "at": "a2", "text": "RECHARGE BLOCKED", "color_element": Constants.ElementType.STORM, "t": 1.8},
					],
				},
			},
			{
				"id": "t2_resist",
				"when": {"type": "resisted"},
				"title": "RESISTANCE & IMMUNITY",
				"body": "Some of that damage never landed. Two different things can eat an incoming hit, and the difference matters:\n• [b]RESISTANCE[/b] is a PERCENTAGE off the top. A mage with 50% Barrier takes half — a big enough hit still hurts, and stacking more damage still gets through. You will see a RESIST number float beside the damage.\n• [b]IMMUNITY[/b] is absolute. The damage is not reduced, it does not happen: UNDEAD are immune to POISON, and a MECH is immune to HEAL either way. No amount of extra damage of that type will ever get through.\nEvery elemental here resists its own colour, so hitting a Flame Elemental with FIRE is the worst thing you can do to it. Answer resistance by [b]switching damage type[/b] — a different element, or a plain {MELEE} weapon — not by hitting harder.",
				"demo": {
					"caption": "Fire into a Flame Elemental: half of it bounces.",
					"enemy": [{"slot": 2, "card": &"mg_flame_elemental", "hp": 8}],
					"ally": [{"slot": 1, "card": &"mg_novice_flame_mage"}, {"slot": 3, "card": &"il_huntress"}],
					"steps": [
						{"do": "attack", "from": "a1", "to": "e2", "dmg": 2, "element": Constants.ElementType.FIRE, "attack_type": Constants.AttackType.SPELL, "t": 0.6},
						{"do": "float", "at": "e2", "text": "RESIST 2", "color_element": Constants.ElementType.FIRE, "t": 1.5},
						{"do": "caption", "text": "Same creature, a different damage type.", "t": 0.9},
						{"do": "attack", "from": "a3", "to": "e2", "dmg": 4, "element": Constants.ElementType.PHYSICAL, "attack_type": Constants.AttackType.RANGED, "t": 1.5},
						{"do": "caption", "text": "Nothing resisted — it lands in full.", "t": 1.4},
					],
				},
			},
			{
				"id": "t2_heal",
				"when": {"type": "heal"},
				"title": "HEALING, OVERHEAL & OVERSHIELD",
				"body": "Healing just landed. Ordinary healing tops a creature back up to its printed maximum and [b]stops there[/b] — pouring 5 HP into a body that is 2 short is 3 HP wasted, so heal what is actually hurt.\nTwo effects break that ceiling, and neither is ordinary healing:\n• [b]OVERHEAL[/b] parks HP ABOVE the maximum. It never refills — once it is chewed through, it is gone.\n• [b]OVERSHIELD[/b] is the same trick on the shield bar (OVERSHIELD_ON_DEATH's bone armour). Normal shields reset to full every turn; the overshield on top of them does not, so it erodes hit by hit.\nRemember the living-type rule: HEAL is a damage type. It restores the LIVING, does nothing at all to MECH, and [b]burns UNDEAD[/b].",
				"demo": {
					"caption": "Heal a wounded ally — up to the cap, and no further.",
					"enemy": [],
					"ally": [{"slot": 1, "card": &"mg_heal_mage_misha"}, {"slot": 3, "card": &"il_royal_guard", "hp": 6}],
					"steps": [
						{"do": "hp", "at": "a3", "delta": -4, "float": "-4", "t": 1.0},
						{"do": "attack", "from": "a1", "to": "a3", "dmg": 3, "element": Constants.ElementType.HEAL, "attack_type": Constants.AttackType.SPELL, "t": 1.3},
						{"do": "attack", "from": "a1", "to": "a3", "dmg": 3, "element": Constants.ElementType.HEAL, "attack_type": Constants.AttackType.SPELL, "t": 0.7},
						{"do": "float", "at": "a3", "text": "FULL", "color": "#AAB2BD", "t": 1.4},
						{"do": "caption", "text": "Overheal is the exception — it sits ABOVE the cap.", "t": 1.0},
						{"do": "hp", "at": "a3", "delta": 2, "max": true, "float": "+2 OVERHEAL", "color": "#22CC22", "t": 1.6},
					],
				},
			},
		],
	},
	{
		"id": "tutorial_3",
		"label": "Speed & Bleed",
		"title": "Speed & Bleed",
		"blurb": "Trashfighters — poison, burrows, growing bodies, Momentum",
		"deck_path": DECK_DIR + "tutorial_3_speed_and_bleed.tres",
		"guild": Constants.GuildFaction.TRASHFIGHTERS,
		"profile_card_id": &"tf_scraphopper",
		"ai_mode": Constants.AIPersonalityMode.ALL_IN,
		"ai_max_spawns_per_turn": -1,
		"hints": [
			{
				"id": "t3_poison",
				"when": {"type": "element_applied", "element": Constants.ElementType.POISON},
				"title": "POISONED",
				"body": "A POISON stack just landed. Poison deals [b]-1 HP[/b] per pip every round and [b]ignores shields[/b] completely — it goes straight to health.\nOnly the LIVING sicken: UNDEAD creatures are immune to poison.\nThe Trashfighters' rusted claws and spores all carry it. Cure it by killing the source or outlasting the pips.",
				"demo": {
					"caption": "Poison seeps straight past shields.",
					"enemy": [{"slot": 2, "card": &"tf_rotborn_possum"}],
					"ally": [{"slot": 2, "card": &"il_royal_guard", "stance": Constants.Stance.DEFENSE}],
					"steps": [
						{"do": "attack", "from": "e2", "to": "a2", "dmg": 1, "element": Constants.ElementType.POISON, "attack_type": Constants.AttackType.MELEE, "t": 1.3},
						{"do": "stacks", "at": "a2", "element": Constants.ElementType.POISON, "count": 2, "t": 1.2},
						{"do": "caption", "text": "The shield does nothing — poison ticks HP directly.", "t": 1.1},
						{"do": "hp", "at": "a2", "delta": -2, "float": "-2", "color_element": Constants.ElementType.POISON, "t": 1.4},
					],
				},
			},
			{
				"id": "t3_burrow",
				"when": {"type": "enemy_spawn", "cards": [&"tf_scraphopper"]},
				"title": "BURROWED",
				"body": "Scraphoppers dig in the moment they land: while BURROWED (DEFENSE stance) they are [b]untargetable[/b] — your attacks cannot reach them.\nThey surface into ATTACK stance to strike, then dive again. Catch them the turn they surface, or clear the board around them.",
				"demo": {
					"caption": "Underground: untargetable. Surfacing: fair game.",
					"enemy": [{"slot": 2, "card": &"tf_scraphopper", "stance": Constants.Stance.DEFENSE}],
					"ally": [{"slot": 2, "card": &"il_legion_recruit"}],
					"steps": [
						{"do": "float", "at": "e2", "text": "UNTARGETABLE", "color": "#AAB2BD", "t": 1.4},
						{"do": "stance", "at": "e2", "stance": Constants.Stance.ATTACK, "t": 1.0},
						{"do": "attack", "from": "e2", "to": "a2", "dmg": 2, "element": Constants.ElementType.PHYSICAL, "attack_type": Constants.AttackType.MELEE, "t": 1.3},
						{"do": "stance", "at": "e2", "stance": Constants.Stance.DEFENSE, "t": 1.0},
						{"do": "caption", "text": "…and it is back underground.", "t": 1.2},
					],
				},
			},
			{
				"id": "t3_herd",
				"when": {"type": "enemy_spawn", "cards": [&"tf_deer_herd"]},
				"title": "THE HERD GROWS",
				"body": "The Deer Herd's health IS its weapon: in ATTACK stance it tramples for its [b]current HP[/b] instead of its printed 1 DMG.\nWhile it braces in DEFENSE it grazes, growing [b]+1 max HP[/b] every turn — so every quiet turn makes the trample worse.\nCut it down early, before the herd is a stampede.",
				"demo": {
					"caption": "Graze to grow, then trample for current HP.",
					"enemy": [{"slot": 2, "card": &"tf_deer_herd", "stance": Constants.Stance.DEFENSE}],
					"ally": [{"slot": 2, "card": &"il_legion_recruit"}],
					"steps": [
						{"do": "hp", "at": "e2", "delta": 1, "max": true, "float": "+1 HP", "t": 1.1},
						{"do": "hp", "at": "e2", "delta": 1, "max": true, "float": "+1 HP", "t": 1.1},
						{"do": "stance", "at": "e2", "stance": Constants.Stance.ATTACK, "t": 1.0},
						{"do": "attack", "from": "e2", "to": "a2", "dmg": 4, "element": Constants.ElementType.PHYSICAL, "attack_type": Constants.AttackType.MELEE, "t": 1.5},
					],
				},
			},
			{
				"id": "t3_speed",
				"when": {"type": "multi_attack"},
				"title": "SPEED = ATTACKS",
				"body": "That creature just struck [b]twice in one turn[/b]. A creature's SPD is how many attacks it takes each turn — the Trashfighters' whole identity is stacking it.\nMama Trash Cat's Feral Vengeance banks +1 DMG for her next turn for every ally that died since her last turn.\nFROST stacks and STUNs still reduce how often the pack can attack.",
				"demo": {
					"caption": "2 SPD = two swings every turn.",
					"enemy": [{"slot": 2, "card": &"tf_mama_trash_cat", "stance": Constants.Stance.ATTACK}],
					"ally": [{"slot": 1, "card": &"il_legion_recruit"}, {"slot": 3, "card": &"il_huntress"}],
					"steps": [
						{"do": "attack", "from": "e2", "to": "a1", "dmg": 2, "element": Constants.ElementType.PHYSICAL, "attack_type": Constants.AttackType.MELEE, "t": 1.2},
						{"do": "attack", "from": "e2", "to": "a3", "dmg": 2, "element": Constants.ElementType.PHYSICAL, "attack_type": Constants.AttackType.MELEE, "t": 1.2},
						{"do": "caption", "text": "Same turn, second target.", "t": 1.2},
					],
				},
			},
			{
				"id": "t3_counter",
				"when": {"type": "parry"},
				"title": "COUNTERDAMAGE",
				"body": "Your {MELEE} melee attacker just got bitten back. Bracing defenders can retaliate: the Armored Wolf's Jagged Armor pays every melee attacker back with POISON, and PARRY defenders reflect their DMG through your shields.\n{RANGED} ranged and {SPELL} spell attacks never trigger melee retaliation — pick your angle.",
				"demo": {
					"caption": "Melee into jagged armor hurts the attacker too.",
					"enemy": [{"slot": 2, "card": &"tf_armored_wolf", "stance": Constants.Stance.DEFENSE}],
					"ally": [{"slot": 2, "card": &"il_legion_recruit"}],
					"steps": [
						{"do": "attack", "from": "a2", "to": "e2", "dmg": 2, "element": Constants.ElementType.PHYSICAL, "attack_type": Constants.AttackType.MELEE, "t": 1.2},
						{"do": "attack", "from": "e2", "to": "a2", "dmg": 1, "element": Constants.ElementType.POISON, "attack_type": Constants.AttackType.MELEE, "t": 1.1},
						{"do": "stacks", "at": "a2", "element": Constants.ElementType.POISON, "count": 1, "t": 1.3},
					],
				},
			},
			{
				"id": "t3_weapon",
				"when": {"type": "gear_equipped", "gear": ["weapon"]},
				"title": "GEAR: WEAPONS",
				"body": "A WEAPON does more than add DMG — it can rewrite [b]how[/b] its holder attacks. Equipping one can change the creature's:\n• [b]ATTACK TYPE[/b] — {MELEE} melee, {RANGED} ranged or {SPELL} spell.\n• [b]ELEMENT[/b] — a flame staff makes its wielder's hits FIRE, a frost staff FROST, poison knives POISON.\nThat is the answer to a defender you cannot safely touch. Melee retaliation — PARRY, the Armored Wolf's jagged armour, a Beacon's stun — only ever punishes {MELEE} attackers. Hand the same creature an [b]Imperial Bow[/b] and its swing becomes {RANGED}: the damage still lands, and nothing comes back.\nThe same lever answers resistance: a creature stonewalled by one element just needs a different staff.",
				"demo": {
					"caption": "Melee into jagged armor — and it bites back.",
					"enemy": [{"slot": 2, "card": &"tf_armored_wolf", "stance": Constants.Stance.DEFENSE}],
					"ally": [{"slot": 2, "card": &"il_sellsword"}],
					"steps": [
						{"do": "attack", "from": "a2", "to": "e2", "dmg": 2, "element": Constants.ElementType.PHYSICAL, "attack_type": Constants.AttackType.MELEE, "t": 0.9},
						{"do": "attack", "from": "e2", "to": "a2", "dmg": 1, "element": Constants.ElementType.POISON, "attack_type": Constants.AttackType.MELEE, "t": 1.4},
						{"do": "caption", "text": "Equip a bow: the same creature now shoots.", "t": 0.9},
						{"do": "float", "at": "a2", "text": "IMPERIAL BOW", "color": "#CCCCCC", "t": 1.1},
						{"do": "attack", "from": "a2", "to": "e2", "dmg": 2, "element": Constants.ElementType.PHYSICAL, "attack_type": Constants.AttackType.RANGED, "t": 1.2},
						{"do": "caption", "text": "Ranged — so no retaliation at all.", "t": 1.5},
					],
				},
			},
			{
				"id": "t3_momentum",
				"when": {"type": "momentum"},
				"title": "MOMENTUM",
				"body": "A kill just [b]rolled over[/b]: when a MOMENTUM creature destroys its target, the overkill damage slides into the next creature in the row — one swing, a whole line.\nThe Sliders feed it deliberately: Aura Farm grows their HP by 2 when they start a turn in DEF stance, and Power Slide swings harder the bigger they are. Every +HP special makes the next slide bloodier.",
				"demo": {
					"caption": "Overkill damage slides into the neighbour.",
					"enemy": [{"slot": 2, "card": &"tf_sliding_christian", "stance": Constants.Stance.ATTACK, "hp": 9}],
					"ally": [{"slot": 1, "card": &"il_legion_recruit", "hp": 3}, {"slot": 2, "card": &"il_huntress", "hp": 3}],
					"steps": [
						{"do": "attack", "from": "e2", "to": "a1", "dmg": 7, "element": Constants.ElementType.PHYSICAL, "attack_type": Constants.AttackType.MELEE, "t": 1.3},
						{"do": "kill", "at": "a1", "t": 0.9},
						{"do": "attack", "from": "e2", "to": "a2", "dmg": 4, "element": Constants.ElementType.PHYSICAL, "attack_type": Constants.AttackType.MELEE, "t": 1.4},
						{"do": "caption", "text": "7 damage into a 3 HP body — 4 keeps rolling.", "t": 1.4},
					],
				},
			},
			{
				# Hung off the SAME momentum event as the hint above, so it queues immediately after
				# it: the player reads what just hit them, then reads the answer to it.
				"id": "t3_spacing",
				"when": {"type": "momentum"},
				"title": "SPACING",
				"body": "WHERE you put a creature is a real decision. Two of the nastiest effects in the game only work on [b]neighbours[/b]:\n• [b]MOMENTUM[/b] rolls overkill damage into the next creature ALONG THE ROW.\n• [b]SPLASH[/b] hits the target plus whoever is standing beside it.\nBoth of them stop dead at an empty square. A tight block of five is one Fire Dance away from losing five bodies; the same five spread across both rows, with gaps, lose one.\nSo: leave gaps against splash and momentum decks, and keep your fragile bodies out of the BACK row's centre — but remember DIRECT attackers ignore rows entirely, and whole-board specials ignore spacing altogether. Spread out against neighbours, not against everything.",
				"demo": {
					"caption": "Packed together: the chain runs the whole row.",
					"enemy": [{"slot": 0, "card": &"tf_sliding_christian", "stance": Constants.Stance.ATTACK, "hp": 9}],
					"ally": [
						{"slot": 1, "card": &"il_legion_recruit", "hp": 2},
						{"slot": 2, "card": &"il_legion_recruit", "hp": 2},
						{"slot": 3, "card": &"il_legion_recruit", "hp": 2},
					],
					"steps": [
						{"do": "attack", "from": "e0", "to": "a1", "dmg": 6, "element": Constants.ElementType.PHYSICAL, "attack_type": Constants.AttackType.MELEE, "t": 0.8},
						{"do": "kill", "at": "a1", "t": 0.5},
						{"do": "attack", "from": "e0", "to": "a2", "dmg": 4, "element": Constants.ElementType.PHYSICAL, "attack_type": Constants.AttackType.MELEE, "t": 0.8},
						{"do": "kill", "at": "a2", "t": 0.5},
						{"do": "attack", "from": "e0", "to": "a3", "dmg": 2, "element": Constants.ElementType.PHYSICAL, "attack_type": Constants.AttackType.MELEE, "t": 0.8},
						{"do": "kill", "at": "a3", "t": 1.4},
						{"do": "caption", "text": "One swing, three bodies. Now leave a gap.", "t": 1.4},
						{"do": "spawn", "at": "a0", "card": &"il_legion_recruit", "hp": 2, "awake": true, "t": 0.5},
						{"do": "spawn", "at": "a2", "card": &"il_legion_recruit", "hp": 2, "awake": true, "t": 0.5},
						{"do": "spawn", "at": "a4", "card": &"il_legion_recruit", "hp": 2, "awake": true, "t": 1.0},
						{"do": "attack", "from": "e0", "to": "a0", "dmg": 6, "element": Constants.ElementType.PHYSICAL, "attack_type": Constants.AttackType.MELEE, "t": 0.8},
						{"do": "kill", "at": "a0", "t": 0.7},
						{"do": "float", "at": "a1", "text": "EMPTY — CHAIN STOPS", "color": "#AAB2BD", "t": 1.8},
					],
				},
			},
		],
	},
	{
		"id": "tutorial_4",
		"label": "Stun & Aura",
		"title": "Stun & Aura",
		"blurb": "Bards College — hexes, stun-locks and battle songs",
		"deck_path": DECK_DIR + "tutorial_4_stun_and_aura.tres",
		"guild": Constants.GuildFaction.BARDS_COLLEGE,
		"profile_card_id": &"bc_minstrel_austin",
		"ai_mode": Constants.AIPersonalityMode.CONTROL,
		"ai_max_spawns_per_turn": -1,
		"hints": [
			{
				"id": "t4_specials",
				"when": {"type": "special_played"},
				"title": "SPECIALS",
				"body": "A SPECIAL is a one-shot card: pay its Spawn Points, it resolves, it goes to the graveyard. It never sits on the board, so it can never be attacked, stolen or dispelled off you — but you only get it once.\nWhat a special asks you to click tells you its shape, and the board highlights the legal choices the moment you pick it up:\n• [b]BUFF[/b] — no target to pick. It lands on your whole side at once (War Drums' +DMG, Shield Wall's +SHD). Cast these when your board is WIDE; on one lonely creature they are a waste of a card.\n• [b]SINGLE TARGET[/b] — pick one creature. All the damage or control in one place, and the way you remove a specific problem (Lullaby, Assassinate).\n• [b]SPLASH[/b] — pick one creature; its NEIGHBOURS take a share too. Aim at the middle of a packed row, never at the end of it.\n• [b]AOE[/b] — no target: it hits an entire SIDE. The biggest total damage in the game, and the reason a five-wide board is a liability.\nRead the highlight before you commit: red rings mean you are choosing a victim, gold means an ally, and no rings at all means the card has already decided.",
				"demo": {
					"caption": "SINGLE TARGET: one creature, all of it.",
					"enemy": [
						{"slot": 1, "card": &"bc_common_bard", "hp": 4},
						{"slot": 2, "card": &"bc_jester", "hp": 4},
						{"slot": 3, "card": &"bc_common_bard", "hp": 4},
					],
					"ally": [{"slot": 2, "card": &"il_sellsword"}],
					"steps": [
						{"do": "highlight", "at": "e2", "kind": "valid_target", "t": 0.8},
						{"do": "attack", "from": "a2", "to": "e2", "dmg": 4, "element": Constants.ElementType.PHYSICAL, "attack_type": Constants.AttackType.SPELL, "t": 0.7},
						{"do": "kill", "at": "e2", "t": 0.9},
						{"do": "highlight", "t": 0.3},
						{"do": "caption", "text": "SPLASH: the target, and whoever stands beside it.", "t": 1.0},
						{"do": "spawn", "at": "e2", "card": &"bc_jester", "hp": 4, "awake": true, "t": 0.6},
						{"do": "highlight", "at": "e2", "kind": "valid_target", "t": 0.7},
						{"do": "attack", "from": "a2", "to": "e2", "dmg": 3, "element": Constants.ElementType.FIRE, "attack_type": Constants.AttackType.SPELL, "t": 0.4},
						{"do": "attack", "from": "a2", "to": "e1", "dmg": 1, "element": Constants.ElementType.FIRE, "attack_type": Constants.AttackType.SPELL, "t": 0.4},
						{"do": "attack", "from": "a2", "to": "e3", "dmg": 1, "element": Constants.ElementType.FIRE, "attack_type": Constants.AttackType.SPELL, "t": 1.2},
						{"do": "highlight", "t": 0.3},
						{"do": "caption", "text": "AOE: no target at all — their whole side.", "t": 1.0},
						{"do": "attack", "from": "a2", "to": "e1", "dmg": 2, "element": Constants.ElementType.FIRE, "attack_type": Constants.AttackType.SPELL, "t": 0.3},
						{"do": "attack", "from": "a2", "to": "e2", "dmg": 2, "element": Constants.ElementType.FIRE, "attack_type": Constants.AttackType.SPELL, "t": 0.3},
						{"do": "attack", "from": "a2", "to": "e3", "dmg": 2, "element": Constants.ElementType.FIRE, "attack_type": Constants.AttackType.SPELL, "t": 1.0},
						{"do": "caption", "text": "BUFF: no target either — your side, all at once.", "t": 0.9},
						{"do": "buff", "at": "a2", "stat": "attack", "delta": 1, "float": "+1 DMG", "t": 1.5},
					],
				},
			},
			{
				"id": "t4_hex",
				"when": {"type": "element_applied", "element": Constants.ElementType.HEX},
				"title": "HEXED",
				"body": "A HEX stack just landed. Hexed creatures lose [b]-1 DMG[/b] per hex pip — the curse saps their strikes while it lasts.\nThe bards and jesters weave it into every song. Hexes fade one pip per round; a heavily hexed attacker might as well be singing along.",
				"demo": {
					"caption": "Hex drains the victim's damage, not its health.",
					"enemy": [{"slot": 2, "card": &"bc_common_bard"}],
					"ally": [{"slot": 2, "card": &"il_sellsword"}],
					"steps": [
						{"do": "attack", "from": "e2", "to": "a2", "dmg": 2, "element": Constants.ElementType.HEX, "attack_type": Constants.AttackType.SPELL, "t": 1.3},
						{"do": "stacks", "at": "a2", "element": Constants.ElementType.HEX, "count": 2, "t": 1.0},
						{"do": "buff", "at": "a2", "stat": "attack", "delta": -2, "float": "-2 DMG", "t": 1.4},
					],
				},
			},
			{
				"id": "t4_stun",
				"when": {"type": "stun", "cards": [&"bc_special_lullaby", &"bc_special_ring_toss", &"bc_special_tangled_silks"]},
				"title": "STUNNED",
				"body": "One of your creatures is STUNNED. A stunned creature [b]skips its turns[/b] — Ring Toss taps for 1 turn, Tangled Silks binds for 2, Lullaby sings them under for 3.\nStuns bleed a fast creature worst: a 3 SPD attacker loses all three swings.\nThe Bards will stack these — spread your threats so one lullaby can't silence your whole plan.",
				"demo": {
					"caption": "A stunned creature just stands there.",
					"enemy": [{"slot": 2, "card": &"bc_jester"}],
					"ally": [{"slot": 2, "card": &"il_sellsword"}],
					"steps": [
						{"do": "float", "at": "e2", "text": "LULLABY", "color": "#E8B923", "t": 1.1},
						{"do": "stun", "at": "a2", "float": "STUNNED", "t": 1.4},
						{"do": "caption", "text": "It skips its next turns entirely.", "t": 1.3},
						{"do": "unstun", "at": "a2", "t": 0.8},
					],
				},
			},
			{
				"id": "t4_aura",
				"when": {"type": "enemy_spawn", "cards": [&"bc_minstrel_austin", &"bc_minstrel_libby"]},
				"title": "AURAS",
				"body": "An Icon Minstrel has taken the stage. AURAS are field-wide songs: while a minstrel plays in ATTACK stance, VALOR grants [b]+1 DMG[/b] to every ally on their side.\nAustin's Inspire adds [b]+1 SHD[/b]; Libby's Mending heals the band each turn.\nAuras live and die with the singer — silence the minstrel and the whole choir weakens at once.",
				"demo": {
					"caption": "One singer, the whole board buffed.",
					"enemy": [{"slot": 1, "card": &"bc_jester"}, {"slot": 2, "card": &"bc_minstrel_austin", "stance": Constants.Stance.ATTACK}, {"slot": 3, "card": &"bc_common_bard"}],
					"ally": [],
					"steps": [
						{"do": "float", "at": "e2", "text": "VALOR", "color": "#E8B923", "t": 1.1},
						{"do": "buff", "at": "e1", "stat": "attack", "delta": 1, "float": "+1 DMG", "t": 0.9},
						{"do": "buff", "at": "e3", "stat": "attack", "delta": 1, "float": "+1 DMG", "t": 1.2},
						{"do": "caption", "text": "Kill the minstrel and the aura dies with him.", "t": 1.2},
						{"do": "kill", "at": "e2", "t": 0.9},
						{"do": "buff", "at": "e1", "stat": "attack", "delta": -1, "float": "-1 DMG", "t": 0.8},
						{"do": "buff", "at": "e3", "stat": "attack", "delta": -1, "float": "-1 DMG", "t": 1.2},
					],
				},
			},
		],
	},
	{
		"id": "tutorial_5",
		"label": "Steal & Loot",
		"title": "Steal & Loot",
		"blurb": "Shadow Legion — bleed them, rob them, raise their dead",
		"deck_path": DECK_DIR + "tutorial_5_steal_and_loot.tres",
		"guild": Constants.GuildFaction.SHADOW_LEGION,
		"profile_card_id": &"sl_shadow_assassin",
		"ai_mode": Constants.AIPersonalityMode.CONTROL,
		"ai_max_spawns_per_turn": -1,
		"hints": [
			{
				"id": "t5_sanguine",
				"when": {"type": "element_applied", "element": Constants.ElementType.SANGUINE},
				"title": "BLED",
				"body": "A SANGUINE stack just landed. Bleeding drains [b]-1 max HP[/b] every round — the wound doesn't just hurt, it makes the creature permanently smaller while it bleeds.\nThe vampires drink what you lose: their bites carry Lifesteal, healing them for every hit that lands.",
				"demo": {
					"caption": "Sanguine shrinks the victim's maximum health.",
					"enemy": [{"slot": 2, "card": &"sl_minor_vampire"}],
					"ally": [{"slot": 2, "card": &"il_royal_guard"}],
					"steps": [
						{"do": "attack", "from": "e2", "to": "a2", "dmg": 2, "element": Constants.ElementType.SANGUINE, "attack_type": Constants.AttackType.MELEE, "t": 1.2},
						{"do": "stacks", "at": "a2", "element": Constants.ElementType.SANGUINE, "count": 2, "t": 1.0},
						{"do": "heal", "at": "e2", "amount": 1, "t": 1.1},
						{"do": "hp", "at": "a2", "delta": -1, "max": true, "float": "-1 max HP", "t": 1.4},
					],
				},
			},
			{
				"id": "t5_undead",
				"when": {"type": "enemy_spawn", "cards": [&"sl_skeleton_warrior"]},
				"title": "THE UNDEAD",
				"body": "That skeleton is UNDEAD and entered in DEF stance. Its Bone Shield takes [b]50% less[/b] PHYSICAL damage — physical {MELEE} blades and {RANGED} arrows glance off bone, but other damage elements are unaffected.\n• POISON does nothing to the UNDEAD.\n• HEAL magic [b]damages[/b] them — a healer's touch burns the unliving.\nBring non-PHYSICAL elements; attack type alone will not bypass or trigger the shield.",
				"demo": {
					"caption": "Steel glances off bone — healing burns it.",
					"enemy": [{"slot": 2, "card": &"sl_skeleton_warrior", "hp": 4}],
					"ally": [{"slot": 1, "card": &"il_legion_recruit"}, {"slot": 3, "card": &"mg_heal_mage_misha"}],
					"steps": [
						# The two floats are the whole point of this demo: a bare "-1" and a bare "-3"
						# look like two ordinary hits of different sizes. RESIST and WEAK name WHY the
						# numbers differ, in the same words the rest of the game uses for them.
						{"do": "attack", "from": "a1", "to": "e2", "dmg": 1, "element": Constants.ElementType.PHYSICAL, "attack_type": Constants.AttackType.MELEE, "t": 0.5},
						{"do": "float", "at": "e2", "text": "RESIST", "color": "#4488FF", "t": 1.5},
						{"do": "caption", "text": "Halved: 2 PHYSICAL became 1.", "t": 1.1},
						{"do": "attack", "from": "a3", "to": "e2", "dmg": 3, "element": Constants.ElementType.HEAL, "attack_type": Constants.AttackType.SPELL, "t": 0.5},
						{"do": "float", "at": "e2", "text": "WEAK", "color": "#FF6B6B", "t": 1.5},
						{"do": "caption", "text": "HEAL vs undead lands at 150%, through shields.", "t": 1.3},
					],
				},
			},
			{
				"id": "t5_loot",
				"when": {"type": "enemy_spawn", "cards": [&"sl_pirate_grunt", &"sl_pirate_corsair"]},
				"title": "LOOTING & THEFT",
				"body": "The pirates take what isn't nailed down. Gear you equip can be [b]stolen[/b]:\n• The Steal scroll rips gear straight off your creatures into the thief's hand.\n• PICKPOCKET thieves swing while braced and lift gear off whatever they hit.\n• DISABLE GEAR scrappers do not steal it — every hit wrecks a piece outright.\n• LOOT killers strip their victims' equipment on a kill, and pirates RECYCLE cards back out of the graveyards.\nEvery sword you hand out here is a sword they might swing back.",
				"demo": {
					"caption": "Equipped gear is never safe near a pirate.",
					"enemy": [{"slot": 2, "card": &"sl_pirate_corsair"}],
					"ally": [{"slot": 2, "card": &"il_sellsword"}],
					"steps": [
						{"do": "float", "at": "a2", "text": "IMPERIAL SWORD", "color": "#CCCCCC", "t": 1.2},
						{"do": "float", "at": "e2", "text": "STEAL!", "color": "#8E44AD", "t": 1.0},
						{"do": "attack", "from": "e2", "to": "a2", "dmg": 0, "element": Constants.ElementType.SHRED, "attack_type": Constants.AttackType.MELEE, "t": 1.2},
						{"do": "buff", "at": "a2", "stat": "attack", "delta": -2, "float": "-2 DMG", "t": 1.3},
						{"do": "caption", "text": "Your sword now sails under their flag.", "t": 1.3},
					],
				},
			},
			{
				"id": "t5_shred",
				"when": {"type": "element_applied", "element": Constants.ElementType.SHRED},
				"title": "SHREDDED",
				"body": "A SHRED stack just landed. Shredded creatures lose [b]-1 SHD[/b] per pip — the cutlasses carve armour away before the killing blow.\nA braced defender under heavy Shred is barely braced at all. Shred fades a pip per round, but the pirates reapply it with every slash.",
				"demo": {
					"caption": "Shred peels the shield off a braced defender.",
					"enemy": [{"slot": 2, "card": &"sl_pirate_corsair", "stance": Constants.Stance.ATTACK}],
					"ally": [{"slot": 2, "card": &"il_royal_guard", "stance": Constants.Stance.DEFENSE}],
					"steps": [
						{"do": "attack", "from": "e2", "to": "a2", "dmg": 3, "element": Constants.ElementType.SHRED, "attack_type": Constants.AttackType.MELEE, "t": 1.2},
						{"do": "stacks", "at": "a2", "element": Constants.ElementType.SHRED, "count": 2, "t": 1.0},
						{"do": "shield", "at": "a2", "delta": -2, "float": "-2 SHD", "t": 1.4},
					],
				},
			},
			{
				"id": "t5_direct",
				"when": {"type": "enemy_spawn", "cards": [&"sl_shadow_assassin", &"sl_assassin_elite_zia"]},
				"title": "FROM THE SHADOWS",
				"body": "An assassin has slipped onto the board. DIRECT attackers ignore the front line — they reach [b]any target[/b], back row included, no matter what stands in the way.\nTheir Poison Blades leave a POISON pip on every hit, and 30% DODGE makes them slippery to punish.\nNothing you tuck behind the wall is safe any more.",
				"demo": {
					"caption": "DIRECT reaches over the front line.",
					"enemy": [{"slot": 2, "card": &"sl_shadow_assassin", "stance": Constants.Stance.ATTACK}],
					"ally": [{"slot": 1, "card": &"il_royal_guard"}, {"slot": 3, "card": &"mg_novice_flame_mage"}],
					"steps": [
						{"do": "caption", "text": "The guard should block… but DIRECT ignores him.", "t": 1.2},
						{"do": "attack", "from": "e2", "to": "a3", "dmg": 2, "element": Constants.ElementType.POISON, "attack_type": Constants.AttackType.MELEE, "t": 1.3},
						{"do": "stacks", "at": "a3", "element": Constants.ElementType.POISON, "count": 1, "t": 1.3},
					],
				},
			},
			{
				"id": "t5_assassinate",
				"when": {"type": "special_played", "cards": [&"sl_special_assassinate"]},
				"title": "ASSASSINATE",
				"body": "Assassinate deals [b]7 TRUE damage[/b] — it ignores shields entirely and hits HP directly.\nNo brace, no armour, no PARRY answers it. Only staying out of reach — or spending the assassins first — keeps your best creature alive.",
				"demo": {
					"caption": "True damage does not knock — it walks straight in.",
					"enemy": [{"slot": 2, "card": &"sl_shadow_assassin"}],
					"ally": [{"slot": 2, "card": &"il_royal_guard", "stance": Constants.Stance.DEFENSE, "hp": 4}],
					"steps": [
						{"do": "float", "at": "e2", "text": "ASSASSINATE", "color": "#8E44AD", "t": 1.1},
						{"do": "attack", "from": "e2", "to": "a2", "dmg": 6, "element": Constants.ElementType.PHYSICAL, "attack_type": Constants.AttackType.SPELL, "t": 1.2},
						{"do": "caption", "text": "Shields untouched. HP gone.", "t": 1.0},
						{"do": "kill", "at": "a2", "t": 1.3},
					],
				},
			},
			{
				"id": "t5_blight",
				"when": {"type": "special_played", "cards": [&"sl_special_blight_spores"]},
				"title": "BLIGHT SPORES",
				"body": "Blight Spores just seeded your whole board with POISON — and worse, next turn you refresh [b]one fewer Spawn Point[/b].\nThat is SP denial: the Shadow Legion taxes your tempo, not just your health. A turn played at 3 SP instead of 4 is a card you never got to play.",
				"demo": {
					"caption": "A pip on everyone — and your next turn is taxed.",
					"enemy": [{"slot": 2, "card": &"sl_giant_skeleton"}],
					"ally": [{"slot": 1, "card": &"il_legion_recruit"}, {"slot": 2, "card": &"il_huntress"}, {"slot": 3, "card": &"il_royal_guard"}],
					"steps": [
						{"do": "stacks", "at": "a1", "element": Constants.ElementType.POISON, "count": 1, "t": 0.6},
						{"do": "stacks", "at": "a2", "element": Constants.ElementType.POISON, "count": 1, "t": 0.6},
						{"do": "stacks", "at": "a3", "element": Constants.ElementType.POISON, "count": 1, "t": 1.0},
						{"do": "caption", "text": "Next turn: 3 SP instead of 4.", "t": 1.6},
					],
				},
			},
			{
				"id": "t5_necromancy",
				"when": {"type": "special_played", "cards": [&"sl_special_necromancy"]},
				"title": "NECROMANCY",
				"body": "Your graveyard is their recruiting ground. Necromancy raises the best creature from [b]your[/b] graveyard onto [b]their[/b] side — returned as UNDEAD, healing-proof and poison-immune.\nEverything you lose can be turned against you. Kill the risen twice, or keep your best bodies out of the grave.",
				"demo": {
					"caption": "Your fallen champion, back — on the wrong side.",
					"enemy": [{"slot": 1, "card": &"sl_giant_skeleton"}],
					"ally": [{"slot": 2, "card": &"il_royal_guard", "hp": 2}],
					"steps": [
						{"do": "kill", "at": "a2", "t": 1.2},
						{"do": "caption", "text": "Into the graveyard… and out again.", "t": 1.1},
						{"do": "float", "at": "e1", "text": "NECROMANCY", "color": "#8E44AD", "t": 1.0},
						{"do": "spawn", "at": "e3", "card": &"il_royal_guard", "undead": true, "t": 1.6},
					],
				},
			},
			{
				"id": "t5_dodge",
				"when": {"type": "dodge"},
				"title": "DODGE",
				"body": "That attack MISSED. DODGE is a percentage roll the defender makes against every incoming hit — the assassins carry 30%, and gear like the Shadow Cloak buys more.\nA dodge is all-or-nothing: the whole attack is erased. No damage, no element pip, no on-hit keyword, nothing to resist — the swing simply never happened.\nThere is no way to aim around it, so you play the odds instead. Against a dodgy target, [b]many small attacks beat one big one[/b]: a 3 SPD creature rolling three times will usually land two, while your one enormous swing is a coin flip you cannot repeat. And never spend a one-shot SPECIAL on a dodger if a creature can do the job.",
				"demo": {
					"caption": "One big swing — and it evaporates.",
					"enemy": [{"slot": 2, "card": &"sl_shadow_assassin"}],
					"ally": [{"slot": 1, "card": &"il_sellsword"}, {"slot": 3, "card": &"il_huntress"}],
					"steps": [
						{"do": "attack", "from": "a1", "to": "e2", "dmg": 0, "element": Constants.ElementType.PHYSICAL, "attack_type": Constants.AttackType.MELEE, "t": 0.4},
						{"do": "float", "at": "e2", "text": "DODGE", "color": "#CCCCCC", "t": 1.6},
						{"do": "caption", "text": "More rolls, more landed hits.", "t": 1.0},
						{"do": "attack", "from": "a3", "to": "e2", "dmg": 0, "element": Constants.ElementType.PHYSICAL, "attack_type": Constants.AttackType.RANGED, "t": 0.4},
						{"do": "float", "at": "e2", "text": "DODGE", "color": "#CCCCCC", "t": 1.0},
						{"do": "attack", "from": "a3", "to": "e2", "dmg": 2, "element": Constants.ElementType.PHYSICAL, "attack_type": Constants.AttackType.RANGED, "t": 1.5},
					],
				},
			},
		],
	},
]

## The level with the given id ("tutorial_1" … "tutorial_5"), or an empty Dictionary.
static func get_level(level_id: String) -> Dictionary:
	for level: Dictionary in LEVELS:
		if str(level["id"]) == level_id:
			return level
	return {}

## True for tier ids that belong to the Tutorial page ("tutorial_" prefix).
static func is_tutorial_tier(tier_id: String) -> bool:
	return tier_id.begins_with("tutorial_")

## Number of lessons. AchievementMgr.TUTORIAL_LEVEL_COUNT mirrors this as a literal (an
## autoload cannot safely reference this class — see that constant's comment).
static func level_count() -> int:
	return LEVELS.size()

## The gesture that flips a creature's stance, named for the device actually in the player's
## hands: a mouse right-clicks, a touchscreen presses and holds (CardSlot maps a long press onto
## the same slot_right_clicked signal). Keyboard and controller reach the same action through a
## rebindable control, so this is the place to add a key-label branch when the copy should name
## that binding instead — every string goes through resolve_input_verbs() below, so the wording
## changes here and nowhere else.
static func stance_verb() -> String:
	return "Press and hold" if UITouch.is_touch_device() else "Right-click"

## Substitutes the input-verb placeholders in authored demo copy. Kept separate from
## TutorialPopup.render_body's damage-type tokens because these captions are rendered live on the
## demo board, on the device the player is holding — hint BODIES name every gesture outright
## instead, since HelpMenu replays those same strings into a reader where device-conditional
## wording would be wrong for the reader's other devices.
static func resolve_input_verbs(text: String) -> String:
	return text.replace("{STANCE}", stance_verb())
