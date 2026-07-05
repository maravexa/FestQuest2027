## WaterConfig — the data-driven description of ONE map's water body, the reusable contract every FF27
## overworld map declares its sea/lake from. It is consumed by three cooperating pieces that all read
## this single resource so the drawn water, the swim/boat surface and the buoyancy stay in lockstep:
##   • OceanRenderer  — draws the surface (a camera-following plane + ocean.gdshader),
##   • OceanState     — owns the wave clock + rogue-wave scheduler, holds the ACTIVE config,
##   • WaterWaves     — the pure CPU wave function (mirrors the shader) the swim/boat queries sample.
##
## Two MODES (the design split the user asked for):
##   • LAKE  — a perfectly flat, still surface (no waves). amplitude is ignored.
##   • OCEAN — Gerstner-summed waves whose amplitude scales with local depth (calm shallows, heavy
##             deeps), plus occasional deep-water rogue swells.
##
## All heights/depths are in WORLD units. A map builds one of these (see IslandMap) and installs it via
## OceanState.set_active(); clearing it (OceanState.clear()) drops back to still water everywhere.
class_name WaterConfig
extends Resource

enum Mode { LAKE, OCEAN }

@export_group("Surface")
## LAKE = flat & still; OCEAN = depth-scaled waves + rogue swells.
@export var mode: Mode = Mode.LAKE
## World Y of the still water line — the plane sits here and waves displace around it.
@export var sea_level: float = 0.0

@export_group("Render plane")
## Side length of the camera-following surface plane (world units). Size it so its edge always sits
## deep in the fog for the map's render distance — past that the plane reads as a hard horizon line.
@export var plane_extent: float = 4000.0
## Plane mesh subdivisions per side (wave vertex resolution). plane_extent / subdivisions ≈ the wave
## vertex spacing; keep it a few metres for a readable swell without blowing the triangle budget.
@export var plane_subdivisions: int = 220
## Resolution (per side) of the CPU-baked depth field the shader reads for colour + wave amplitude.
## Coarse is fine — the crisp shoreline comes from the terrain occluding the plane, not this texture —
## and it keeps the rebake cheap (size² height samples): 64² = 4,096 vs 128² = 16,384, a 4× cut to the
## first-bake cost that gates the island's loading veil, with the low-frequency tint/foam bands intact.
@export var depth_tex_size: int = 64
## Max |water-column depth| the depth texture encodes (it stores depth into an 8-bit channel as
## depth/(2·range)+0.5, so it filters on any GPU). Set above the map's deepest seabed; values past it
## clamp (cosmetic only — they're all "deep" anyway).
@export var depth_encode_range: float = 90.0

@export_group("Depth tint")
## Colours by water-column depth: the near-shore shallows, the mid water, and the deep abyss. Alpha is
## the surface opacity at that depth (shallows clearer, deeps near-opaque).
@export var color_shallow: Color = Color(0.20, 0.62, 0.66, 0.60)
@export var color_mid: Color = Color(0.13, 0.43, 0.60, 0.80)
@export var color_deep: Color = Color(0.04, 0.16, 0.36, 0.92)
## A foam tint blended in right at the waterline (depth → 0).
@export var color_foam: Color = Color(0.85, 0.95, 1.0, 0.9)
## Y2K toon seafoam: a bright, cel-shaded foam ring quantised into hard steps hugging the waterline,
## layered over the softer shore foam. Colour, the depth band it fades over (tighter than foam_band for
## a crisp ring), the number of hard rings, and how much the churn field wobbles the ring edges.
@export var color_seafoam: Color = Color(0.90, 1.0, 1.0, 0.95)
@export var seafoam_band: float = 1.0
@export var seafoam_steps: int = 3
@export var seafoam_churn: float = 0.6
## Depth at which the colour reaches "shallow" / "deep" (also the wave-amplitude ramp bounds).
@export var shallow_depth: float = 2.5
@export var deep_depth: float = 30.0
## Depth by which the surface reaches (near) full opacity — usually SHALLOWER than deep_depth, so the
## shallows stay clear and readable but the deep water turns murky and hides the seabed at range. Pair
## with a high color_deep alpha (≈1.0) for the "murky deep ocean" look.
@export var murk_depth: float = 16.0
## Depth band over which the foam + the alpha fade in from the dry shore (kills a hard water rim). Wider
## = a broader foam ring that more reliably covers small water/shore gaps.
@export var foam_band: float = 1.2
## Spatial frequency of the animated shore-foam churn pattern (higher = smaller foam blotches).
@export var foam_scale: float = 0.25
## How fast the shore foam churns (multiplies the wave clock; 0 = a static foam band).
@export var foam_scroll_speed: float = 0.6

@export_group("Waves (OCEAN mode)")
## Base (deep-water) wave amplitude — the vertical half-range of the swell, scaled down toward shore.
@export var wave_amplitude: float = 1.1
## Base wavelength of the dominant swell (world units between crests).
@export var wave_length: float = 60.0
## Wave clock multiplier — how fast the swell rolls (higher = quicker).
@export var wave_speed: float = 0.85
## At full depth the wavelength is multiplied by this (longer, broader deep-ocean rollers).
@export var deep_wave_length_mult: float = 2.2
## At full depth the wave clock is multiplied by this (< 1 = deep swells roll in SLOWER — big and slow).
@export var deep_wave_speed_mult: float = 0.55

@export_group("Rogue waves (deep OCEAN only)")
## Per scheduling tick (OceanState.ROGUE_TICK seconds), the chance a rogue swell spawns near the player.
@export var rogue_chance: float = 0.12
## Peak amplitude of a rogue swell — authored to roughly the height of a galleon's hull.
@export var rogue_amplitude: float = 6.5
## Radius of the rogue swell's gaussian envelope (world units).
@export var rogue_radius: float = 70.0
## A rogue only spawns where the water is at least this deep (so they stay out in the open ocean).
@export var rogue_min_depth: float = 28.0
## How long one rogue swell lives (seconds) — it eases up to peak and back down over this span.
@export var rogue_lifetime: float = 7.0


## True when this body should display + simulate rolling waves.
func is_ocean() -> bool:
	return mode == Mode.OCEAN


## The depth-scaled wave-amplitude factor (0 at/under the shallow bound → 1 at/over the deep bound).
## Mirrored exactly by ocean.gdshader's amp_scale, so the buoyant surface matches the drawn one.
func amp_scale_for_depth(depth: float) -> float:
	return clampf((depth - shallow_depth) / maxf(deep_depth - shallow_depth, 0.001), 0.0, 1.0)
