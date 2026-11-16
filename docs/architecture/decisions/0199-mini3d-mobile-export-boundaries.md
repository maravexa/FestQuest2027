# ADR 0199: Mini3D mobile art and optional payload boundaries

Status: accepted, 2026-11-16.

Mini3D retains its full model/outfit pipeline and five existing games. Its existing
`BuildProfile.allow_builtin_modpacks()` boundary excludes Iconic Elements. The native
exporter therefore injects recovery provenance with no native-mod artifacts for
`icons_mini` without `mini_2d`, then returns before injecting Original/S25 binaries or
private audio. Products that support Elements retain their existing export branch.
The runtime recovery helper and all game-owned rule identities remain unchanged.

Android Mini3D explicitly enables `mobile_art`. The existing art export customizer
retains the source card paths and 768px maximum width, using quality 0.85 on exported
card textures only. It preserves opaque RGB8 and no mipmaps. Source images/import
settings, transparent concept art, UI, 3D materials and other products are unchanged.
The web `lowres_art` profile retains its 448px/0.75 rules, including concept art.
Customization cache identity includes profile, rules and implementation version.

Maximum card/profile framing is 3x. Lower 640/512px candidates showed visible softness
in that view despite looking close at picker size; do not apply those reductions as a
universal invisible optimization. Encoding quality reduces download bytes without
reducing pixel dimensions or promising GPU-memory savings. Resource customization
happens at export, not during gameplay; do not retain a second compressed RAM copy.

Shared UI must resolve optional mod presentation code lazily after checking resource
availability. In particular, `AudioClipPreview` cannot preload an Elements provider
while the core TCG deck/card editor is being parsed in a product that excludes it.

Verify the actual standalone APK with `tools/verify_mini3d_android.py` and the Android
SDK signature/manifest/alignment tools, then run a matching compiled Mini3D diagnostic
sibling for art, real launcher/editor routes and save/recovery. Preserve exact game
source identities and authored 3D imports. Source-only checks do not establish export
or physical Android acceptance. Keep versioned LAN downloads and per-product latest
links; Mini3D publication must not replace Mini2D metadata, latest or history. Hosted
CI remains disabled. See the [size audit](../../audit/2026-11-16-mini3d-android-size.md).
