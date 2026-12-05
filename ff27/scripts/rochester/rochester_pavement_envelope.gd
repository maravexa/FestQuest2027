## Read-only centimetre upper bounds baked from the *actual* crowned road and
## junction faces for each supported terrain grid. No Godot SceneTree objects;
## ~4 MB uncompressed, one selected tier, shared by render/physics and audit.
extends RefCounted
const PATH:="res://ff27/data/rochester/rochester-pavement-seat-%d.bin.gz"
const GIS:="e944778ee6580132cf23763d758cae1265e2b85d0d08d4661e493f68912fabfa"
var _authored:Dictionary={}
var _bytes:=PackedByteArray()
var _tiles:Dictionary={}
func load_tier(q:int,base_hash:String)->bool:
	if base_hash!=GIS or q<0 or q>2:return false
	var data:=FileAccess.get_file_as_bytes(PATH%q).decompress_dynamic(12*1024*1024,FileAccess.COMPRESSION_GZIP)
	if data.size()<14 or data.decode_u32(0)!=0x45435146 or data.decode_u16(4)!=1 or data.decode_u16(6)!=q:return false
	var tiles:Dictionary={}
	var off:=8
	while off+6<=data.size():
		var tile:=Vector2i(data.decode_s16(off),data.decode_s16(off+2))
		var n:=data.decode_u16(off+4)
		if n not in [16,32,64,128] or tiles.has(tile):return false
		off+=6
		tiles[tile]=Vector2i(off,n)
		off+=2*(n+1)*(n+1)
	if off!=data.size() or tiles.is_empty():return false
	_bytes=data;_tiles=tiles
	return true
func cap_grid(point:Vector2i,h:float)->float:
	# point in 2m lattice indices, not metres. Boundaries exported identically
	# from either tile; intermediate vertices of a mixed edge interpolate the
	# capped coarse endpoints in TerrainGrade, exactly as the renderer does.
	if not _authored.is_empty():h=minf(h,float(_authored.get(point,INF)))
	var t:=Vector2i(point.x>>7,point.y>>7)
	var ref_:Vector2i=_tiles.get(t,Vector2i.ZERO)
	if ref_.y==0:return h
	var stride:=128/ref_.y
	var x:=point.x&127
	var z:=point.y&127
	if x%stride!=0 or z%stride!=0:return h
	var cm:=_bytes.decode_u16(ref_.x+2*((z/stride)*(ref_.y+1)+x/stride))
	return minf(h,cm*.01) if cm!=65535 else h

## Small authored edits (today, the four West Main arms) are cut on top of the
## immutable imported bake; they do not need a new full-city pack. Intersect
## actual polygons with the terrain grid, reserving the lower of nearby decks.
func add_authored_face(a:Vector3,b:Vector3,c:Vector3,divisions:Callable)->void:
	var poly:=PackedVector2Array([Vector2(a.x,a.z),Vector2(b.x,b.z),Vector2(c.x,c.z)])
	if absf((poly[1]-poly[0]).cross(poly[2]-poly[0]))<.00001:return
	var lo:=poly[0].min(poly[1]).min(poly[2])
	var hi:=poly[0].max(poly[1]).max(poly[2])
	var ceiling:=minf(a.y,minf(b.y,c.y))-.065
	for tz:int in range(floori(lo.y/256),floori(hi.y/256)+1):
		for tx:int in range(floori(lo.x/256),floori(hi.x/256)+1):
			var tile:=Vector2i(tx,tz);var n:=int(divisions.call(tile));var s:=256/n
			var start:=tile*256
			var min_i:Vector2i=Vector2i(((lo-Vector2(start))/float(s)).floor()).clamp(Vector2i.ZERO,Vector2i.ONE*(n-1))
			var max_i:Vector2i=Vector2i(((hi-Vector2(start))/float(s)).floor()).clamp(Vector2i.ZERO,Vector2i.ONE*(n-1))
			for z:int in range(min_i.y,max_i.y+1):
				for x:int in range(min_i.x,max_i.x+1):
					var p:=start+Vector2i(x,z)*s
					var rect:=PackedVector2Array([Vector2(p),Vector2(p+Vector2i(s,0)),Vector2(p+Vector2i(s,s)),Vector2(p+Vector2i(0,s))])
					if Geometry2D.intersect_polygons(poly,rect).is_empty():continue
					for v:Vector2 in rect:
						var at:=Vector2i(v)/2
						_authored[at]=minf(float(_authored.get(at,INF)),ceiling)
						# Coarse seam endpoints constrain the rendered intermediate vertex.
						for dir:Vector2i in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
							var axis:=0 if dir.x!=0 else 1
							var on_edge:=int(v[axis])==start[axis]+(256 if dir[axis]>0 else 0)
							if not on_edge:continue
							var coarse:=128/int(divisions.call(tile+dir))
							var other:=1-axis
							if coarse<=s/2 or posmod(at[other],coarse)==0:continue
							var left:=at
							left[other]-=posmod(left[other],coarse)
							var right:=left;right[other]+=coarse
							for edge:Vector2i in [left,right]:
								_authored[edge]=minf(float(_authored.get(edge,INF)),ceiling)
