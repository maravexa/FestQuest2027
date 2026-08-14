## EIMapType — the Empire Icon battlefield shapes, as an enum with no engine dependencies.
##
## This lives apart from EITerrain (which owns the mesh that realises each shape) for one reason:
## EILibrary tags every level with a map type, and ModLoader reaches EILibrary to register modded
## buildings, ships and factions — so a bare `EITerrain.MapType.ISLAND` in EILibrary made the whole
## terrain builder, and with it MeshInstance3D / SurfaceTool / StandardMaterial3D, resolve at PARSE
## time inside an autoload. The Icons TCG standalone runs on a `disable_3d=yes` engine template
## where that is a boot failure (see BuildProfile.has_3d).
##
## Naming a map shape is data, not geometry. Keeping the enum here lets the data half be referenced
## from anywhere while EITerrain stays behind the 3D seam.
class_name EIMapType
extends RefCounted

enum MapType { ISLAND, MEADOWS, ARCHIPELAGO, HIGHLANDS, FASTEST8 }
