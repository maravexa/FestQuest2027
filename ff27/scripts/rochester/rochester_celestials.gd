## Rochester's scoped civil calendar, visual Sun/Moon and render-scaled lighting.
## Gameplay advances an offline ephemeris, never the user's wall clock.
extends RefCounted

const Ephemeris := preload("res://ff27/scripts/rochester/rochester_ephemeris.gd")
const SKY_SHADER := preload("res://ff27/shaders/rochester_celestial_sky.gdshader")
const MOON_DISK := preload("res://ff27/assets/rochester_celestials/moon_full_nasa_svs_5415.webp")
const STARS_LITE := "res://ff27/assets/rochester_celestials/deep_stars_svs4851_2k.jpg"
const STARS_HIGH := "res://ff27/assets/rochester_celestials/deep_stars_svs4851_8k.jpg"
const LATITUDE := 43.1566
const LONGITUDE := -77.6088
const FULL_DIRECT_Y := 0.052335956 # sin(3°)
const FULL_MOON_RENDER_ENERGY := 0.095 # display contrast budget, not calibrated physical lux
const NOMINAL_FULL_MAG := -12.74
# Leave enough margin for the soft limb to read at least five times wider.
const DISK_DIAMETER_MULTIPLIER := 5.6 # relative to the previous Rochester presentation

var active := false
var utc_seconds: float = Ephemeris.START_UTC
var has_calendar := false
var ephemeris := Ephemeris.new()
var sample: Dictionary = {}
var moon_direction := Vector3.DOWN
var sun_direction := Vector3.UP
var _env: Environment
var _original_sky: Sky
var _sky_material: ShaderMaterial
var _sun: DirectionalLight3D
var _original_sun_basis := Basis.IDENTITY
var _moon: DirectionalLight3D
var _star_tier := -1
var _high_pending := false
var _want_high := false
var _basis_tick := -1
var _range_warned := false


func bind(enabled: bool, sun: DirectionalLight3D, world_env: WorldEnvironment) -> void:
	_restore()
	active = enabled and ephemeris.load_data()
	if enabled and not active:
		push_error("Rochester: offline celestial ephemeris missing or invalid.")
	if not active:
		return
	has_calendar = true
	_sun = sun
	if is_instance_valid(_sun):
		_original_sun_basis = _sun.basis
		_moon = DirectionalLight3D.new()
		_moon.name = "RochesterMoonLight"
		_moon.light_color = Color(0.86, 0.91, 1.0)
		_moon.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
		_moon.light_energy = 0
		_moon.hide()
		_sun.get_parent().add_child(_moon)
	if not is_instance_valid(world_env) or world_env.environment == null or world_env.environment.sky == null:
		return
	_env = world_env.environment
	_original_sky = _env.sky
	var local_sky := _original_sky.duplicate() as Sky
	_sky_material = ShaderMaterial.new()
	_sky_material.shader = SKY_SHADER
	_sky_material.set_shader_parameter(&"lunar_disk", MOON_DISK)
	_star_tier = -1
	_basis_tick = -1
	local_sky.sky_material = _sky_material
	_env.sky = local_sky


func _restore() -> void:
	if _env and _original_sky:
		_env.sky = _original_sky
	if is_instance_valid(_sun):
		_sun.basis = _original_sun_basis
	if is_instance_valid(_moon):
		_moon.hide()
		# Hiding is immediate; defer tree mutation while a parent may be exiting.
		_moon.queue_free()
	_env = null
	_original_sky = null
	_want_high = false
	_sky_material = null
	_sun = null
	_moon = null


func reset_calendar() -> void:
	utc_seconds = Ephemeris.START_UTC
	_range_warned = false
	has_calendar = active


func set_utc(utc: float) -> bool:
	if not is_finite(utc) or utc < Ephemeris.START_UTC - 43200.0 or not ephemeris.load_data() or not ephemeris.supports(utc):
		return false
	utc_seconds = utc
	has_calendar = true
	return true


func advance(seconds: float) -> void:
	if not has_calendar:
		return
	if not set_utc(utc_seconds + seconds) and not _range_warned:
		_range_warned = true
		push_warning("Rochester: offline ephemeris range ended. Extend the dataset before advancing this calendar.")


## Stable 24-hour progression for existing growth/integration listeners.
## Use local_datetime() for civil display (EDT/EST skips/repeats one hour).
func progression_fraction() -> float:
	return fposmod(utc_seconds - 14400.0, Ephemeris.SECONDS_PER_DAY) / Ephemeris.SECONDS_PER_DAY


func set_local_fraction(fraction: float, next_occurrence: bool = false) -> bool:
	var current_offset := ephemeris.utc_offset(utc_seconds)
	var local_seconds := utc_seconds + current_offset
	var target := floorf(local_seconds / Ephemeris.SECONDS_PER_DAY) * Ephemeris.SECONDS_PER_DAY + fraction * Ephemeris.SECONDS_PER_DAY
	if next_occurrence and target <= local_seconds:
		target += Ephemeris.SECONDS_PER_DAY
	var utc := target - current_offset
	# Resolve the offset of the target too when a dev time jump crosses DST.
	utc = target - ephemeris.utc_offset(utc)
	return set_utc(utc)


func restore_legacy_fraction(fraction: float) -> void:
	utc_seconds = Ephemeris.START_UTC
	if active:
		var utc := Ephemeris.START_UTC - Ephemeris.SECONDS_PER_DAY*0.5 + fposmod(fraction,1.0)*Ephemeris.SECONDS_PER_DAY
		# The initial player's first calendar date is all of Aug 1, including a
		# saved clock value before noon. Brand-new games start at noon.
		if ephemeris.supports(utc):
			utc_seconds = utc
	has_calendar = active


func local_datetime() -> Dictionary:
	return ephemeris.local_stamp(utc_seconds)

## ISO local YYYY-MM-DDTHH:MM[:SS], interpreted at Rochester. Verify both
## candidate offsets by round trip; DST gaps and duplicated hours are rejected.
func set_local_datetime(value: String) -> bool:
	if value.length() != 16 and value.length() != 19:
		return false
	var pattern := RegEx.new()
	pattern.compile("^([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2})(?::([0-9]{2}))?$")
	var match_time := pattern.search(value)
	if match_time == null:
		return false
	var year := int(match_time.get_string(1))
	var month := int(match_time.get_string(2))
	var day := int(match_time.get_string(3))
	var hour := int(match_time.get_string(4))
	var minute := int(match_time.get_string(5))
	var second := int(match_time.get_string(6))
	if year < 2027 or year > 2037 or month < 1 or month > 12 or day < 1 or day > 31 or hour > 23 or minute > 59 or second > 59:
		return false
	var civil := Time.get_unix_time_from_datetime_dict({"year":year,"month":month,"day":day,"hour":hour,"minute":minute,"second":second})
	var round_trip := Time.get_datetime_dict_from_unix_time(civil)
	if round_trip.year != year or round_trip.month != month or round_trip.day != day:
		return false
	var edt := civil + 14400
	var est := civil + 18000
	var matches_edt := ephemeris.utc_offset(edt) == -14400
	var matches_est := ephemeris.utc_offset(est) == -18000
	return matches_edt != matches_est and set_utc(edt if matches_edt else est)


func update_sample() -> void:
	if not active:
		return
	sample = ephemeris.sample(utc_seconds)
	if not sample.is_empty():
		sun_direction = sample.sun
		moon_direction = sample.moon


## Reuse the artist's gradients, but tie dusk/twilight length to solar altitude
## instead of lighting the city by a hardcoded 18:00 clock in all seasons.
func profile_time() -> float:
	var elevation := rad_to_deg(asin(sun_direction.y))
	var distance := 0.25 + (0.25*smoothstep(0.0,38.0,elevation) if elevation >= 0.0
		else -0.25*smoothstep(0.0,18.0,-elevation))
	return distance if sun_direction.x >= 0.0 else fposmod(1.0-distance,1.0)


func phase_name() -> String:
	var y := sun_direction.y
	if y <= sin(deg_to_rad(-5.0)):
		return "night"
	if y >= sin(deg_to_rad(3.5)):
		return "day"
	return "dawn" if sun_direction.x >= 0.0 else "dusk"


func apply_sun(properties: Dictionary, shadow_quality: int, clouds: bool, haze: bool) -> void:
	if not active or sample.is_empty() or not is_instance_valid(_sun):
		return
	_sun.global_basis = Basis.looking_at(-sun_direction, Vector3.UP)
	_sun.light_color = properties.sun_color
	_sun.light_energy = float(properties.sun_energy)*smoothstep(0.00001,FULL_DIRECT_Y,sun_direction.y)
	if is_instance_valid(_moon):
		_moon.global_basis = Basis.looking_at(-moon_direction, Vector3.UP)
		# Astronomical magnitude already includes phase and distance. Don't apply
		# another phase/distance multiplier. Extinction is additional atmosphere.
		var rel_flux := minf(1.40,pow(10.0,0.4*(NOMINAL_FULL_MAG-float(sample.magnitude))))
		var horizon := smoothstep(0.0,sin(deg_to_rad(13.0)),moon_direction.y)
		var dark := 1.0 - smoothstep(sin(deg_to_rad(-13.0)),sin(deg_to_rad(-5.0)),sun_direction.y)
		var atmosphere := (0.67 if clouds else 1.0)*(0.71 if haze else 1.0)
		_moon.light_energy = FULL_MOON_RENDER_ENERGY*rel_flux*horizon*dark*atmosphere
		_moon.visible = _moon.light_energy >= 0.0001
	update_shadow_gate(shadow_quality)


## Artist's lunar illusion: angular radius grows toward the skyline. Physical direction,
## distance, phases and lighting energies deliberately never read this parameter.
static func disk_scale(altitude_y: float) -> float:
	return DISK_DIAMETER_MULTIPLIER * lerpf(2.05, 1.55, smoothstep(0.0, sin(deg_to_rad(22.0)), altitude_y))


## Local (east, up, south) to equatorial J2000 (RA=0, RA=6h, north pole).
## GMST rotates the sky at the Earth's sidereal rate; transpose of the IAU 1976
## J2000→date precession restores the source atlas epoch. UTC approximates UT1.
static func local_to_j2000(utc: float) -> Basis:
	var days := utc / 86400.0 - 10957.5  # Julian date minus 2451545.0
	var t := days / 36525.0
	var lst := deg_to_rad(fposmod(280.46061837 + 360.98564736629 * days
		+ 0.000387933 * t*t - t*t*t / 38710000.0 + LONGITUDE, 360.0))
	var lat := deg_to_rad(LATITUDE)
	var east := Vector3(-sin(lst), cos(lst), 0)
	var up := Vector3(cos(lat)*cos(lst), cos(lat)*sin(lst), sin(lat))
	var south := Vector3(sin(lat)*cos(lst), sin(lat)*sin(lst), -cos(lat))
	var zeta := deg_to_rad(t*(2306.2181 + t*(0.30188 + 0.017998*t))/3600.0)
	var z := deg_to_rad(t*(2306.2181 + t*(1.09468 + 0.018203*t))/3600.0)
	var theta := deg_to_rad(t*(2004.3109 - t*(0.42665 + 0.041833*t))/3600.0)
	var precession := Basis(Vector3.BACK,z)*Basis(Vector3.UP,-theta)*Basis(Vector3.BACK,zeta)
	return precession.transposed()*Basis(east,up,south)


func apply_sky(render_tier: int = 1) -> void:
	if not active or _sky_material == null or sample.is_empty():
		return
	_sky_material.set_shader_parameter(&"moon_direction", moon_direction)
	_sky_material.set_shader_parameter(&"sun_size", deg_to_rad(0.267)*disk_scale(sun_direction.y))
	_sky_material.set_shader_parameter(&"moon_size", asin(Ephemeris.MOON_RADIUS_KM/float(sample.distance_km))*disk_scale(moon_direction.y))
	_sky_material.set_shader_parameter(&"lunar_lit_fraction", float(sample.lit))
	# A new game starts at noon. Never decode or upload an atlas in that
	# time-to-interactive path, and never wait on the high texture at dusk.
	_want_high = render_tier >= 2 and not OS.has_feature("mobile")
	if sun_direction.y > 0.10:
		return
	var tick := floori(utc_seconds/2.0)
	if tick != _basis_tick:
		_basis_tick = tick
		_sky_material.set_shader_parameter(&"local_to_catalog", local_to_j2000(utc_seconds))
	if _star_tier < 0 or (not _want_high and _star_tier > 0):
		_sky_material.set_shader_parameter(&"catalog_stars", load(STARS_LITE))
		_sky_material.set_shader_parameter(&"catalog_ready", true)
		_star_tier = 0
	if _want_high and _star_tier == 0 and not _high_pending:
		_high_pending = ResourceLoader.load_threaded_request(STARS_HIGH, "Texture2D")==OK
	poll_star_atlas()


## Poll even when the dev pauses the game clock. Never take the blocking getter
## before LOADED. If a tier/map changed during loading, simply release it.
func poll_star_atlas() -> void:
	if not _high_pending:
		return
	var status := ResourceLoader.load_threaded_get_status(STARS_HIGH)
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return
	_high_pending = false
	if status != ResourceLoader.THREAD_LOAD_LOADED:
		return
	var high := ResourceLoader.load_threaded_get(STARS_HIGH) as Texture2D
	if high and _sky_material and _want_high and _star_tier==0:
		_sky_material.set_shader_parameter(&"catalog_stars", high)
		_star_tier = 1



func update_shadow_gate(shadow_quality: int) -> void:
	if not active:
		return
	if is_instance_valid(_sun):
		_sun.shadow_enabled = shadow_quality > 0 and _sun.light_energy > 0.00001 and sun_direction.y > 0.00001
	if is_instance_valid(_moon):
		_moon.shadow_enabled = shadow_quality > 0 and _moon.light_energy > 0.006 and moon_direction.y > 0.0
		_moon.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		_moon.directional_shadow_max_distance = 105.0 if shadow_quality > 1 else 70.0
		_moon.shadow_bias = 0.065
