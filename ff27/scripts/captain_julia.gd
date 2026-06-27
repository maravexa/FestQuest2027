class_name CaptainJulia
extends NPCInteractable

## Captain Julia — the island's shipwright, stationed by the dock. Talking to her opens the Ship
## Builder (Shipyard) menu, where the player buys hulls and fits out the fleet moored at the pier
## (see ShipyardMenu / ShipyardManager). She barks a line of flavour each time as well.


func _on_interact() -> void:
	# Base interaction bookkeeping + a flavour bark, then open the shipyard menu over the viewport.
	super._on_interact()
	var menu: ShipyardMenu = ShipyardMenu.open_for(self)
	if menu == null:
		return
	# Pause the overworld while the menu is up so the player can't walk and the camera can't re-grab
	# the cursor (its left-click recapture is gated by pause). The menu layer is PROCESS_MODE_ALWAYS,
	# so it keeps running; closing it unpauses. The menu itself frees/restores the mouse cursor.
	get_tree().paused = true
	menu.closed.connect(_on_shipyard_closed, CONNECT_ONE_SHOT)


func _on_shipyard_closed() -> void:
	get_tree().paused = false
