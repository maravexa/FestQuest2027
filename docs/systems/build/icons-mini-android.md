# Icons Mini local builds and Android releases

The **Icons Mini — Linux**, **Icons Mini — Windows** and **Icons Mini — Android**
presets build one product. The launcher includes Icons & Minions TCG, Iconic
Elements, Icons TD, Empire Icon, Icon Arena and Icon Brawl. Use the stock
templates matching [the Godot pin](../../../.godot-version) and the matching
Iconic Elements native target. Linux and Windows need the exported
`mods/iconic_elements/native/bin/` library beside the executable. Android
packages the ARM64 library inside the APK.

With the project imported, export into a new directory. Use a local debug key
for Android testing.

```sh
mkdir -p "$OUTPUT/linux" "$OUTPUT/android"
godot --headless --path . --export-release "Icons Mini — Linux" "$OUTPUT/linux/IconsMini.x86_64"
godot --headless --path . --export-debug "Icons Mini — Android" "$OUTPUT/android/IconsMini-raw.apk"
```

Use the pinned native Godot launcher. The Android build requires the Android
SDK, JDK and native Elements payload for the current game version. On Godot
4.7.2, run `tools/repair_android_export.py --package com.maravexa.iconsmini`
against the matching Android template if the Startup provider authority or
themed icon needs the existing repair. Align with SDK `zipalign -P 16` and sign
the repaired APK with the local debug key. Verify with `apksigner verify`,
`zipalign -c -P 16 -v 4` and
`python3 tools/verify_mini3d_android.py --unified --apk <apk> --source . --output <report>`.
The Android exporter can stage files under `/tmp` even when `TMPDIR` is set.
On Xena the temporary quota was resolved by binding a fresh SSD directory over
`/tmp` for the export process only. Sign and check the APK with the SDK afterward.
See the [local acceptance record](../../audit/2026-11-18-icons-mini-unified.md).

The old 2D/3D presets and their outputs remain available as fallbacks. The
2D-only RetroArch adapter has its own preset and guide.

## Xena particle testing

Open this checkout in Godot, allow its first import to finish, then run Icons Mini and select Iconic Elements. In the Shop, select a card and use its green gear. Under Ability Presentation choose Apply to, Projectile family, Tracer particles, Impact particles and Impact sound. Save to Mod persists the selection; Reset Card restores defaults. PARTICLE EDITOR previews effects against a real card.

For private original audio, use the existing external 33-clip directory with the isolated development launcher:

```sh
python3 tools/run_private_elements_audio.py --godot /home/mara/.local/opt/godot-4.7.2/godot --bundle /home/mara/Documents/Codex/2026-10-23/task/analysis/original/sounds
```

This creates a disposable profile and directly opens Iconic Elements. Normal saves are not changed. The original audio remains external even though this repository is private. Private packaged builds use an explicit bundle/export gate; public exports retain the audio exclusion boundary.

## Android release contract

Use the existing versioned private release workflow. Rebuild the native target
when its inputs change, verify the packaged runtime, native libraries, audio and
16 KB alignment, use the approved release-signing environment on Cyberdeck, and
retain earlier versions on the existing LAN page. Keep signing credentials in
that environment.

The unified APK uses `com.maravexa.iconsmini`. The legacy
`com.maravexa.iconsmini2d` and `com.maravexa.iconsmini3d` apps each keep private
access to their own saves. A later release could take over **one** legacy
package after verifying the installed certificate and choosing a higher Android
version code. That path retains that package's saves and requires a separate
transfer plan for the other package. Side-by-side installation gives the unified
app a new profile directory. Desktop unified and prior desktop Icons Mini use
Godot's existing `Icons Mini` user directory. Use disposable profiles for tests
and keep backups before changing installed packages.

## Verification limits

Code26 source passed 17 aggregate suites and 12 focused groups; packaged validation passed eight functional groups. Retained limits include dense frame-budget misses, intermittent audio-onset misses, 18 waveform discrepancies, incomplete exhaustive passive coverage, portrait layout limitations and an unreproduced Android opponent-turn stall. Source/desktop checks do not establish phone acceptance.
