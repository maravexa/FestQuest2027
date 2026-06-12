## CurrencyFormatter — shared currency display formatting.
## Single source of truth for the "Xg Ys Zc" doubloon string; previously
## duplicated (with diverging letter case) in BattleResultsController and
## Shop2DController. All methods are static.
class_name CurrencyFormatter


## Formats a copper amount as "Xg Ys Zc". Zero-valued units are omitted;
## a zero total renders as "0c".
static func format_doubloons(copper_amount: int) -> String:
	var gold: int = int(copper_amount / float(Constants.GOLD))
	var remaining: int = copper_amount - gold * Constants.GOLD
	var silver: int = int(remaining / float(Constants.SILVER))
	remaining -= silver * Constants.SILVER
	var parts: Array[String] = []
	if gold > 0:
		parts.append("%dg" % gold)
	if silver > 0:
		parts.append("%ds" % silver)
	if remaining > 0 or parts.is_empty():
		parts.append("%dc" % remaining)
	return " ".join(parts)
