extends RefCounted
## Wiki/Flash whitespace-separated base32 card codes and pinned Original compact decks.
const DIGITS := "0123456789abcdefghijklmnopqrstuv"

static func _encode(number: int, width: int = 3) -> String:
	var result := ""
	while number > 0:
		result = DIGITS[number % 32] + result
		number /= 32
	return result.lpad(width, "0")

static func _decode(value: String) -> int:
	var number := 0
	for character: String in value:
		var digit := DIGITS.find(character)
		if digit < 0:
			return -1
		number = number * 32 + digit
	return number

static func export_wiki(cards: Dictionary, ids: Array) -> String:
	var result := PackedStringArray()
	for id: String in ids:
		if not cards.has(id):
			return ""
		result.append(_encode(int(cards[id].code) + 4000))
	return " ".join(result)

static func parse(cards: Dictionary, text: String, current_mark: int) -> Dictionary:
	var normalized := text.strip_edges().to_lower().replace("\n", " ").replace("\r", " ").replace("\t", " ")
	if normalized.is_empty() or normalized.length() > 4096:
		return {"error": "Paste an Elements deck code.", "cards": []}
	var ids: Array[String] = []
	var mark := current_mark
	var codes: Array[int] = []
	var spaced := normalized.contains(" ") or normalized.length() == 3
	if spaced:
		for group: String in normalized.split(" ", false):
			if group.length() != 3:
				return {"error": "Wiki deck codes use three-character cards separated by spaces.", "cards": []}
			codes.append(_decode(group) - 4000)
	else:
		if normalized.length() % 5 != 0:
			return {"error": "Compact Original deck codes use five-character groups.", "cards": []}
		for offset: int in range(0, normalized.length(), 5):
			var count := _decode(normalized.substr(offset, 2))
			var code := _decode(normalized.substr(offset + 2, 3))
			if count < 1 or count > 60 or codes.size() + count > 61 or code < 0:
				return {"error": "Invalid deck-code count or card.", "cards": []}
			for _copy: int in count:
				codes.append(code)
	var marks := 0
	for code: int in codes:
		if not spaced and code >= 9011 and code <= 9022:
			mark = code - 9010
			marks += 1
			continue
		var id := "etg_v_%d" % code
		if not cards.has(id):
			return {"error": "Unknown card code: %d." % code, "cards": []}
		ids.append(id)
	if marks > 1:
		return {"error": "A deck can only contain one mark setting.", "cards": []}
	return {"error": "", "cards": ids, "mark": mark}
