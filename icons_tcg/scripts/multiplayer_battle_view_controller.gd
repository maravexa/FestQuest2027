## MultiplayerBattleViewController — the destination screen a LAN match transitions into once
## the host presses START. In THIS foundation pass it is an honest placeholder: it confirms the
## handshake worked (roles assigned, decks exchanged, all peers transitioned together) and it
## stands up the NetMatchBridge — the seam the follow-up fills in to drive the authoritative,
## server-streamed match. It deliberately does NOT fake a live game.
##
## What lands here in the follow-up (see docs/MULTIPLAYER_LAN.md):
##   - HOST: instantiate the real CardBattleController/TCGMatchManager, feed the remote
##     player's relayed actions into the opponent side, and broadcast per-recipient board
##     snapshots through the bridge after each engine event.
##   - PLAYER/SPECTATOR: render a read-only board rebuilt from those snapshots (hands hidden:
##     a player sees only their own; a spectator sees neither).
class_name MultiplayerBattleViewController
extends PanelContainer

## Leave the match and tear the session down (return to the Icons & Minions menu).
signal exit_requested

var session: MultiplayerSession = null
var config: Dictionary = {}

## The in-match networking seam, reparented to /root for a stable RPC path.
var bridge: NetMatchBridge = null

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	MenuStyle.apply_black_background(self)
	_build_ui()
	_install_bridge()
	if session != null:
		session.server_disconnected.connect(_on_server_disconnected)

func _exit_tree() -> void:
	_remove_bridge()

# ---------------------------------------------------------------------------
# Bridge
# ---------------------------------------------------------------------------

func _install_bridge() -> void:
	bridge = NetMatchBridge.new()
	var bridge_name: String = String(NetMatchBridge.BRIDGE_NODE_NAME)
	bridge.name = bridge_name
	bridge.session = session
	# Anchor at /root so host and clients resolve the same RPC node path.
	var root: Node = get_tree().root
	var stale: Node = root.get_node_or_null(NodePath(bridge_name))
	if stale != null:
		# A stale bridge from a previous match — clear it before re-anchoring.
		stale.queue_free()
	root.call_deferred("add_child", bridge)
	bridge.match_concluded.connect(_on_match_concluded)

func _remove_bridge() -> void:
	if bridge != null and is_instance_valid(bridge):
		bridge.queue_free()
		bridge = null

# ---------------------------------------------------------------------------
# UI
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 64)
	margin.add_theme_constant_override("margin_top", 56)
	margin.add_theme_constant_override("margin_right", 64)
	margin.add_theme_constant_override("margin_bottom", 56)
	add_child(margin)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 18)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	margin.add_child(column)

	var title: Label = Label.new()
	MenuStyle.style_heading(title, "MATCH CONNECTED", 52)
	column.add_child(title)

	var role_label: Label = Label.new()
	role_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	role_label.add_theme_font_size_override("font_size", 26)
	role_label.add_theme_color_override("font_color", Color(0.7, 0.8, 0.95))
	var role_int: int = session.role if session != null else MultiplayerSession.Role.NONE
	role_label.text = "Your role: %s" % MultiplayerSession.role_label(role_int)
	column.add_child(role_label)

	var matchup: Label = Label.new()
	matchup.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	matchup.add_theme_font_size_override("font_size", 22)
	matchup.add_theme_color_override("font_color", Color.WHITE)
	matchup.text = "%s   vs   %s" % [
		String(config.get("host_name", "Host")),
		String(config.get("client_name", "Opponent")),
	]
	column.add_child(matchup)

	var info: Label = Label.new()
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.custom_minimum_size = Vector2(720, 0)
	info.add_theme_font_size_override("font_size", 18)
	info.add_theme_color_override("font_color", Color(0.78, 0.76, 0.55))
	info.text = "LAN handshake complete — decks exchanged and all peers are in the match. " \
		+ "The live, server-authoritative board sync is scaffolded (NetMatchBridge) and lands " \
		+ "in the follow-up pass. See docs/MULTIPLAYER_LAN.md."
	column.add_child(info)

	var leave_btn: Button = Button.new()
	leave_btn.text = "LEAVE MATCH"
	MenuStyle.style_menu_button(leave_btn, 22, 260, 60)
	MenuStyle.style_back_button(leave_btn)
	leave_btn.pressed.connect(_on_leave_pressed)
	column.add_child(leave_btn)

# ---------------------------------------------------------------------------
# Events
# ---------------------------------------------------------------------------

func _on_leave_pressed() -> void:
	exit_requested.emit()

func _on_match_concluded(_result: String) -> void:
	# TODO(follow-up): show the real post-game result. For now, leaving returns to the menu.
	pass

func _on_server_disconnected() -> void:
	exit_requested.emit()
