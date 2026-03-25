# autoloads/signal_bus.gd
class_name SignalBus
extends Node

## Platform-wide pub/sub hub. No system holds a direct reference to another's node.
## Emitters call  SignalBus.<signal>.emit(...)
## Listeners call SignalBus.<signal>.connect(callback) in their _ready().
## Only platform-level signals live here — game-specific signals stay in their plugin.

# ── Plugin / layer lifecycle ─────────────────────────────────────────────────
signal mini_game_started(game_id: StringName)
signal mini_game_suspended(game_id: StringName)
signal mini_game_resumed(game_id: StringName)
## Emitted after GameLayerMgr successfully pushes a new layer.
## layer_id: String — the scene_path (or game_id) of the layer that became active
## context: GameContext — the normalized context passed to the layer
signal layer_became_active(layer_id: String, context: GameContext)

# ── CyberGIRL overlay ────────────────────────────────────────────────────────
signal cyber_girl_opened
signal cyber_girl_closed

# ── Save / load ──────────────────────────────────────────────────────────────
signal save_requested(slot: int)
signal load_requested(slot: int)
signal save_completed(slot: int, success: bool)
signal load_completed(slot: int, success: bool)

# ── Currency (platform-level, visible across all layers) ─────────────────────
signal credits_changed(new_total: int)
signal doubloons_changed(new_total_copper: int)

# ── Mod system ───────────────────────────────────────────────────────────────
signal mod_loaded(mod_id: StringName)
signal mod_error(mod_id: StringName, message: String)

# ── Decryption ───────────────────────────────────────────────────────────────
signal decryption_level_changed(new_level: int)
