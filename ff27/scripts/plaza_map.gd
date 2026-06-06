## PlazaMap — a second overworld map used to exercise MapRouter.load_map(). It reuses the
## festival's TerrainGenerator + WorldBuilder but supplies a recoloured MapDefinition, built in
## code from the default layout, so the swapped-in world reads as unmistakably different (teal
## ground) while keeping the exact terrain shape — and therefore valid spawn heights.
class_name PlazaMap
extends OverworldMap


func _enter_tree() -> void:
	# Build the definition before OverworldMap registers us, so MapContext.active_map_def
	# resolves to it. Done here (not _init) so the scene's exported map_id/display_name are set.
	if definition == null:
		definition = _build_definition()
	super._enter_tree()


func _build_definition() -> MapDefinition:
	var def: MapDefinition = ZoneData.build_default_definition()
	def.map_id = map_id
	def.display_name = display_name
	# Recolour every cell to a cool teal; elevations are left untouched so the terrain shape
	# (and the authored spawn heights) stay valid.
	for cell_id: int in def.cells:
		def.cells[cell_id]["color"] = Color(0.12, 0.5, 0.62)
	return def
