extends RefCounted
## Automatic presentation profiles for the thirteen Original quanta factions.

const TRACER_BY_ELEMENT := {
	0: "iconic_elements_chroma_beam",
	1: "iconic_elements_entropy_beam",
	2: "iconic_elements_death_beam",
	3: "iconic_elements_gravity_beam",
	4: "iconic_elements_earth_beam",
	5: "iconic_elements_life_beam",
	6: "iconic_elements_flame_beam",
	7: "iconic_elements_frost_beam",
	8: "iconic_elements_light_beam",
	9: "iconic_elements_air_beam",
	10: "iconic_elements_time_beam",
	11: "iconic_elements_darkness_beam",
	12: "iconic_elements_aether_beam",
}

const IMPACT_BY_ELEMENT := {
	0: "iconic_elements_chroma_flux",
	1: "iconic_elements_entropy_vortex",
	2: "iconic_elements_death_wisps",
	3: "iconic_elements_gravity_implosion",
	4: "iconic_elements_earth_debris",
	5: "iconic_elements_life_bloom",
	6: "iconic_elements_flame_scatter",
	7: "iconic_elements_water_splash",
	8: "iconic_elements_light_radiance",
	9: "iconic_elements_air_gust",
	10: "iconic_elements_time_spiral",
	11: "iconic_elements_darkness_veil",
	12: "iconic_elements_aether_orbit",
}

static func tracer_for(element: int, authored: StringName = &"") -> StringName:
	return authored if authored != &"" else StringName(str(TRACER_BY_ELEMENT.get(element, "")))

static func impact_for(element: int, authored: StringName = &"") -> StringName:
	return authored if authored != &"" else StringName(str(IMPACT_BY_ELEMENT.get(element, "")))
