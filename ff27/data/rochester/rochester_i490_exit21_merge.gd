## NYS 2023 aerial: WB I-490 entry into NB NY-590. The pavement begins
## sharing the outer lane before the cartographic graph join at the north.
## Use the existing grade-aware motorway fork, not two independent strips.
extends RefCounted

const AXIS := Vector2(.62,-.7846018)
const MOUTH := 2655.6053
const SITE := {
	"id":"i490_exit21_ny590_nb",
	"main_route":"S-590",
	"tiles":Rect2i(21,3,2,2),
	"axis":AXIS,
	"direction":1.0,
	"shared_side":1.0,
	"main_ids":["437634776","437634544","437634481"],
	"ramp_ids":["437634996"],
	"join":Vector2(5717.88,1071.07),
	"mouth":MOUTH,
	"main_control":[Vector2(5703.29,1087.75),Vector2(5676.48,1112.83)],
	# The physical mouth crosses this source span before the next survey knot.
	# Extrapolating the next span here introduced a visible 0.91 m shoulder notch.
	"ramp_control":[Vector2(5656.81,1144.14),Vector2(5692.99,1108.11)],
	"through":3,
	"far_lanes":4,
	"lane_m":2.7432,
	"aux_lane_m":3.45,
	"aux_shoulder_m":1.8,
	"normal_shoulder_m":2.1,
	"inventory":19973,
	"stations":[[2607.0,-1.0,1.0,0.0],[2631.0,-1.0,1.0,1.0],[MOUTH,-1.0,1.0,1.0],
		[2668.0,2.0,1.0,1.0],[2688.0,.35,1.0,1.0],[2704.7222,0.0,1.0,1.0],
		[2725.9485,0.0,1.0,1.0],[2750.0771,0.0,1.0,0.0]],
	"paint_shift":[[2607.0,0.0],[2750.0771,0.0]],
	"preserve_reference":true,
}
