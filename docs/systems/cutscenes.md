# CUTSCENES — shared cutscene system (2D implemented, 3D stubbed)

A cross-layer cutscene feature usable by the main FF27 game **and** every mini-game (Icons TCG/TD,
Empire Icon, FestQuest). It lives entirely under `shared/`, so deleting any one layer leaves it
intact (per the project invariant).

Two cutscene kinds exist:

- **2D** — a slideshow of background images layered with the reusable dialogue component, bracketed
  by a chosen intro/outro transition. Fully implemented.
- **3D** — reserved for a future 3D-scene renderer. **Stubbed**: the player shows a clear placeholder
  with a Continue button so a 3D entry authored today still plays through a flow without breaking it.

## Pieces

| Piece | Path | Role |
|-------|------|------|
| `DialogueLine` | `shared/types/dialogue/dialogue_line.gd` | One spoken line: speaker, BBCode text, portrait (2D texture **or** 3D model path), reveal speed. Decoupled from cutscenes. |
| `DialogueBox` | `shared/ui/dialogue/dialogue_box.gd` (+ `.tscn`) | **The reusable dialogue component.** Renders a `DialogueLine`: portrait + speaker name + rich-text body with an optional typewriter. Context-agnostic; instance with `DialogueBox.new()` or the scene. |
| `DialoguePortrait3D` | `shared/ui/dialogue/dialogue_portrait_3d.gd` | Small isolated SubViewport that renders a `.glb`/`.gltf`/`.tscn` model as a portrait (framed + idle spin). Used by `DialogueBox` for `MODEL_3D` portraits. |
| `SceneTransition` | `shared/ui/transitions/scene_transition.gd` (+ `.tscn`, `cutscene_transition.gdshader`) | **The reusable transition layer.** `play_in()` reveals (cover→clear), `play_out()` covers (clear→cover). Kinds: `NONE, FADE, WIPE, DISSOLVE, PIXELATE`. Wall-clock driven so it runs while the SceneTree is paused; GL-Compatibility-safe (no screen-texture sampling). |
| `CutsceneBeat` | `shared/types/cutscene/cutscene_beat.gd` | One Next-press step: optionally change the background, optionally show a dialogue line, optional per-beat timer hold. |
| `CutsceneDefinition` | `shared/types/cutscene/cutscene_definition.gd` | A whole cutscene: id/title/type, advance mode (manual/timer), intro/outro transition, beats, music. Authored as `.tres`. |
| `CutscenePlayer` | `shared/ui/cutscene/cutscene_player.gd` (+ `.tscn`) | Plays a `CutsceneDefinition`. Layers backdrop → background slideshow (cross-fade) → `DialogueBox` → click-catcher → Next/Skip + timer bar → `SceneTransition`. |
| `CutsceneEditor` | `shared/ui/cutscene/cutscene_editor.gd` (+ `.tscn`) | Dev tool: author a cutscene, live-preview a beat, play the whole thing, Save to Core. Opened from the title screen's **Cutscene Editor** button. |
| `CutsceneLibrary` | `shared/util/cutscene_library.gd` | Static list/load/save/delete helpers over `res://shared/data/cutscenes/*.tres` (mirrors `GlbLibrary`). No autoload. |

## Authoring

Title screen → **Cutscene Editor** (right column, dev tools). It opens as an overlay (Esc closes).

- **Left**: the beat list with Add / Duplicate / Delete / Move Up / Down.
- **Middle**: cutscene-wide settings (title, id, type, advance mode + default seconds, allow-skip,
  intro/outro transition + seconds + colour, music) and the selected beat (background + fill, and a
  dialogue toggle that reveals speaker / colour / BBCode text / reveal speed / portrait kind +
  picker / side / per-beat hold).
- **Right**: a live SubViewport preview of the selected beat, and **▶ Play Full Preview** which runs
  the real `CutscenePlayer` over the editor (transitions, typewriter, timer and all).
- **Save to Core** writes `res://shared/data/cutscenes/<id>.tres` via `ResourceSaver` (same pattern
  as the Card / Theme editors; read-only in exported builds → surfaces a status message).

The **background** and the **2D portrait** image fields' Browse button opens the in-game **asset
loader** (the shared `AssetPickerGrid` scoped to `AssetType.IMAGE` — a lazy thumbnail selection grid of
every 2D image in the project, with the catalog's Source / Category / Search filter bar, mirroring the
profile-picture picker), **not** the OS file dialog. Clicking a thumbnail loads that image (its res://
path → `Texture2D`) and assigns it. The **3D portrait model** and **music** fields still use a filtered
`res://` file picker (those aren't 2D images).

The **advance mode** toggle is the manual-vs-timer switch: *Manual* shows a Next button (click /
Space / Enter also advance); *Timer* hides Next and auto-advances each beat after its text finishes
revealing (per-beat `hold_seconds`, else the cutscene `default_beat_seconds`). Skip (Esc / button)
is always available when `allow_skip` is on.

## Playing one from code

```gdscript
var def := CutsceneLibrary.load_cutscene(&"intro_festquest")
var player := CutscenePlayer.play_for(self, def, false)   # false = don't auto-free; we'll swap scene
player.finished.connect(func() -> void:
    get_tree().change_scene_to_file("res://ff27/scenes/overworld.tscn"))
```

`finished` fires **after** the outro transition has fully covered the screen, so the next scene can
load with no flash. Pass `auto_free = true` (the default) for an in-place cutscene that just returns
control afterwards (this is what the editor's preview uses).

## Using the dialogue component on its own

`DialogueBox` is deliberately standalone — drop it into any screen:

```gdscript
var box := DialogueBox.new()
box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
add_child(box)
box.show_line(line)         # line: DialogueLine
await box.reveal_finished   # optional: wait out the typewriter
if box.is_revealing():
    box.skip_reveal()       # complete the line on the next click
```

## Notes / budget

- Transitions and the player run with `process_mode = ALWAYS` and a wall-clock timer (not Tweens),
  matching `LoadingScreen`, so they work over a paused game layer.
- The 3D portrait is the only 3D cost in a 2D cutscene: one isolated 256×256 SubViewport that stops
  rendering when it isn't the active portrait (`set_rendering_enabled`). It's lazily created the
  first time a `MODEL_3D` line is shown, so 2D-only cutscenes never spin one up.
- Sample: `res://shared/data/cutscenes/intro_festquest.tres` (text + BBCode, manual advance, fade in
  / dissolve out) — loads first in the editor.
