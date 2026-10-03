## Authored IconsTD grid, appearance, economy and finite/endless wave policy.
class_name TDMapDef
extends Resource

@export var id: StringName
@export var display_name: String = ""
## Constants.Rarity — bounty-poster color + campaign gating order.
@export var tier: int = 0
@export var season: int = Constants.Season.S25
## Endless maps generate further waves after their optional opening table.
@export var endless: bool = false
## Campaign commander; empty uses the map's ordinary faction pool.
@export var opponent_id: StringName = &""

@export_group("Grid")
@export var cols: int = 14
@export var rows: int = 9
## Ordered cells the creep walks (entry → exit). Non-path cells are buildable tower squares.
@export var path: Array[Vector2i] = []

@export_group("Economy / waves")
## The guild this map's creeps are drawn from (a Constants.GuildFaction). -1 = any faction. Each
## campaign map locks to one guild so a level fields a single faction's roster end to end.
@export var creep_faction: int = -1
@export var base_hp: int = 20
## Essence the player starts a match with. 100 = exactly one tower (the first tower costs
## Constants.TD_TOWER_COST_BASE; each subsequent tower costs TOWER_COST_STEP more), so the opening
## move is to deploy a single tower.
@export var start_essence: int = 100
## Wave dictionaries (see TDLevelLibrary schema). Edited in the card/wave tooling, preserved here.
@export var waves: Array[Dictionary] = []

@export_group("Appearance")
## Map-wide default colors (alpha 0 = use the TDField built-in default). Per-cell overrides win.
@export var path_color: Color = Color(0, 0, 0, 0)
@export var tower_color: Color = Color(0, 0, 0, 0)
## Per-cell color overrides, keyed "x,y" → Color.
@export var cell_colors: Dictionary = {}
## Per-cell texture overrides, keyed "x,y" → res:// texture path String.
@export var cell_textures: Dictionary = {}
