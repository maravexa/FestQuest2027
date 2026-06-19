// procedural_eye.gdshader — the body_v1 eyeball material, with three style modes (character creator's
// "Eyes" picker). The eyeballs ship in body_v1.glb (the MakeHuman eyeballs) with a centred eye UV (the
// iris/pupil sit at UV centre — see tools/blender/build_body_v1_base.py _project_eye_uv), so the HUMAN
// mode can draw a real iris/pupil/sclera procedurally with NO texture. PlayerAvatar._apply_eyes binds this
// shader to the MH_Eye surface and sets eye_mode + eye_color from the cosmetics. Compatibility-renderer safe.
//
//   eye_mode 0  SOLID     — the whole eyeball is eye_color (white / black / any solid colour).
//   eye_mode 1  EMISSIVE  — the whole eyeball GLOWS eye_color (single glowing eyes).
//   eye_mode 2  HUMAN     — white sclera + eye_color iris (with radial shading + limbal ring) + dark pupil;
//                           the eye-colour picker drives the IRIS only, sclera stays white.
shader_type spatial;
render_mode diffuse_toon, specular_disabled;

uniform int eye_mode : hint_range(0, 2) = 2;
uniform vec4 eye_color : source_color = vec4(0.40, 0.56, 0.78, 1.0);   // iris / solid / glow colour
uniform vec4 sclera_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float emission_energy = 3.0;        // EMISSIVE glow strength
uniform float pupil_radius = 0.10;          // UV radius (centred eye UV: pole = 0.5,0.5)
uniform float iris_radius = 0.33;           // UV radius of the iris outer edge
uniform float limbal_darken = 0.5;          // how much the iris darkens at its rim

void fragment() {
	if (eye_mode == 0) {                      // SOLID
		ALBEDO = eye_color.rgb;
	} else if (eye_mode == 1) {               // EMISSIVE — glowing
		ALBEDO = eye_color.rgb * 0.08;
		EMISSION = eye_color.rgb * emission_energy;
	} else {                                   // HUMAN
		float r = distance(UV, vec2(0.5));
		if (r < pupil_radius) {
			ALBEDO = vec3(0.02);              // pupil
		} else if (r < iris_radius) {
			float t = (r - pupil_radius) / max(iris_radius - pupil_radius, 1e-4);
			vec3 iris = mix(eye_color.rgb, eye_color.rgb * 0.45, t);          // darker toward the rim
			iris *= mix(1.0, limbal_darken, smoothstep(0.78, 1.0, t));        // limbal ring
			ALBEDO = iris;
		} else {
			ALBEDO = sclera_color.rgb;        // sclera (untinted white)
		}
	}
}
