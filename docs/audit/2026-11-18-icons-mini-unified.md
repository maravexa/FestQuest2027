# Unified Icons Mini local acceptance — 2026-11-18

Pinned engine: Godot 4.7.2.stable.official.ed1daf0bf. The builds, debug key,
captured frames and per-check logs are local to Xena. No release was published
or installed as part of these checks.

| APK | Package | Version code | Bytes |
| --- | --- | ---: | ---: |
| Unified QA, debug-signed ARM64 | `com.maravexa.iconsmini` | 27 | 708,204,704 |
| Retained Mini3D r1 test release | `com.maravexa.iconsmini3d` | 15 | 703,829,817 |
| Earlier Mini2D image, 0.7.1 Alpha | `com.maravexa.iconsmini2d` | 11 | 223,960,441 |

These are download sizes. No installed footprint or device performance was
measured. The unified QA APK is 4,374,887 bytes larger than the retained Mini3D
sample. It adds the Original Elements engine and five retained S25 Android
engines, their matching hashed assets, and the Brawl tracks. The Android preset
retains the mobile card-art profile and texture deduplication. The two Brawl Ogg
sources total 1,301,628 bytes.

The two sampled legacy APKs had matching debug certificates. The unified test
uses its own disposable debug certificate and an independent Android package
ID. Those APK signatures do not establish the signer or version of an app
installed on a particular device. Keep both legacy apps and their profiles
available during testing. See the [Android release contract](../systems/build/icons-mini-android.md#android-release-contract)
before any upgrade or profile transfer.

- The Android SDK verified the signature and 16 KB ZIP alignment. All eight
  ARM64 libraries have 16 KB-aligned ELF load segments. The manifest
  contains the launcher alias, package-specific Startup and FileProvider
  authorities and the LAN permissions. The artifact passed 9,297 sparse entry
  size/checksum checks and resolved all 1,304 listed visual assets. The Original
  and retained S25 binaries match their build records. Source, private Flash
  audio and diagnostic fixtures stayed outside the package. The bundled
  license files include the OpenEtG notice and both Brawl track credits.
- The Linux x86-64 executable booted with its bundled mods. The executable is
  928,937,704 bytes and its 27 sibling native libraries total 83,500,192 bytes.
  A pinned-engine probe of the compiled pack loaded all 197 S25 cards and opened
  all six launcher routes, the Original Elements provider and a Brawl Training
  match. The probe logged an exit-time ObjectDB leak warning after switching
  scenes. The ordinary executable boot completed without that warning.
- Rendered Brawl checks exercised add, remove, clear and save in Favorites,
  profile reload, nonfavorites and controller navigation in a long fighter list.
  They also exercised the shared music mixer, menu/match transitions, Campaign,
  LAN loadout and combat presentation. Audio was routed to the test driver and
  controller events were simulated.
- The parser accepted 1,448 scripts. Local ENet completed two-, three- and
  four-peer matches and both disconnect cases. ADB listed zero devices.
- The Mini UI Round 2 fixture aborts at the outdated TD title Editor-button
  assertion. The shared menu route suite exercises the current menus and passed.
  Physical Android play and Windows packaging remain unverified. The matching
  Windows Elements backend and cross-linker were unavailable on Xena.

Unified QA APK SHA-256:
`adc245ff20553aa141606ef48c7e8c2d4e9f219dcd5888bc9518561654ad6a08`.
