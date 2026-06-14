## EIEconomy — a single faction's per-match resource stockpile and population accounting.
##
## This is a TRANSIENT, per-match ledger — deliberately NOT the persistent ResourceInventory
## autoload (match resources must never pollute the FF27 crafting inventory). One EIEconomy
## exists per EIFactionState.
class_name EIEconomy
extends RefCounted

signal resources_changed
signal population_changed

## EILibrary.ResourceKind int → amount.
var _stock: Dictionary = {}
var pop_used: int = 0
var pop_cap: int = EILibrary.BASE_POP_CAP


func _init() -> void:
	for res: int in EILibrary.START_RESOURCES.keys():
		_stock[res] = int(EILibrary.START_RESOURCES[res])


func get_amount(res: int) -> int:
	return int(_stock.get(res, 0))


func add(res: int, amount: int) -> void:
	_stock[res] = get_amount(res) + amount
	resources_changed.emit()


## True if every resource in cost (an EILibrary.ResourceKind→amount dict) is affordable.
func can_afford(cost: Dictionary) -> bool:
	for res: int in cost.keys():
		if get_amount(res) < int(cost[res]):
			return false
	return true


## Spend a cost dict. Returns false (and spends nothing) if unaffordable.
func spend(cost: Dictionary) -> bool:
	if not can_afford(cost):
		return false
	for res: int in cost.keys():
		_stock[res] = get_amount(res) - int(cost[res])
	resources_changed.emit()
	return true

# ---------------------------------------------------------------------------
# Population
# ---------------------------------------------------------------------------

func has_pop_room(cost: int) -> bool:
	return pop_used + cost <= pop_cap

func add_pop_used(cost: int) -> void:
	pop_used = maxi(pop_used + cost, 0)
	population_changed.emit()

func add_pop_cap(amount: int) -> void:
	pop_cap = maxi(pop_cap + amount, 0)
	population_changed.emit()
