## SkillNodeDef — one node (button) in a skill tree.
##
## A lightweight runtime data holder (not a .tres): SkillTreeLibrary builds these from a shared
## canonical layout so every tree — across every context — has the SAME node shape, differing only in
## colour and id namespace. `tier` 0 is the BOTTOM row (unlocked first); the tree unlocks UPWARD toward
## higher tiers. `column` is the horizontal slot. `prerequisites` are the node ids (on lower tiers) that
## must be unlocked before this one becomes available.
class_name SkillNodeDef
extends RefCounted

var id: StringName = &""
var display_name: String = ""
var description: String = ""
## 0 = bottom row (unlocked first). Higher tiers sit further up and unlock later.
var tier: int = 0
## Horizontal slot (0 = leftmost column).
var column: int = 0
## Node ids (lower tier) that must be unlocked before this node is available.
var prerequisites: Array[StringName] = []
## Skill points spent to unlock this node.
var cost: int = 1


func _init(p_id: StringName = &"", p_tier: int = 0, p_column: int = 0,
		p_prerequisites: Array[StringName] = [], p_name: String = "",
		p_description: String = "", p_cost: int = 1) -> void:
	id = p_id
	tier = p_tier
	column = p_column
	prerequisites = p_prerequisites
	display_name = p_name
	description = p_description
	cost = p_cost
