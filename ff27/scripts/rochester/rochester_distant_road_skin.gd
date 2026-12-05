## Ground-draped overhead road albedo, not navigation or collision. Visible only
## on the existing low-detail terrain outside completed full-detail road tiles.
## Neither construction nor texture upload blocks initial player reveal.
extends RefCounted

const TILE := 256.0
const WIDTH_TILES := 72
const SOUTH_TILES := 24
const PIXELS_PER_TILE := 40
const PIXEL_M := TILE/PIXELS_PER_TILE


static func bake(roads: Dictionary,north_tiles: int) -> Dictionary:
	if north_tiles < 1 or north_tiles > 64:
		return {}
	var w:=WIDTH_TILES*PIXELS_PER_TILE
	var h:=(north_tiles+SOUTH_TILES)*PIXELS_PER_TILE
	var pixels:=PackedByteArray()
	pixels.resize(w*h)
	var origin:=Vector2(-WIDTH_TILES*0.5*TILE,-north_tiles*TILE)
	var segments:=0
	for batch: Array in roads.values():
		for row: Array in batch:
			# Decks are real structures: do not print the upper highway onto
			# ground beneath it. Water render occludes the albedo pass as well.
			if row.size()<10 or absf(float(row[4]))>0.07 or absf(float(row[5]))>0.07:
				continue
			var a:=(Vector2(float(row[0]),float(row[1]))-origin)/PIXEL_M
			var b:=(Vector2(float(row[2]),float(row[3]))-origin)/PIXEL_M
			var ray:=b-a
			var len_sq:=ray.length_squared()
			if not a.is_finite() or not b.is_finite() or len_sq<0.00001 or len_sq>10000:
				continue
			var radius:=clampf(float(row[6])/PIXEL_M,0.45,3.0)
			var alpha_edge:=radius+0.55
			var lx:=clampi(floori(minf(a.x,b.x)-alpha_edge),0,w-1)
			var hx:=clampi(ceili(maxf(a.x,b.x)+alpha_edge),0,w-1)
			var lz:=clampi(floori(minf(a.y,b.y)-alpha_edge),0,h-1)
			var hz:=clampi(ceili(maxf(a.y,b.y)+alpha_edge),0,h-1)
			for z in range(lz,hz+1):
				for x in range(lx,hx+1):
					var from:=Vector2(x+0.5,z+0.5)-a
					var t:=clampf(from.dot(ray)/len_sq,0.0,1.0)
					var distance:=(from-ray*t).length()
					var opacity:=roundi(255.0*clampf((alpha_edge-distance)/1.10,0.0,1.0))
					var i:=z*w+x
					if opacity>pixels[i]:
						pixels[i]=opacity
			segments+=1
	return {"width":w,"height":h,"pixels":pixels,"ribbons":segments}
