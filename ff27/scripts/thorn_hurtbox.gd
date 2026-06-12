class_name ThornHurtbox
extends Area3D

## A small damage volume worn by thorny bushes. The player can stand right next to the
## bush to pick its berries (the harvest InteractionArea is far wider), but pushing INTO
## the thorns — past the bush's slim solid collision — costs a little health. Damage is
## re-applied on a cooldown while the player stays inside, so brushing past nicks once
## while shoving in repeatedly stings.
##
## The host bush sets collision_mask = 1 (the player body layer) and collision_layer = 0
## in the scene; this script only needs the overlap state.

## Health lost per thorn nick.
const DAMAGE: int = 3
## Seconds between successive nicks while the player remains in the thorns.
const NICK_INTERVAL: float = 0.8

var _cooldown: float = 0.0


func _ready() -> void:
	monitoring = true
	body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node3D) -> void:
	if _cooldown <= 0.0 and body is CharacterBody3D:
		_nick()


func _process(delta: float) -> void:
	if _cooldown > 0.0:
		_cooldown -= delta
		return
	# Re-nick a player who is still pressed into the thorns after the cooldown elapsed.
	for body: Node3D in get_overlapping_bodies():
		if body is CharacterBody3D:
			_nick()
			return


func _nick() -> void:
	PlayerVitals.damage(DAMAGE)
	_cooldown = NICK_INTERVAL
