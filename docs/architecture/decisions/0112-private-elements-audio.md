# 0112: External, opt-in original Elements audio

Status: Accepted for private development (user authorization, 2026-10-24).

Original 1.327 audio was recovered for analysis; redistribution rights are not
established. Public assets and ordinary exports must not acquire those bytes.

AudioMgr accepts an already-loaded stream through its ordinary SFX pool, mixer,
mute/volume controls and 50 ms repeat guard. IconicElements selects originals only
when `ICONIC_PRIVATE_AUDIO=1` and the runtime is the editor or has the dedicated
`private_elements_audio` feature. Checked-in export presets omit that feature.
Even private builds remain off without the environment opt-in.

The 33-file bundle stays outside the repository and user-profile directory. Each
file must match its SHA-256 before loading. Public code stores fingerprints and
semantic mappings only. Normal builds use existing replacement sounds; this decision does not establish their licensing.
Per-card silence and registered sound overrides take precedence. Neurotoxin uses
the poison application's sound; its additional notification supplies a status
particle rather than inventing another original sound.

The source/index/artifact scanner and export exclusion guard against accidental
inclusion. The isolated integration checkout installs the supplied pre-commit
hook; other clones must explicitly install or chain it. Integrity runs the source
check. These are not DRM: deliberate transcoding or disabling checks can bypass
them. The exporter never injects the external bundle, including for private builds.

Additive vendor patches emit observations without changing game rules, RNG or
terminal/reward policy. Presentation protocol 11 rejects old native binaries that
would silently omit these notifications.

See [the mapping ledger](../../../mods/iconic_elements/audit/AUDIOVISUAL_MAPPING.md).

## Existing music boundary finding

Package comparison during this milestone found that extracted SWF sound IDs 36
and 39 are byte subsequences of already-tracked `etg_false_god.mp3` and
`etg_intro_piano.mp3`, respectively. Both are also present in the unchanged public
0.7.3 APK. All 27 audio resources in the private development export are identical
to that APK's resources. No extracted effect file was newly embedded. Existing
music was preserved, not newly authorized for redistribution by this decision.
Its provenance/clearance remains a separate unresolved public-delivery concern.

The exact-file hash guard catches renamed originals, not arbitrary substrings or
transcodes. A broad substring audit initially failed on these existing music
matches; resource-level comparison resolved their origin without suppressing the
finding. Do not describe this boundary as proving that packages contain no
original-audio bytes at all.
