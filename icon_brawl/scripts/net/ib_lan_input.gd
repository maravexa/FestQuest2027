extends IBPlayerInput
## Guest intent uses bounded held state plus cumulative press counters. Repeated
## packets recover isolated UDP losses without replaying the same action.

const HOLD_UP := 1
const HOLD_DOWN := 2
const HOLD_STRONG := 4
const HOLD_SPECIAL := 8
const HOLD_SHIELD := 16
const HOLD_JUMP := 32
const INACTIVE := 64
const AXIS_RANGE := 127
const FRESH_MS := 250
const HEADER_SIZE := 3
const COUNTER_COUNT := 15
const SPECIAL_AIM := HEADER_SIZE + COUNTER_COUNT
const PACKET_SIZE := SPECIAL_AIM + 2
const COUNTER_WRAP := 256

var inactive := true
var _outgoing := PackedInt32Array()
var _incoming := PackedInt32Array()
var _consumed := PackedInt32Array()
var _received_at := -FRESH_MS - 1
var _last_frame := -1


func _init() -> void:
	_outgoing.resize(PACKET_SIZE)
	_incoming.resize(PACKET_SIZE)
	_consumed.resize(COUNTER_COUNT)


func encode(enabled: bool) -> PackedInt32Array:
	_outgoing[0] += 1
	if not enabled:
		reset()
		_outgoing[1] = 0
		_outgoing[2] = INACTIVE
		return _outgoing.duplicate()

	super.poll()
	_outgoing[1] = roundi(move_x * AXIS_RANGE)
	var flags := 0
	if up_held: flags |= HOLD_UP
	if down_held: flags |= HOLD_DOWN
	if strong_held: flags |= HOLD_STRONG
	if special_held: flags |= HOLD_SPECIAL
	if shield_held: flags |= HOLD_SHIELD
	if jump_held: flags |= HOLD_JUMP
	_outgoing[2] = flags
	if special_pressed:
		var aim := super.special_aim()
		_outgoing[SPECIAL_AIM] = int(aim.x)
		_outgoing[SPECIAL_AIM + 1] = roundi(aim.y * AXIS_RANGE)
	var edges: Array[bool] = [jump_pressed, weak_pressed, strong_pressed, special_pressed,
		dodge_pressed, grab_pressed, down_pressed, shield_pressed, horizontal_pressed == -1,
		horizontal_pressed == 1, taunt_pressed == 1, taunt_pressed == 2, taunt_pressed == 3,
		taunt_pressed == 4, up_pressed]
	for i: int in COUNTER_COUNT:
		if edges[i]:
			_outgoing[HEADER_SIZE + i] = (_outgoing[HEADER_SIZE + i] + 1) % COUNTER_WRAP
	return _outgoing.duplicate()


func accept(packet: PackedInt32Array, now: int, frame: int) -> bool:
	if packet.size() != PACKET_SIZE or frame == _last_frame:
		return false
	var advance := packet[0] - _incoming[0]
	if advance <= 0 or advance > 720 or packet[0] > 100000000:
		return false
	if absi(packet[1]) > AXIS_RANGE or packet[2] < 0 or packet[2] > INACTIVE:
		return false
	if packet[2] == INACTIVE and packet[1] != 0:
		return false
	if packet[SPECIAL_AIM] < 0 or packet[SPECIAL_AIM] > 2 or absi(packet[SPECIAL_AIM + 1]) > AXIS_RANGE:
		return false
	for i: int in range(HEADER_SIZE, SPECIAL_AIM):
		var count := packet[i]
		if count < 0 or count >= COUNTER_WRAP or posmod(count - _incoming[i], COUNTER_WRAP) > mini(advance, 96):
			return false
	_received_at = now
	_last_frame = frame
	_incoming = packet.duplicate()
	return true


func poll() -> void:
	var flags := _incoming[2]
	if Time.get_ticks_msec() - _received_at > FRESH_MS or flags == INACTIVE:
		reset()
		return
	inactive = false
	move_x = float(_incoming[1]) / AXIS_RANGE
	up_held = bool(flags & HOLD_UP)
	down_held = bool(flags & HOLD_DOWN)
	strong_held = bool(flags & HOLD_STRONG)
	special_held = bool(flags & HOLD_SPECIAL)
	shield_held = bool(flags & HOLD_SHIELD)
	jump_held = bool(flags & HOLD_JUMP)
	jump_pressed = _edge(0)
	weak_pressed = _edge(1)
	strong_pressed = _edge(2)
	special_pressed = _edge(3)
	dodge_pressed = _edge(4)
	grab_pressed = _edge(5)
	down_pressed = _edge(6)
	shield_pressed = _edge(7)
	var left := _edge(8)
	var right := _edge(9)
	horizontal_pressed = int(right) - int(left)
	taunt_pressed = 0
	for i: int in 4:
		if _edge(10 + i):
			taunt_pressed = i + 1
	up_pressed = _edge(14)


func special_aim() -> Vector2:
	return Vector2(float(_incoming[SPECIAL_AIM]), float(_incoming[SPECIAL_AIM + 1]) / AXIS_RANGE)


func _edge(index: int) -> bool:
	var count := _incoming[HEADER_SIZE + index]
	var changed := count != _consumed[index]
	_consumed[index] = count
	return changed


func reset() -> void:
	super.reset()
	inactive = true
	for i: int in COUNTER_COUNT:
		_consumed[i] = _incoming[HEADER_SIZE + i]
