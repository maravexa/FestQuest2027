class_name Interactable
extends StaticBody3D

## Base class for all world objects the player can interact with.

signal interaction_started(interactable: Interactable)
signal interaction_completed(interactable: Interactable)

@export var display_name: String = "Interactable"
@export var prompt_text: String = "[E] Interact"
@export var interaction_enabled: bool = true

## Set by the interaction system when player is in range.
var is_player_nearby: bool = false

## Child nodes — expected in the scene tree.
@onready var interaction_area: Area3D = $InteractionArea
@onready var prompt_label: Label3D = $PromptLabel


func _ready() -> void:
	interaction_area.body_entered.connect(_on_body_entered)
	interaction_area.body_exited.connect(_on_body_exited)
	prompt_label.text = ""
	prompt_label.visible = false


func _on_body_entered(body: Node3D) -> void:
	if body is CharacterBody3D and interaction_enabled:
		is_player_nearby = true
		prompt_label.text = prompt_text
		prompt_label.visible = true


func _on_body_exited(body: Node3D) -> void:
	if body is CharacterBody3D:
		is_player_nearby = false
		prompt_label.visible = false
		_on_interaction_cancelled()


func _unhandled_input(event: InputEvent) -> void:
	if not is_player_nearby or not interaction_enabled:
		return
	if event.is_action_pressed("interact"):
		_on_interact()


## Override in subclasses for specific behavior.
func _on_interact() -> void:
	interaction_started.emit(self)


## Override in subclasses — called when player walks away mid-interaction.
func _on_interaction_cancelled() -> void:
	pass


## Call from subclass when interaction is done.
func _complete_interaction() -> void:
	interaction_completed.emit(self)
