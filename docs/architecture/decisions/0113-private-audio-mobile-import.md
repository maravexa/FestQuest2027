# 0113: Opt-in app-private audio import on Android

Status: Accepted for private development, 2026-10-24.

Extends [ADR 0112](0112-private-elements-audio.md) for Android, superseding only
its requirement that the runtime bundle remain outside the user-data directory.
The source bundle remains outside Git and all exports. A private-feature build
can import one bounded JSON/base64 bundle using the native Android file picker
(ACCESS_FILESYSTEM), through FileAccess's scoped URI support. No broad storage
permission, credentials, plugins or device security changes are required.

All 33 pinned hashes must validate before replacing the app-private copy. Import
is not opt-in: a separate enable control saves consent in the dedicated
`user://private_elements_audio` directory. Disable retains the imported bundle
but stops its use. Normal exports have neither the entry point nor permission to
read the store; the runtime checks the build feature, not just file presence.
This is app-wide development configuration, separate from save/progression data.
No normal desktop profile is used for tests. Installation is left to the user.

The transport bundle is also rejected by the source/index guard and exporter.
Private builds never embed it. Existing music overlap and uncertain clearance
from ADR 0112 are unchanged. Five effects are mapped; imported availability is
not a claim that all 33 have known semantic triggers.

A private Android version code 15 provides an upgrade from public code 14 using
the same package and existing Cyberdeck signing identity. Its name clearly says
AV Private. Returning to a public update requires a suitable later version code;
do not uninstall merely to downgrade, since that can erase app data.

Reference: [Godot native FileDialog](https://docs.godotengine.org/en/stable/classes/class_filedialog.html).
Phone picker/playback and OEM installer acceptance remain device validation,
not established by host-side tests.
