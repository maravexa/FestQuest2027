# Mini3D export-only texture deduplication — 2026-11-16

The implementation follows the approved exact-byte deduplication pilot. The default
standalone ARM64 testing build is `0.7.4-Alpha-Mini3D-r2`, Android version code 16,
package `com.maravexa.iconsmini3d`. Shared `Constants.BUILD_VERSION` remains
`0.7.4-Alpha`; private testing version/counter metadata belongs to the isolated
export/LAN page, as with code15. Check that metadata before the next private build.

## Implementation and measured sizes

`addons/lowres_art/texture_dedup_plan.gd` reads target CTEX imports, applies the preset
exclusions, groups exact hashes/bytes and selects canonical paths deterministically.
The companion export plugin retains every source PNG path/UID, adds internal CTEX
remaps, and lets Godot generate its sparse index. Source artwork and source `.import`
files are unchanged. Only the Android Mini3D preset opts in; the Linux acceptance
sibling explicitly opts in without changing the normal Linux product preset.

| Artifact | Bytes |
| --- | ---: |
| Published code15 signed APK | 703,829,817 |
| Code16 deduplicated unsigned/aligned | 506,398,158 |
| Code16 deduplicated signed APK | 507,234,073 |
| Local ETC2-ZIP6 candidate, unsigned/aligned | 432,256,742 |

The signed default saves **196,595,744 bytes (196.60 MB, 27.93%)** relative to code15.
The plan removes 196,654,924 payload bytes in 164 redundant CTEX files across 48
identical groups. Export/index/remap/signature metadata accounts for the difference.
There are 212 original source image aliases; their original UIDs remain unchanged.
The published APK retains the original CTEX storage method and texture format.

Code16 SHA256:
`3b63f51f227725d2b2d0cca7317731945afc1d57edad9bdf9230ac50ac4db1ad`.
The signer matches code15 and the earlier local Mini3D build:
`6d64e1bc0eab196734634efb4a3eec16f1d34ce36dfbe91e202c254f43c8c41a`.

Native libraries remain 77,555,944 extracted bytes. APK plus extracted native data
is therefore approximately 584,790,017 bytes, before platform/dex/cache/save costs;
this is not a measured installed footprint. Texture dimensions, mipmaps and GPU
formats are unchanged. Runtime resource objects remain independent, so no GPU/RAM
saving is claimed from package deduplication.

The local compression tool processes 221 stored ETC2 CTEX entries, preserving every
resource byte and the sparse index. Its aligned unsigned saving is 74,141,416 bytes
versus the default aligned unsigned APK. Native libraries, scenes, 2D card/concept
art and UI are untouched. The candidate is **not signed or published** because no
Android device is attached to assess loading, seek/inflate stalls and peak memory.
The smaller candidate is not physical performance acceptance of the default build.

## Verification

Evidence: `/home/mara/Documents/Codex/2026-11-15/task/mini3d-dedup-release`.

- Source contracts cover target-specific grouping, deterministic canonical choice,
  original UID/metadata preservation, exclusions, unchanged source files and the next
  export after replacing one intended asset. Unflagged/Mini2D/TCG exports remain out
  of scope. The project parser and focused asset/provenance contracts pass.
- All 1,484 original imported resources resolve to byte-identical payloads compared
  with code15; 799 checked 3D/concept imports are unchanged. All 1,224 catalog paths
  remain available. Sparse-directory MD5/size checks pass for all 7,743 entries.
- All 904 non-addon game/runtime compiled scripts and the complete recovery manifest
  (140 source fingerprints, no mod-native payload) match code15 exactly. Card texture
  paths, 768px resolution, q0.85 and IDs remain unchanged under ADR0199.
- Pinned-engine headless readback mounts the actual extracted Android sparse pack and
  loads all 212 source paths, internal paths and UIDs with identical ETC2 pixel/mipmap
  bytes. This is Android asset-container acceptance on a desktop engine, not Android
  GPU/runtime acceptance. The desktop software renderer lacks native ETC2 support;
  its fallback readback is not used to assert Android pixel fidelity.
- The matching compiled Linux product verifies 164 distinct cached source-object/RID
  pairs. Replacing one cached source texture changes that asset while the other stays
  unchanged, then the test restores it. Package payload sharing does not merge logical
  resource identity. Its diagnostic fixture also opens all five real game routes and
  the core deck builder, rendering supported landscape and native 4:3 windows. The
  existing keep-height policy letterboxes 1024×768 to a 1024×576 game region.
- Compiled acceptance covers ordinary launcher/native close, valid compiled provenance,
  real Empire Play/pause/checkpoint/Resume, three-process world continuation,
  four-process settlement and six-faction save profiling. Cross-process source
  fixtures additionally write with code15 source and read with code16 source for
  TCG checkpoints, TD progress and Empire/Arena/Brawl terminal progress. These source
  replays are labeled separately from compiled and physical-device acceptance.
- 45 Python tests cover malformed sparse packs, remap cycles/missing targets, a raw
  source coexisting with its imported resource, signed-input rejection, lossless
  repacking, recovery provenance and existing product/SDK packaging behavior.
- Package identity, version16, minSDK24/targetSDK36, existing permissions, startup
  authority/themed icon, signature and native payload checks pass. ZIP alignment is
  checked independently of native ELF `PT_LOAD` alignment. Native bytes match code15;
  the separate ELF analysis records 16 KiB segment alignment and offset/address
  congruence. Static checks do not prove full 16 KiB device compatibility.

Signing leaves the existing key, editor settings and player profiles unchanged.
No physical install, touch, Back/cold-resume, multiplayer/thermal/loading performance
or actual Android RAM/VRAM acceptance is claimed. The diagnostic multi-route teardown
retains its previously observed small ObjectDB warning; ordinary product close and
Empire acceptance are clean. No hosted workflow was enabled.

The LAN publication retains code15 and every prior Mini2D APK, adds code15 to the
Mini3D history, and updates only the Mini3D latest/checksum/build metadata and the
existing download page's Mini3D section. Mini2D latest, metadata, checksums and CSS
remain unchanged; the approved LAN vhost is not modified.
