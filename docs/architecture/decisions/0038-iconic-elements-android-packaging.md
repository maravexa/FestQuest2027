# ADR 0038: Iconic Elements Android packaging

Status: accepted

Date: 2026-10-05

This decision supersedes ADR 0037 only where it excluded Android. The standalone ARM64 Icons TCG
Android product ships Iconic Elements. The export plugin injects the descriptor into the resource
pack and places the `aarch64-linux-android` Original engine in the APK's `lib/arm64-v8a/` directory.
The Android preset includes the Iconic Elements resource tree while continuing to exclude the two
example packs.

The native builder uses the SDK-managed NDK clang at API 24. Clean release staging requires the
generated Android library alongside the Linux and Windows libraries so an Android export cannot
silently retain the mod UI without its authoritative engine.
