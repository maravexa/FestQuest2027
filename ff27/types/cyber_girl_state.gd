## CyberGirlState — persisted state of the CyberGIRL / GameLayerMgr.
class_name CyberGirlState
extends Resource

@export_group("Decryption")
## Current decryption level: 1=Common, 2=Odd, 3=Rare, 4=Exotic.
@export var decryption_level: int = 1

@export_group("Layer")
## Name of the layer currently active when the game was saved.
@export var active_layer_name: String = ""
