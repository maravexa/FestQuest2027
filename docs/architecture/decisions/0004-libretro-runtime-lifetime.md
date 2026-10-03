# ADR 0004: Isolate the Godot runtime lifetime from the libretro loader

Status: accepted

Date: 2026-09-27

## Context

The Icons Mini libretro adapter renders correctly, but destroying and recreating
Godot 4.7.2 in the same loaded library fails: class initialization caches survive
`Main::cleanup()`. RetroArch must be able to close and reopen content without
restarting its process. C++ GNU-unique symbols and outstanding thread-local
finalizers can also prevent the dynamic linker from actually unloading a library.

## Decision

Split the core into `iconsmini_libretro.so`, a small C ABI loader, and a companion
`iconsmini_godot.runtime`, the engine and platform adapter. Install them together.
The loader uses `dlopen`/`dlclose` to give each content session a fresh runtime.
Hardware and keyboard callbacks retained by the frontend point to loader
trampolines, which stop dispatching after the runtime unloads.

The runtime exports only libretro entry points. Wrap C++ thread-local destructor
registration with pthread-key finalizers; join Godot workers during shutdown and
explicitly drain the frontend thread's finalizers before unloading. Do not rely
on private glibc APIs or repeated linker namespaces.

## Consequences

The binary layout is now a loader, companion runtime, metadata, and game PCK.
Packaging must check the ABI of both ELF files. Engine upgrades must preserve
complete unload behavior, including a repeated-session test exceeding 16 cycles.
This remains a Linux/glibc x86-64 implementation; it is not a portable loader for
other operating systems.

## Related implementation and knowledge

- `tools/retroarch/loader.c`
- `tools/retroarch/thread_local_cleanup.cpp`
- `tools/retroarch/retroarch.exports.map`
- [Initial libretro build decision](0003-icons-mini-libretro.md)
- [RetroArch build guide](../../systems/retroarch.md)
