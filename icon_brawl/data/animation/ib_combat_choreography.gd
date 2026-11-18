# SPDX-License-Identifier: CC0-1.0
extends RefCounted
## Icon Brawl's original clip cuts and accent keyframes. Source clips and provenance
## are recorded in docs/games/icon-brawl/animation-provenance.md.
## Each row lists the UAL source, Ultimate Animated Character source, contact fraction and end fraction.
## Optional dictionaries add contact accents in character-space degrees and
## point selected limbs along a strike direction at contact.

const ATTACKS := {
	&"jab": ["Punch_Jab", "Punch_Left", 0.33, 0.93],
	&"cross": ["Punch_Cross", "Punch_Right", 0.41, 0.97],
	&"hook": ["Melee_Hook", "Punch_Right", 0.48, 1.0],
	&"breaker": ["Melee_Hook", "Punch_Right", 0.53, 1.0, {"chest": Vector3(12, -19, 0)}],
	&"uppercut": ["Punch_Cross", "Punch_Right", 0.38, 0.94, {"chest": Vector3(-15, 0, 0)}, {"right_arm": Vector3(0.22, 0.8, 0.56), "right_forearm": Vector3(0.12, 1, 0.2)}],
	&"low": ["Punch_Jab", "Kick_Left", 0.30, 0.93, {"chest": Vector3(28, 0, -5), "right_arm": Vector3(25, 0, 0)}],
	&"sweep": ["Slide_Start", "Kick_Right", 0.56, 0.98, {"chest": Vector3(7, -16, 14)}],
	&"dash": ["Punch_Cross", "Punch_Right", 0.36, 0.96, {"chest": Vector3(20, 0, -6)}],
	&"air_neutral": ["Punch_Jab", "Punch_Left", 0.34, 0.92, {"right_leg": Vector3(-36, 0, 0), "left_leg": Vector3(-26, 0, 0)}],
	&"air_forward": ["Punch_Cross", "Kick_Right", 0.38, 0.95, {"right_leg": Vector3(-47, 0, 8), "chest": Vector3(-8, 0, 0)}],
	&"air_back": ["Melee_Hook", "Kick_Left", 0.43, 1.0, {"chest": Vector3(9, 38, 0), "left_leg": Vector3(36, 0, -12)}, {"right_arm": Vector3(0.3, 0.20, -1), "right_forearm": Vector3(0.35, 0.38, -1)}],
	&"air_up": ["NinjaJump_Start", "Punch_Right", 0.62, 0.97, {"chest": Vector3(-13, 0, 0)}, {"right_arm": Vector3(0.25, 1, 0.3), "right_forearm": Vector3(0.07, 1, 0.08)}],
	&"air_down": ["Punch_Jab", "Kick_Right", 0.34, 0.95, {"chest": Vector3(28, 0, 0), "right_leg": Vector3(24, 0, 0)}, {"right_arm": Vector3(0.35, -1, 0.52), "right_forearm": Vector3(0.08, -1, 0.22), "left_arm": Vector3(-0.16, -0.92, 0.43), "left_forearm": Vector3(-0.1, -1, 0.32)}],
	&"shot": ["Spell_Simple_Shoot", "Gun_Shoot", 0.37, 0.96],
	&"burst": ["Spell_Simple_Shoot", "Interact", 0.42, 0.97, {"chest": Vector3(-13, 0, 0)}],
	&"spin": ["Melee_Hook", "Kick_Right", 0.43, 0.96, {"chest": Vector3(-9, 14, 9), "left_arm": Vector3(0, 38, 0), "right_arm": Vector3(0, -32, 0)}],
	&"blade_a": ["Sword_Regular_A", "Punch_Right", 0.38, 0.94],
	&"blade_b": ["Sword_Regular_B", "Punch_Left", 0.41, 0.94],
	&"blade_c": ["Sword_Regular_C", "Kick_Right", 0.48, 0.94],
	&"rise": ["NinjaJump_Start", "Kick_Right", 0.35, 0.97, {"right_arm": Vector3(-46, 0, 0)}],
}

## Each row lists the UAL and UAC sources, optional accents, limb aims, and a sustained sample fraction.
const ACTIONS := {
	&"spot_dodge": ["Shield_OneShot", "HitRecieve", {"chest": Vector3(-23, 12, 0)}],
	&"air_dodge": ["Jump_Start", "Roll", {"right_leg": Vector3(-28, 0, 0), "left_leg": Vector3(-36, 0, 0)}],
	&"ledge_roll": ["Roll", "Roll"],
	&"climb": ["NinjaJump_Land", "Interact"],
	&"land": ["Jump_Land", "Interact", {"chest": Vector3(13, 0, 0)}],
	&"guard": ["Shield_OneShot", "HitRecieve_2"],
	&"catch": ["Interact", "Interact", {"chest": Vector3(18, 0, 0)},
		{"right_arm": Vector3(0.24, -0.12, 1), "left_arm": Vector3(-0.24, -0.12, 1)}],
	&"grab_hold": ["Interact", "Interact", {"chest": Vector3(14, -7, 0)},
		{"right_arm": Vector3(0.26, -0.08, 1), "right_forearm": Vector3(-0.10, 0.03, 1),
			"left_arm": Vector3(-0.26, -0.06, 1), "left_forearm": Vector3(0.10, 0.03, 1)}, 0.52],
	&"grabbed": ["Shield_OneShot", "HitRecieve", {"chest": Vector3(-24, 8, 0)},
		{"right_arm": Vector3(0.42, -0.30, 1), "right_forearm": Vector3(0.12, 0.80, 1),
			"left_arm": Vector3(-0.42, -0.30, 1), "left_forearm": Vector3(-0.12, 0.80, 1)}, 0.52],
	&"throw": ["OverhandThrow", "Punch_Right"],
	&"throw_back": ["OverhandThrow", "Punch_Left", {"chest": Vector3(6, 55, 0)}],
	&"cheer": ["Yes", "Wave", {"right_arm": Vector3(-55, 0, 0), "left_arm": Vector3(-38, 0, 0)}],
	&"challenge": ["Melee_Hook_Rec", "Punch_Left", {"chest": Vector3(-9, -10, 0)}],
	&"bow": ["Interact", "Interact", {"chest": Vector3(32, 0, 0)}],
	&"wave": ["Idle_Rail_Call", "Wave"],
}
