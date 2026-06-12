## StatDisplay — BBCode helpers for color-coded stat text (HP/DMG/SHD/SPD).
## Colors come from Constants.STAT_COLORS — never hardcode the hex values.
class_name StatDisplay


## Wraps text in a BBCode color tag using the shared stat palette.
## stat_key: "hp", "dmg", "shd", or "spd". Unknown keys render white.
static func bbcode(stat_key: String, text: String) -> String:
	var color: Color = Constants.STAT_COLORS.get(stat_key, Color.WHITE)
	return "[color=#%s]%s[/color]" % [color.to_html(false), text]
