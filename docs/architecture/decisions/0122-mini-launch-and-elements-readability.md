# 0122 — Explicit mini-game launch identity and Elements readability

The Icons Mini launcher offers enabled reviewed Elements as its own entry. The base TCG entry selects core TCG regardless of the saved mod toggle. This identity is transient in TCGRulesetHost, cleared when the launcher mounts; no mod preference or save identity is rewritten. Other hosts retain the existing default selection. Loading gives click feedback and two frames before a threaded scene-resource request; instantiation remains on the main thread. A generation token cancels interrupted requests and duplicate entry is guarded.

Elements attack cadence retains its frame ratios. Speed scales are 1.4, 0.7, 0.25; AI action delays are 0.7, 0.25, 0.025 seconds. First-action handoff after causal presentation settles is 1.4, 1.0, 0.65 seconds. Opponent flash hold/fade is separately 4/2, 2.8/1.4, 1.4/0.7 seconds, doubling the previous visible lifetime. Cosmetic flashes never gate gameplay or delay state updates.

Mini-game title exits return immediately only when their standalone return target is Icons Mini. The Icons Mini application-exit confirmation and unsaved-result warnings remain intact.

Private Lobotomizer feedback resolves the exact Parallel Universe placement. A positive attack completely absorbed by shield uses the original Stoneskin clip as intentional feedback, distinct from hit and evade. Dimensional/Phase Shield display charges are actual duration charges; Bone Wall charges retain their per-hit meaning. The final charge remains visible. No shield mechanics change.
