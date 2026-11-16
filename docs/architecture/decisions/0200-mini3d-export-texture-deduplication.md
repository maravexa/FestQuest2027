# ADR 0200: Share identical Mini3D imported texture payloads

Status: accepted, 2026-11-16.

The Android Mini3D preset explicitly enables `texture_dedup`. The export-only plugin
registered by `addons/lowres_art/plugin.gd` groups imported PNG textures from the
four retained outfit, terrain, character and body roots. Group keys hash the actual
target CTEX bytes; a byte comparison guards grouping. Matching source images alone
are insufficient because platform formats, normal maps, mipmaps and import settings
can differ. Canonical choice follows sorted original source paths.

Every source PNG and source import file remains untouched. Exported import metadata
retains the original source UID and points at the canonical CTEX. Original internal
CTEX paths receive ResourceLoader remaps where their duplicate payload is omitted.
Godot's export save proxy emits all added files and rebuilds ordinary/sparse pack
metadata; the plugin must not delete entries from an already generated APK or patch
its directory manually. Planned aliases must all be visited or the export fails.
Preset exclusions participate in grouping. The reviewed full-resource preset is
required; other products, including Mini2D, do not opt in. Linux opt-in exists for
matching compiled acceptance; the normal Linux preset stays unchanged.

Only package bytes are shared. Original texture resource paths and cached object
identities remain independent. Do not promise GPU/RAM sharing. An intended source
asset that is edited/reimported ceases to share when its target bytes differ. Verify
both the next export plan and cached runtime replacement isolation.

`tools/verify_mini3d_android.py` follows remap chains, checks original UID/payload
aliases and validates every sparse-directory size/MD5. Baseline comparison checks
all authored 3D/concept imported payloads and game/runtime GDCs while allowing build
plugin changes. Local malformed-pack tests and `texture_dedup` source contracts
cover lookup order, cycles, checksums, exclusions, target formats, replacement and
source immutability. Validate actual exported source/internal/UID paths, compiled
routes, cache isolation and save recovery as separate checks.

Lossless ETC2 ZIP compression is a separate packaging candidate. The unsigned-only
`tools/repack_android_textures.py` never resizes/re-encodes textures, changes native
libraries or changes resource bytes. Run SDK repair/alignment/signing afterward.
It remains outside the default published build until Android loading/seek/frame
and peak-memory behavior is exercised. ZIP page alignment and native ELF segment
alignment are independent checks; neither replaces 16 KiB runtime acceptance.
No hosted CI, renderer change, source-art reduction, morph removal, menu or game
persistence changes accompany this decision.
