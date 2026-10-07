# Icons & Minions half-board backgrounds

Each file is one player's side of the board, authored at **2880 × 640 px** (a **9:2** ratio).
The runtime uses aspect-preserving cover cropping; it never stretches the image. Keep essential
subjects inside the central 80% of the width and central 70% of the height so narrow viewports and
safe-area adjustments can crop the outer edges without losing important detail.

For new art, export an opaque sRGB PNG at 2880 × 640. Avoid text, UI-like frames, card-slot outlines,
and important detail beneath the board's play rows. The opponent and player images are independent;
the renderer places one in each half of the full board.

`parchment_table.png` and `cyber_grid.png` were generated with OpenAI image generation and then
center-cropped/resampled to this contract.
