## HumanoidClipMap — resolves a fixed set of LOGICAL animation states (IDLE, WALK, RUN, ATTACK …)
## to the ACTUAL clip names found inside an arbitrary humanoid model's AnimationPlayer.
##
## This is the piece that makes the animation system reusable across different humanoid GLBs. The
## overworld characters are the Quaternius "Ultimate Animated Characters" pack (clips named
## "CharacterArmature|Idle", "CharacterArmature|Walk", …), but a 3D minigame might load a Mixamo rig
## ("mixamo.com"), another Quaternius pack ("Idle", "Run"), or a custom export. Rather than hard-code
## one naming scheme, HumanoidAnimator asks this map "what is this rig's WALK clip?" and gets back the
## real name to feed the AnimationPlayer / AnimationTree.
##
## Resolution for each logical state, in order:
##   1. An explicit override (caller-supplied { logical: "Exact Clip Name" }).
##   2. The first candidate keyword that matches an actual clip — exact base-name match first
##      (case-insensitive, after stripping any "Library/" prefix and "Armature|" prefix), then a
##      substring contains-match.
##   3. A fallback chain (RUN→WALK→IDLE, SWIM→WALK, CROUCH_WALK→WALK, …) so a sparse rig still drives
##      every state it can. A state that resolves to "" is simply skipped by the animator (e.g. JUMP
##      on a rig with no jump clip leaves the locomotion pose showing — the body still moves because
##      movement is code-driven).
##
## Pure data / static helpers — no scene-tree or autoload dependencies. Safe to call from anywhere.
class_name HumanoidClipMap
extends RefCounted

# ── Logical state ids ────────────────────────────────────────────────────────────────────────
# StringName constants so callers compare by id without typo-prone literals. These are the states
# the rig can express; HumanoidAnimator and its consumers reference these exclusively.
const IDLE: StringName = &"idle"
const WALK: StringName = &"walk"
const RUN: StringName = &"run"
const RUN_BACK: StringName = &"run_back"
const STRAFE_L: StringName = &"strafe_left"
const STRAFE_R: StringName = &"strafe_right"
const JUMP: StringName = &"jump"
const FALL: StringName = &"fall"
const LAND: StringName = &"land"
const CROUCH_IDLE: StringName = &"crouch_idle"
const CROUCH_WALK: StringName = &"crouch_walk"
const ROLL: StringName = &"roll"
const SWIM: StringName = &"swim"
const SWIM_IDLE: StringName = &"swim_idle"
const SIT: StringName = &"sit"
## A boat-driver's held idle — a hand-on-the-tiller, lantern-holding pose. Resolves to the Quaternius
## UAL2 `Idle_Lantern_Loop` and falls back to SIT (then IDLE) on a rig without it. Driven via
## HumanoidAnimator.set_boating() while the player steers a ship (see _drive_locomotion).
const BOAT: StringName = &"boat"
const ATTACK: StringName = &"attack"
const ATTACK_2: StringName = &"attack_2"
const KICK: StringName = &"kick"
const CAST: StringName = &"cast"
const BLOCK: StringName = &"block"
const HIT: StringName = &"hit"
const DEATH: StringName = &"death"
const WAVE: StringName = &"wave"
const INTERACT: StringName = &"interact"
# Work / labour states for the 3D minigames (Empire Icon RTS units). THROW is a one-shot ranged
# attack; CHOP / GATHER / BUILD are SUSTAINED loops a unit holds while it works (driven via
# HumanoidAnimator.set_loop_action rather than request_action). They resolve to the Quaternius
# "Universal Animation Library" clips the Universal Base Characters carry (OverhandThrow,
# TreeChopping_Loop, Fixing_Kneeling); a rig lacking them simply doesn't play that action.
const THROW: StringName = &"throw"
const CHOP: StringName = &"chop"
const GATHER: StringName = &"gather"
const BUILD: StringName = &"build"
## A carrying locomotion clip — walking while hauling a load, used as a WALK replacement while an RTS
## worker carries resources. Resolves to the Quaternius UAL "Walk_Carry_Loop"; a rig without it falls
## back to the ordinary WALK clip (so carrying still reads as a normal walk).
const CARRY: StringName = &"carry"
# Platform-fighter (Icon Brawl) attack one-shots. The neutral light attack alternates PUNCH_JAB →
# PUNCH_CROSS (a two-hit boxing combo); the heavy attack is a committed MELEE_HOOK followed by a
# MELEE_HOOK_REC recovery; HIT_CHEST is the stagger played when a fighter is struck mid-hook. They
# resolve to a boxing / melee clip pack when the rig carries one, else fall back to the generic
# attack / hit clips (so a fighter on the shipped rig still reads). MELEE_HOOK_REC has no fallback —
# a rig without a recovery clip simply holds (the fighter's own timer still paces the recovery).
const PUNCH_JAB: StringName = &"punch_jab"
const PUNCH_CROSS: StringName = &"punch_cross"
const MELEE_HOOK: StringName = &"melee_hook"
const MELEE_HOOK_REC: StringName = &"melee_hook_rec"
const HIT_CHEST: StringName = &"hit_chest"
## Ground recovery (UAL2 LayToIdle). No fallback to an unrelated attack or idle clip.
const GET_UP: StringName = &"get_up"
# Sword combo (RPG-style A → B → C chain) + the held shield-block stance. These resolve to the
# Quaternius "Universal Animation Library" UAL2 clips the UE-Mannequin characters carry
# (`Sword_Regular_A/B/C` with `Sword_Regular_A_Rec`/`_B_Rec` recoveries, `Idle_Shield_Loop`). A rig
# without them degrades cleanly: each combo hit falls back to the generic ATTACK clip, the recoveries
# simply hold the pose, and the block stance falls back to IDLE.
const SWORD_A: StringName = &"sword_a"
const SWORD_B: StringName = &"sword_b"
const SWORD_C: StringName = &"sword_c"
const SWORD_A_REC: StringName = &"sword_a_rec"
const SWORD_B_REC: StringName = &"sword_b_rec"
const BLOCK_IDLE: StringName = &"block_idle"
# Staff-spell channel animation set (UAL1 `Spell_Simple_*`). A cast plays ENTER (wind-up one-shot) →
# SPELL_CHARGE (the held idle loop) → CAST (`Spell_Simple_Shoot`, the existing state) on fire, or
# SPELL_EXIT (lower the hand) when the charge is cancelled. ENTER / EXIT have no fallback: a rig
# without them simply skips that beat (goes straight to the loop / nothing). SPELL_CHARGE falls back to
# a plain IDLE while charging.
const SPELL_CHARGE: StringName = &"spell_charge"
const SPELL_ENTER: StringName = &"spell_enter"
const SPELL_EXIT: StringName = &"spell_exit"
# Firearm (pistol / musket) animation set — the Quaternius "Ultimate Animated Characters" gun clips
# (`Idle_Gun_Pointing`, `Gun_Shoot`) the overworld characters carry. AIM_GUN is the HELD aiming pose the
# upper-body stance overlay hangs on the torso + arms while the legs keep walking (mirrors the shield
# BLOCK_IDLE / spell SPELL_CHARGE holds); GUN_SHOOT is the firing one-shot; GUN_RELOAD is the reload
# gesture. AIM_GUN falls back to a plain IDLE, GUN_SHOOT to the generic ATTACK, and GUN_RELOAD to the
# INTERACT reach (the shipped rig has no dedicated reload) so firearms still read on a rig without them.
const AIM_GUN: StringName = &"aim_gun"
const GUN_SHOOT: StringName = &"gun_shoot"
const GUN_RELOAD: StringName = &"gun_reload"

## All logical states, in a stable order — used by the animator to build its resolved table.
const ALL_STATES: Array[StringName] = [
	IDLE, WALK, RUN, RUN_BACK, STRAFE_L, STRAFE_R,
	JUMP, FALL, LAND, CROUCH_IDLE, CROUCH_WALK, ROLL,
	SWIM, SWIM_IDLE, SIT, BOAT,
	ATTACK, ATTACK_2, KICK, CAST, BLOCK, HIT, DEATH, WAVE, INTERACT,
	THROW, CHOP, GATHER, BUILD, CARRY,
	PUNCH_JAB, PUNCH_CROSS, MELEE_HOOK, MELEE_HOOK_REC, HIT_CHEST, GET_UP,
	SWORD_A, SWORD_B, SWORD_C, SWORD_A_REC, SWORD_B_REC, BLOCK_IDLE,
	SPELL_CHARGE, SPELL_ENTER, SPELL_EXIT,
	AIM_GUN, GUN_SHOOT, GUN_RELOAD,
]

## logical → ordered candidate keywords. Lower-cased; matched against each clip's lower-cased base
## name. The first listed keyword that hits wins, so put the most specific / most-likely-correct
## keyword first. Covers the Quaternius names the project ships with plus common Mixamo / generic
## synonyms so a different humanoid rig dropped into a minigame still maps cleanly.
## Keys are the logical-state StringName VALUES (literals, identical to the IDLE/WALK/… constants
## above) so this stays an unambiguous constant-literal dictionary.
## NOTE on the two shipped rigs: the bare keywords (`idle`, `walk`, `run`, …) exact-match the
## Quaternius "Ultimate Animated Characters" clip names (`Idle`, `Walk`, `Run`, …). The `*_loop` /
## `*_fwd` keywords exact-match the Quaternius "Universal Animation Library" (UE-Mannequin-rig) clip
## names used by the Universal Base Characters (`Idle_Loop`, `Walk_Loop`, `Sprint_Loop`,
## `Jump_Loop`, `Crouch_Idle_Loop`, …). Because the exact-name pass tries every keyword before any
## substring match, each rig resolves to its own clean primary clip with no cross-talk.
## The `gallop` RUN keyword exact-matches the Quaternius "Ultimate Animated Animals" rig (the
## overworld creatures — Deer/Fox/Stag/Wolf/Horse), whose run clip is `Gallop`, not `Run`. The
## quadruped rig shares no bone names with either humanoid rig (so its supplemental packs are
## skipped) but its locomotion clips (`Idle`/`Walk`/`Gallop`) drive the same logical states.
const _CANDIDATES: Dictionary = {
	&"idle":         ["idle", "idle_loop", "idle_neutral", "breathing idle", "stand", "idle_a"],
	&"walk":         ["walk", "walk_loop", "walking", "walk_a", "walk forward"],
	&"run":          ["run", "sprint_loop", "jog_fwd_loop", "running", "jog", "sprint", "run_a", "fast run", "gallop"],
	&"run_back":     ["run_back", "walk_back", "running backward", "run backward"],
	&"strafe_left":  ["run_left", "strafe_left", "left strafe", "strafe left", "walk_left"],
	&"strafe_right": ["run_right", "strafe_right", "right strafe", "strafe right", "walk_right"],
	&"jump":         ["jump", "jump_loop", "jump_up", "jumping", "jump_start", "jump_a"],
	&"fall":         ["fall", "falling", "fall_idle", "falling idle", "fall_a", "in_air", "jump_loop"],
	&"land":         ["land", "landing", "jump_down", "jump_land"],
	&"crouch_idle":  ["crouch_idle", "crouch_idle_loop", "crouch", "crouching idle", "sneak_idle", "crouch idle"],
	&"crouch_walk":  ["crouch_walk", "crouch_fwd_loop", "crouch_fwd", "sneak", "crouching walk", "sneak_walk", "crouch forward"],
	&"roll":         ["roll", "dodge", "dodge_roll", "evade", "dive"],
	&"swim":         ["swim", "swim_fwd_loop", "swimming", "swim_forward"],
	&"swim_idle":    ["swim_idle", "swim_idle_loop", "tread", "treading water", "float", "swim idle"],
	&"sit":          ["sit", "sitting_idle_loop", "sitting", "mount", "ride", "seated"],
	&"boat":         ["idle_lantern_loop", "idle_lantern", "lantern", "tiller", "helm", "steer"],
	&"attack":       ["sword_slash", "attack", "sword_attack", "slash", "melee", "punch_right", "punch", "attack_a"],
	&"attack_2":     ["punch_left", "attack_2", "slash_2", "combo", "attack_b"],
	&"kick":         ["kick_right", "kick", "kick_left"],
	&"cast":         ["cast", "spell_simple_shoot", "spell", "spellcast", "idle_gun_pointing", "magic", "gun_shoot"],
	&"block":        ["block", "sword_block", "guard", "shield", "defend"],
	&"hit":          ["hitrecieve", "hit_react", "hit", "damage", "impact", "flinch"],
	&"death":        ["death", "dying", "die", "dead", "ko"],
	&"wave":         ["wave", "waving", "greeting", "hello"],
	&"interact":     ["interact", "pickup", "pick_up", "use", "press", "open"],
	# Work / labour clips (UE-Mannequin "Universal Animation Library" names first, then generic
	# synonyms for other rigs). The exact base-name pass tries every keyword before any substring
	# match, so each pins its intended UAL clip (e.g. `gather` → `Fixing_Kneeling`, never the broader
	# `Farm_Harvest`) while still degrading sensibly on a rig that only has a loose synonym.
	&"throw":        ["overhandthrow", "overhand_throw", "throw", "overhand", "toss"],
	&"chop":         ["treechopping_loop", "treechopping", "tree_chopping", "chop", "chopping", "mining", "mine", "axe", "pickaxe"],
	&"gather":       ["fixing_kneeling", "gather", "forage", "kneeling", "pick_up", "pickup", "harvest"],
	&"build":        ["fixing_kneeling", "build", "building", "construct", "repair", "hammer", "kneeling"],
	# Carry-walk: the UAL "Walk_Carry_Loop" pinned first, then generic synonyms for other rigs.
	&"carry":        ["walk_carry_loop", "carry_walk", "walk_carry", "carrying", "carry_loop", "carry", "pack_walk", "haul"],
	# Icon Brawl boxing / melee clips. The exact base-name pass tries every keyword before any substring
	# match, so the spaced / underscored variants the user authored ("Punch Jab", "Melee Hook Rec", …)
	# pin their intended clip; "melee hook rec" is listed before the bare "hook" so the recovery clip is
	# never grabbed by MELEE_HOOK and vice-versa.
	&"punch_jab":      ["punch jab", "punch_jab", "jab"],
	&"punch_cross":    ["punch cross", "punch_cross", "cross punch", "cross"],
	&"melee_hook":     ["melee hook", "melee_hook", "hook punch", "hook"],
	&"melee_hook_rec": ["melee hook rec", "melee_hook_rec", "melee hook recovery", "hook recovery", "hook rec"],
	&"hit_chest":      ["hit chest", "hit_chest", "hitchest", "chest hit"],
	&"get_up":         ["laytoidle", "lay_to_idle", "get_up", "getup", "stand_up"],
	# Sword combo chain (UAL2 "Sword_Regular_*") + the shield-block idle stance ("Idle_Shield_Loop").
	# The exact base-name pass pins each combo clip before any substring match (so "sword_regular_c"
	# never grabs "Sword_Regular_Combo").
	&"sword_a":        ["sword_regular_a", "sword_slash_a", "sword_combo_a"],
	&"sword_b":        ["sword_regular_b", "sword_slash_b", "sword_combo_b"],
	&"sword_c":        ["sword_regular_c", "sword_slash_c", "sword_combo_c"],
	&"sword_a_rec":    ["sword_regular_a_rec", "sword_slash_a_rec", "sword_a_recovery"],
	&"sword_b_rec":    ["sword_regular_b_rec", "sword_slash_b_rec", "sword_b_recovery"],
	&"block_idle":     ["idle_shield_loop", "idle_shield", "shield_idle", "block_idle", "guard_idle"],
	&"spell_charge":   ["spell_simple_idle_loop", "spell_idle_loop", "spell_charge", "cast_loop", "channel"],
	&"spell_enter":    ["spell_simple_enter", "spell_enter", "cast_enter", "cast_start"],
	&"spell_exit":     ["spell_simple_exit", "spell_exit", "cast_exit", "cast_end"],
	# Firearm clips. `idle_gun_pointing` / `gun_shoot` exact-match the shipped Quaternius UAC gun clips;
	# the extra synonyms pin an aim / fire / reload clip on other rigs. GUN_RELOAD has no shipped clip, so
	# its synonyms only hit rigs that carry one (else it degrades to INTERACT via the fallback below).
	&"aim_gun":        ["idle_gun_pointing", "idle_gun", "aim_pistol", "pistol_aim", "gun_aim", "aim", "aiming"],
	&"gun_shoot":      ["gun_shoot", "idle_gun_shoot", "pistol_shoot", "shoot", "fire", "shooting"],
	&"gun_reload":     ["gun_reload", "reload", "reloading", "pistol_reload"],
}

## logical → logical fallback when the state itself can't be resolved. Followed transitively (RUN_BACK
## →RUN→WALK→IDLE). A state with no entry and no match resolves to "" (skipped by the animator).
## Keys/values are the logical-state StringName literals (identical to the constants above).
const _FALLBACK: Dictionary = {
	&"walk": &"idle",
	&"run": &"walk",
	&"run_back": &"run",
	&"strafe_left": &"run",
	&"strafe_right": &"run",
	&"crouch_idle": &"idle",
	&"crouch_walk": &"walk",
	&"swim": &"walk",
	&"swim_idle": &"idle",
	&"sit": &"idle",
	# A boat driver without the lantern idle degrades to the seated pose, then a plain idle.
	&"boat": &"sit",
	&"attack_2": &"attack",
	&"kick": &"attack",
	&"cast": &"attack",
	&"block": &"idle",
	# A throw degrades to the rig's generic attack clip (like kick/cast do) when it has no dedicated
	# throw clip — so a thrown attack still reads on rigs without OverhandThrow.
	&"throw": &"attack",
	# A carried load degrades to the ordinary WALK clip on a rig without a dedicated carry-walk clip.
	&"carry": &"walk",
	# Icon Brawl punches degrade to the generic attack clips; the chest stagger to the generic hit
	# reaction — so a fighter on the shipped Quaternius rig (no boxing pack) still swings and flinches.
	&"punch_jab": &"attack",
	&"punch_cross": &"attack_2",
	&"melee_hook": &"attack_2",
	&"hit_chest": &"hit",
	# Each sword-combo hit degrades to the generic ATTACK clip on a rig without the combo pack; the
	# block stance degrades to a plain IDLE. The _Rec recoveries deliberately have NO fallback (like
	# melee_hook_rec): a rig without them just holds while the swing's own timer paces the recovery.
	&"sword_a": &"attack",
	&"sword_b": &"attack",
	&"sword_c": &"attack",
	&"block_idle": &"idle",
	&"spell_charge": &"idle",
	# A firearm without gun clips degrades: the held aim to a plain idle, the shot to the generic ATTACK,
	# and the reload to the INTERACT reach gesture — so pistols still read on a rig without gun clips.
	&"aim_gun": &"idle",
	&"gun_shoot": &"attack",
	&"gun_reload": &"interact",
	# melee_hook_rec deliberately has NO fallback (like jump / fall / roll): a rig without a recovery
	# clip just holds its pose while the fighter's own phase timer paces the recovery beat.
	# jump / fall / land / roll / hit / death / wave / interact / chop / gather / build deliberately
	# have NO fallback: if the rig lacks them the action is simply not played rather than mimicked by
	# a wrong clip (a worker just keeps its idle pose while it harvests / builds).
}


## Resolves every logical state to an actual clip name for `player`. Returns
## { logical_StringName: actual_clip_name_String }, where missing states map to "". `overrides`
## ({ logical: "Exact Name" }) wins over keyword matching and is the escape hatch for a rig whose
## clip names the heuristics guess wrong.
static func resolve(player: AnimationPlayer, overrides: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {}
	if player == null:
		for state: StringName in ALL_STATES:
			out[state] = ""
		return out

	var clips: PackedStringArray = player.get_animation_list()

	# Pass 1: overrides + keyword matching.
	for state: StringName in ALL_STATES:
		if overrides.has(state):
			var forced: String = str(overrides[state])
			out[state] = forced if player.has_animation(forced) else ""
			continue
		out[state] = _match_keywords(clips, _CANDIDATES.get(state, []))

	# Pass 2: resolve "" states through the fallback chain.
	for state: StringName in ALL_STATES:
		if str(out[state]) != "":
			continue
		out[state] = _follow_fallback(state, out)

	return out


## Best clip for `keywords` against `clips`: every exact base-name match is tried (across all
## keywords) before any substring match, so "run" prefers a clip literally named "Run" over one
## merely containing "run" (e.g. "Run_Back"). Returns "" when nothing matches.
static func _match_keywords(clips: PackedStringArray, keywords: Array) -> String:
	# Exact base-name pass.
	for kw: Variant in keywords:
		var needle: String = str(kw).to_lower()
		for clip: String in clips:
			if _base_name(clip).to_lower() == needle:
				return clip
	# Substring pass.
	for kw: Variant in keywords:
		var needle: String = str(kw).to_lower()
		for clip: String in clips:
			if _base_name(clip).to_lower().contains(needle):
				return clip
	return ""


## Walks the fallback chain for `state` until a resolved clip is found in `resolved`, guarding against
## cycles. Returns the clip name or "".
static func _follow_fallback(state: StringName, resolved: Dictionary) -> String:
	var seen: Dictionary = {}
	var cur: StringName = state
	while _FALLBACK.has(cur):
		if seen.has(cur):
			break
		seen[cur] = true
		cur = _FALLBACK[cur]
		var clip: String = str(resolved.get(cur, ""))
		if clip != "":
			return clip
	return ""


## Strips a clip name down to the part used for matching: drops a "Library/" prefix (Godot animation
## libraries) and an "Armature|"-style prefix (glTF exporters such as Quaternius / Blender prepend the
## armature name with "|"). "CharacterArmature|Run" → "Run"; "anims/mixamo.com" → "mixamo.com".
static func _base_name(clip: String) -> String:
	var s: String = clip
	var slash: int = s.rfind("/")
	if slash >= 0:
		s = s.substr(slash + 1)
	var bar: int = s.rfind("|")
	if bar >= 0:
		s = s.substr(bar + 1)
	return s
