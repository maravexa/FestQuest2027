## ProfilingSession — capture a bounded, machine-readable runtime sample across a real scene.
## Added to /root by ProfilingMenu so a target scene can replace the menu without stopping capture.
class_name ProfilingSession
extends Node

const SAMPLE_SECONDS := 30.0
const WARMUP_SECONDS := 5.0
const SAMPLE_PERIOD := 0.25

var _case_id := ""
var _warmup_left := 0.0
var _sample_left := 0.0
var _accum := 0.0
var _samples: Array[Dictionary] = []

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

func begin(case_id: String, warmup_seconds := WARMUP_SECONDS, sample_seconds := SAMPLE_SECONDS) -> void:
	_case_id = case_id
	_warmup_left = warmup_seconds
	_sample_left = sample_seconds
	_accum = SAMPLE_PERIOD
	_samples.clear()
	get_viewport().set_meta("profiling_case", case_id)
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)

func _process(delta: float) -> void:
	if _case_id.is_empty():
		return
	if _warmup_left > 0.0:
		_warmup_left -= delta
		return
	_sample_left -= delta
	_accum += delta
	if _accum >= SAMPLE_PERIOD:
		_accum = 0.0
		_samples.append(_sample())
	if _sample_left <= 0.0:
		_finish()

func _sample() -> Dictionary:
	var vp := get_viewport()
	return {
		"fps": Performance.get_monitor(Performance.TIME_FPS),
		"process_ms": Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		"physics_ms": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		"cpu_render_ms": RenderingServer.viewport_get_measured_render_time_cpu(vp.get_viewport_rid()),
		"gpu_render_ms": RenderingServer.viewport_get_measured_render_time_gpu(vp.get_viewport_rid()),
		"draw_calls": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"primitives": Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		"objects": Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
		"nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		"texture_bytes": Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED),
	}

func _finish() -> void:
	var dir := "user://profiling"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var path := "%s/%s-%d.json" % [dir, _case_id, Time.get_unix_time_from_system()]
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify({"case": _case_id, "warmup_seconds": WARMUP_SECONDS, "sample_seconds": SAMPLE_SECONDS, "samples": _samples}, "  "))
	file.close()
	print("[Profiling] Saved %d samples: %s" % [_samples.size(), path])
	_case_id = ""
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), false)
