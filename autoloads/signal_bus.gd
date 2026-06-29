# autoloads/signal_bus.gd
extends Node

## Platform-wide pub/sub hub. No system holds a direct reference to another's node.
## Emitters call  SignalBus.<signal>.emit(...)
## Listeners call SignalBus.<signal>.connect(callback) in their _ready().
## Only platform-level signals live here — game-specific signals stay in their plugin.

# ── Plugin / layer lifecycle ─────────────────────────────────────────────────
@warning_ignore("unused_signal")
signal mini_game_started(game_id: StringName)
@warning_ignore("unused_signal")
signal mini_game_suspended(game_id: StringName)
@warning_ignore("unused_signal")
signal mini_game_resumed(game_id: StringName)
## Emitted after GameLayerMgr successfully pushes a new layer.
## layer_id: String — the scene_path (or game_id) of the layer that became active
## context: GameContext — the normalized context passed to the layer
@warning_ignore("unused_signal")
signal layer_became_active(layer_id: String, context: GameContext)

# ── CyberGIRL overlay ────────────────────────────────────────────────────────
@warning_ignore("unused_signal")
signal cyber_girl_opened
@warning_ignore("unused_signal")
signal cyber_girl_closed

# ── Save / load ──────────────────────────────────────────────────────────────
@warning_ignore("unused_signal")
signal save_requested(slot: int)
@warning_ignore("unused_signal")
signal load_requested(slot: int)
@warning_ignore("unused_signal")
signal save_completed(slot: int, success: bool)
@warning_ignore("unused_signal")
signal load_completed(slot: int, success: bool)

# ── Currency (platform-level, visible across all layers) ─────────────────────
@warning_ignore("unused_signal")
signal credits_changed(new_total: int)
@warning_ignore("unused_signal")
signal doubloons_changed(new_total_copper: int)

# ── Mod system ───────────────────────────────────────────────────────────────
@warning_ignore("unused_signal")
signal mod_loaded(mod_id: StringName)
@warning_ignore("unused_signal")
signal mod_error(mod_id: StringName, message: String)

# ── Decryption ───────────────────────────────────────────────────────────────
@warning_ignore("unused_signal")
signal decryption_level_changed(new_level: int)

# ── Crafting / Cooking stations ──────────────────────────────────────────────
## Requests to open a station menu over the overworld. Emitted by the station terminals
## and by the Dev Menu; the overworld controller listens and shows the StationMenu.
@warning_ignore("unused_signal")
signal open_crafting_requested
@warning_ignore("unused_signal")
signal open_cooking_requested

# ── Script Forge ─────────────────────────────────────────────────────────────
## Request to open the Script Forge (compile/decompile Scripts from code snippets) over
## the overworld. Emitted by the Dev Menu (and, later, a Script Forge terminal); the
## overworld controller listens and shows the ScriptForgeMenu.
@warning_ignore("unused_signal")
signal open_script_forge_requested

# ── Blacksmith ───────────────────────────────────────────────────────────────
## Request to open the Blacksmith forge (assemble weapons from components / disassemble gear) over the
## overworld. Emitted by the Blacksmith station terminal + the Dev Menu; the overworld controller listens.
@warning_ignore("unused_signal")
signal open_blacksmith_requested

# ── Weapons vendor ───────────────────────────────────────────────────────────
## Request to open the dockside weapons vendor (buy random single-blade weapon permutations for Credits).
## Emitted by the WeaponsVendorStation terminal; the overworld controller listens.
@warning_ignore("unused_signal")
signal open_weapons_vendor_requested
