extends RefCounted
## Presentation policy, not rules. Original IDs are artifact-local, partially mapped.
const Presentation = preload("res://mods/iconic_elements/scripts/ability_presentation.gd")
static var _custom_cues: Dictionary = {}
const HASHES = preload("res://mods/iconic_elements/scripts/private_audio_fingerprints.gd")
const Bundle = preload("res://mods/iconic_elements/scripts/private_audio_bundle.gd")
const Enhancement = preload("res://mods/iconic_elements/scripts/ability_audio_policy.gd")
static var _enhancement_voices: Dictionary = {}
static var _streams: Dictionary = {}
const Placements = preload("res://mods/iconic_elements/scripts/original_placements.gd")
static var _placement_streams: Dictionary = {}
static var _lifetimes: Dictionary = {}
static var _clip_lifetimes: Dictionary = {}
static var _played_cues: Dictionary = {}

static func cancel_owner(owner: int) -> void:
	_lifetimes[owner] = int(_lifetimes.get(owner, 0)) + 1
	AudioMgr.stop_sfx_owner(owner)
	_enhancement_voices.erase(owner)

static func placement_stream(row: Dictionary) -> AudioStream:
	var id := str(row.get("sound_id", ""))
	var source := original_stream(id)
	if source == null:
		return null
	var key := str(row.get("offset", ""))
	if _placement_streams.has(key):
		return _placement_streams[key]
	var prepared := Bundle.prepared_placement(int(row.offset))
	if prepared != null:
		_placement_streams[key] = prepared
		return prepared
	var definition: Dictionary = Placements.DEFINITIONS[id]
	var source_rate: float = [5512.5, 11025.0, 22050.0, 44100.0][(int(definition.flags) >> 2) & 3]
	var rate := float(AudioServer.get_mix_rate())
	var begin := int(row.get("in_sample") if row.get("in_sample") != null else 0)
	var end := int(row.get("out_sample") if row.get("out_sample") != null else round(float(definition.samples) * 44100.0 / source_rate))
	var frames := maxi(1, int(round((float(end - begin) / 44100.0 + 1.0 / source_rate) * rate)))
	var playback := source.instantiate_playback()
	# Decode from the beginning: MP3 time seeks can reset the bit reservoir and
	# resampler phase, changing short trimmed cues. Discard exact output samples.
	var prefix := maxi(0, int(round((float(definition.seek_samples) / source_rate + float(begin) / 44100.0) * rate)))
	playback.start(0.0)
	var samples := playback.mix_audio(1.0, prefix + frames).slice(prefix)
	var reference := Bundle.reference_pcm(id)
	if not reference.is_empty():
		# Reference PCM is decoded at 44.1 kHz, before SOUNDINFO clipping/envelopes.
		# Avoid the platform MP3 decoder's demonstrated stereo discrepancy for 2475.
		var source_begin := float(definition.seek_samples) * 44100.0 / source_rate + float(begin)
		for i in frames:
			var position := source_begin + float(i) * 44100.0 / rate
			var index := int(floor(position))
			var weight := position - float(index)
			if (index + 1) * 8 + 8 <= reference.size():
				var a := Vector2(reference.decode_float(index * 8), reference.decode_float(index * 8 + 4))
				var b := Vector2(reference.decode_float((index + 1) * 8), reference.decode_float((index + 1) * 8 + 4))
				samples[i] = a.lerp(b, weight)
	playback.stop()
	var loops := maxi(1, int(row.get("loop_count") if row.get("loop_count") != null else 1))
	var bytes := PackedByteArray()
	bytes.resize(frames * loops * 4)
	var envelope: Array = row.get("envelopes", [])
	for i in frames:
		var value: Vector2 = samples[i] if i < samples.size() else Vector2.ZERO
		var gains := Vector2.ONE
		if not envelope.is_empty():
			var position := float(i) * 44100.0 / rate
			var left: Dictionary = envelope[0]
			var right: Dictionary = envelope[-1]
			for point: Dictionary in envelope:
				if float(point.sample) <= position:
					left = point
				if float(point.sample) >= position:
					right = point
					break
			var weight := clampf((position - float(left.sample)) / maxf(1.0, float(right.sample) - float(left.sample)), 0.0, 1.0)
			gains = Vector2(lerpf(float(left.left), float(right.left), weight), lerpf(float(left.right), float(right.right), weight)) / 32768.0
		value *= gains
		for loop_index in loops:
			var offset := (loop_index * frames + i) * 4
			bytes.encode_s16(offset, clampi(int(round(value.x * 32767.0)), -32768, 32767))
			bytes.encode_s16(offset + 2, clampi(int(round(value.y * 32767.0)), -32768, 32767))
	var result := AudioStreamWAV.new()
	result.format = AudioStreamWAV.FORMAT_16_BITS
	result.mix_rate = int(rate)
	result.stereo = true
	result.data = bytes
	result.set_meta("original_sha256", HASHES.SHA256[id])
	result.set_meta("original_placement", int(row.offset))
	_placement_streams[key] = result
	return result

static func placement_for(id: String, key: String, target_kind: String = "creature") -> Dictionary:
	var aliases := {"death": "die2", "snipe": "arrow", "sniper": "arrow", "antimatter": "entropy", "enchant": "immortal", "quint": "immortal", "dshield": "immortal", "precognition": "hasten", "evolve": "hatch", "rebirth": "hatch", "readiness": "hatch", "deadalive": "fakedeath", "stoneform": "stoneskin", "bless": "holy light", "shield_block": "stoneskin", "lobotomize": "parallel", "parallel_copy": "parallel", "reverse time": "hasten", "rewind": "hasten", "parallel universe": "parallel", "ice bolt": "icebolt", "fire bolt": "firebolt", "drain life": "drainlife", "poison_applied": "poison", "heal": "heal", "holylight": "holy light", "gpullspell": "gravity pull", "mitosisspell": "mitosis", "swave": "Shockwave", "sskin": "stoneskin"}
	key = str(aliases.get(key, key))
	var nested := {"icebolt": "2420", "firebolt": "2424", "nova": "2700", "nova2": "2700", "blacknova": "2700", "drainlife": "2470"}
	if nested.has(key):
		for row: Dictionary in Placements.ROWS:
			if str(row.scope) == str(nested[key]) and str(row.sound_id) == id and str(row.label).is_empty():
				return row
	if key == "poison":
		key = "poison" if target_kind == "player" else "poisonfx"
	if key == "gpull":
		key = "gravity pull"
	var preferred := "2708" if target_kind == "player" else "2521"
	for scope: String in [preferred, "41", "2521", "2708", "2724", "2868", "root"]:
		for row: Dictionary in Placements.ROWS:
			if str(row.sound_id) == id and str(row.scope) == scope and str(row.label).to_lower() == key.to_lower():
				return row
	# Only a uniquely defined payload is safe without its timeline context.
	var candidate: Dictionary = {}
	for row: Dictionary in Placements.ROWS:
		if str(row.sound_id) == id:
			if not candidate.is_empty() and [candidate.in_sample, candidate.out_sample, candidate.loop_count, candidate.envelopes] != [row.in_sample, row.out_sample, row.loop_count, row.envelopes]:
				return {}
			candidate = row
	return candidate

static func play_event_sequence(event: Dictionary, card: Dictionary) -> void:
	var key := ability_key(event, card)
	if str(event.get("type", "")) not in ["ability_target", "ability_used", "ability_name", "attack_target"]:
		key = str(event.get("semantic", event.get("type", "")))
	if str(event.get("type", "")) == "health_change":
		key = "heal" if int(event.get("amount", 0)) > 0 else ""
	if str(event.get("type", "")) == "attack_target":
		var damage := int(event.get("damage", 0))
		if bool(event.get("shield_absorbed", false)):
			key = "shield_block"
		elif damage <= 0:
			return
		else:
			key = "hit%d" % (int(floor(sqrt(float(damage + 1)))) - 1)
	var owner := int(event.get("audio_owner", 0))
	var token := int(_lifetimes.get(owner, 0))
	var cue_key := "%d:%s:%d:%d:%s" % [owner, str(event.get("presentation_id", "")), int(event.get("source_uid", -1)), int(event.get("target_uid", event.get("uid", -1))), key]
	if not str(event.get("presentation_id", "")).is_empty():
		if _played_cues.has(cue_key):
			return
		_played_cues[cue_key] = true
		if _played_cues.size() > 2048:
			_played_cues.erase(_played_cues.keys()[0])
	if key in ["lightning", "thunderstorm", "rain of fire"]:
		# Original empty/immune boards dispatch no creature effect. Spell-play
		# fallback cannot substitute for an eligible target's actual arrival.
		if str(event.get("type", "")) != "ability_target":
			return
		var storm_key := "%d:%s:%s" % [owner, str(event.get("presentation_id", "")).get_slice(":", 0), key]
		if key in ["lightning", "thunderstorm"]:
			if _played_cues.has(storm_key):
				return
			_played_cues[storm_key] = true
			# Every target restarts the same original root sound controller in
			# this frame: one two-cue lightning sequence, not one per target.
			await play_timeline("41", "lightning", owner)
		else:
			var target_clip := "%d:%d" % [owner, int(event.get("target_uid", -1))]
			var target_token := int(_clip_lifetimes.get(target_clip, 0)) + 1
			_clip_lifetimes[target_clip] = target_token
			var rng := RandomNumberGenerator.new()
			rng.randomize()
			var row: Dictionary = {}
			for candidate: Dictionary in Placements.ROWS:
				if int(candidate.offset) == 6147071:
					row = candidate
			var stream := placement_stream(row)
			# Original frame 407 jumps forward 0..9 frames; sound at 418.
			await wait_until_audio_deadline(Time.get_ticks_usec() + int(round(float(rng.randi_range(2, 11)) * 1000000.0 / 21.0)))
			if int(_lifetimes.get(owner, 0)) == token and int(_clip_lifetimes.get(target_clip, 0)) == target_token and stream != null:
				AudioMgr.play_sfx_stream(&"elements_private/2412", stream, 0.0, 0.0, owner)
		return
	var ids := original_ids(event, card)
	if key.begins_with("hit"):
		ids = []
		for row: Dictionary in Placements.ROWS:
			if str(row.scope) == "41" and str(row.label) == key:
				ids.append(str(row.sound_id))
	var semantic := str(event.get("semantic", event.get("type", "")))
	var clip_key := "%d:%d" % [owner, int(event.get("target_uid", event.get("uid", event.get("source_uid", -1))))]
	if key in ["icebolt", "ice bolt", "firebolt", "fire bolt", "snipe", "sniper"]:
		clip_key += ":projectile:%s" % str(event.get("presentation_id", ""))
	var clip_token := int(_clip_lifetimes.get(clip_key, 0)) + 1
	if not ids.is_empty():
		_clip_lifetimes[clip_key] = clip_token
	# Prepare all segments before the first cue so decoding cannot consume a later gap.
	for id: String in ids:
		var prepared := placement_for(id, key, str(event.get("target_kind", "creature")))
		if not prepared.is_empty():
			placement_stream(prepared)
	if key in ["nova", "nova2", "blacknova"]:
		# Original sprite 2700 starts each of twelve stars at floor(random*10)+1;
		# its frame-10 cue therefore lands 0..9 frames later. Cosmetic RNG is
		# independent of the engine's deterministic match RNG.
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		var delays: Array[int] = []
		for star in 12:
			delays.append(rng.randi_range(0, 9))
		delays.sort()
		var origin := Time.get_ticks_usec()
		var stream := placement_stream(placement_for("40", key))
		for frame: int in delays:
			await wait_until_audio_deadline(origin + int(round(float(frame) * 1000000.0 / 21.0)))
			if int(_lifetimes.get(owner, 0)) != token or int(_clip_lifetimes.get(clip_key, 0)) != clip_token:
				return
			if stream != null:
				AudioMgr.play_sfx_stream(&"elements_private/40", stream, 0.0, 0.0, owner)
		return
	var deadline := Time.get_ticks_usec()
	for index in ids.size():
		var row := placement_for(str(ids[index]), key if not key.is_empty() else semantic, str(event.get("target_kind", "creature")))
		if row.is_empty():
			continue
		if index > 0:
			var prior := placement_for(str(ids[index - 1]), key, str(event.get("target_kind", "creature")))
			var gap := maxi(0, int(row.frame) - int(prior.get("frame", row.frame)))
			if gap > 0:
				deadline += int(round(float(gap) * 1000000.0 / 21.0))
				await wait_until_audio_deadline(deadline)
		if int(_lifetimes.get(owner, 0)) != token or int(_clip_lifetimes.get(clip_key, 0)) != clip_token:
			return
		var stream := placement_stream(row)
		if stream != null:
			AudioMgr.play_sfx_stream(StringName("elements_private/" + str(ids[index])), stream, 0.0, 0.0, owner)


static func cue(event: Dictionary) -> Dictionary:
	var kind := str(event.get("type", ""))
	var semantic := str(event.get("semantic", kind))
	if kind == "health_change":
		semantic = "heal" if int(event.get("amount", 0)) > 0 else ""
	var table := {
		"poison_applied": ["attack_poison", "38", "common_debuff_fall"],
		"neuro_applied": ["", "", "common_debuff_fall"],
		"cure": ["attack_heal", "200", "common_buff_rise"],
		"heal": ["attack_heal", "2699" if str(event.get("target_kind", "")) == "player" else "", "common_buff_rise"],
		"parallel_copy": ["", "2427", "common_buff_rise"],
		"death": ["creature_death", "2475", ""],
		"remove": ["shield_break", "", ""],
		"replace": ["card_play", "", "common_buff_rise"],
		"aura_added": ["attack_magic", "", "common_buff_rise"],
		"aura_removed": ["attack_magic", "", "common_debuff_fall"],
		"quanta": ["", "", ""],
		"freeze": ["", "2482", "common_debuff_fall"],
		"delay": ["", "2397", "common_debuff_fall"],
		"unfrozen": ["", "2413", "common_buff_rise"],
		"undelay": ["", "", "common_buff_rise"],
	}
	if not table.has(semantic):
		if bool(event.get("visual_only", false)):
			return {"semantic": semantic, "sound": "", "original": "", "particle": "common_buff_rise"}
		return {}
	var values: Array = table[semantic]
	return {"semantic": semantic, "sound": values[0], "original": values[1], "particle": values[2]}

static func private_enabled() -> bool:
	return Bundle.source_enabled() or Bundle.bundled_enabled() or (OS.get_environment("ICONIC_PRIVATE_AUDIO") == "1" \
		and (OS.has_feature("editor") or OS.has_feature("private_elements_audio")))

static func external_root_allowed(root: String, resource_root: String, user_root: String) -> bool:
	if not root.is_absolute_path() or root.begins_with("res://") or root.begins_with("user://"):
		return false
	for forbidden: String in [resource_root.simplify_path().trim_suffix("/"), user_root.simplify_path().trim_suffix("/")]:
		if not forbidden.is_empty() and (root == forbidden or root.begins_with(forbidden + "/")):
			return false
	return true

static func original_stream(id: String) -> AudioStreamMP3:
	if id.is_empty() or not HASHES.SHA256.has(id):
		return null
	var imported := Bundle.bundled_clip(id) if Bundle.bundled_enabled() else Bundle.source_clip(id) if Bundle.source_enabled() else Bundle.clip(id)
	if not imported.is_empty():
		var stream := AudioStreamMP3.new()
		stream.data = imported
		return stream
	if not private_enabled():
		return null
	var root := OS.get_environment("ICONIC_PRIVATE_AUDIO_DIR").simplify_path()
	var resource_root := ProjectSettings.globalize_path("res://").simplify_path()
	# Embedded packs have no filesystem res:// root; do not treat empty as a prefix.
	if resource_root.is_empty():
		resource_root = OS.get_executable_path().get_base_dir()
	if not external_root_allowed(root, resource_root, ProjectSettings.globalize_path("user://")):
		return null
	var path := root.path_join(id + ".mp3")
	if FileAccess.get_sha256(path) != HASHES.SHA256[id]:
		return null
	if not _streams.has(path):
		var stream := AudioStreamMP3.new()
		stream.data = FileAccess.get_file_as_bytes(path)
		_streams[path] = stream
	return _streams[path]

## Names are native effect names, not card display names. Shared animation cues are explicit.
const ABILITY_CLIPS := {
	"antimatter": ["40"], "enchant": ["40"], "quint": ["40"], "dshield": ["40"],
	"precognition": ["2441"], "evolve": ["200", "2397"], "rebirth": ["200", "2397"],
	"readiness": ["200", "2397"], "deadalive": ["2475"], "stoneform": ["2492"], "bless": ["37"],
	"parallel": ["2427"], "parallel universe": ["2427"],
	"adrenaline": ["2489"], "rewind": ["2441"], "reverse time": ["2441"],
	"hatch": ["200", "2397"], "deja": ["2400"], "dejavu": ["2400"],
	"lightning": ["33"], "dive": ["2406"], "holylight": ["37"], "holy light": ["37"],
	"hasten": ["2441"], "lobotomize": ["2427"], "immolate": ["2412"],
	"burrow": ["2478", "2479"], "freeze": ["2482"], "delay": ["2397"],
	"gpull": ["40"], "gpullspell": ["40"], "gravity pull": ["40"], "immortal": ["40"], "wisdom": ["40"],
	"shockwave": ["34"], "swave": ["34"], "sskin": ["2492"], "stoneskin": ["2492"],
	"duality": ["2427"], "mitosis": ["37", "2509"], "mitosisspell": ["37", "2509"], "acceleration": ["40"],
	"integrity": ["37", "2492"], "miracle": ["37"],
	"icebolt": ["2412", "2413"], "ice bolt": ["2412", "2413"], "firebolt": ["2412"], "fire bolt": ["2412"], "drainlife": ["38"], "drain life": ["38"],
	"nova": ["40"], "nova2": ["40"], "blacknova": ["40"],
	"cloak": ["38"], "plague": ["38"], "ignite": ["2479"],
	"snipe": ["2406", "34", "2397"], "sniper": ["2406", "34", "2397"],
	"butterfly": ["2492"], "boneyard": [], "unburrow": ["2478", "2479"],
}

static func ability_key(event: Dictionary, card: Dictionary) -> String:
	var name := str(event.get("ability_name", "")).to_lower().trim_prefix("v_")
	if int(card.get("code", 0)) in [1606, 3606]:
		return "firebolt" # Explicit Deflagration feedback policy; other destroy skills are unchanged.
	if name == "storm":
		return "thunderstorm" if int(card.get("element", 0)) == 9 else "rain of fire" if int(card.get("element", 0)) == 6 else name
	if not name.is_empty():
		return name
	var skills: Variant = card.get("skills", {})
	if skills is Dictionary:
		name = str(skills.get("cast", skills.get("Cast", ""))).get_slice(" ", 0).to_lower().trim_prefix("v_")
	elif skills is Array:
		for group: Dictionary in skills:
			if str(group.get("event", "")).to_lower() in ["cast", "active"]:
				var entries: Array = group.get("skills", [])
				if not entries.is_empty():
					name = str(entries[0].get("id", entries[0].get("raw", ""))).get_slice(" ", 0).to_lower().trim_prefix("v_")
	if name == "storm":
		return "thunderstorm" if int(card.get("element", 0)) == 9 else "rain of fire" if int(card.get("element", 0)) == 6 else name
	return name

static func original_ids(event: Dictionary, card: Dictionary = {}) -> Array:
	var kind := str(event.get("type", ""))
	if kind == "attack_target":
		return ["2492"] if bool(event.get("shield_absorbed", false)) else ["34"] if int(event.get("damage", 0)) > 0 else []
	if kind in ["ability_target", "ability_used", "ability_name"]:
		var key := ability_key(event, card)
		if ABILITY_CLIPS.has(key):
			return ABILITY_CLIPS[key].duplicate()
		var result: Array = []
		var scope := "2708" if str(event.get("target_kind", "")) == "player" else "2521"
		for row: Dictionary in Placements.ROWS:
			if str(row.scope) == scope and str(row.label).to_lower() == key:
				result.append(str(row.sound_id))
		return result
	var effect := cue(event)
	return [effect.original] if not effect.is_empty() and not str(effect.original).is_empty() else []

static func play_sequence(ids: Array, key: String) -> void:
	for index in ids.size():
		if index > 0:
			var frames := 1
			if key in ["icebolt", "ice bolt"]:
				frames = 6
			elif key in ["snipe", "sniper"]:
				frames = 4 if index == 1 else 1
			elif key not in ["rewind", "reverse time", "hatch", "burrow", "unburrow", "settlement"]:
				frames = 0
			if frames > 0:
				await AudioMgr.get_tree().create_timer(float(frames) / 21.0).timeout
		play_original(str(ids[index]))

static func play_original(id: String) -> void:
	var stream := original_stream(id)
	if stream != null:
		AudioMgr.play_sfx_stream(StringName("elements_private/" + id), stream)

static func has_authored_audio(event: Dictionary, card: Dictionary) -> bool:
	var key := ability_key(event, card)
	if key in ["lightning", "thunderstorm", "rain of fire"]:
		return str(event.get("type", "")) == "ability_target"
	for id: String in original_ids(event, card):
		var cue_key := key if str(event.get("type", "")) in ["ability_target", "ability_used", "ability_name"] else str(event.get("semantic", event.get("type", "")))
		if str(event.get("type", "")) == "health_change":
			cue_key = "heal"
		if not placement_for(id, cue_key, str(event.get("target_kind", "creature"))).is_empty():
			return true
	return false

static func enhancement_offset(event: Dictionary, card: Dictionary, batch: Array, cards: Dictionary) -> int:
	if str(event.get("type", "")) != "ability_resolved":
		return 0
	var source := int(event.get("source_uid", -1))
	var start := int(event.get("audio_span_start", -1))
	var finish := int(event.get("observation_sequence", -1))
	var cast_action := false
	for related: Dictionary in batch:
		# The impact cue covers these shield reactions; do not layer a borrowed passive cue.
		if str(event.get("skill_id", "")) in ["evade100", "blockwithcharge"] and int(related.get("target_uid", -2)) == source and bool(related.get("shield_absorbed", false)):
			return 0
		var same_source := int(related.get("source_uid", -2)) == source
		var type := str(related.get("type", ""))
		if same_source and type in ["play", "ability_used", "ability_target"]:
			cast_action = true
		if same_source and type == "play" and str(card.get("kind", "")) == "spell":
			# Spell-play fallback starts authored self/global sequences (notably
			# Nova) without a separate targeted event in the native batch.
			if has_authored_audio({"type": "ability_used"}, card):
				return 0
		var index := int(related.get("observation_sequence", -1))
		if (index >= start and index < finish) or (same_source and type in ["ability_target", "ability_used"] and str(related.get("presentation_id", "")) == str(event.get("presentation_id", ""))):
			var related_card: Dictionary = cards.get(str(related.get("source_card_id", "")), card if same_source else {})
			if has_authored_audio(related, related_card):
				return 0
	# Rejected commands never reach this boundary. Guarded passive callbacks and
	# pure derived-state queries have no feedback; legal no-op casts acknowledge.
	if not bool(event.get("audio_changed", false)) and not cast_action:
		return 0
	# Preserve the authored empty/immune storm guard even for a legal no-op cast.
	if ability_key(event, card) in ["lightning", "thunderstorm", "rain of fire"]:
		return 0
	return Enhancement.donor(str(event.get("skill_id", "")), int(card.get("element", -1)))

static func play_enhancement(event: Dictionary) -> void:
	if not private_enabled():
		return
	var offset := int(event.get("enhancement_offset", 0))
	if offset == 0:
		return
	var owner := int(event.get("audio_owner", 0))
	var key := "enhance:%d:%s:%d:%s" % [owner, str(event.get("presentation_id", "")), int(event.get("source_uid", -1)), str(event.get("skill_id", ""))]
	if _played_cues.has(key):
		return
	_played_cues[key] = true
	if _played_cues.size() > 2048:
		_played_cues.erase(_played_cues.keys()[0])
	var voices: Array = _enhancement_voices.get(owner, [])
	voices = voices.filter(func(v): return is_instance_valid(v) and not v.is_queued_for_deletion() and v.playing)
	# Only borrowed cues are bounded; authored overlapping sequences are untouched.
	if voices.size() >= 16:
		var oldest: AudioStreamPlayer = voices.pop_front()
		oldest.stop()
		oldest.finished.emit()
	for row: Dictionary in Placements.ROWS:
		if int(row.offset) != offset:
			continue
		var stream := placement_stream(row)
		if stream != null:
			var capture := func(_id, _stream, voice):
				voice.set_meta("elements_enhancement", true)
				voices.append(voice)
			AudioMgr.sfx_started.connect(capture, CONNECT_ONE_SHOT)
			AudioMgr.play_sfx_stream(StringName("elements_private/" + str(row.sound_id)), stream, 0.0, 0.0, owner)
			if AudioMgr.sfx_started.is_connected(capture):
				AudioMgr.sfx_started.disconnect(capture)
		_enhancement_voices[owner] = voices
		return

static func play(event: Dictionary, card: Dictionary = {}) -> Dictionary:
	var effect := cue(event)
	if _play_custom(event, card): return effect
	if str(event.get("type", "")) == "ability_resolved":
		play_enhancement(event)
		return {}
	if str(card.get("sound_effect_id", "")) == "__none__":
		return effect
	if private_enabled():
		play_event_sequence(event, card)
		return effect
	if effect.is_empty():
		return effect
	var override := StringName(str(card.get("sound_effect_id", "")))
	if override != &"" and AudioMgr.sound_path(override) != "":
		AudioMgr.play_sfx(override)
		return effect
	var sound := StringName(str(effect.sound))
	if sound != &"":
		AudioMgr.play_sfx(sound)
	return effect

static func play_reel_cue(cue_name: String, owner: int = 0) -> void:
	if not private_enabled():
		return
	if cue_name == "reel_stop":
		AudioMgr.stop_sfx_owner(owner)
		return
	var frames := {"reel_loop": 4, "reel_lock1": 11, "reel_lock2": 19, "reel_settle": 28}
	if not frames.has(cue_name):
		return
	for row: Dictionary in Placements.ROWS:
		if str(row.scope) == "2868" and int(row.frame) == int(frames[cue_name]):
			var stream := placement_stream(row)
			if stream != null:
				AudioMgr.play_sfx_stream(StringName("elements_private/" + str(row.sound_id)), stream, 0.0, 0.0, owner)

static func play_field_card(kind: String, side: int, owner: int) -> void:
	var scope := ("2618" if side == 0 else "2674") if kind == "creature" else ("2567" if side == 0 else "2539")
	play_child_frame(scope, 3 if kind == "creature" else 2, owner)

static func play_opening(owner: int) -> void:
	if not private_enabled():
		return
	# Three fixed field controllers per seat initialize alongside the first
	# coin cue. This is field initialization, not a hand/deck draw sound.
	for row: Dictionary in Placements.ROWS:
		if str(row.scope) in ["2750", "2567", "2539"]:
			placement_stream(row)
	var token := int(_lifetimes.get(owner, 0))
	var deadline := Time.get_ticks_usec() + int(round(2000000.0 / 21.0))
	play_timeline("2750", "", owner, 1)
	await wait_until_audio_deadline(deadline)
	if int(_lifetimes.get(owner, 0)) != token:
		return
	for side in [0, 1]:
		for controller in 3:
			play_field_card("permanent", side, owner)

static func play_child_frame(scope: String, frame: int, owner: int = 0) -> void:
	if not private_enabled():
		return
	for row: Dictionary in Placements.ROWS:
		if str(row.scope) == scope and int(row.frame) == frame:
			var stream := placement_stream(row)
			if stream != null:
				AudioMgr.play_sfx_stream(StringName("elements_private/" + str(row.sound_id)), stream, 0.0, 0.0, owner)

static func play_timeline(scope: String, label: String, owner: int = 0, from_frame: int = -1) -> void:
	if not private_enabled():
		return
	var rows: Array = []
	for row: Dictionary in Placements.ROWS:
		if str(row.scope) == scope and str(row.label) == label:
			rows.append(row)
	if rows.is_empty():
		return
	for row: Dictionary in rows:
		placement_stream(row)
	var token := int(_lifetimes.get(owner, 0))
	var timeline_clip := "%d:timeline:%s" % [owner, scope]
	var timeline_token := int(_clip_lifetimes.get(timeline_clip, 0)) + 1
	_clip_lifetimes[timeline_clip] = timeline_token
	var deadline := Time.get_ticks_usec()
	var previous := int(rows[0].frame) if from_frame < 0 else from_frame
	for row: Dictionary in rows:
		var gap := int(row.frame) - previous
		previous = int(row.frame)
		if gap > 0:
			deadline += int(round(float(gap) * 1000000.0 / 21.0))
			await wait_until_audio_deadline(deadline)
		if int(_lifetimes.get(owner, 0)) != token or int(_clip_lifetimes.get(timeline_clip, 0)) != timeline_token:
			return
		var stream := placement_stream(row)
		if stream != null:
			AudioMgr.play_sfx_stream(StringName("elements_private/" + str(row.sound_id)), stream, 0.0, 0.0, owner)

## SceneTree timers can consume the current frame's already elapsed decode time.
## Absolute monotonic deadlines preserve original cue gaps even on a cold frame.
static func wait_until_audio_deadline(deadline: int) -> void:
	while Time.get_ticks_usec() < deadline:
		await AudioMgr.get_tree().process_frame

## Optional jukebox provider: definitions, not every trimmed placement variant.
static func jukebox_entries() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not DevTools.is_dev_tools_enabled() or not private_enabled(): return result
	for id: String in HASHES.SHA256:
		if original_stream(id) == null: continue
		result.append({"id": StringName("elements_private/" + id), "kind": "sfx",
			"title": clip_title(id), "group": "Elements (private)",
			"path": "", "elements_clip": id})
	return result
static func jukebox_stream(id: String) -> AudioStream:
	return original_stream(id) if DevTools.is_dev_tools_enabled() and private_enabled() else null

static func _play_custom(event: Dictionary, card: Dictionary) -> bool:
	var settings := Presentation.resolve(card, event)
	var id := str(settings.get("sound_effect_id", ""))
	if id == "__none__": return true
	if id.is_empty(): return false
	var clip := id.trim_prefix("elements_private/")
	var is_private := id.begins_with("elements_private/") and HASHES.SHA256.has(clip)
	var is_cc0 := id.begins_with("cc0_") and not AudioMgr.sound_path(StringName(id)).is_empty()
	if private_enabled() != is_private and not is_cc0: return false
	if not is_private and AudioMgr.sound_path(StringName(id)).is_empty(): return false
	if not is_private and not is_cc0 and not card.has("ability_presentation"): return false # Preserve legacy card-wide public semantic routing.
	# Native ability_resolved is the single causal completion boundary, including no-target,
	# passive and multi-target paths. Earlier descriptive events must not duplicate its cue.
	if str(event.get("type", "")) not in ["attack_target", "ability_resolved"]: return true
	var owner := int(event.get("audio_owner", 0))
	var action := str(event.get("presentation_id", event.get("sequence", event.get("id", ""))))
	if str(event.get("type", "")) != "attack_target": action = action.get_slice(":", 0)
	var key := "%d:%d:%s:%d:%s:%s" % [owner, int(_lifetimes.get(owner,0)), action, int(event.get("source_uid", -1)), Presentation.key_for(event,card), id]
	if _custom_cues.has(key): return true
	_custom_cues[key] = true
	if _custom_cues.size() > 2048: _custom_cues.erase(_custom_cues.keys()[0])
	if is_private:
		var stream := original_stream(clip)
		if stream != null: AudioMgr.play_sfx_stream(StringName(id), stream, 0.0, 0.0, owner)
	else: AudioMgr.play_sfx(StringName(id),0.0,owner)
	return true

const CLIP_LABELS := {
	"2397": "Fast ticking", "2441": "Slow ticking · Reverse Time",
	"2479": "Explosion-like (tentative)", "2489": "Adrenaline · jungle-cat meow",
	"2496": "Angry bull/cow (tentative)", "2520": "Water noises · flooding? (tentative)",
	"36": "False God music", "37": "Soft healing", "39": "Original piano theme music",
}
static func clip_title(id: String) -> String:
	return "Elements " + id + " · " + str(CLIP_LABELS[id]) if CLIP_LABELS.has(id) else "Elements original " + id

## Original button sound, borrowed for the remaster's menu feedback.
static func play_menu_click() -> void:
	if not private_enabled(): return
	var stream := original_stream("15")
	if stream != null: AudioMgr.play_sfx_stream(&"elements_private/15", stream)
