## BuildLayout — an authored set of build-mode placements for the FF27 overworld.
##
## Produced in the Godot editor by BuildModeController's "Save to Core" button
## (which writes res://ff27/data/build_layout.tres via ResourceSaver) and committed
## so the placements ship with the game and are restored on startup. In an exported
## build res:// is read-only, so the player's own runtime placements are persisted
## to user:// instead and layered on top of this authored baseline.
class_name BuildLayout
extends Resource

@export var placements: Array[BuildPlacement] = []
