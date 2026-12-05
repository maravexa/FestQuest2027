// overworld_sky.gdshader — the FF27 overworld skybox.
//
// A single Sky shader that DayNightCycle drives across the day: a top→horizon→ground gradient, a
// glowing SUN disk (where the DirectionalLight3D points) and an opposing full-MOON disk, a night
// STAR field, and two OPT-IN layers that the pause menu's Video panel toggles:
//   • Volumetric Clouds — layered fbm cloud cover (cumulus + stratus) replacing the low-poly puffs.
//   • Volumetric Fog    — a horizon haze band that melts the low sky into the fog colour, so the sea
//                         (which the depth fog already fades at distance) and the sky blur together.
//
// Everything is rendered at infinity in the skybox (no follow-camera geometry). The cheap base
// (gradient + sun + moon) always runs; the expensive bits (stars, clouds, haze) are each gated
// behind a uniform AND skipped in the radiance (cubemap) pass, so the default look stays within the
// integrated-GPU budget and the two Video toggles are the only things that add cost. GL3.3-safe.

render_mode use_debanding;

// ── Sky gradient ──
uniform vec3 sky_top_color : source_color = vec3(0.30, 0.50, 0.90);
uniform vec3 sky_horizon_color : source_color = vec3(0.70, 0.75, 0.80);
uniform vec3 ground_color : source_color = vec3(0.28, 0.30, 0.32);
uniform float gradient_curve = 0.35;   // <1 pushes the horizon band up; higher = more top colour

// ── Sun (direction points TOWARD the sun; DayNightCycle feeds the light's +Z basis) ──
uniform vec3 sun_direction = vec3(0.0, 0.7, 0.7);
uniform vec3 sun_color : source_color = vec3(1.0, 0.95, 0.80);
uniform float sun_brightness = 1.3;
uniform float sun_size = 0.03;         // angular radius (radians) of the disk

// ── Moon (full-moon disk on the opposite side of the sky) ──
uniform vec3 moon_direction = vec3(0.0, -0.7, -0.7);
uniform vec3 moon_color : source_color = vec3(0.90, 0.93, 1.0);
uniform float moon_brightness = 1.0;
uniform float moon_size = 0.03;
#ifdef ROCHESTER_CELESTIALS
uniform sampler2D catalog_stars : source_color, filter_linear_mipmap, repeat_enable;
uniform mat3 local_to_catalog;
uniform bool catalog_ready = false;
uniform sampler2D lunar_disk : source_color, filter_linear, repeat_disable;
uniform float lunar_lit_fraction : hint_range(0.0, 1.0) = 1.0;
#endif

// ── Stars (night only; DayNightCycle fades star_intensity in as the sun drops) ──
uniform float star_intensity = 0.0;

// ── Volumetric Fog toggle → horizon haze band ──
uniform vec3 haze_color : source_color = vec3(0.75, 0.70, 0.60);
uniform float haze_strength = 0.0;     // 0 = off

// ── Volumetric Clouds toggle → layered fbm cover ──
uniform float cloud_amount = 0.0;      // 0 = off (low-poly SkyClouds puffs are used instead)
uniform vec3 cloud_color : source_color = vec3(1.0, 1.0, 1.0);
uniform vec3 cloud_dark : source_color = vec3(0.45, 0.50, 0.60);
uniform float cloud_speed = 0.006;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 345.45));
	p += dot(p, p + 34.345);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		v += a * vnoise(p);
		p *= 2.02;
		a *= 0.5;
	}
	return v;
}

// Sparse star field: stereographic projection of the upper hemisphere into cells, one candidate
// star per cell, kept only above a hash threshold. Cheap (a few hashes) and stable per direction.
float star_field(vec3 dir) {
	vec2 uv = dir.xz / (dir.y + 1.0) * 100.0;
	vec2 cell = floor(uv);
	vec2 f = fract(uv);
	float present = step(0.965, hash21(cell * 1.7));
	vec2 pos = vec2(hash21(cell + 5.1), hash21(cell + 9.3));
	float d = distance(f, pos);
	float bright = present * smoothstep(0.09, 0.0, d);
	bright *= 0.4 + 0.6 * hash21(cell + 2.3);   // per-star brightness variation
	return bright;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float up = dir.y;

	// Base gradient: sky above the horizon, ground below, softly blended at the seam.
	float above = smoothstep(-0.02, 0.04, up);
	vec3 grad = mix(sky_horizon_color, sky_top_color, pow(clamp(up, 0.0, 1.0), gradient_curve));
	vec3 col = mix(ground_color, grad, above);

	// Stars (night). Skipped in the radiance pass — ambient doesn't need them.
	if (star_intensity > 0.001 && up > 0.0 && !AT_CUBEMAP_PASS) {
		#ifdef ROCHESTER_CELESTIALS
		vec3 eq = normalize(local_to_catalog * dir);
		float ra = atan(eq.y, abs(eq.x) > 0.0000001 ? eq.x : 0.0000001);
		float dec = asin(clamp(eq.z, -1.0, 1.0));
		vec2 atlas_uv = vec2(0.5 - ra/TAU, 0.5 - dec/PI);
		// Differentiate the direction, not the wrapped RA: no dark mip seam
		// at 12h. Clamp declination against pole wrap in vertical sampling.
		float xy2 = max(dot(eq.xy, eq.xy), 0.000001);
		vec3 du = vec3(eq.y, -eq.x, 0.0)/(TAU*xy2);
		vec3 dv = vec3(0.0, 0.0, -1.0)/(PI*sqrt(xy2));
		vec3 dx = dFdx(eq), dy = dFdy(eq);
		float half_row = 0.5/float(textureSize(catalog_stars,0).y);
		atlas_uv.y = clamp(atlas_uv.y,half_row,1.0-half_row);
		vec3 stars = textureGrad(catalog_stars,atlas_uv,vec2(dot(du,dx),dot(dv,dx)),vec2(dot(du,dy),dot(dv,dy))).rgb;
		// Low-light vision has little color sensitivity. Suppress the chroma
		// noise of faint compressed pixels; preserve bright stars' native color.
		float stellar_luma = dot(stars, vec3(0.2126,0.7152,0.0722));
		stars = mix(vec3(stellar_luma), stars, smoothstep(0.018,0.23,stellar_luma));
		col += float(catalog_ready) * 2.4 * stars * star_intensity * smoothstep(0.0,0.16,up);
#else
		col += vec3(star_field(dir)) * star_intensity * above;
#endif
	}

#ifdef ROCHESTER_CELESTIALS
	// The visible horizon clips the disks; a sun below it can still color the
	// atmosphere, but the map's direct light / shadow gate is independent.
	vec3 solar = normalize(sun_direction);
	vec3 lunar = normalize(moon_direction);
	float sd = dot(dir, solar);
	float md = dot(dir, lunar);
	float sky_mask = smoothstep(-0.001, 0.004, up);
	float twilight = smoothstep(-0.15, 0.025, solar.y);
	float sun_glare = pow(max(sd, 0.0), 200.0) * 0.34 + pow(max(sd, 0.0), 13.0) * 0.20;
	col += sun_color * sun_brightness * sun_glare * twilight * sky_mask;

	if (!AT_CUBEMAP_PASS && up > -0.001) {
		// Use chord length rather than acos: stable at the center of a small disk.
		float solar_radius = length(dir - solar);
		float solar_chord = 2.0 * sin(sun_size * 0.5);
		float aa = max(fwidth(solar_radius) * 0.65, 0.0001);
		float sun_disk = 1.0 - smoothstep(solar_chord - aa, solar_chord + aa, solar_radius);
		float warm = exp(-max(solar.y, 0.0) * 18.0);
		vec3 solar_color = mix(vec3(1.0, 0.98, 0.92), vec3(1.0, 0.48, 0.15), warm);
		float limb = sqrt(max(0.0, 1.0 - pow(solar_radius / max(solar_chord, 0.0001), 2.0)));
		col += solar_color * sun_disk * sky_mask * (1.25 + 0.50 * limb);
		// Actual lunar angular diameter from range. The near-side texture remains
		// intact, but shade its spherical normals with the Sun-facing terminator.
		if (md > cos(moon_size * 1.28) && lunar.y > -0.011) {
			vec3 right = normalize(cross(lunar, vec3(0.0, 1.0, 0.0)));
			vec3 vertical = cross(right, lunar);
			vec2 offset = vec2(dot(dir, right), dot(dir, vertical)) / sin(moon_size);
			float radial = length(offset);
			vec2 uv = vec2(0.5) + offset * vec2(0.5, -0.5);
			float edge = 1.0 - smoothstep(0.939, 1.045, radial);
			float lunar_haze = smoothstep(-0.004, 0.08, lunar.y);
			vec3 albedo = textureLod(lunar_disk, uv, 0.0).rgb;
			// Horizons gives illuminated fraction. Its phase cosine sets the
			// component toward the viewer; projected Sun gives the limb angle.
			float facing = 2.0*lunar_lit_fraction - 1.0;
			vec2 projected = vec2(dot(solar,right),dot(solar,vertical));
			vec2 toward_sun = projected / max(0.00001,length(projected));
			vec3 incident = vec3(toward_sun*sqrt(max(0.0,1.0-facing*facing)),facing);
			vec3 surface = vec3(offset,sqrt(max(0.0,1.0-dot(offset,offset))));
			float weighted = dot(incident,surface);
			float lit_mask = smoothstep(-0.035,0.03,weighted);
			float sunlit = pow(max(0.0,weighted),0.30);
			float daylight = smoothstep(-0.075,0.15,solar.y);
			vec3 near_side = albedo*mix(vec3(0.56,0.58,0.60),vec3(0.75,0.80,0.91),1.0-daylight);
			float coverage = edge*sky_mask*lunar_haze*lit_mask;
			// Air in front of the Moon remains luminous in daytime. Add the
			// surface's reflected light through that column; don't subtract sky
			// brightness and turn a daylight crescent into a gray silhouette.
			col = mix(col,near_side*(0.58+0.42*sunlit),coverage*(1.0-daylight));
			col += near_side*(0.24+0.26*sunlit)*coverage*daylight;
		}
	}
#else
	// Full moon: bright disk + a faint halo + slight limb brightening for a "full" read.
	float md = dot(dir, normalize(moon_direction));
	float moon_cos = cos(moon_size);
	float moon_disk = smoothstep(moon_cos - 0.0015, moon_cos + 0.0008, md);
	float moon_limb = smoothstep(moon_cos, 1.0, md);
	float moon_halo = pow(max(md, 0.0), 350.0) * 0.35;
	vec3 moon_rgb = moon_color * (0.75 + 0.25 * moon_limb);
	col += moon_rgb * moon_brightness * (moon_disk + moon_halo);

	// Sun: bright disk + a tight halo and a wide soft glow. Drawn after the moon so it dominates.
	float sd = dot(dir, normalize(sun_direction));
	float sun_cos = cos(sun_size);
	float sun_disk = smoothstep(sun_cos - 0.0015, sun_cos + 0.0008, sd);
	float sun_halo = pow(max(sd, 0.0), 250.0) * 0.6 + pow(max(sd, 0.0), 12.0) * 0.06;
	col += sun_color * sun_brightness * (sun_disk * 1.4 + sun_halo);

#endif

	// Volumetric clouds (opt-in). Two fbm layers — chunky low cumulus + wispy high stratus — for
	// tropical ocean cover, faded out toward the horizon so they don't stack into a wall.
	if (cloud_amount > 0.001 && up > 0.03 && !AT_CUBEMAP_PASS) {
		vec2 base = dir.xz / max(up, 0.06);
		float drift = TIME * cloud_speed;
		float low = fbm(base * 0.9 + vec2(drift, drift * 0.6));
		float lo = smoothstep(1.0 - cloud_amount, 1.0 - cloud_amount * 0.35, low);
		float high = fbm(base * 0.35 + vec2(-drift * 0.5, drift * 0.3));
		float hi = smoothstep(0.55, 0.95, high) * 0.55;
		float cover = clamp(lo + hi, 0.0, 1.0) * smoothstep(0.03, 0.22, up);
		vec3 cc = mix(cloud_dark, cloud_color, smoothstep(0.2, 0.9, lo));
		col = mix(col, cc, cover);
	}

	// Volumetric fog (opt-in): melt the low sky into the fog colour so the sea and sky blur at the
	// horizon. Pairs with DayNightCycle's boosted depth fog, which fades the distant ocean to match.
	if (haze_strength > 0.001) {
		float band = 1.0 - smoothstep(-0.05, 0.32, up);
		col = mix(col, haze_color, clamp(band * haze_strength, 0.0, 1.0));
	}

	COLOR = col;
}
