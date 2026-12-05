## Measured City of Rochester basemap pavement, with registered NYS Streets termini.
## Each record is [terminal XZ, trim along the stem, widest station XZ,
## distance to positive/negative tangent-normal pavement edges, front depth].
## These game controls are not a surveyed sidewalk inventory or highway standards.
extends RefCounted

const SITES := {
	"437616152": [Vector2(-2338.65,-6683.98), 19.0, Vector2(-2338.61,-6681.81), 13.07,11.39,12.91],
	"437612538": [Vector2(-1126.63,-8024.38), 15.0, Vector2(-1126.58,-8026.56), 10.28,8.52,9.63],
	"437608745": [Vector2(-379.91,-10746.37), 21.0, Vector2(-381.48,-10745.12), 11.71,12.06,12.12],
	"437629783": [Vector2(5850.52,-525.84), 18.0, Vector2(5851.91,-527.19), 10.38,13.69,10.98],
}
