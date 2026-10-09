class_name ParticleColorMappings
extends Resource
## Core-authored visual defaults for named Particle Editor quick-palette entries.

## Keys are `<context>:<entry-id>` so alternate hosts can tune their own vocabulary without
## changing another game's shortcuts. Values are Colors serialized directly by ResourceSaver.
@export var colors: Dictionary = {}

## Optional ParticlePreset.Blend values stored separately so older color-only mappings remain valid.
@export var blend_modes: Dictionary = {}
