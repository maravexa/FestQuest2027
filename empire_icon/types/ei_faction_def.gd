## EIFactionDef — authored, editable definition for one Empire Icon playable faction (an S25 guild).
##
## Holds the faction's editor-tunable identity: its display name, an EMPIRE-ICON-LOCAL color override
## (so recoloring a faction here never touches the game-wide Constants.GUILD_FILL_COLORS used by card
## art / other layers), the building-art set code, and per-building name / 3D-model / 2D-profile-image
## overrides keyed by building id.
##
## Code-defaulted in EILibrary for this bootstrap (EILibrary._default_faction_def seeds every field
## from the existing constants), and promoted to an authored `.tres` the first time the Faction Editor
## saves it (EILibrary loads empire_icon/data/factions/<key>.tres when present, else the default), so
## the "delete empire_icon/ and the rest still works" invariant holds.
class_name EIFactionDef
extends Resource

## The guild this faction maps to (Constants.GuildFaction).
@export var faction: int = 0
## Player-facing faction name (e.g. "Imperial Legion").
@export var display_name: String = ""
## Empire-Icon-local PRIMARY fill color for this faction's units/buildings/perimeters. Defaults to the
## game-wide Constants.GUILD_FILL_COLORS value; editing it here only recolors Empire Icon. Painted onto a
## building GLB's PRIMARY material slot (the `Main` material, by convention) — see EIFactionPainter.
@export var fill_color: Color = Color(0.5, 0.5, 0.55)
## Empire-Icon-local SECONDARY/accent color, painted onto a building GLB's SECONDARY material slot
## (a `Secondary`/`Accent`/`Trim` material, by convention). Defaults to Constants.GUILD_ALT_COLORS.
@export var secondary_color: Color = Color(0.7, 0.7, 0.72)
## Empire-Icon-local edge/border color (defaults to Constants.GUILD_COLORS).
@export var edge_color: Color = Color(0.1, 0.1, 0.12)
## Building-art set code, "IL" or "TF" (which GLB family the faction-prefixed buildings draw from).
@export var art_code: String = "IL"

## Per-building display-name overrides keyed by building id String (e.g. {"camp": "Imperial Camp"}).
## Empty / missing entry → fall back to the EIBuildingDef's own display_name.
@export var building_names: Dictionary = {}
## Per-building 3D model path overrides keyed by building id String (a res:// .glb path). Empty /
## missing → fall back to EIBuildingDef.model_path, then the level-tiered convention.
@export var building_model_overrides: Dictionary = {}
## Per-building 2D profile-image path overrides keyed by building id String (a res:// .png path).
## When set, the HUD build button shows this image instead of the rendered 3D thumbnail.
@export var building_thumb_overrides: Dictionary = {}

## Authored research-tree items for this faction — the canonical Empire Icon tech tree (replacing the
## old gear-card-by-rarity grouping). Each EIResearchItem names the building + level it hangs off and
## the tunable buffs it grants. Authored in the Research Tree Editor and saved into this faction's
## .tres. Empty for the code-default faction (no authored research yet).
@export var research_items: Array[EIResearchItem] = []
