# ADR 0047: Iconic Elements Icons Mini 2D packaging

Status: accepted

Date: 2026-10-05

This decision supersedes ADR 0037 only for the supported Icons Mini 2D products. Icons Mini 2D
Linux, Windows, and ARM64 Android exports include the Iconic Elements resource tree and the matching
native Original engine. The export plugin injects the descriptor and platform library using the same
paths as the standalone Icons TCG products.

The Icons Mini 2D preset excludes only the two example packs, rather than all `mods/`, so the
built-in Iconic Elements pack remains discoverable by the shared mod loader. The `mini_2d` product
enables built-in mod loading; other Icons Mini products retain their existing disabled state.
RetroArch stays excluded: its native-extension runtime has not been implemented and exercised.
Icons Mini 3D, Web, and macOS also remain excluded until a matching native engine is built and
tested.
