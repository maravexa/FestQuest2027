# Making a FestQuest Tattoo

Tattoos in FestQuest are painted in the character creator's **TATTOO** paint mode, and saved as a small,
shareable `TattooDesign` file. They are **texture-space** body paint — they live in the skin's UV, so they
stay anchored to the skin across every body morph (skinny↔heavy), pose, and animation. No decals, no limits.

> **The canonical tattoo is a STROKE LIST, not an image.** A `TattooDesign` stores your brush strokes
> (brush, path, size, colour, layer, blend mode) in UV space — resolution-independent. The game *bakes* it
> to a texture on demand (high-res for normal play, low-res for the retro "in-VR-game" look). Share the
> small `.tres`, not a 2048² PNG.

---

## Painting

1. Open the Character Creator and go to the **Appearance → TATTOO** section.
2. Toggle **Paint Mode: On**.
3. Pick a **Brush** (Pen = crisp, Marker = soft, Spray = stipple, Stamp = solid), an **Ink** colour, and a
   **Size**. Optionally set **Symmetry** (Left/Right or Top/Bottom) to mirror as you paint.
4. **Drag on the character** to ink. You can paint anywhere on the body and head — a stroke that crosses the
   neck reads continuously (the head and body share one paint surface).
5. **Undo Stroke** pops your last stroke; **Clear** wipes the design.

Painting happens in the neutral pose. Because the tattoo is stored in UV space, it then follows the body when
you change the build sliders or when the character animates — that's the whole point.

## What you can't do (by design)

- No painting "through" the model onto the far side — the brush only inks the nearest surface.
- No layer-by-layer PSD editing — just simple ordered strokes (later strokes draw on top; `layer` orders
  them; blend modes are normal / multiply / add / overlay / erase).
- No decal stickers and no AI image generation — this is hand-painted texture-space ink only.

## Saving & sharing

A design is a `TattooDesign` resource. It saves to a `.tres` and reloads **pixel-identically** (same strokes
→ same bake). To share, hand someone the `.tres`; they load it onto a character with the same body version
(`target_body_version` must match — a design painted on `body_v1` needs a `body_v1` character). The design is
also stored in the character's `CharacterDefinition.tattoo`, so it travels with the character and shows up on
the overworld model, the inventory preview, cards, and the portrait.

## Tips

- **Seams:** you won't see gaps at UV island edges — the baker dilates strokes a few pixels past every edge.
- **Crossing the neck:** the head and body use one shared tattoo atlas, so a collar/neck tattoo joins cleanly.
- **Retro contexts:** inside an in-VR retro game the tattoo re-bakes at low resolution automatically; expect a
  chunkier read there (it's the same design, just pixelated to match the PSX look).
- **Raised ink / sheen:** the skin shader can give ink a subtle raised-normal and a fresh-ink sheen — these
  are optional channels a design/skin can enable.
