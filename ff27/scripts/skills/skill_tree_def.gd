## SkillTreeDef — one skill tree (one tab in the Character Level menu).
##
## A runtime data holder (not a .tres) built by SkillTreeLibrary. Carries the tree's identity, its
## faction-derived colours (the tab background is `fill_color` under a black translucent overlay, so it
## reads as a muted faction tint; `accent_color` styles unlocked/available borders and lines), and its
## nodes. All trees share the same node LAYOUT (see SkillTreeLibrary.CANONICAL_LAYOUT) — only colour and
## id namespace differ — so switching tabs keeps an identical structure.
class_name SkillTreeDef
extends RefCounted

var id: StringName = &""
var display_name: String = ""
## The GuildFaction this tree maps to (Constants.GuildFaction), or -1 for a context stub.
var faction: int = -1
## Full-strength tree colour; the tab paints this, then dims it with a black overlay.
var fill_color: Color = Color(0.2, 0.2, 0.2)
## Brighter accent used for unlocked/available node borders and dependency lines.
var accent_color: Color = Color(0.9, 0.9, 0.9)
var nodes: Array[SkillNodeDef] = []


func _init(p_id: StringName = &"", p_name: String = "", p_faction: int = -1,
		p_fill: Color = Color(0.2, 0.2, 0.2), p_accent: Color = Color(0.9, 0.9, 0.9)) -> void:
	id = p_id
	display_name = p_name
	faction = p_faction
	fill_color = p_fill
	accent_color = p_accent
