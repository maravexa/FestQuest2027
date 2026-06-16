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


## The resource cost of the next un-researched gear node in the current tier ({} once all researched).
static func current_research_cost(st: EIFactionState) -> Dictionary:
	if st == null:
		return {}
	for c in st.civ.gear_for_tier(st.civ.current_tier):
		if not st.civ.is_researched(c.id):
			return EILibrary.gear_research_cost(c.rarity)
	return {}


## Cost to purchase the advance into the next civ tier ({} at max tier / no state).
static func current_levelup_cost(st: EIFactionState) -> Dictionary:
	if st == null:
		return {}
	var target: int = EILibrary.next_tier(st.civ.current_tier)
	if target < 0:
		return {}
	return EILibrary.LEVEL_UP_COST.get(target, {})


## Research the next un-researched gear node of the current tier (spends resources via try_research).
static func research_now(st: EIFactionState) -> void:
	if st == null:
		return
	for c in st.civ.gear_for_tier(st.civ.current_tier):
		if not st.civ.is_researched(c.id):
			if st.try_research(c):
				break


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
	var tl: Variant = btn.get_meta("title_label", null)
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
	elif not st.civ.can_start_level_up() or st.civ.is_researching():
		# Tier not fully researched / at max tier / busy researching → can't level up or queue it.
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


## Refresh a Research button's text/enabled (and optional cost caption) from civ state. No-op on a null
## button.
static func update_research_button(btn: Button, cost_label: RichTextLabel, st: EIFactionState, eco: EIEconomy) -> void:
	if btn == null or not is_instance_valid(btn) or st == null:
		return
	var gear: Array = st.civ.gear_for_tier(st.civ.current_tier)
	var done: int = 0
	for c in gear:
		if st.civ.is_researched(c.id):
			done += 1
	# One timed task at a time: while the CC is spawning a villager the button QUEUES the research (it
	# fires when the villager is done); while it is advancing the civ, research is fully blocked.
	var hq = st.hq
	var producing: bool = hq != null and is_instance_valid(hq) and hq.is_producing()
	var queued: bool = hq != null and is_instance_valid(hq) and hq.queued_task == &"research"
	var nothing: bool = done >= gear.size()
	if st.civ.is_researching():
		_set_btn_title(btn, "Researching… %d%%" % int(st.civ.research_fraction() * 100.0))
		btn.disabled = true
	elif st.civ.leveling:
		_set_btn_title(btn, "Research (%d/%d)" % [done, gear.size()])
		btn.disabled = true
	elif producing or queued:
		if nothing:
			_set_btn_title(btn, "Research (%d/%d)" % [done, gear.size()])
			btn.disabled = true
		elif queued:
			_set_btn_title(btn, "Queued ✓ Research (tap to cancel)")
			btn.disabled = false
		else:
			_set_btn_title(btn, "Queue Research (%d/%d)" % [done, gear.size()])
			btn.disabled = false
	else:
		_set_btn_title(btn, "Research (%d/%d)" % [done, gear.size()])
		btn.disabled = nothing
	if cost_label != null and is_instance_valid(cost_label):
		var cost: Dictionary = current_research_cost(st)
		if cost.is_empty():
			cost_label.text = "[center]—[/center]"
		else:
			EIWidgets.set_cost_label(cost_label, cost, eco)
