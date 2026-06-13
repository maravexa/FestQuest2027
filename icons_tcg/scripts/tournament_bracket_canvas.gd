## TournamentBracketCanvas — the surface a TournamentBracketView draws its bracket on. Match-node
## panels are added as children at absolute positions; this node draws the connector lines between
## them. The owning view sizes it to the bracket's natural extent and uniformly scales it to fill the
## screen. Pure presentation: the view computes the polylines and assigns them to `lines`, then calls
## queue_redraw().
class_name TournamentBracketCanvas
extends Control

## Each entry: { "points": PackedVector2Array, "color": Color, "width": float }
var lines: Array = []

func _draw() -> void:
	for line: Dictionary in lines:
		var points: PackedVector2Array = line.get("points", PackedVector2Array())
		if points.size() < 2:
			continue
		draw_polyline(points, line.get("color", Color.WHITE), float(line.get("width", 2.0)), true)
