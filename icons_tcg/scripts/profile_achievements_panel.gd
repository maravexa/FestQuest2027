## ProfileAchievementsPanel — the Achievements tab of the Player Profile screen, extracted from
## PlayerProfileController. A self-building Control that renders a scrolling list of achievement rows
## (via the shared AchievementButton): each carries its icon, an all-caps title, and how to unlock
## it. Unlocked rows read gold (title + border); locked rows read white-on-grey.
##
## Read-only: it resolves AchievementMgr via the same /root/ lookup the host uses (in _ready, once
## it's in the tree), re-checks unlocks on open, and builds rows. No state, no signals.
class_name ProfileAchievementsPanel
extends Control

## Reach AchievementMgr through the scene tree rather than its global autoload identifier (its cyclic
## ProfileMgr-cluster dependency makes the compile-time global resolve non-deterministically). The
## /root/ lookup resolves at runtime — AchievementMgr is always registered when this panel displays.
func _achievements() -> Node:
	return get_node("/root/AchievementMgr")

func _ready() -> void:
	# The roster runs past one screenful, so it scrolls vertically. Horizontal scrolling is
	# disabled so the rows stretch to the tab width (matching the Stats tab).
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)

	var margin: MarginContainer = MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 40)
	margin.add_theme_constant_override("margin_right", 40)
	margin.add_theme_constant_override("margin_bottom", 24)
	scroll.add_child(margin)

	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 14)
	margin.add_child(column)

	# Re-check unlocks on open so anything newly earned this session reads as unlocked, then
	# render each roster entry with its locked/unlocked styling (gold title + gold border once
	# unlocked, white title + grey border while still locked).
	_achievements().check_all()
	for entry: Dictionary in _achievements().get_roster():
		var unlocked: bool = _achievements().is_unlocked(entry["id"])
		# Show the achievement's bespoke photo where one exists (null keeps the placeholder sword).
		var icon: Texture2D = _achievements().get_icon_texture(entry["id"])
		column.add_child(AchievementButton.build(entry["title"], entry["description"], unlocked, \
			AchievementButton.ROW_HEIGHT, icon))
