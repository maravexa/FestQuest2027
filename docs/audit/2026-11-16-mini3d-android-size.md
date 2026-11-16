# Mini3D Android size and acceptance audit — 2026-11-16

The standalone ARM64 testing APK is `IconsMini3D-0.7.4-Alpha-Mini3D-r1-code15.apk`,
package `com.maravexa.iconsmini3d`, Android version code 15. The shared game release
constant remains `0.7.4-Alpha`; the testing suffix/counter belongs to the isolated
export and LAN metadata. Consult that metadata before the next private 3D build.
This is an APK, not an AAB. No deployment to a public service or hosted CI is involved.

## Method and measured package sizes

All shared UI/overlay and completed Brawl work was committed and pushed first as
`9ffc84e2a97bd6aa6dc6c3de13b3cdd1df4b763d`. A plain full-source copy retained the
normal 3D asset roots, matching stock Godot `4.7.2.stable.official.ed1daf0bf` templates,
S25 content, and an independently copied import cache. Both stock and optimized
Android exports use the existing five-game Mini3D product and the same ARM64 target.
An accidental private-Elements experimental export was archived and **excluded**
from the baseline and claimed savings: Mini3D does not ship that mod or its audio.
The SDK repair restores the known manifest startup authority/themed icon issue and
re-aligns APKs without changing game payload. The final signing certificate matches
the earlier local Mini3D acceptance APK, not the separate Mini2D package's key.

| Measurement | Stock baseline | Selected build |
| --- | ---: | ---: |
| Signed standalone download bytes | 726,188,853 | 703,829,817 |
| Same repair/alignment, unsigned bytes | 725,354,314 | 703,000,131 |
| Sum of uncompressed signed ZIP entries | 792,812,179 | 761,569,824 |
| Native libraries after extraction | 93,412,664 | 77,555,944 |
| APK + extracted native bytes (estimate only) | 819,601,517 | 781,385,761 |

Download reduction: **22,359,036 bytes (22.36 MB / 21.32 MiB, 3.08%)**.
Unsigned paired packaging reduces 22,354,183 bytes; signing/ZIP overhead explains the
small difference. Final SHA256:
`84e223ab446f652760d5f2f7e32133c6c57734243e0ac3f6e344181f84183b1d`.

The manifest requests native extraction. Android normally keeps the compressed APK
and extracts the native libraries, so APK + native bytes is a useful estimate, not a
measured installed footprint. Filesystem allocation, dex optimization, caches and
player saves add platform-dependent bytes. The uncompressed ZIP total is **not** the
installed footprint. No connected device was available to measure installation.

Largest stock APK contributions, using exported remaps to attribute imported data:

| Source family | Compressed APK bytes |
| --- | ---: |
| Outfits, including embedded imported models | 219,769,493 |
| Terrain | 176,782,432 |
| Character assets | 160,637,738 |
| Shared 3D bodies | 54,812,070 |
| Native libraries, including unused mod libraries | 41,776,849 |
| Card art + its import entries | 15,913,802 |
| Concept art + its import entries | 11,511,401 |
| Additional unused mod ABI/hash/provenance files | 4,177,993 |

The four 3D roots account for about 84% of the baseline. Card art is about 2.2%.
The largest authored model import is a 28.5 MB helmet; another armor import is 21.5 MB.
Removing outfit/body roots would break the existing character/customization pipeline,
including cards such as Arch Mage Mara. Existing asset/editor availability is retained.

## Selected reductions and compatibility repair

- Align native export with the existing Mini3D mod boundary: omit the unavailable
  Original engine, four retained Android S25 libraries and their hash/index copies.
  This removes about 20.03 MB of compressed payload without removing a playable game.
  Recovery provenance still contains all 140 exact source fingerprints, with an empty
  native map. The TCG and Empire rule/source identities are unchanged.
- Opt Android Mini3D into export-only 768px/q0.85 card re-encoding. Card-family APK
  bytes fall from 15,913,802 to 13,598,115, about 14.6%. All 202 exported texture
  paths retain their resolution and IDs; original PNG/import files are untouched.
  Transparent concept art, UI and 3D textures keep their original imported payloads.
- Fix a pre-existing product load blocker: `AudioClipPreview` eagerly preloaded an
  excluded Elements script, causing the compiled core deck/card editor dependency
  chain to fail. Resolve that optional provider only when available. Core audio
  audition and Elements-capable source behavior pass the existing UI41 check; the
  Mini3D artifact exercises the real deck-builder action and missing-provider fallback.

## Card quality, import settings and memory

The checked card imports use lossy mode 1, quality 0.9, no mipmaps, 768×512 RGB8.
The selected `PortableCompressedTexture2D` uses lossy WebP storage, RGB8 and no
mipmaps, and releases its retained compressed buffer after upload. It is not ETC2 or
ASTC GPU compression. The compatibility renderer and 3D texture import policy are
unchanged. Representative Android model textures already select `.etc2.ctex` with
VRAM-compressed imports and mipmaps; changing WebP quality would not reduce those.

Compare at a 180px picker, a 600px inspection view, and the actual maximum 3x framing,
including a square crop based on the shorter image dimension. Representatives were
Arch Mage Mara, Fairy Princess Crissi, Poison Knives and Broken Sword. Actual compiled
selected pixels were compared with decoded stock imports, as well as 640px/q85 and
512px/q85 experiments. At picker size the alternatives are close; at maximum framing
the lower resolutions noticeably soften fine hair, lightning and edges. Native q85
retains detail well in these samples, with small lossy differences; universal
imperceptibility is not claimed. Actual selected-vs-stock PSNR spans 38.15–44.20 dB
for these four examples; this supports comparison, not a perceptual acceptance rule.

With one common offline WebP encoder, 202 decoded cards measured 12.64 MB at native
q85, 8.52 MB at 640px and 6.09 MB at 512px. Those are experimental encoded buffers,
not APK forecasts: actual Godot native-q85 card payloads measure 13,560,528 bytes.
The lower-resolution options were rejected for this build because of maximum zoom.

The compiled selected samples each decode to 1,179,648 bytes (768×512×3), exactly the
stock RGB8 pixel footprint. Thus this change saves download/storage bytes and does
**not** reduce pixel count or establish GPU-memory savings. GPU allocation can include
padding/driver formats; actual Android residency must be measured on a device. If
all 202 native cards were simultaneously decoded, their RGB bytes would total
238,288,896; the hypothetical 640px and 512px variants total 165,607,680 and 105,802,752.
Those are pixel budgets, not observed whole-game RAM/VRAM usage or residency claims.

## Higher-value candidates for a separate measured pass

1. **Deduplicate identical 3D imports while preserving source paths.** SHA256 plus
   byte/size checks find 38 groups of identical imported payloads over 100 KB, with
   195,590,042 theoretical redundant download bytes (about 186.5 MiB). The path-rock
   texture alone appears 21 times; identical foliage and character maps also recur.
   A safe implementation needs an export remap owner, UID/dependency tests for every
   scene/material and editor/picker path, and rendered model/material coverage. Do not
   delete similarly named textures or canonicalize materials based on filenames.
   Storage savings would not automatically prove GPU sharing: cache identity matters.
2. **Lossless ZIP compression of stored texture entries.** An offline exact round-trip
   experiment on 379 stored CTEX payloads reduces 368,654,010 to 194,199,378 bytes,
   a theoretical 174,454,632-byte saving. Desktop zlib decoding took about 1.60 seconds
   across all samples, not representative phone latency. Test Godot's Android asset
   access, seeks, launch/loading hitches, RSS and thermal behavior before adopting this
   trade. This is not shipped. These savings overlap the deduplication opportunity;
   do not add them together.
3. **Profile texture resolution/imports by material use.** Large model textures and
   embedded outfit images offer more value than cards. Inspect normal-map/color-space,
   ETC2/ASTC compatibility, mipmap and alpha needs, then compare animated closeups and
   worst zoom on physical target hardware. Preserve original source/art licenses.
4. **Custom 3D engine template / stricter dependency export.** The stock Godot library is
   25.47 MB compressed / 76.18 MB extracted. A 3D-capable trimmed template may reduce
   unused modules but requires reproducible templates and full game/native regression.
   The existing no-3D TCG template cannot replace it. Narrowing `all_resources` needs
   explicit handling of dynamically loaded models and authoring catalogs.

Keep the standalone APK/LAN testing workflow. Splitting into an AAB is not a substitute.

## Validation and remaining device acceptance

Evidence root: `/home/mara/Documents/Codex/2026-11-15/task/mini3d-release`.

- Existing shared-work baseline: 1,381-script parsing, Brawl slice/runtime, rebinding,
  particle/audio, 477 Mini UI checks, overlays/battles/pause, Empire runtime/menu checks,
  plus rendered Empire/Brawl fixtures. All passed before the first commit/push.
- Final local checks: parser, recovery identity, asset manifest, modpack/rules, UI41
  audio-preview regression and 37 Python provenance/packaging/acceptance tests pass.
- `verify_mini3d_android.py` on the actual signed APK: 1,224 asset references resolve;
  five game menus present; 202 portable card textures; all 799 checked authored
  3D/concept imports byte-identical to stock. 927 compiled scripts are byte-identical;
  only two export plugins and the optional-audio preview differ. All 140 recovery
  source fingerprints match the stock baseline. No private Elements payload or
  diagnostic fixture ships.
- Matching compiled Linux sibling: ordinary launcher/window close, compiled provenance,
  real Empire launcher → Skirmish → Play → pause/checkpoint → Resume, three-process
  world continuation, four-process session settlement and six-faction save profiling
  pass. Production `.gdc` bytes and provenance match the uninstrumented Linux product.
- Separate compiled art/route fixture opens all five games and the real core deck
  builder, verifies missing optional audio safely, and renders landscape/4:3 windows.
  Actual native window dimensions are asserted and recorded separately from the
  viewport image dimensions under the unchanged project stretch policy. At a native
  1024×768 window, the existing keep-height policy renders a 1024×576 game region
  with letterboxing; the 1280×720 window renders 1280×720. Samples
  decode to native RGB8. Diagnostic multi-route teardown emits a small ObjectDB leak
  warning; ordinary product startup/close and the Empire acceptance harness are clean.
- Android manifest/ABI/minSDK24/targetSDK36, startup authority, themed icon, v2 signature,
  native ELF and ZIP 16 KiB alignment pass. Signing preserves every validated payload
  byte, player profiles, settings and the existing local Mini3D key. Certificate SHA256:
  `6d64e1bc0eab196734634efb4a3eec16f1d34ce36dfbe91e202c254f43c8c41a`.

ADB inventory is empty. No physical installation, Android decoder/GPU memory, touch,
Back/cold-resume, multiplayer/LAN, controller, thermal/power or device performance
acceptance is claimed. Desktop replay is not physical Android acceptance. No hosted
workflow was enabled. Broader UI/phase-4 and fighter changes remain outside this batch.
