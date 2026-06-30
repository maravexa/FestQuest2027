## WeaponBlueprint — an assembled weapon: a weapon family/template plus the chosen WeaponComponent per
## class. This is the Blacksmith's output (a saved dev variant, or a player-forged weapon) and the
## equippable unit: WeaponBlueprintRegistry serves it, EquipmentData treats it as a weapon, and
## PlayerAvatar builds its visual through WeaponAssembler.
##
## Components are stored as { class(String) -> component_id(String) } so the assembler can resolve each
## piece through WeaponComponentRegistry. The whole assembly is mounted to the hand and sized by
## `model_height` exactly like a one-piece Equipment weapon GLB (the split kept source coords, so an
## assembled weapon's bounds match the original it was derived from). Stats are stubbed this round
## (the aggregation hook for a later pass).
##
## Authored as .tres under res://shared/data/weapons/blueprints/ (core) and served by
## WeaponBlueprintRegistry; player-forged blueprints are registered at runtime + saved by
## BlacksmithManager. Versioned like the other data resources.
class_name WeaponBlueprint
extends Resource

const SCHEMA_VERSION: int = 1

@export var schema_version: int = SCHEMA_VERSION

@export_group("Identity")
@export var id: StringName = &""
@export var display_name: String = ""
## sword / axe / spear / hammer / bow (keys into BlacksmithDatabase.WEAPON_TEMPLATES).
@export var weapon_type: StringName = &""

@export_group("Equip")
## EquipmentData.Slot value (WEAPON = 0, TWO_HANDED = 10). Stored as int to avoid an ff27 dependency
## from shared/.
@export var slot: int = 0
## Attachment-point name PlayerAvatar mounts the assembly to (RightHand for held weapons).
@export var attach: StringName = &"RightHand"

@export_group("Components")
## class(String) -> component_id(String), e.g. { "handle": "handle_leather", "guard": "guard_cross",
## "blade": "blade_cutlass_iron" }. The optional guard class may be absent.
@export var components: Dictionary = {}

@export_group("Mount fit")
## Target world height the whole assembly is uniform-scaled to (ModelMeshBuilder fit), mirrors an
## EquipmentData weapon's model_height.
@export var model_height: float = 0.8
@export var model_pos: Vector3 = Vector3.ZERO
@export var model_scale: float = 1.0

@export_group("Stats (stub)")
@export var attack_bonus: int = 0
@export var defense_bonus: int = 0


## The component ids this blueprint references, in a stable class order (handle first, grip last) — so
## disassembly and the assembler iterate deterministically.
const CLASS_ORDER: Array[StringName] = [&"handle", &"haft", &"long_haft", &"pole", &"bow", &"limbs",
	&"barrel", &"shaft", &"guard", &"blade", &"head", &"side1", &"side2", &"end1", &"end2",
	&"sights", &"string", &"fletching", &"grip"]

func ordered_component_ids() -> Array[String]:
	var out: Array[String] = []
	for cls: StringName in CLASS_ORDER:
		var key: String = String(cls)
		if components.has(key) and str(components[key]) != "":
			out.append(str(components[key]))
	# Append any classes not in CLASS_ORDER (forward-compat), in dictionary order.
	for key: Variant in components:
		var cid: String = str(components[key])
		if cid != "" and not out.has(cid):
			out.append(cid)
	return out


## Lazily aggregates component stats for this blueprint. Resolves each component id through
## WeaponComponentRegistry and returns a Dictionary with the summed weapon profile:
##
##   offense, defense, speed, reach, durability, crit, weight, balance — additive sum across
##     ALL components (handle/haft/pole + guard + every head + any grip).
##   slash_pct, pierce_pct, chop_pct, blunt_pct — the damage profile, blended across ALL profile-bearing
##     "head" components (blade / head / side1 / side2 / end1 / end2 — any part whose profile sums > 0),
##     offense-weighted then renormalised to exactly 100. Single-head families = that head's profile. 0 if
##     no head. (Phase 1J: a pollaxe blends its axe + hammer heads.)
##   chop_power / blunt_power — float: SUMMED across heads (Σ head.offense * head.pct / 100.0), so a
##     double-axe chops harder and a double-hammer mines harder. 0.0 if no head.
##
## Nothing is serialized; call this each time you need stats to avoid stale data after edits.
func get_stats() -> Dictionary:
	var off: int = 0
	var def_: int = 0
	var spd: int = 0
	var rch: int = 0
	var dur: int = 0
	var crit: int = 0
	var wt: int = 0
	var bal: int = 0
	var rng: int = 0
	var rld: int = 0
	var acc: int = 0
	var spr: int = 0
	# Profile-bearing components ("heads": blade / head / side / end). Detected class-agnostically by a
	# non-zero profile so the blend generalises across families.
	var heads: Array[WeaponComponent] = []
	for cid: String in ordered_component_ids():
		var comp: WeaponComponent = WeaponComponentRegistry.get_component(StringName(cid))
		if comp == null:
			continue
		off   += comp.offense
		def_  += comp.defense
		spd   += comp.speed
		rch   += comp.reach
		dur   += comp.durability
		crit  += comp.crit
		wt    += comp.weight
		bal   += comp.balance
		rng   += comp.range_bonus
		rld   += comp.reload_mod
		acc   += comp.accuracy
		spr   += comp.spread
		if comp.slash_pct + comp.pierce_pct + comp.chop_pct + comp.blunt_pct > 0:
			heads.append(comp)

	# Blend the damage profile (offense-weighted) and SUM the powers across all heads.
	var slash: int = 0
	var pierce: int = 0
	var chop: int = 0
	var blunt: int = 0
	var chop_power: float = 0.0
	var blunt_power: float = 0.0
	var off_sum: float = 0.0
	var w_slash: float = 0.0
	var w_pierce: float = 0.0
	var w_chop: float = 0.0
	var w_blunt: float = 0.0
	for h: WeaponComponent in heads:
		var ho: float = float(h.offense)
		off_sum   += ho
		w_slash   += ho * float(h.slash_pct)
		w_pierce  += ho * float(h.pierce_pct)
		w_chop    += ho * float(h.chop_pct)
		w_blunt   += ho * float(h.blunt_pct)
		chop_power  += float(h.offense) * float(h.chop_pct) / 100.0
		blunt_power += float(h.offense) * float(h.blunt_pct) / 100.0
	if off_sum > 0.0:
		slash  = int(round(w_slash / off_sum))
		pierce = int(round(w_pierce / off_sum))
		chop   = int(round(w_chop / off_sum))
		blunt  = int(round(w_blunt / off_sum))
		# Each head profile sums to 100, so the weighted blend does too in exact arithmetic; integer
		# rounding can drift ±1–2, so fold the remainder into the largest portion → exactly 100.
		var drift: int = 100 - (slash + pierce + chop + blunt)
		if drift != 0:
			if slash >= pierce and slash >= chop and slash >= blunt:
				slash += drift
			elif pierce >= chop and pierce >= blunt:
				pierce += drift
			elif chop >= blunt:
				chop += drift
			else:
				blunt += drift
	push_warning("[WEAPON] get_stats %s off=%d def=%d spd=%d rch=%d dur=%d crit=%d wt=%d bal=%d s/p/c/b=%d/%d/%d/%d chop_power=%.2f blunt_power=%.2f" \
		% [str(id), off, def_, spd, rch, dur, crit, wt, bal, slash, pierce, chop, blunt, chop_power, blunt_power])
	return {
		"offense":    off,
		"defense":    def_,
		"speed":      spd,
		"reach":      rch,
		"durability": dur,
		"crit":       crit,
		"weight":     wt,
		"balance":    bal,
		"slash_pct":  slash,
		"pierce_pct": pierce,
		"chop_pct":   chop,
		"blunt_pct":  blunt,
		"chop_power": chop_power,
		"blunt_power": blunt_power,
		"range_bonus": rng,
		"reload_mod": rld,
		"accuracy":   acc,
		"spread":     spr,
	}


## Migration stub (mirrors the other data resources). No shape changes yet; every field defaults safely.
static func migrate(data: Dictionary, _from_version: int) -> Dictionary:
	var out: Dictionary = data.duplicate(true)
	out["schema_version"] = SCHEMA_VERSION
	return out
