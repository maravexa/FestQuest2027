## Five ordered trainer matches. Lesson prose is shared by popups and the Help reader.
## Trainer decks deliberately bypass normal construction limits and are played unshuffled.
## Every hint fires once per match when TutorialDirector observes its live event.
class_name TutorialLevels
extends RefCounted

const SCENARIOS = preload("res://icons_tcg/scripts/tutorial/tutorial_scenarios.gd")
const DECK_DIR: String = "res://shared/data/decks/tutorial/"
const AI_HP: int = 20
## Every lesson win pays this purse, including replays; tutorial matches never award card reels.
const COMPLETION_DOUBLOONS: int = 5

const LEVELS: Array[Dictionary] = [
	{
		"id": "tutorial_1",
		"label": "Basics",
		"title": "Basic Gameplay",
		"blurb": "Spawn minions, trade blows, strike the enemy player",
		"deck_path": "res://shared/data/decks/tutorial/tutorial_1_basic_training.tres",
		"guild": Constants.GuildFaction.IMPERIAL_LEGION,
		"profile_card_id": "il_legion_recruit",
		"ai_mode": Constants.AIPersonalityMode.ALL_IN,
		"ai_max_spawns_per_turn": 2,
		"hints": [
			{
				"id": "t1_welcome",
				"when": {
					"type": "match_start",
				},
				"title": "WELCOME TO THE TABLE",
				"body": "Start with 7 cards. Your first turn adds 3 Spawn Points; unspent SP carries over. The starting player skips the first draw. Later turns draw one card, up to the 7-card hand limit.\nPlay cards by paying their SP cost. Common Minions cost 1 or 2 SP; stronger units and support cards cost more. Most new creatures sleep until your next turn; HASTE is an exception.\nMinions use the front row. Icons use the back row. This trainer spawns at most two creatures per turn.",
				"demo": "t1_welcome",
			},
			{
				"id": "t1_attack",
				"when": {
					"type": "player_ready_attack",
				},
				"title": "ATTACK THE ENEMY",
				"body": "Select one of your creatures with attacks available, then select a highlighted enemy. The creature's current stance determines which ability it uses.\nSPD is its attack allowance for the turn. A printed 0 still gives the usual one attack; extra SPD can give more. Each attack spends one action, whether it hits or is dodged.\n{MELEE} melee, {RANGED} ranged and {SPELL} spell are attack types. They interact differently with defenses.",
				"demo": "t1_attack",
			},
			{
				"id": "t1_face",
				"when": {
					"type": "enemy_board_empty",
				},
				"title": "STRIKE THE PLAYER",
				"body": "Defeat the creatures protecting the enemy player square, then select an attacker and the enemy identity square to deal direct damage.\nOrdinary targeting reaches the front row before the back row. DIRECT can bypass that creature order, but does not let you ignore creatures protecting the player square.\nReduce the enemy player's HP to zero to win. The tutorial trainer starts with 20 HP.",
				"demo": "t1_face",
			},
			{
				"id": "t1_stance",
				"when": {
					"type": "stance_change",
				},
				"title": "STANCES",
				"body": "Right-click a creature, or press and hold on a touchscreen, to change its stance when that action is available.\nATTACK activates its attack ability; DEFENSE activates its defense ability. Either stance can attack unless an ability prevents it.\nEntering DEFENSE immediately adds its shield bonus, even from zero. Leaving DEFENSE removes that bonus, stopping at zero. Switching does not restore attacks already spent. Standard owner upkeep regenerates the SHD stat (at least 1) in ATTACK and twice that amount in DEFENSE, capped at the shield maximum. Each Storm pip subtracts one from regeneration; a negative result drains shield. SHRED still lowers the shield maximum.",
				"demo": "t1_stance",
			},
			{
				"id": "t1_gear",
				"when": {
					"type": "gear_equipped",
					"gear": ["armor", "shield", "amulet"],
				},
				"title": "GEAR: ARMOR, SHIELDS & AMULETS",
				"body": "Select a GEAR card, then a legal creature to equip it. Pay its SP cost when it is equipped.\nA creature has separate weapon, armor, shield, amulet and potion slots. Replacing an occupied slot sends the old piece to the graveyard.\nImperial Armor adds 2 SHD. Other equipment has its own stats and abilities: inspect the card instead of assuming every armor or amulet works alike.",
				"demo": "t1_gear",
			},
			{
				"id": "t1_potion",
				"when": {
					"type": "gear_equipped",
					"gear": ["potion"],
				},
				"title": "GEAR: POTIONS",
				"body": "POTIONS occupy their own gear slot. You can use one without replacing a weapon, armor, shield or amulet.\nA Health Potion heals 2 HP on equip and 2 HP at the next owner upkeep, then expires. Unlike ordinary healing, this potion explicitly grants surplus as overheal without increasing maximum HP.\nOther potions grant different effects, including SPD or spell damage. Read their duration and effect; they are not all healing pulses.",
				"demo": "t1_potion",
			},
		],
	},
	{
		"id": "tutorial_2",
		"label": "Elements",
		"title": "Elemental Damage",
		"blurb": "Fire, Frost and Storm — stacks that keep hurting",
		"deck_path": "res://shared/data/decks/tutorial/tutorial_2_elements.tres",
		"guild": Constants.GuildFaction.MAGES_GUILD,
		"profile_card_id": "mg_flame_elemental",
		"ai_mode": Constants.AIPersonalityMode.ALL_IN,
		"ai_max_spawns_per_turn": -1,
		"hints": [
			{
				"id": "t2_intro",
				"when": {
					"type": "match_start",
				},
				"title": "ELEMENTAL DAMAGE",
				"body": "Elemental attacks can add coloured stack pips. The attack's damage and its chance to add pips are separate parts of the card.\nStacks act at the affected creature's owner upkeep and fade one pip at a time. Resistances, immunity and the creature's living type can change what happens.\nThis trainer introduces Fire, then Frost, then Storm as it draws through its deck.",
			},
			{
				"id": "t2_fire",
				"when": {
					"type": "element_applied",
					"element": Constants.ElementType.FIRE,
				},
				"title": "BURNED",
				"body": "FIRE burns at owner upkeep for 1 damage per pip, with shields absorbing damage before HP. Matching resistance can reduce the burn.\nAfter pips decay, the remaining Fire also sets a healing-block budget for that turn. Two remaining pips block the first 2 HP of ordinary healing in total; later healing can get through.\nThe example begins with three Fire pips already applied.",
				"demo": "t2_fire",
			},
			{
				"id": "t2_frost",
				"when": {
					"type": "element_applied",
					"element": Constants.ElementType.FROST,
				},
				"title": "CHILLED",
				"body": "Each FROST pip removes one point of effective SPD. At owner upkeep, one pip has a 50% chance to freeze; two or more guarantee a freeze for that turn.\nA frozen creature cannot attack. Frost pips then decay, and freeze clears as that owner turn ends.\nBlizzard marks the enemy side: at each of its next two upkeeps, it deals 1 spell damage and applies one Frost pip, subject to defenses. It does not freeze the side immediately.",
				"demo": "t2_frost",
			},
			{
				"id": "t2_storm",
				"when": {
					"type": "element_applied",
					"element": Constants.ElementType.STORM,
				},
				"title": "SHOCKED",
				"body": "STORM deals 1 damage per pip at owner upkeep, through shields before HP, then loses a pip.\nShields regenerate by their SHD stat (at least 1) in ATK stance and twice that amount in DEF. Each remaining Storm pip subtracts one from this regeneration amount.\nA negative amount drains shield, floored at zero, without damaging HP. Storm reduces the regeneration rate rather than the shield maximum. The example starts with a spent shield and two Storm pips.",
				"demo": "t2_storm",
			},
			{
				"id": "t2_resist",
				"when": {
					"type": "resisted",
				},
				"title": "RESISTANCE & IMMUNITY",
				"body": "RESISTANCE reduces the damage it covers. Element resistance and attack-type resistance are different: a Flame Elemental resists Fire, while a Huntress's defensive ability resists ranged attacks.\nIMMUNITY prevents the effect it names. Undead reject Poison and Sanguine stacks, but still take half direct damage of those elements. Mech receive no ordinary HEAL.\nInspect the active ability and choose a damage type it does not cover.",
				"demo": "t2_resist",
			},
			{
				"id": "t2_heal",
				"when": {
					"type": "heal",
				},
				"title": "HEALING, OVERHEAL & OVERSHIELD",
				"body": "Ordinary HEAL restores missing HP up to the healing ceiling. It does not create extra HP above the maximum. Fire can suppress healing and Sanguine can lock cells.\nOVERHEAL and OVERSHIELD are extra HP and shield granted by specific effects. Damage spends them first; ordinary regeneration does not refill them.\nHEAL restores Living creatures, does nothing to Mech, and harms Undead. The example shows Misha healing a wounded ally while a resting Deer Herd earns overheal.",
				"demo": "t2_heal",
			},
		],
	},
	{
		"id": "tutorial_3",
		"label": "Speed & Bleed",
		"title": "Speed & Bleed",
		"blurb": "Trashfighters — poison, burrows, growing bodies, Momentum",
		"deck_path": "res://shared/data/decks/tutorial/tutorial_3_speed_and_bleed.tres",
		"guild": Constants.GuildFaction.TRASHFIGHTERS,
		"profile_card_id": "tf_scraphopper",
		"ai_mode": Constants.AIPersonalityMode.ALL_IN,
		"ai_max_spawns_per_turn": -1,
		"hints": [
			{
				"id": "t3_poison",
				"when": {
					"type": "element_applied",
					"element": Constants.ElementType.POISON,
				},
				"title": "POISONED",
				"body": "POISON stacks deal 1 damage per pip at owner upkeep, directly to HP. Shields do not absorb that tick. One pip fades afterward.\nA direct Poison attack still resolves its own damage normally; do not confuse that hit with the later stack damage.\nRotborn Possum turns Poison into healing. Undead cannot receive Poison stacks.",
				"demo": "t3_poison",
			},
			{
				"id": "t3_burrow",
				"when": {
					"type": "enemy_spawn",
					"cards": ["tf_scraphopper"],
				},
				"title": "BURROWED",
				"body": "Scraphopper has HASTE, so it can act on the turn it enters. It starts in DEFENSE, where Burrow makes it untargetable and unable to attack.\nSwitch it to ATTACK to surface. Its attack stance has a dodge chance, but enemies can now target it.\nAfter attacking, it can return to Burrow when the stance control allows it. Watch the active stance, not just the card's name.",
				"demo": "t3_burrow",
			},
			{
				"id": "t3_herd",
				"when": {
					"type": "enemy_spawn",
					"cards": ["tf_deer_herd"],
				},
				"title": "THE HERD GROWS",
				"body": "Deer Herd has HASTE. Its ATTACK ability, Stampede, adds one SPD for every point of current HP. That gives more attacks; it does not turn each hit into HP-sized damage.\nMultiply banks +1 HP when the herd spends no combat action on its owner turn. If Multiply is active at the next owner upkeep, the bank heals missing HP or becomes overheal at full health.\nChoose between attacking now and saving actions to grow.",
				"demo": "t3_herd",
			},
			{
				"id": "t3_speed",
				"when": {
					"type": "multi_attack",
				},
				"title": "SPEED = ATTACKS",
				"body": "SPD gives more attacks in the same turn. Mama Trash Cat's ATTACK stance adds one SPD, giving her two ordinary attacks before other effects.\nHer Feral Vengeance grants +1 SPD for one turn whenever another ally dies. This is a temporary speed bonus.\nFrost and stun subtract from that allowance. Each separate attack still needs a legal target.",
				"demo": "t3_speed",
			},
			{
				"id": "t3_counter",
				"when": {
					"type": "parry",
				},
				"title": "COUNTERDAMAGE",
				"body": "Armored Wolf's defensive Jagged Armor puts one POISON pip on a melee attacker. That pip hurts at the attacker's next owner upkeep; Jagged Armor itself does not deal an immediate damage hit.\nPARRY is different: a surviving defender can make a normal counterattack. That attack can be dodged or reduced by defenses.\n{RANGED} ranged and {SPELL} spell attacks avoid these melee-only responses.",
				"demo": "t3_counter",
			},
			{
				"id": "t3_weapon",
				"when": {
					"type": "gear_equipped",
					"gear": ["weapon"],
				},
				"title": "GEAR: WEAPONS",
				"body": "Weapons can change damage, attack type or attack element. Read the gear ability and your creature's active stance.\nAn Imperial Bow changes the wearer's attacks to {RANGED} ranged. The same creature can then attack Armored Wolf without receiving a new Jagged Armor Poison pip.\nAn elemental staff can change the element used in ATTACK stance. This can help against an element resistance; it does not remove existing pips.",
				"demo": "t3_weapon",
			},
			{
				"id": "t3_momentum",
				"when": {
					"type": "momentum",
				},
				"title": "MOMENTUM",
				"body": "MOMENTUM repeats a landed hit straight back to the Icon in the same column. It stops at the center gap or an empty back cell, never diagonally or at player HP. A Recruit with two adjacent friendlies stops it if the Recruit survives.\nSliding Christian gains 2 overheal at owner upkeep in DEFENSE. In ATTACK, Power Slide adds half his current HP, rounded down, to his normal damage.\nThe example starts with a grown Slider, a Minion and an Icon behind it.",
				"demo": "t3_momentum",
			},
			{
				"id": "t3_spacing",
				"when": {
					"type": "momentum",
				},
				"title": "SPACING",
				"body": "Momentum stops when no eligible Icon stands behind the target. Splash reaches nearby cells on both ranks.\nThe example attacks an outer flank with no Icon behind it; the other creature survives.\nSpacing does not stop whole-side effects such as Blizzard. Read a Special's highlighted area rather than assuming every area effect has the same shape.",
				"demo": "t3_spacing",
			},
		],
	},
	{
		"id": "tutorial_4",
		"label": "Stun & Aura",
		"title": "Stun & Aura",
		"blurb": "Bards College — hexes, stun-locks and battle songs",
		"deck_path": "res://shared/data/decks/tutorial/tutorial_4_stun_and_aura.tres",
		"guild": Constants.GuildFaction.BARDS_COLLEGE,
		"profile_card_id": "bc_minstrel_austin",
		"ai_mode": Constants.AIPersonalityMode.CONTROL,
		"ai_max_spawns_per_turn": -1,
		"hints": [
			{
				"id": "t4_specials",
				"when": {
					"type": "special_played",
				},
				"title": "SPECIALS",
				"body": "A SPECIAL costs SP, resolves, then goes to the graveyard. Its effects can remain on the board afterward.\nRing Toss deals 3 damage to its target and neighbours, and stuns the primary target. Blizzard reaches the enemy side; War Drums buffs your side.\nSingle-target and nearby-area cards need a legal target. Whole-side cards can be confirmed on that side of the board. Follow the highlighted targets.",
				"demo": "t4_specials",
			},
			{
				"id": "t4_hex",
				"when": {
					"type": "element_applied",
					"element": Constants.ElementType.HEX,
				},
				"title": "HEXED",
				"body": "Each HEX pip subtracts one DMG from the creature's attacks. Damage cannot fall below zero. Hex does not directly remove HP.\nOne pip fades at owner upkeep, so damage recovers as the curse clears.\nThe example begins with two Hex pips and shows one fading at the creature's next turn.",
				"demo": "t4_hex",
			},
			{
				"id": "t4_stun",
				"when": {
					"type": "stun",
				},
				"title": "STUNNED",
				"body": "STUN taxes the creature's attack allowance. One stun removes one action; a 2 SPD creature can still have one attack left. A creature with no actions left must wait.\nRing Toss applies one stun, Tangled Silks two, and Lullaby three. The remaining count falls as affected owner turns end.\nThe example uses Ring Toss against Mama Trash Cat in ATTACK stance, then shows her remaining attack.",
				"demo": "t4_stun",
			},
			{
				"id": "t4_aura",
				"when": {
					"type": "enemy_spawn",
					"cards": ["bc_minstrel_austin", "bc_minstrel_libby"],
				},
				"title": "AURAS",
				"body": "An AURA works while its source and required stance remain active. Minstrel Austin grants +1 DMG to allies in ATTACK, or +1 SHD in DEFENSE.\nMinstrel Libby instead heals allies at owner upkeep with her defensive Mending song. Healing already received is not undone when a song ends.\nChanging the singer's stance or removing the singer ends that ongoing aura. Some other auras reach only neighbours.",
				"demo": "t4_aura",
			},
		],
	},
	{
		"id": "tutorial_5",
		"label": "Steal & Loot",
		"title": "Steal & Loot",
		"blurb": "Shadow Legion — bleed them, rob them, raise their dead",
		"deck_path": "res://shared/data/decks/tutorial/tutorial_5_steal_and_loot.tres",
		"guild": Constants.GuildFaction.SHADOW_LEGION,
		"profile_card_id": "sl_shadow_assassin",
		"ai_mode": Constants.AIPersonalityMode.CONTROL,
		"ai_max_spawns_per_turn": -1,
		"hints": [
			{
				"id": "t5_sanguine",
				"when": {
					"type": "element_applied",
					"element": Constants.ElementType.SANGUINE,
				},
				"title": "BLED",
				"body": "Each SANGUINE pip locks one HP cell. It lowers the healing ceiling and trims HP above that ceiling without changing the printed maximum. It does not deal another damage tick each round.\nAs pips fade, the cells reopen, but missing HP is not restored automatically. Undead cannot receive these pips.\nLIFESTEAL is a separate ability: it heals the attacker after damaging a non-Undead target's shield or HP. Armored Wolf has both a Sanguine attack and Lifesteal.",
				"demo": "t5_sanguine",
			},
			{
				"id": "t5_undead",
				"when": {
					"type": "enemy_spawn",
					"cards": ["sl_skeleton_warrior"],
				},
				"title": "THE UNDEAD",
				"body": "Skeleton Warrior's defensive Bone Shield resists 50% of PHYSICAL damage. Changing only the attack type does not bypass that element resistance.\nUndead reject Poison and Sanguine stacks, and take half direct damage from those elements.\nHEAL harms Undead at 150% of its healing amount, rounded up, with shields absorbing first. A matching immunity can still prevent it.",
				"demo": "t5_undead",
			},
			{
				"id": "t5_loot",
				"when": {
					"type": "special_played",
					"cards": ["sl_special_steal"],
				},
				"title": "STEAL & RECYCLE",
				"body": "Steal stuns a legal target for one turn and takes one equipped piece into the caster's hand. It does not take every item or equip the stolen piece automatically.\nPirate Grunt and Pirate Corsair have RECYCLE: spend an attack action to recover eligible gear from a graveyard into your hand. You still pay to equip it.\nOther cards may have PICKPOCKET, LOOT or DISABLE GEAR. Those are different abilities with their own chances and conditions.",
				"demo": "t5_loot",
			},
			{
				"id": "t5_shred",
				"when": {
					"type": "element_applied",
					"element": Constants.ElementType.SHRED,
				},
				"title": "SHREDDED",
				"body": "Each SHRED pip removes one SHD and lowers the shield maximum by one while it remains.\nPirate Corsair's ATTACK applies Shred. A damaged defender can become easier to finish even if some HP is left.\nPips fade at owner upkeep; the missing shield still has to regenerate under the creature's stance rules.",
				"demo": "t5_shred",
			},
			{
				"id": "t5_direct",
				"when": {
					"type": "enemy_spawn",
					"cards": ["sl_shadow_assassin", "sl_assassin_elite_zia"],
				},
				"title": "FROM THE SHADOWS",
				"body": "DIRECT lets an attacker choose a legal back-row creature while front-row defenders remain. It does not bypass taunt, spawning protection, untargetability or the creatures protecting the player square.\nShadow Assassin has DIRECT in ATTACK and Burrow in DEFENSE. Assassin Elite Zia has DIRECT in ATTACK and a dodge chance in DEFENSE.\nBoth have Poison Blades. A dodged attack does not apply its on-hit poison.",
				"demo": "t5_direct",
			},
			{
				"id": "t5_assassinate",
				"when": {
					"type": "special_played",
					"cards": ["sl_special_assassinate"],
				},
				"title": "ASSASSINATE",
				"body": "Assassinate deals 7 TRUE damage to one legal enemy creature, bypassing shields and ordinary damage resistance.\nIt is a Special, so it does not trigger melee Parry. Untargetable creatures cannot be selected.\nThe example casts the real Special against a braced defender: the hit reaches HP directly.",
				"demo": "t5_assassinate",
			},
			{
				"id": "t5_blight",
				"when": {
					"type": "special_played",
					"cards": ["sl_special_blight_spores"],
				},
				"title": "BLIGHT SPORES",
				"body": "Blight Spores deals 1 Poison damage and applies one Poison pip across the enemy side, subject to each target's defenses.\nIt also reduces the opponent's next base SP income by one. Standard income becomes +2 instead of +3; SP already banked is kept.\nThe penalty is used on the next refresh. Further casts can add further penalties.",
				"demo": "t5_blight",
			},
			{
				"id": "t5_necromancy",
				"when": {
					"type": "special_played",
					"cards": ["sl_special_necromancy"],
				},
				"title": "NECROMANCY",
				"body": "Necromancy fills open front-row slots with selected COMMON MINIONS from either graveyard. The returned creatures join the caster's side as Undead.\nIcons and higher-rarity Minions are not eligible. A full front row leaves no room.\nRaised creatures keep their card abilities, but their new living type changes healing and Poison/Sanguine interactions.",
				"demo": "t5_necromancy",
			},
			{
				"id": "t5_dodge",
				"when": {
					"type": "dodge",
				},
				"title": "DODGE",
				"body": "A defender's DODGE chance can make an incoming dodgeable attack miss. A dodged ordinary attack deals no damage and applies no on-hit element pip, but still spends the attacker's action.\nAssassin Elite Zia gains dodge from her DEFENSE ability. Shadow Assassin's defensive Burrow is untargetability, not a dodge roll.\nSeveral attacks give several chances to hit. They do not guarantee a hit; use the actual printed chance when judging the risk.",
				"demo": "t5_dodge",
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

## Only registered lesson IDs belong to the Tutorial page.
static func is_tutorial_tier(tier_id: String) -> bool:
	return not get_level(tier_id).is_empty()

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

## Scenario dictionaries are private copies; the loop never mutates the registry.
static func demo_for_hint(hint: Dictionary) -> Dictionary:
	return SCENARIOS.get_scenario(str(hint.get("demo", "")))
