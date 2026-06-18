## SceneTransition — a reusable full-screen "cover/reveal" transition overlay.
##
## Drop one in front of anything (a cutscene, a layer swap, a menu) and call play_in() to REVEAL the
## content under it (cover -> clear) or play_out() to COVER the content (clear -> cover) before a swap:
##
##     var t := SceneTransition.new()
##     add_child(t)                       # add LAST so it draws on top
##     await t.play_out(SceneTransition.Kind.FADE)   # screen now covered
##     # …load the next scene…
##     await t.play_in(SceneTransition.Kind.FADE)    # reveal it
##
## Both calls are awaitable. Effects are driven by a procedural shader (no screen-texture sampling,
## so it's GL-Compatibility safe). Progress is advanced from a wall-clock timer in _process (not a
## Tween), so transitions run correctly even while the SceneTree is paused (process_mode ALWAYS).
class_name SceneTransition
extends Control

## The transition styles. The integer values MUST match the @export_enum order stored on
## CutsceneDefinition (None, Fade, Wipe, Dissolve, Pixelate) so an authored int maps straight here.
enum Kind { NONE = 0, FADE = 1, WIPE = 2, DISSOLVE = 3, PIXELATE = 4 }

## Emitted whenever a play_in / play_out finishes (also what those methods await internally).
signal finished

const _SHADER_PATH := "res://shared/ui/transitions/cutscene_transition.gdshader"

var _rect: ColorRect
var _mat: ShaderMaterial

# Animation state (wall-clock driven so it survives SceneTree pause).
var _active: bool = false
var _from: float = 0.0
var _to: float = 0.0
var _duration: float = 0.6
var _start_ms: int = 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	set_process(false)


func _build() -> void:
	_rect = ColorRect.new()
	_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	var shader: Shader = load(_SHADER_PATH) as Shader
	if shader != null:
		_mat.shader = shader
	_rect.material = _mat
	_set_progress(0.0)
	_rect.visible = false
	add_child(_rect)


## REVEAL: animate cover -> clear (progress 1 -> 0). Use as a cutscene's intro / after a scene load.
## Awaitable; returns immediately for Kind.NONE.
func play_in(kind: int, duration: float = 0.6, cover: Color = Color(0, 0, 0, 1)) -> void:
	await _play(kind, 1.0, 0.0, duration, cover)


## COVER: animate clear -> cover (progress 0 -> 1). Use as a cutscene's outro / before a scene load.
## Awaitable; returns immediately for Kind.NONE. Leaves the screen fully covered when done.
func play_out(kind: int, duration: float = 0.6, cover: Color = Color(0, 0, 0, 1)) -> void:
	await _play(kind, 0.0, 1.0, duration, cover)


## Sets the screen instantly covered (no animation) — handy to pre-cover before the first reveal.
func cover_now(cover: Color = Color(0, 0, 0, 1)) -> void:
	_configure(Kind.FADE, cover)
	_rect.visible = true
	_set_progress(1.0)


func _play(kind: int, from: float, to: float, duration: float, cover: Color) -> void:
	# Guard against a caller that plays a transition the same frame it adds this node.
	if not is_node_ready():
		await ready
	_configure(kind, cover)
	# NONE = no visual transition at all: leave the screen CLEAR for both reveal and cover, so a
	# "None" outro is a clean cut (no flash of cover colour) and a "None" intro just shows the beat.
	if kind == Kind.NONE:
		_set_progress(0.0)
		_rect.visible = false
		_finish_immediately()
		await finished
		return
	# A real effect with no time: jump straight to the end state (clear for reveal, covered for cover).
	if duration <= 0.0:
		_set_progress(to)
		_rect.visible = to > 0.0
		_finish_immediately()
		await finished
		return
	_rect.visible = true
	_from = from
	_to = to
	_duration = duration
	_start_ms = Time.get_ticks_msec()
	_set_progress(from)
	_active = true
	set_process(true)
	await finished


## Ends a transition this frame: deferred so an awaiting caller can subscribe before `finished` fires.
func _finish_immediately() -> void:
	_active = false
	set_process(false)
	finished.emit.call_deferred()


## Applies the per-play shader parameters: which pattern, the cover colour, and (for dissolve /
## pixelate) the cell grid, sized so blocks stay roughly square for the current aspect ratio.
func _configure(kind: int, cover: Color) -> void:
	if _mat == null:
		return
	_mat.set_shader_parameter("mode", maxi(1, kind))
	_mat.set_shader_parameter("cover_color", cover)
	var vp: Vector2 = get_viewport_rect().size
	var aspect: float = (vp.x / vp.y) if vp.y > 0.0 else 1.777
	if kind == Kind.PIXELATE:
		var bx: float = 28.0
		_mat.set_shader_parameter("cells", Vector2(bx, maxf(1.0, round(bx / aspect))))
		_mat.set_shader_parameter("softness", 0.02)
	else:
		var cx: float = 90.0
		_mat.set_shader_parameter("cells", Vector2(cx, maxf(1.0, round(cx / aspect))))
		_mat.set_shader_parameter("softness", 0.06)


func _set_progress(p: float) -> void:
	if _mat != null:
		_mat.set_shader_parameter("progress", clampf(p, 0.0, 1.0))


func _process(_delta: float) -> void:
	if not _active:
		return
	var elapsed: float = float(Time.get_ticks_msec() - _start_ms) / 1000.0
	var t: float = clampf(elapsed / maxf(_duration, 0.0001), 0.0, 1.0)
	# Smoothstep easing for a softer in/out.
	var eased: float = t * t * (3.0 - 2.0 * t)
	var p: float = lerpf(_from, _to, eased)
	_set_progress(p)
	if t >= 1.0:
		_active = false
		set_process(false)
		# Hide the cover when we've fully revealed, keep it when we've fully covered.
		_rect.visible = _to > 0.0
		finished.emit()
