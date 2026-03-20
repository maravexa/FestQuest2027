## Test harness for the CyberGIRL shell (Phase 5).
## Simulates what FF27 will do: registers as the base layer and opens the CyberGIRL.
##
## Verification checklist (run manually in the Godot editor):
##   1. Press "Open CyberGIRL" → overlay appears, this scene pauses (process_mode = DISABLED).
##   2. Select "Icons TCG" → TCG main menu appears inside the CyberGIRL SubViewport.
##   3. Select "Tournament Brackets" → bracket selector shows act1_winners / act1_losers.
##   4. Select act1_winners → bracket detail shows 3 rounds (Grunt, Guardian, Alpha).
##   5. Press "Begin Round" → match starts (auto-resolves via TCGMatchManager).
##   6. Back out from any screen → clean pop back to the previous menu.
##   7. Close CyberGIRL → overlay disappears, this scene resumes.
##   8. Verify: GameLayerMgr.get_stack_depth() == 0 after closing.
##   9. Verify: this scene is no longer paused (status label updates again).
##
## Edge case tests:
##   - Open → TCG → Brackets → Begin Round → close mid-tournament → stack depth = 0, no orphans.
##   - Open → TCG → Back → TCG again → Back → Close → clean state.
extends Control

@onready var _open_btn: Button = $VBoxContainer/OpenCyberGirlButton
@onready var _status_label: Label = $VBoxContainer/StatusLabel
@onready var _depth_label: Label = $VBoxContainer/DepthLabel

func _ready() -> void:
	# Register as the base layer so GameLayerMgr knows what to pause/resume.
	GameLayerMgr.register_base_layer(self)

	_open_btn.pressed.connect(_on_open_cyber_girl_pressed)
	GameLayerMgr.cyber_girl_opened.connect(_on_cyber_girl_opened)
	GameLayerMgr.cyber_girl_closed.connect(_on_cyber_girl_closed)
	GameLayerMgr.layer_pushed.connect(_on_layer_pushed)
	GameLayerMgr.layer_popped.connect(_on_layer_popped)

	_status_label.text = "Test harness ready. Press 'Open CyberGIRL' to begin."
	_update_depth()

func _process(_delta: float) -> void:
	# This update only runs while this scene is NOT paused (i.e., CyberGIRL is closed).
	_update_depth()

func _on_open_cyber_girl_pressed() -> void:
	GameLayerMgr.open_cyber_girl()

func _on_cyber_girl_opened() -> void:
	_status_label.text = "CyberGIRL opened. Base layer paused."
	_update_depth()

func _on_cyber_girl_closed() -> void:
	_status_label.text = "CyberGIRL closed. Base layer resumed. Stack depth: %d" % GameLayerMgr.get_stack_depth()
	_update_depth()

func _on_layer_pushed(scene_path: String) -> void:
	_depth_label.text = "Stack depth: %d  (pushed: %s)" % [GameLayerMgr.get_stack_depth(), scene_path.get_file()]

func _on_layer_popped() -> void:
	_depth_label.text = "Stack depth: %d  (popped)" % GameLayerMgr.get_stack_depth()

func _update_depth() -> void:
	if is_instance_valid(_depth_label):
		_depth_label.text = "Stack depth: %d" % GameLayerMgr.get_stack_depth()
