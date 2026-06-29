class_name WeaponsVendorStation
extends TerminalInteractable

## Dockside weapons vendor terminal — on interact, asks the overworld to open the WeaponsVendorPanel
## (buy random single-blade weapon permutations for Credits). The overworld controller listens for
## SignalBus.open_weapons_vendor_requested and shows the shop over the paused world. Visual is the
## market_stall prop instanced under this body (see weapons_vendor.tscn).


func _ready() -> void:
	super._ready()
	terminal_type = "weapons_vendor"
	prompt_text = "[E] Weapons Vendor"


func _on_interact() -> void:
	super._on_interact()
	SignalBus.open_weapons_vendor_requested.emit()
	_complete_interaction()
