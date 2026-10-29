extends RefCounted
## Private build payload and legacy local import. Public builds read neither.
const HASHES = preload("res://mods/iconic_elements/scripts/private_audio_fingerprints.gd")
const FORMAT := "iconic-elements-private-audio-v1"
const STORE := "user://private_elements_audio/bundle.json"
const ENABLED := "user://private_elements_audio/enabled"
const MAX_BYTES := 2000000
# Verified reference decode of the original 2475 MP3; bytes remain private.
const PCM_SHA256 := {"2475": "d068a7cfda3b08fb2023d76351d6095cf84d63eadca6cbc4a71744c9bbb87288"}
static var _pcm: Dictionary = {}
static var _source_clips: Dictionary = {}
const SOURCE := "res://mods/iconic_elements/private_source_audio/"
static func source_enabled() -> bool:
	return OS.has_feature("editor") and FileAccess.file_exists(SOURCE + "15.mp3")

static func source_clip(id: String) -> PackedByteArray:
	if not source_enabled() or not HASHES.SHA256.has(id): return PackedByteArray()
	if _source_clips.has(id): return _source_clips[id]
	var path := SOURCE + id + ".mp3"
	if FileAccess.get_sha256(path) != HASHES.SHA256[id]: return PackedByteArray()
	_source_clips[id] = FileAccess.get_file_as_bytes(path)
	return _source_clips[id]

const PACKAGED := "res://private_elements_audio/bundle.json"
static var _clips: Dictionary = {}
static var _packaged_clips: Dictionary = {}
static var _packaged_checked := false

static func export_requested(features: PackedStringArray, explicit_switch: String) -> bool:
	return explicit_switch == "1" and features.has("private_elements_audio") and features.has("private_elements_audio_bundled")

static func bundled_enabled() -> bool:
	return OS.has_feature("private_elements_audio") and OS.has_feature("private_elements_audio_bundled")

static func bundled_clip(id: String) -> PackedByteArray:
	if not bundled_enabled():
		return PackedByteArray()
	if not _packaged_checked:
		_packaged_checked = true
		var result := validate(_read(PACKAGED))
		if result.has("error"):
			push_error("Private bundled audio failed validation: " + str(result.error))
		else:
			_packaged_clips = result.clips
			_pcm = result.get("pcm", {})
	return _packaged_clips.get(id, PackedByteArray())


static func available() -> bool:
	return OS.has_feature("editor") or OS.has_feature("private_elements_audio")

static func enabled() -> bool:
	return available() and FileAccess.file_exists(ENABLED)

static func validate(data: PackedByteArray) -> Dictionary:
	if data.size() > MAX_BYTES:
		return {"error": "Bundle is too large."}
	var parser := JSON.new()
	if parser.parse(data.get_string_from_utf8()) != OK:
		return {"error": "Not a valid JSON audio bundle."}
	var value: Variant = parser.data
	if not value is Dictionary or value.get("format", "") != FORMAT or not value.get("clips") is Dictionary:
		return {"error": "Not an Elements private audio bundle."}
	var encoded: Dictionary = value.clips
	if encoded.size() != HASHES.SHA256.size():
		return {"error": "Bundle must contain all 33 verified clips."}
	var decoded: Dictionary = {}
	for id: String in HASHES.SHA256:
		if not encoded.get(id) is String:
			return {"error": "Missing clip " + id}
		var bytes := Marshalls.base64_to_raw(encoded[id])
		var hash := HashingContext.new()
		hash.start(HashingContext.HASH_SHA256)
		hash.update(bytes)
		if hash.finish().hex_encode() != HASHES.SHA256[id]:
			return {"error": "Altered clip " + id}
		decoded[id] = bytes
	var pcm: Dictionary = {}
	var encoded_pcm: Variant = value.get("pcm_f32_stereo_44100", {})
	if not encoded_pcm is Dictionary:
		return {"error": "Invalid reference PCM."}
	for id: String in encoded_pcm:
		if not PCM_SHA256.has(id) or not encoded_pcm[id] is String:
			return {"error": "Unknown reference PCM."}
		var bytes := Marshalls.base64_to_raw(encoded_pcm[id])
		var hash := HashingContext.new()
		hash.start(HashingContext.HASH_SHA256)
		hash.update(bytes)
		if hash.finish().hex_encode() != PCM_SHA256[id]:
			return {"error": "Altered reference PCM " + id}
		pcm[id] = bytes
	return {"clips": decoded, "pcm": pcm}

static func _read(path: String) -> PackedByteArray:
	# Native Android picker returns a scoped content URI. FileAccess handles it.
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return PackedByteArray()
	# Bound the read even for providers that do not report a length.
	return file.get_buffer(MAX_BYTES + 1)

static func _atomic_write(path: String, data: PackedByteArray) -> Error:
	var error := DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if error != OK:
		return error
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_buffer(data)
	file.flush()
	error = file.get_error()
	file.close()
	if error != OK:
		return error
	return DirAccess.rename_absolute(path + ".tmp", path)

static func import_path(path: String) -> String:
	if not available():
		return "Private audio is unavailable in this build."
	var data := _read(path)
	var result := validate(data)
	if result.has("error"):
		return str(result.error)
	if _atomic_write(STORE, data) != OK:
		return "Could not save the bundle in app-private storage."
	_clips = result.clips
	# Import alone does not opt in. The user must explicitly enable playback.
	return ""

static func set_enabled(value: bool) -> String:
	if not available():
		return "Private audio is unavailable in this build."
	if not value:
		if FileAccess.file_exists(ENABLED) and DirAccess.remove_absolute(ENABLED) != OK:
			return "Could not disable private audio."
		return ""
	var result := validate(_read(STORE))
	if result.has("error"):
		return "Import a verified bundle before enabling private audio."
	_clips = result.clips
	if _atomic_write(ENABLED, "enabled\n".to_utf8_buffer()) != OK:
		return "Could not save the audio preference."
	return ""

static func clip(id: String) -> PackedByteArray:
	if not enabled():
		return PackedByteArray()
	if _clips.is_empty():
		var result := validate(_read(STORE))
		if result.has("error"):
			return PackedByteArray()
		_clips = result.clips
	return _clips.get(id, PackedByteArray())

## Optional verified decoder-normalized source; legacy bundles retain MP3 playback.
static func reference_pcm(id: String) -> PackedByteArray:
	if source_enabled() and PCM_SHA256.has(id) and not _pcm.has(id):
		var path := SOURCE + id + ".reference.f32"
		if FileAccess.get_sha256(path) == PCM_SHA256[id]: _pcm[id] = FileAccess.get_file_as_bytes(path)
	if bundled_enabled():
		bundled_clip(id)
	elif OS.has_feature("editor") and OS.get_environment("ICONIC_PRIVATE_AUDIO") == "1":
		var path := OS.get_environment("ICONIC_PRIVATE_REFERENCE_BUNDLE")
		if _pcm.is_empty() and path.is_absolute_path():
			var result := validate(_read(path))
			if not result.has("error"):
				_pcm = result.get("pcm", {})
	return _pcm.get(id, PackedByteArray())

static func prepared_placement(offset: int) -> AudioStreamWAV:
	if not bundled_enabled():
		return null
	var index = preload("res://mods/iconic_elements/scripts/prepared_audio_fingerprints.gd")
	var key := str(offset)
	if not index.ROWS.has(key):
		return null
	var path := "res://private_elements_audio/placements/" + key + ".wav"
	if not FileAccess.file_exists(path):
		return null
	if FileAccess.get_sha256(path) != str(index.ROWS[key].sha256):
		push_error("Private placement PCM fingerprint mismatch: " + key)
		return null
	var bytes := FileAccess.get_file_as_bytes(path)
	# The verified files have the canonical PCM WAV header emitted by Godot.
	if bytes.size() != 44 + int(index.ROWS[key].frames) * 4 or bytes.slice(0,4).get_string_from_ascii() != "RIFF":
		push_error("Private placement PCM header mismatch: " + key)
		return null
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = int(index.ROWS[key].rate)
	stream.stereo = true
	stream.data = bytes.slice(44)
	stream.set_meta("original_sha256", HASHES.SHA256[str(index.ROWS[key].sound_id)])
	stream.set_meta("original_placement", offset)
	return stream
