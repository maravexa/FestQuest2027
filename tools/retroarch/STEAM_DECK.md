# Icons Mini 2D for RetroArch — Linux x86-64

This package contains the Icons TCG / Icons TD game pack, a RetroArch core,
and its companion Godot runtime. It targets Steam Deck's 1280×800 display at 60 Hz.

## Install

1. Extract the archive in Desktop Mode.
2. In RetroArch, open **Settings → Directory** and note the **Cores** and
   **Core Info** directories. Copy **both** `iconsmini_libretro.so` and
   `iconsmini_godot.runtime` into Cores, side by side. Copy
   `iconsmini_libretro.info` into Core Info. Keep all three supplied filenames.
   Restart RetroArch after copying the metadata.
3. Place `IconsMini2D-<version>.pck` in your games directory.
4. Select **Settings → Drivers → Video → glcore**, then restart RetroArch.
   This core needs OpenGL 3.3; Vulkan is not supported by this initial adapter.
5. Select **Load Core → Icons Mini 2D**, then **Load Content** and the `.pck`.
   If a file browser filters it out, disable its extension filter or load it from
   a playlist with the core assigned.
6. Set a writable **Settings → Directory → Save Files** directory.
   Profiles and settings are stored in its `IconsMini2D/` subdirectory (inside
   RetroArch's per-core folder when its save-sorting option is enabled).

For Flatpak RetroArch, keep the `.pck` in a directory accessible to the sandbox.
If loading fails, enable **Settings → Logging → Logging Verbosity** and
**Log to File**, reproduce once, and send the resulting log with the core version.

## Steam Deck controls

These are the default physical Xbox-layout labels on Steam Deck. RetroArch's
internal RetroPad names use SNES labels; the core's input descriptions identify
functions independently of those names. Use a normal gamepad Steam Input layout.

| Control | Action |
| --- | --- |
| Left stick or D-pad | Move the on-screen pointer |
| A (south) or R2 | Left click; hold to drag |
| B (east) | Back / cancel |
| X (west) | Right click |
| Y (north) | Space |
| L1 / R1 | Scroll up / down |
| L2 held | Slower, precise pointer movement |
| Menu / Start | Pause / back |
| View / Select | Tab |
| Right stick click | Enter |

A trackpad mapped to mouse also works. Touch input depends on RetroArch's input
backend. For text entry, use a keyboard or Steam's keyboard when it supplies
keyboard events to RetroArch. The core does not provide an on-screen keyboard.
RetroArch's own menu shortcut remains configured by RetroArch.

## Saves and supported features

Use the game's normal profile/save system. RetroArch save states, rewind,
run-ahead/preemptive frames, and rollback netplay are not implemented. Disable
those features for this core. **Reset** returns to the Icons Mini title screen;
it does not erase the profile. Recreating RetroArch's graphics context also
returns to the title; an in-progress match is not restored. The core does not advertise support for other
Godot games or other operating systems.

The core uses Godot 4.7.2 with 3D disabled. Its Linux ABI targets glibc 2.35 or
newer and includes the C++ runtime. Graphics drivers are supplied by RetroArch.
The engine and adapter license notices are in `licenses/`; those licenses do not
relicense the game's artwork or other content.

## Desktop command line

```sh
retroarch --verbose --set-shader '' -L ./iconsmini_libretro.so ./IconsMini2D-<version>.pck
```

Select `glcore` in your RetroArch configuration before launching. Loading a
locally supplied core does not require it to appear in the Online Updater.
