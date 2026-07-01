## ElementPalette — the element half of the unified "palette × shape" projectile vocabulary.
##
## Turns an ElementType into a small particle-look bundle: a primary colour (ALWAYS read from
## Constants.ELEMENT_COLORS — the single authoritative element-colour source; this class never
## redefines it), a complementary accent colour so the effect reads on the toon-shaded world, a
## motion hint that drives particle direction/gravity/lifetime, and a few tuning defaults. Shared by
## every layer's projectiles/impacts (ImpactBurst, ProjectileFx3D, the 2D AttackArrowsOverlay).
##
## Palettes are built once per element and cached for the session (pure data, cheap RefCounted).
class_name ElementPalette
extends RefCounted

## How this element's particles move — consumed by ImpactBurst / ProjectileFx3D to pick a direction,
## gravity and velocity profile without every call site re-deriving it.
enum Motion {
	RISE,     ## flame licking upward (fire)
	FLICKER,  ## fast erratic sparks (storm/lightning)
	DRIFT,    ## slow falling shards (frost/snow)
	SWIRL,    ## outward-curling energy (magic / hex)
	SMOKE,    ## slow rising haze (poison)
	GLOW,     ## gentle rising motes (heal)
	MIST,     ## low hanging spray (sanguine / blood)
	DUST,     ## outward puff, settles (physical impact)
	SPARK,    ## sharp metallic sparks (shred)
}

var primary: Color = Color(0.69, 0.60, 0.50)  ## from Constants.ELEMENT_COLORS[element]
var accent: Color = Color.WHITE               ## secondary tint so the look reads
var motion: int = Motion.DUST
var glow_energy: float = 1.8                   ## emission_energy_multiplier for cores/particles
var amount: int = 14                           ## default particle count (before density scaling)
var lifetime: float = 0.5                      ## default particle lifetime (s)
var spread: float = 30.0                       ## default emission cone half-angle (deg)

static var _cache: Dictionary = {}  # element int → ElementPalette

## Returns the cached palette for an ElementType. The primary colour is always taken from
## Constants.ELEMENT_COLORS; only the accent/motion/tuning are element-specific here.
static func for_element(element: int) -> ElementPalette:
	if _cache.has(element):
		return _cache[element]
	var p: ElementPalette = ElementPalette.new()
	p.primary = Constants.ELEMENT_COLORS.get(element, Color(0.69, 0.60, 0.50))
	match element:
		Constants.ElementType.FIRE:
			p.accent = Color(1.0, 0.85, 0.25); p.motion = Motion.RISE
			p.glow_energy = 2.4; p.amount = 18; p.lifetime = 0.5; p.spread = 25.0
		Constants.ElementType.STORM:
			p.accent = Color(1.0, 1.0, 0.85); p.motion = Motion.FLICKER
			p.glow_energy = 2.6; p.amount = 14; p.lifetime = 0.32; p.spread = 42.0
		Constants.ElementType.FROST:
			p.accent = Color(0.92, 0.98, 1.0); p.motion = Motion.DRIFT
			p.glow_energy = 1.8; p.amount = 16; p.lifetime = 0.75; p.spread = 38.0
		Constants.ElementType.POISON:
			# ELEMENT_COLORS.POISON is black; the sickly-green accent makes the smoke read.
			p.accent = Color(0.35, 0.8, 0.15); p.motion = Motion.SMOKE
			p.glow_energy = 1.4; p.amount = 16; p.lifetime = 0.7; p.spread = 45.0
		Constants.ElementType.MAGIC:
			p.accent = Color(0.35, 0.45, 1.0); p.motion = Motion.SWIRL
			p.glow_energy = 2.2; p.amount = 16; p.lifetime = 0.55; p.spread = 30.0
		Constants.ElementType.HEAL:
			p.accent = Color(0.7, 1.0, 0.7); p.motion = Motion.GLOW
			p.glow_energy = 2.0; p.amount = 14; p.lifetime = 0.8; p.spread = 30.0
		Constants.ElementType.SANGUINE:
			p.accent = Color(0.8, 0.1, 0.2); p.motion = Motion.MIST
			p.glow_energy = 1.6; p.amount = 16; p.lifetime = 0.7; p.spread = 40.0
		Constants.ElementType.HEX:
			# ELEMENT_COLORS.HEX is blue; the purple accent carries the "hex" mood.
			p.accent = Color(0.6, 0.2, 0.9); p.motion = Motion.SWIRL
			p.glow_energy = 2.0; p.amount = 16; p.lifetime = 0.55; p.spread = 30.0
		Constants.ElementType.SHRED:
			p.accent = Color(0.78, 0.78, 0.82); p.motion = Motion.SPARK
			p.glow_energy = 1.8; p.amount = 12; p.lifetime = 0.3; p.spread = 50.0
		_:  # PHYSICAL and any future default
			p.accent = Color(0.82, 0.77, 0.70); p.motion = Motion.DUST
			p.glow_energy = 0.9; p.amount = 10; p.lifetime = 0.35; p.spread = 50.0
	_cache[element] = p
	return p

## The visible core/glow colour for this element: its authoritative primary, unless that is too dark
## to read as a glowing core (e.g. POISON is black) — then the accent stands in. Used by projectile
## cores and glow lights.
func core_color() -> Color:
	var lum: float = 0.299 * primary.r + 0.587 * primary.g + 0.114 * primary.b
	return primary if lum >= 0.16 else accent

## Convenience: a 0.5 / 1.0 / 1.5 particle-count multiplier from a mini-game's "Particle Density"
## (or "Projectile Effects") video setting. Callers with a game context pass their game key; the
## VFX helpers accept the result as their `density` argument. Falls back to 1.0 when the setting
## (or the MiniGameSettings autoload) is unavailable — the effect still plays at nominal count.
static func density_scale(game: StringName, key: StringName = &"particle_density") -> float:
	var loop: MainLoop = Engine.get_main_loop()
	if loop == null:
		return 1.0
	var root: Node = (loop as SceneTree).root if loop is SceneTree else null
	if root == null:
		return 1.0
	var mgs: Node = root.get_node_or_null("MiniGameSettings")
	if mgs == null or not mgs.has_method("video_index"):
		return 1.0
	match int(mgs.video_index(game, key)):
		0: return 0.5
		2: return 1.5
		_: return 1.0
