# ADR 0216: Unified Icons Mini product

- Status: Accepted
- Date: 2026-11-18
- Supersedes the default product split in [ADR 0047](0047-iconic-elements-icons-mini-2d-packaging.md) and [ADR 0199](0199-mini3d-mobile-export-boundaries.md). The legacy presets retain their original behavior.

The Linux, Windows and Android **Icons Mini** presets use stock 3D-capable
templates and ship the five core games and Iconic Elements in a single launcher.
The `mini_unified` feature opts these presets into built-in mod discovery and the
existing platform-specific Iconic Elements export. Android retains the Mini3D
card-art and texture deduplication settings. The legacy presets, installed apps
and earlier downloads are available for recovery. RetroArch remains a separate
2D compatibility target.

The unified Android package `com.maravexa.iconsmini` can be tested alongside both
legacy packages. Android assigns each package its own save directory. The
package ID, existing release signer and Android version code govern in-place
upgrades. Review the save and signing options before publishing or migrating
profiles. See [the local build and Android guide](../../systems/build/icons-mini-android.md).
