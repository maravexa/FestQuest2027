# Verification

## Scope

Verification artifacts live primarily in `tools/`: Godot verification scenes, probes, static checks, balance simulation, and asset/build utilities.

## Working rules

- Use the narrowest existing check that covers the changed behavior.
- Treat a passing parser/import check as limited evidence, not proof that all affected scenes and behavior work.
- For broad GDScript changes, use `tools/verify_scripts_parse.tscn` when Godot is available; it force-loads scripts beyond the normal editor import path.
- Consult the relevant system or tool README before running a tool. Some tools need a scene entry point, initialized autoloads, generated input, or external workstation software.

## Primary locations

- `tools/verify_*.tscn` and `tools/verify_*.gd`: focused checks
- `tools/probe_*.tscn` and `tools/probe_*.gd`: diagnostic/manual probes
- `tools/tcg_sim/`: headless balance simulation
- `tools/blender/`: workstation asset recipes and validators

## Related knowledge

- [build and export](build-and-export.md)
- [Icons TCG contract verification](../games/icons-tcg/verification.md) — isolated runner, observed results, and gaps
- [Icons TCG landing page](../games/icons-tcg/README.md)
- [IconsTD contract verification](../games/icons-td/verification.md) — isolated TD runner, restart checks and coverage limits
- [FestQuest overworld landing page](../games/festquest-overworld/README.md)
