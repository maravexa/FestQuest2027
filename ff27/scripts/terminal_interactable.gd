class_name TerminalInteractable
extends Interactable

## Base class for all terminal-type interactables (card tables, crafting benches, etc.)

@export var terminal_type: String = "generic"
@export var guild_affiliation: ZoneData.Guild = ZoneData.Guild.SHADOW_LEGION
