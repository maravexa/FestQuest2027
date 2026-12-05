## Shared crossing curb profiles and tactile finish for both Rochester streetscape builders.
## Distances are game dimensions. Sites come from the crossing builder, not GPS guesses.
extends RefCounted

const TEXTURE := preload("res://ff27/scripts/roads/rochester_tactile_paver.gdshader")
const LIP_M := 0.018
const BLEND_M := 1.55
const PAD_WIDTH_M := 1.4 # measured along the kerb
const PAD_DEPTH_M := 0.61
const STRIP_BIAS_M := 0.003
const CURB_JOIN_M := 0.025

static func range_for(near_m:float,far_m:float)->Vector2:
	var center := (near_m+far_m)*0.5
	return Vector2(center-PAD_WIDTH_M*0.5,center+PAD_WIDTH_M*0.5)

static func lip_at(s:float,plateau:Vector2,normal_lip:float)->float:
	var distance:=maxf(maxf(plateau.x-s,s-plateau.y),0.0)
	return lerpf(minf(normal_lip,LIP_M),normal_lip,smoothstep(0.0,BLEND_M,distance))

static func split(a:float,b:float,plateau:Vector2)->PackedFloat32Array:
	var ss:=PackedFloat32Array([a])
	for p:float in [plateau.x-BLEND_M,plateau.x-BLEND_M*.5,plateau.x,plateau.y,plateau.y+BLEND_M*.5,plateau.y+BLEND_M]:
		if p>a+.0005 and p<b-.0005:
			ss.append(p)
	ss.append(b)
	return ss

static func on_plateau(s:float,plateau:Vector2)->bool:
	return s>=plateau.x-0.0005 and s<=plateau.y+0.0005

static func pad(a:Vector3,outer_a:Vector3,b:Vector3,outer_b:Vector3)->PackedVector3Array:
	# Identical pavement plane but independent lightweight orange finish. Exact
	# shared geometry supplies collision; the dots are visual, not wheel bumps.
	var x := a+Vector3.UP*STRIP_BIAS_M
	var y := a.move_toward(outer_a,PAD_DEPTH_M)+Vector3.UP*STRIP_BIAS_M
	var u := b+Vector3.UP*STRIP_BIAS_M
	var v := b.move_toward(outer_b,PAD_DEPTH_M)+Vector3.UP*STRIP_BIAS_M
	return PackedVector3Array([x,y,v,u])

static func material()->ShaderMaterial:
	var m:=ShaderMaterial.new()
	m.shader=TEXTURE
	return m
