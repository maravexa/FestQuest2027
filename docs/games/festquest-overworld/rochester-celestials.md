# Rochester's Dated Skies

A new save starts **August 1, 2027, 12:00 p.m. EDT** (16:00 UTC), using the existing game-time speed. The Moon is a thin waning crescent at that moment, with about **0.85%** of its face lit. It is above the horizon in daytime, but too close to brilliant sunlight to expect an obvious disc. The date advances over midnight and through US Eastern daylight saving changes. The game saves UTC in the existing optional FF27 `day_night` object. Older saves carry their previous clock time onto August 1; leave/return keeps the current date. Off the Rochester map, the legacy environment and its existing clock behaviors remain (including interiors pausing the clock).

## See It in Game

With DEV TOOLS, enter a timestamp in the Overworld console (Rochester civil time unless you append `Z` for UTC):

- `skydate 2027-08-01T12:00`: actual new-game position; a very thin daytime crescent.
- `skydate 2027-08-08T16:17`: a near-quarter Moon about 17° above the southeast skyline in daylight. Its light contribution to the ground is zero because the Sun is up.
- `skydate 2027-08-17T00:23`: a near-full Moon about 32° above the south-southeast skyline illuminates geometry. Shadow Quality controls lunar shadows too.
- `skydate 2027-08-01T23:13`: the Sun and Moon are both below the horizon. No direct celestial lighting; ambient sky and local street illumination are separate.
- `skydate` shows the civil date/time and EDT or EST. A DST hour skipped in spring or duplicated in fall is rejected unless explicitly disambiguated with UTC.

The packaged lookup runs from July 30, 2027 to August 3, 2037 UTC (inclusive hour endpoint). The first playable civil date is August 1, 2027; the earlier samples pad interpolation. At end of the supported range, the clock warns and holds instead of silently looping or inventing placements. This is more than 600 hours of real playing time at the default rate. Extend the documented bake to support later dates.

## Physical Model and Limits

The basis is [NASA JPL Horizons](https://ssd.jpl.nasa.gov/horizons/manual.html), source DE441. The observer is geodetic 43.1566° N, 77.6088° W, 0.153 km AMSL. Airless apparent topocentric azimuth + elevation are sampled hourly, quantized to 0.01°, and interpolated in 3D east/up/south vectors. The measured Moon range controls the physical angular size before visual scaling; apparent magnitude controls light flux and already includes phase and range. The lit fraction and projected Sun direction independently orient the visible lunar terminator. The diffuse profile and near-horizon twilight remain even when direct sunlight is exactly zero. Near-horizon extinction and volumetric clouds/haze reduce moonlight. The maximum renderer output is intentionally tone-mapped for playability; engine energy is **not physical lux**.

The lunar map is a credited NASA SVS near-side visualization (see asset README). Captures use one bearing/elevation for all loaded terrain, not a distinct ephemeris per street block. This does not model meteorological refraction at the horizon, libration or fine lunar axis roll, annual daylight-law changes, or eclipses. [NIST daylight saving rules](https://www.nist.gov/pml/time-and-frequency-division/popular-links/daylight-saving-time-dst) determine EDT/EST. The old fixed full moon and orbit remain in legacy maps.

## Rebuild and Verify

`python3 tools/bake_rochester_ephemeris.py --cache /tmp/horizons --output /tmp/rochester-de441.bin.gz --fetch`

[Horizons API](https://ssd-api.jpl.nasa.gov/doc/horizons.html) targets Sun (10) quantity 4 and Moon (301) quantities 4, 9, 10, 20, observer center 399, no atmospheric refraction. Fetches occur sequentially at bake time; no game network calls. Use `--cache` without `--fetch` to replay downloaded source responses.

Pack SHA-256: `b00eb3f3cac6cc3a4790e9cb9d7d5f1eac0f5141a1261f66bb4b521e98289006`. Raw response SHA-256 values (including JPL report headers, so header timestamps may differ on later downloads):

| Target and UTC span | Response digest |
|---|---|
| Sun 2027-07-30–2032-07-30 | `3b20bab95ac86ad679907c09b3d5e7e918a5ddd58e8244554fd26ad7e635cb0c` |
| Sun 2032-07-30–2037-08-03 | `522acf3c5c191ac27aace30e92c67b642a22caa1963fb697fea4d98e835ced64` |
| Moon 2027-07-30–2032-07-30 | `e1fa739847480608fc2bd7d4bd7c5ea0600407f872ab2e4a9555d7ba9ed47061` |
| Moon 2032-07-30–2037-08-03 | `574889c753e5bd37bed7385672726aa37e2a583623d1899312e48c7f4eaf210b` |

Run `godot --headless --script tools/verify_rochester_ephemeris.gd` to compare five independent one-minute JPL samples, daylight and phase, year-to-year movement and DST. Then run `tools/capture_rochester_road_audit.sh --celestials` under the documented isolated display. Compare the two full-moon geometry frames, where only the directional light is manually hidden. A nonzero difference verifies the sky is not merely decorative.


## Readable disks and the Rochester star atlas

Rochester alone displays the Sun and Moon at **5.6× their previous in-game angular diameter**, leaving room for the softly shaded edge to read at least five times wider. That's **8.68×** their physical diameter high in the sky, blending to **11.48×** on the horizon below 22° altitude. The Sun is about 4.64° high in the sky and 6.13° on the horizon. This is an intentional perceptual effect, not physical growth. The DE441 bearings, Moon distance/phase, direct lighting and below-horizon shadow cutoff are unchanged. The very thin August 1 launch crescent is still deliberately difficult to see; use the August 17 full Moon command above for a visual test.

The sky texture is the real ICRF/J2000 [NASA Deep Star Maps 2020](https://svs.gsfc.nasa.gov/4851/), not a random scatter or a fixed panorama of upstate New York. It is sampled from east/up/south game directions using Rochester's surveyed coordinates, UTC-derived Greenwich mean sidereal time, and inverse IAU 1976 precession to the atlas epoch. Vega rises, crosses the meridian and sets; Polaris stays close to true north. The texture represents catalogued stars, not transient satellites, planets, a forecast, or a simulation of neighborhood light pollution. UT1 ≈ UTC, nutation/aberration and individual proper motion are omitted. The sky is for playing, not precision astrometry.

High desktop **Rochester Rendering** selects the GPU-compressed 8192×4096 atlas (about 21.3 MiB including mipmaps); the other tiers and mobile use 2048×1024 (about 1.33 MiB). No atlas loads on the default noon spawn. At dusk a low atlas covers the sky while High streams in the background. Stars fade with daylight and near the horizon, and are omitted from lighting cubemaps. Shader cost is one mip-filtered atlas read per visible night sky pixel rather than star geometry. VR skies are unchanged. See the [asset credits and bake](../../../ff27/assets/rochester_celestials/README.md).

Run `FQ_AUDIT_GODOT=/path/to/godot tools/capture_rochester_road_audit.sh --star-atlas` for isolated GPU captures of the summer sky, noon Sun and full Moon, pixel checks, quality-tier switch and circumpolar/seasonal/diurnal tests. That check measures rendered disk widths at a 56° vertical field of view, changing only angular size between the old and new captures. The separate geometry-check closeups use an 18° field of view.
