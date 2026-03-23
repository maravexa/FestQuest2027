## Terminal — CyberGIRL access point in the FF27 3D overworld.
## Glowing interactable object. Player walks up and presses E to open CyberGIRL.
extends StaticBody3D

signal interaction_requested

@onready var prompt_label: Label3D = $PromptLabel
@onready var mesh: MeshInstance3D = $TerminalMesh

var _player_in_range: bool = false

func _ready() -> void:
	collision_layer = 2

	$InteractionArea.body_entered.connect(_on_body_entered)
	$InteractionArea.body_exited.connect(_on_body_exited)

	prompt_label.visible = false
	prompt_label.text = "Press E to open CyberGIRL"
	prompt_label.font_size = 24
	prompt_label.modulate = Color(0, 0.8, 0.6)

func _on_body_entered(body: Node3D) -> void:
	if body is CharacterBody3D:
		_player_in_range = true
		prompt_label.visible = true

func _on_body_exited(body: Node3D) -> void:
	if body is CharacterBody3D:
		_player_in_range = false
		prompt_label.visible = false

func _unhandled_input(event: InputEvent) -> void:
	if _player_in_range and event.is_action_pressed("interact"):
		interaction_requested.emit()
