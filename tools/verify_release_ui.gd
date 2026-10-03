## Runtime layout and input checks for the campaign and LAN loadout controls.
extends Node

var failures: int = 0

func _ready() -> void:
	_run.call_deferred()

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		print("FAIL: ", message)

func _run() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1920, 1080)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	var campaign := CampaignMainController.new()
	viewport.add_child(campaign)
	campaign.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for dimensions: Vector2i in [Vector2i(1920, 1080), Vector2i(2560, 1080), Vector2i(1280, 720), Vector2i(960, 540)]:
		viewport.size = dimensions
		for frame: int in 20:
			await get_tree().process_frame
		for row: HBoxContainer in campaign._live_boards.values():
			for poster: Button in row.get_children():
				var overlay: MarginContainer = poster.get_child(0)
				var bounds: Rect2 = poster.get_global_rect().grow(1)
				check(bounds.encloses(overlay.get_global_rect()), "content fits poster at %s: %s vs %s" % [dimensions, overlay.get_global_rect(), bounds])
				var stack: VBoxContainer = overlay.get_child(0)
				var gap_height: float = -1
				for part: Control in stack.get_children():
					check(bounds.encloses(part.get_global_rect()), "section fits poster at %s" % dimensions)
					if part.get_class() == "Control":
						if gap_height >= 0:
							check(absf(part.size.y - gap_height) <= 1, "spare space is evenly distributed")
						gap_height = part.size.y
		print("Checked campaign at ", dimensions)
		if OS.get_cmdline_user_args().has("--capture-release-ui"):
			await RenderingServer.frame_post_draw
			viewport.get_texture().get_image().save_png("/tmp/fq066-campaign-%dx%d.png" % [dimensions.x, dimensions.y])
	var pad := InputEventJoypadButton.new()
	pad.pressed = true
	campaign._input(pad)
	check(campaign._arrow_left.get_node("InputHint").text == "L", "controller left hint")
	check(campaign._arrow_right.get_node("InputHint").text == "R", "controller right hint")
	var touch := InputEventScreenTouch.new()
	campaign._input(touch)
	check(not campaign._arrow_left.get_node("InputHint").visible, "touch hides keyboard hint")
	var key := InputEventKey.new()
	campaign._input(key)
	check(campaign._arrow_left.get_node("InputHint").visible and campaign._arrow_left.get_node("InputHint").text == "Q", "keyboard restores Q")
	campaign.queue_free()
	await get_tree().process_frame
	viewport.size = Vector2i(1920, 1080)
	var browser := MultiplayerBrowserController.new()
	viewport.add_child(browser)
	browser.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for frame: int in 8:
		await get_tree().process_frame
	var footer: HBoxContainer = browser._status.get_parent()
	var client_build: Label = footer.get_child(1)
	check(client_build.text.contains(Constants.BUILD_VERSION), "footer labels current client build")
	check(client_build.global_position.x > browser._status.global_position.x and client_build.global_position.y > viewport.size.y * 0.8,
		"client build stays bottom right beside network status: build=%s status=%s viewport=%s" % [client_build.get_global_rect(), browser._status.get_global_rect(), viewport.size])
	var browser_margin: MarginContainer = browser.get_child(0)
	var browser_body: HBoxContainer = browser_margin.get_child(0).get_child(1)
	var browser_body_rect: Rect2 = browser_body.get_global_rect()
	browser.queue_free()
	await get_tree().process_frame
	var session := MultiplayerSession.new()
	session.name = "MpSession"
	add_child(session)
	var lobby := MultiplayerLobbyController.new()
	lobby.session = session
	viewport.add_child(lobby)
	lobby.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for frame: int in 8:
		await get_tree().process_frame
	var lobby_margin: MarginContainer = lobby.get_child(0)
	var lobby_body: HBoxContainer = lobby_margin.get_child(0).get_child(1)
	check(lobby_body.get_global_rect().position.is_equal_approx(browser_body_rect.position),
		"browser and lobby content start at the same position")
	check(is_equal_approx(lobby_body.size.x, browser_body_rect.size.x), "browser and lobby share content width: browser=%s lobby=%s" % [browser_body_rect, lobby_body.get_global_rect()])
	check(lobby._deck_btn.get_child_count() > 0, "lobby uses equipped-deck portrait")
	lobby._open_deck_popup()
	check(lobby._deck_popup.get_script() == preload("res://icons_tcg/ui/saved_deck_picker_popup.gd"), "lobby uses saved deck grid")
	lobby.queue_free()
	session.queue_free()
	await get_tree().process_frame
	viewport.queue_free()
	print("RELEASE UI: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)
