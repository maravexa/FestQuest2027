## EICivCommands — shared civilization command logic (research the current tier's gear, advance the civ
## tier) for a faction's DEFAULT command center. The always-on bottom-bar Research / Level Up buttons
## (EIMatchController) AND the command-center popup's copies (EIBuildingPanel) both drive the same
## default HQ (EIFactionState.hq) through these helpers, so the two surfaces always read identical state
## and act on the same building. All `static`; operates purely on the passed EIFactionState + EIEconomy.
## Extracted from EIMatchController (Phase 1 of the match-controller split) so the popup could leave the
## controller without re-coupling to it.
class_name EICivCommands
extends RefCounted


## 0..1 progress of the current gear-node research (0 when idle / no state). Drives the Research bar.
static func research_fraction(st: EIFactionState) -> float:
	return st.civ.research_fraction() if st != null and st.civ.is_researching() else 0.0


## 0..1 progress of the in-flight civilization level-up (0 when idle / no state). Drives the Level Up bar.
static func levelup_fraction(st: EIFactionState) -> float:
	return st.civ.level_up_fraction() if st != null and st.civ.leveling else 0.0


## The resource cost of the next available research item ({} when nothing is available to research).
static func current_research_cost(st: EIFactionState) -> Dictionary:
	if st == null:
		return {}
	var item: EIResearchItem = st.next_research_item()
	return item.effective_cost() if item != null else {}


## Cost to purchase the advance into the next civ tier ({} at max tier / no state).
static func current_levelup_cost(st: EIFactionState) -> Dictionary:
	if st == null:
		return {}
	var target: int = EILibrary.next_tier(st.civ.current_tier)
	if target < 0:
		return {}
	return EILibrary.LEVEL_UP_COST.get(target, {})


## Research the next available research item (spends resources via try_research_item).
static func research_now(st: EIFactionState) -> void:
	if st == null:
		return
	st.try_research_next()


## Research button press: research now if the default HQ is free, else QUEUE it to start when the HQ
## finishes producing (one progress bar at a time). Tapping again toggles the queued research off.
static func research_or_queue(st: EIFactionState) -> void:
	if st == null:
		return
	var hq = st.hq
	if hq != null and is_instance_valid(hq) and hq.is_producing():
		hq.queue_task(&"research")
	else:
		research_now(st)


## Level Up (civ advance) press: advance now if the default HQ is free, else QUEUE it. Tap again cancels.
static func levelup_or_queue(st: EIFactionState) -> void:
	if st == null:
		return
	var hq = st.hq
	if hq != null and is_instance_valid(hq) and hq.is_producing():
		hq.queue_task(&"level_up")
	else:
		st.try_start_level_up()


## Set a Research / Level Up button's title. The bottom-bar copies carry a "title_label" overlay (so the
## centered title sits above the cost the button encompasses); the command-center popup copies have no
## such meta and fall back to the Button's own text. Keeps the updaters layout-agnostic.
static func _set_btn_title(btn: Button, text: String) -> void:
	var tl: Variant = btn.get_meta("title_label") if btn.has_meta("title_label") else null
	if tl != null and is_instance_valid(tl):
		(tl as Label).text = text
	else:
		btn.text = text


## Refresh a civ Level Up button + cost caption from civ state (researched-gate, in-progress %, max
## tier, and the "Queue while the default HQ is producing" toggle). No-op on a null button.
static func update_levelup_button(btn: Button, cost_label: RichTextLabel, st: EIFactionState, eco: EIEconomy) -> void:
	if btn == null or not is_instance_valid(btn) or st == null:
		return
	# The command center runs ONE timed task at a time. While the default HQ is spawning a villager the
	# Level Up button QUEUES the civ advance (it fires when the villager is done) instead of being blocked.
	var hq = st.hq
	var cc_producing: bool = hq != null and is_instance_valid(hq) and hq.is_producing()
	var queued: bool = hq != null and is_instance_valid(hq) and hq.queued_task == &"level_up"
	if st.civ.leveling:
		_set_btn_title(btn, "Leveling… %d%%" % int(st.civ.level_up_fraction() * 100.0))
		btn.disabled = true
	elif not st.can_level_up() or st.civ.is_researching():
		# Available research not finished / at max tier / busy researching → can't level up or queue it.
		_set_btn_title(btn, "Level Up")
		btn.disabled = true
	elif cc_producing or queued:
		_set_btn_title(btn, "Queued ✓ Level Up (tap to cancel)" if queued else "Queue Level Up")
		btn.disabled = false
	else:
		_set_btn_title(btn, "Level Up")
		btn.disabled = false
	if cost_label != null and is_instance_valid(cost_label):
		var cost: Dictionary = current_levelup_cost(st)
		if cost.is_empty():
			cost_label.text = "[center]Max tier[/center]"
		else:
			EIWidgets.set_cost_label(cost_label, cost, eco)


## The research item the Research button represents: the in-progress node while researching, else the
## next available node it would start (null when nothing is in progress or available). Drives the
## button's NAME + art so the player sees WHAT they're researching, like a barracks summon entry.
static func research_subject_item(st: EIFactionState) -> EIResearchItem:
	if st == null:
		return null
	if st.civ.is_researching():
		var id: StringName = st.civ.researching_item_id()
		for it in EILibrary.faction_research_items(st.faction):
			if it != null and it.id == id:
				return it
		return null
	return st.next_research_item()


## Cache for explicit research-item icons (icon_path → Texture2D) so the per-frame Research-button
## refresh doesn't reload a picture off disk each tick. Card art is already cached by CardDatabase.
static var _icon_cache: Dictionary = {}

## The profile image for a research item: an explicit icon path OVERRIDES the source card art (so a
## research item can re-skin its picture, and a CUSTOM item — which has no card — can still have one),
## then the source card's art, else null.
static func research_item_texture(item: EIResearchItem) -> Texture2D:
	if item == null:
		return null
	if item.icon_path != "":
		if _icon_cache.has(item.icon_path):
			return _icon_cache[item.icon_path]
		var t: Texture2D = EILibrary.load_image_texture(item.icon_path)
		if t != null:
			_icon_cache[item.icon_path] = t
			return t
	if item.source_card_id != &"":
		return CardDatabase.get_card_texture(item.source_card_id)
	return null


## Show a research item's art as a small left-aligned thumbnail on the Research button. Configures the
## button's icon sizing once (so the widescreen card art shrinks to a tidy 40px-wide chip instead of
## rendering at native size), then keeps the texture in sync without needless redraws.
static func _set_research_icon(btn: Button, tex: Texture2D) -> void:
	if not btn.has_meta("_research_icon_setup"):
		btn.set_meta("_research_icon_setup", true)
		btn.expand_icon = true
		btn.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.add_theme_constant_override("icon_max_width", 40)
	if btn.icon != tex:
		btn.icon = tex


## Refresh a Research button's icon / name / enabled (and optional cost caption) from civ state. The
## button now shows the research item's profile art + name (not a bare "Research"), like a barracks
## summon button. No-op on a null button.
static func update_research_button(btn: Button, cost_label: RichTextLabel, st: EIFactionState, eco: EIEconomy) -> void:
	if btn == null or not is_instance_valid(btn) or st == null:
		return
	var total: int = EILibrary.faction_research_items(st.faction).size()
	var done: int = st.civ.researched_count()
	# The item whose name + art the button shows: the in-progress node, else the next available one.
	var subject: EIResearchItem = research_subject_item(st)
	var sname: String = subject.display_name if subject != null and subject.display_name != "" else "Research"
	_set_research_icon(btn, research_item_texture(subject))
	btn.tooltip_text = "Research  %d / %d researched" % [done, total]
	# One timed task at a time: while the CC is spawning a villager the button QUEUES the research (it
	# fires when the villager is done); while it is advancing the civ, research is fully blocked.
	var hq = st.hq
	var producing: bool = hq != null and is_instance_valid(hq) and hq.is_producing()
	var queued: bool = hq != null and is_instance_valid(hq) and hq.queued_task == &"research"
	# "Nothing to research" = no item is currently AVAILABLE (owned-building-gated), even if some
	# authored items remain locked behind buildings the faction hasn't built/levelled yet.
	var nothing: bool = st.available_research_items().is_empty()
	if st.civ.is_researching():
		_set_btn_title(btn, "%s … %d%%" % [sname, int(st.civ.research_fraction() * 100.0)])
		btn.disabled = true
	elif st.civ.leveling:
		_set_btn_title(btn, sname)
		btn.disabled = true
	elif producing or queued:
		if nothing:
			_set_btn_title(btn, "Research (%d/%d)" % [done, total])
			btn.disabled = true
		elif queued:
			_set_btn_title(btn, "Queued ✓ %s (tap to cancel)" % sname)
			btn.disabled = false
		else:
			_set_btn_title(btn, "Queue %s" % sname)
			btn.disabled = false
	else:
		if nothing:
			_set_btn_title(btn, "Nothing to research" if total > 0 else "Research")
			btn.disabled = true
		else:
			_set_btn_title(btn, sname)
			btn.disabled = false
	if cost_label != null and is_instance_valid(cost_label):
		var cost: Dictionary = current_research_cost(st)
		if cost.is_empty():
			cost_label.text = "[center]—[/center]"
		else:
			EIWidgets.set_cost_label(cost_label, cost, eco)
