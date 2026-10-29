# 0114: Self-contained private audiovisual builds

Status: Accepted, 2026-10-25 (explicit user request).

Supersedes the external/import-only delivery requirement in
[ADR 0112](0112-private-elements-audio.md) and
[ADR 0113](0113-private-audio-mobile-import.md) for explicitly private artifacts.
Private Android AV builds contain the verified sound bundle and use it by default.
They do not present import or enable controls. Existing master/SFX mute, volume,
card silence, sound overrides and repeat suppression remain authoritative.

Public source and default exports still exclude the original assets. The exporter
requires both `private_elements_audio` and `private_elements_audio_bundled` features,
plus `ICONIC_PRIVATE_AUDIO_EMBED=1` and an absolute external bundle path in
`ICONIC_PRIVATE_AUDIO_BUNDLE`. It validates all 33 pinned hashes before injecting
one private resource. Resource enumeration and source/index guards still reject
private bytes; the private artifact is deliberately rejected by the public APK
scanner. Private build scripts must verify the payload separately and fail on
export errors. The source bundle and temporary export workspace remain outside
tracked source. No asset bytes or private presets are checked in.

At runtime both feature tags are required, and the embedded bundle is validated
before use. It takes precedence over legacy imports, without reading or modifying
normal audio preferences. The legacy import path is retained for earlier private
workflows but hidden in bundled builds. Public builds cannot use either private
path. Only five original sound IDs currently have semantic mappings; bundling 33
sound definitions does not establish complete audiovisual parity.

Private version code 16 upgrades codes 14/15 under the established Cyberdeck
signing identity. App label/version identify the bundled private build. Existing
music overlap and uncertain redistribution rights remain unresolved. This is
private development delivery, not authorization for public release.
