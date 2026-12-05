# Road finish contract: metres, not rectangles
Every source tile bakes one pavement shader binding. The road vertex UV is
(signed lateral metres, chain station metres); UV2 is (local half-width,
signed paint profile). Every triangle on a junction carries profile zero.
The underlying CC0 2.3 m asphalt scan uses world position so the pavement in a
junction does not suddenly switch textures. Its two filtered samples provide
fine aggregate and slow mottling. Lines do not need their own meshes, physics
bodies, depth bias or draw calls. Shoulders and pavement respond to scene light;
paint is not emissive. Renderer-aware mapping is required: treating Compatibility
source colors as linear previously crushed the aggregate nearly black.

**Design references, not claims about what is painted at a particular address:**
[FHWA MUTCD, revision 1, Part 3, §§3A.03–.04 and 3B](https://mutcd.fhwa.dot.gov/pdfs/11th_Editionr1/part3r1.pdf)
and [NYSDOT standard drawings, pavement markings](https://www.dot.ny.gov/main/business-center/engineering/specifications/busi-e-standards-usc/usc-repository/2026_9_stdsht_usc_book_4.pdf#page=70).
The broken lane separator uses a 3.048 m segment, 9.144 m gap; solid lane
lines are 120–150 mm wide. White separates same-direction lanes, yellow
opposing directions. Divided one-way freeway: yellow left edge and white
right edge in the direction of travel. The shader uses coverage-based
antialiasing; high-frequency dash cycles approach mean coverage in the distance.
NYS data supplies signed road names and one-way travel (FT/TF), not detailed
lane counts, curb-to-curb surveys, or actual passing restrictions. Two lanes per
imported freeway carriageway are a representative fit to this pack, not an
as-built inventory. Authored profiles can override the game defaults. Unmarked
local streets are not force-painted.

## Junctions, cut tiles and future region packs

Station remains continuous across tile splits, source ID changes and reversed
digitization for same-name degree-two chains. Coordinates are keyed to source
centimetres and grade. Forks, unrelated routes and disjoint grade layers never
inherit an arbitrary branch phase. A closed circuit has one anchor seam. Never
reset phase per rendered quad or per resident tile: this changes dashes as the
player drives and produces double stripes at boundaries.

Sidewalks use the actual road-edge samples and their miter extent. Concrete uses
an unjointed CC0 diffuse scan, road-local UV and 2.15 m transverse contraction
joints rather than a world-aligned paving grid. Per tile the standard ribbons
emit one combined walking mesh with a top collider and one curb mesh with no
blocking walls. The West Main ramp/corner footprints are an explicit local
specialization; generic curb returns attach only to accepted paired road
ports. Ambiguous mouths retain space instead of laying a curb across traffic.
Eligibility covers approximated core and eastern urban blocks, not a survey
of Rochester sidewalk presence, or all of Monroe County. For a surveyed
correction, extend the road attributes; do not add a one-off second overlapping
mesh at a showcase location. Document CC0 source and both physical scale and
source checksum in the [surface manifest](../../../ff27/assets/rochester_surfaces/SOURCES.md).

## Gates
`godot --headless --path . --script tools/verify_rochester_network_finishes.gd`
compares station values on the real 18,807-row pack, checks orientation,
reversed lane directions, paint overrides, and actual sidewalk geometry.
On the current pack: 436/436 two-leg freeway tile-boundary samples agree and
5,306 city rows pass the illustrative footway classifier. This is not 5,306
separately surveyed streets.

From an isolated graphical session, set FQ_CONTRACT_USER_ROOT to a writable
scratch directory, then use `godot --path . --resolution 1280x720 tools/verify_rochester_finish_raster.tscn`.
It renders the same material contract and verifies actual framebuffer pixels for
lane dash-on versus gap, yellow versus white, joint versus slab, and visible
asphalt/concrete aggregate variation. It is a material gate, not a substitute
for screenshots of whole routed streets or on-device frame pacing.

## Rochester city road markings
The shipping Rochester network resolves its existing segment IDs against
[NYS Streets](https://nysgeohub.ny.gov/arcgis/rest/services/Transportation/NYS_Streets/MapServer/5)
using the [NYS fields and class codes](https://gis.ny.gov/system/files/documents/2023/07/streets_data_dictionary.pdf).
`python3 tools/bake_rochester_city_markings.py` refreshes the compact offline
lookup without rebuilding terrain or road geometry. The Dec 4, 2026 pull
matched all 5,783 IDs. The game never queries New York State while running.

- Two-way named arterials use double yellow; wide one-way arterials use dashed
  white between same-direction lanes. Both omit freeway shoulder lines.
- The modeled wide two-way public neighborhood roads use thinner, more worn
  double yellow, without highway shoulder paint. Single-lane one-way locals
  stay unstriped. This is a visual design choice for game navigation, not
  observed striping or real-world traffic regulation.
- Actual FCC and owner fields exclude service roads, parking aisles, driveways,
  trails, private roads, and other off-street ways; unknown IDs fail closed.
  Ramps keep the separate one-way edge-line profile. Imported labels alone are
  insufficient: a paved driveway may look like a named street in the geometry.
- Junction polygons remain unmarked. City markings stop just before an accepted
  junction mouth and are pulled back further at untrimmed fallback junctions.
  This does not add stop bars or imply a yield/stop rule where none was modeled.
- Coverage in the currently bundled region: 1,293/1,293 nonsigned arterial
  source rows; 3,302/4,174 local source rows (the remaining 872 are one-way
  single-lane); 0/3,439 excluded rows painted. These are split mesh source rows,
  not a count of separately named streets. No extra mesh or collision instances.

## Sidewalk grade joins and detectable warnings

A sidewalk with a matching road-edge ribbon now owns the street-to-terrain
join. At grade, fill starts at the outer concrete edge instead of drawing a
second apron from the asphalt under the concrete. Closed or ambiguous corner
approaches taper curb height and width to the pavement over the last 1.3 m;
ordinary joined ends keep their shared section. Where there is no sidewalk
section, the existing asphalt bank remains. Grade-separated spans never get
an at-grade earthwork skirt.

The starting West Main/Fitzhugh junction and admitted marked signal crossings
use the same 1.40 × 0.61 m red-orange detectable-warning profile and material.
Sidewalk collision lowers to an 18 mm lip; the tactile material follows the
concrete 3 mm above it and carries no second collider. The 60 mm dot pitch
loses contrast as it approaches a pixel, avoiding a separate drawn mesh per
dome. Each loaded tile needs at most one additional mesh for network pads, with
the same streetlight shading as road paint.

The [City's S608-29 construction detail](https://www.cityofrochester.gov/departments/department-environmental-services-des/public-works-construction-details)
and the [NYSDOT sidewalk and curb ramp sheets](https://www.dot.ny.gov/main/business-center/engineering/cadd-info/drawings/standard-sheets-us/608)
are visual references, not a surveyed inventory or an accessibility
compliance claim. Where compiled crossing geometry or a compatible walk is
missing, no pad is invented. This corrects the duplicate street-edge apron;
it does not claim to straighten every legacy road seam, building overlap,
or unusual intersection.

`verify_rochester_network_finishes.gd` tests zero height at tapered ends and
all four matching vertices at a synthetic 256 m tile seam.
`verify_festquest_rochester_streetscape.tscn` loads the game as a player and
raycasts 40 sidewalk points, including the ramp lips.
`verify_rochester_curb_ramps.tscn` visits the arrival crossing and a second
streamed signal crossing, raycasts every rendered pad triangle onto its
physical sidewalk, and writes native reference photos to
`FQ_CONTRACT_USER_ROOT` when run against a real renderer.

At the arrival junction, the corner fan now uses the actual sidewalk ribbon's
beveled endpoints instead of inferring them from the old road mouth. The two
short grade faces join the underside of the corner to the pavement. The
procedural pilot lamp can slide along its concrete ribbon when its wide base
would overlap a tactile panel; the street blades and light pool follow the
same base. This leaves the city survey poles at their supplied coordinates.
The fixture test checks the actual mounted pole positions, not only a proposed
relocation.
The West Main signal assembly also slides its simulated mast and collider
along the walkway when they cross a pad. Signal heads still face their
original approaches and the stop locations and timing are untouched. The
runtime check waits for the built-out streetscene, then checks the four
distinct signal support positions separately from streetlight posts.
