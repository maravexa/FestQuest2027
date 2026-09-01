extends Node

## Measures whether a stance flip moves the Help screen's demo board geometry.
##
## The demo renders REAL CardSlots, and a CardSlot's card frame is portrait in ATTACK and landscape
## in DEFENSE. If either shape feeds back into the slot's own minimum size, flipping a card mid-demo
## resizes the rank, the board and the page around it — which reads as the preview "skewing scale".

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	# A real laid-out width, so the slot side lands mid-range instead of clamping to MIN_SQUARE
	# where any stance-driven variation would be hidden by the clamp.
	var host: VBoxContainer = VBoxContainer.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.size = Vector2(900, 700)
	get_tree().root.add_child(host)

	var demo: TutorialDemoBoard = TutorialDemoBoard.new()
	demo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host.add_child(demo)
	demo.setup({
		"caption": "probe",
		"enemy": [{"slot": 1, "card": &"il_huntress"}],
		"ally": [{"slot": 1, "card": &"il_legion_recruit"}],
		"steps": [],
	})
	for i in range(12):
		await get_tree().process_frame
	_snap(demo, "ATTACK  ")

	for addr: String in demo._cards:
		var inst: TCGCardInstance = demo._cards[addr]
		inst.stance = Constants.Stance.DEFENSE
	for addr: String in demo._slots:
		var slot: CardSlot = demo._slots[addr]
		if demo._cards.has(addr):
			slot.update_display(demo._cards[addr])
	for i in range(12):
		await get_tree().process_frame
	_snap(demo, "DEFENSE ")
	get_tree().quit()


func _snap(demo: TutorialDemoBoard, label: String) -> void:
	var sizes: PackedStringArray = PackedStringArray()
	var addrs: Array = demo._slots.keys()
	addrs.sort()
	for addr: String in addrs:
		var slot: CardSlot = demo._slots[addr]
		sizes.append("%s=%.0fx%.0f" % [addr, slot.size.x, slot.size.y])
	# The number that matters: the content scale each slot settled on. If it differs between
	# stances, the card visibly resizes on a flip — which is what the Help preview must not do.
	var scales: PackedStringArray = PackedStringArray()
	for addr: String in ["a1", "e1"]:
		if demo._slots.has(addr):
			scales.append("%s=%.3f" % [addr, (demo._slots[addr] as CardSlot)._content_scale])
	print("%s board=%.0fx%.0f  minY=%.0f  contentScale: %s  slots: %s" % [
		label, demo.size.x, demo.size.y, demo.custom_minimum_size.y, " ".join(scales), " ".join(sizes)])
