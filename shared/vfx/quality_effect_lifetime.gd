extends Node
## Generic cosmetic watcher; no 3D classes enter stripped-product parse graphs.
var game: StringName = &""
var authored_amount: int = -1

func _ready() -> void:
	MiniGameSettings.video_changed.connect(_changed)
	_changed(game, &"particle_quality")

func _changed(changed_game: StringName, key: StringName) -> void:
	if changed_game != game or key not in [&"", &"particle_quality"]: return
	var effect := get_parent()
	if effect == null: return
	if not ParticleQuality.enabled(game) or not ParticleQuality.is_within_budget(effect, game):
		effect.queue_free()
	elif authored_amount >= 0 and "amount" in effect:
		effect.set("amount", maxi(1, ParticleQuality.scaled_amount(authored_amount, game)))
