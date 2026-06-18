## MorphSet — a versioned bag of morph-channel deltas, keyed to MorphRegistry ids.
##
## This is the serialisable form of "how this character/face is sculpted away from the body_v1 neutral".
## Keys are MorphRegistry channel ids (`body.*` / `face.*`); values are the channel weights. A MorphSet is
## namespace-agnostic — CharacterDefinition keeps one for `body` and one for `face`, but the type is the
## same. CharacterAssembler resolves each key to a blendshape by name and applies the (clamped) weight.
##
## Versioned like the card-data resources: bump `schema_version` when the on-disk shape changes and add a
## branch to migrate(). Phase 0 ships v1.
class_name MorphSet
extends Resource

const SCHEMA_VERSION: int = 1

## Bump when the SERIALISED shape of this resource changes (a field added/retyped, a value rescaled).
@export var schema_version: int = SCHEMA_VERSION

## channel id (StringName) → weight (float). Only non-neutral channels need be present; absent channels
## resolve to the registry default. Unknown ids are tolerated on load (a forward-compat morph from a newer
## build) but skipped at apply time.
@export var weights: Dictionary = {}


## Sets `id`'s weight, clamped into the channel's registry domain. Silently ignores an unregistered id so
## a typo can't seed an un-appliable channel.
func set_weight(id: StringName, value: float) -> void:
	if not MorphRegistry.has_channel(id):
		push_warning("MorphSet: ignoring unregistered morph channel '%s'." % id)
		return
	weights[id] = MorphRegistry.clamp_value(id, value)


## The weight for `id`: the stored value (re-clamped) when present, else the registry default.
func get_weight(id: StringName) -> float:
	if weights.has(id):
		return MorphRegistry.clamp_value(id, float(weights[id]))
	return MorphRegistry.default_value(id)


## The applied weights as { registry-id : clamped-weight }, registered channels only. This is what
## CharacterAssembler iterates; it drops any unknown/forward-compat ids.
func resolved() -> Dictionary:
	var out: Dictionary = {}
	for id: Variant in weights:
		var sid: StringName = StringName(str(id))
		if MorphRegistry.has_channel(sid):
			out[sid] = MorphRegistry.clamp_value(sid, float(weights[id]))
	return out


func is_empty() -> bool:
	return weights.is_empty()


## Migration stub. Returns a plain data Dictionary of `weights` upgraded from `from_version` to the
## current SCHEMA_VERSION. Phase 0 is identity (v1 is the first version); later phases add per-version
## branches here exactly as the card migration does.
static func migrate(data: Dictionary, from_version: int) -> Dictionary:
	var weights_in: Dictionary = data.get("weights", {})
	match from_version:
		SCHEMA_VERSION:
			return weights_in.duplicate(true)
		_:
			# No older versions exist yet. An unknown version is passed through unchanged with a warning
			# so a forward save degrades to "neutral where unrecognised" rather than erroring.
			push_warning("MorphSet.migrate: unknown from_version %d; passing weights through." % from_version)
			return weights_in.duplicate(true)
