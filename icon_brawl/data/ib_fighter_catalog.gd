extends RefCounted
## Bounded, versioned data for Brawl. No card templates or live matches are mutated.
const VERSION := 1
const ABILITIES := ["none", "extra_jump", "air_control", "shield_regen", "meter_flow"]
const ARCHETYPES := {
 "all_rounder": {"name":"All-rounder", "run":1.0, "jump":1.0, "weight":1.0, "attack":1.0},
 "rushdown": {"name":"Rushdown", "run":1.2, "jump":1.08, "weight":0.92, "attack":0.9},
 "heavy": {"name":"Heavy / grappler", "run":0.8, "jump":0.94, "weight":1.12, "attack":1.12},
 "zoner": {"name":"Zoner", "run":0.95, "jump":1.0, "weight":1.0, "attack":0.95}}
# startup, active, recovery, damage, launch, reach, radius, priority
const PRESETS := {
 "jab": [0.05,0.06,0.12,0.6,1.0,1.3,1.0,1],
 "sweep": [0.09,0.08,0.20,0.8,0.8,1.6,0.8,1],
 "launcher": [0.10,0.08,0.22,0.8,1.05,1.3,0.9,2],
 "aerial": [0.07,0.10,0.22,0.75,0.9,1.4,0.9,1],
 "smash": [0.12,0.14,0.45,2.0,1.0,1.4,1.05,3],
 "dash": [0.13,0.10,0.38,1.4,0.9,1.6,0.9,2],
 "projectile": [0.18,0.06,0.38,1.35,0.8,1.3,0.65,2],
 "recovery": [0.10,0.10,0.35,1.1,0.8,1.0,0.8,2],
 "burst": [0.14,0.10,0.30,1.8,1.0,1.3,1.1,2],
 "multi": [0.15,0.30,0.40,0.45,0.45,1.5,0.85,1],
 "air_hammer": [0.12,0.11,0.28,1.65,1.0,1.5,0.96,2],
 "air_spike": [0.17,0.10,0.32,1.48,0.88,0.9,0.81,2],
 "charge_shot": [0.12,0.06,0.32,1.05,0.78,1.25,0.36,2],
 "breaker": [0.31,0.09,0.55,2.8,1.05,1.6,1.0,3],
 "spin": [0.14,0.34,0.37,0.65,0.58,0.0,1.28,2]}

static func slots() -> Array[String]:
 var result: Array[String] = []
 for air: int in 2:
  for kind: int in 3:
   for direction: int in 3: result.append("%d:%d:%d" % [air,kind,direction])
 return result

static func allowed(kind: int) -> Array:
 return [["jab","sweep","launcher","aerial"], ["smash","dash","aerial","air_hammer","air_spike"], ["burst","projectile","recovery","multi","charge_shot","breaker","spin"]][clampi(kind,0,2)]

static func create(card_id: String, archetype := "all_rounder") -> Dictionary:
 var result := {"version":VERSION,"id":"fighter", "name":"New Fighter", "card_id":card_id,
 "archetype":archetype, "ability":"none", "run_scale":1.0,"jump_scale":1.0,"weight_scale":1.0,
 "element":Constants.ElementType.PHYSICAL, "color":"ffffff", "moves":{}}
 for slot: String in slots():
  var parts := slot.split(":")
  var kind := int(parts[1]); var direction := int(parts[2])
  var preset: String = ["jab","smash","burst"][kind]
  if kind == 0:
   if int(parts[0]) == 1: preset = "aerial"
   elif direction == 1: preset = "launcher"
   elif direction == 2: preset = "sweep"
  if kind == 2 and direction == 1: preset = "recovery"
  if kind == 1:
   if int(parts[0]) == 1: preset = "air_spike" if direction == 2 else "air_hammer"
   elif archetype == "rushdown": preset = "dash"
  if kind == 2 and direction == 0:
   match archetype:
    "zoner": preset = "charge_shot"
    "heavy": preset = "breaker"
    "rushdown": preset = "spin"
  result.moves[slot] = {"preset":preset,"damage_scale":1.0,"launch_scale":1.0,
   "cast_particle":"", "hit_particle":"", "cast_sound":"", "hit_sound":""}
 return result

## Core Icons get the same archetype trade-offs as authored fighters.
static func core_archetype(profile: IconUnitProfile) -> String:
 if profile.attack_type != Constants.AttackType.MELEE:
  return "zoner"
 if profile.hp >= 8:
  return "heavy"
 if profile.speed >= 3 or String(profile.definition.id) in [
  "tf_slippin_cyd", "tf_sliding_christian", "il_blademaster_rio", "sl_assassin_elite_zia",
  "sl_assassin_elite_jenna", "bc_skydancer_rachel", "bc_skydancer_ruby", "bc_skydancer_janelle"]:
  return "rushdown"
 return "all_rounder"


static func errors(data: Variant) -> Array[String]:
 var out: Array[String] = []
 if not data is Dictionary: return ["Fighter must be an object"]
 if data.get("version") != VERSION: out.append("Unsupported fighter version")
 for key: String in ["id","name","card_id","archetype","ability","color"]:
  if not data.get(key) is String or str(data.get(key, "")).is_empty() or str(data.get(key, "")).length() > 80: out.append("Invalid " + key)
 if not safe_id(str(data.get("id", ""))): out.append("Use letters, numbers, underscores or dashes for ID")
 if not ARCHETYPES.has(data.get("archetype")): out.append("Unknown archetype")
 if data.get("ability") not in ABILITIES: out.append("Unknown ability")
 if not Color.html_is_valid(str(data.get("color", ""))): out.append("Invalid palette color")
 for key: String in ["run_scale", "jump_scale", "weight_scale"]:
  if not number(data.get(key),0.9,1.1): out.append("Invalid " + key)
 if not number(data.get("element"),0,10) or float(data.get("element",0)) != floorf(float(data.get("element",0))): out.append("Invalid element")
 var moves: Variant = data.get("moves")
 if not moves is Dictionary or moves.size() != 18: return out + ["All 18 move slots are required"]
 for slot: String in slots():
  var move: Variant = moves.get(slot)
  if not move is Dictionary: out.append("Missing " + slot); continue
  if move.get("preset") not in allowed(int(slot.split(":")[1])): out.append("Incompatible move in " + slot)
  for key: String in ["damage_scale","launch_scale"]:
   if not number(move.get(key),0.75,1.25): out.append("Invalid move " + key)
  for key: String in ["cast_particle","hit_particle","cast_sound","hit_sound"]:
   var value: Variant = move.get(key)
   if not value is String or value.length() > 128 or "/" in str(value) or ".." in str(value): out.append("Invalid cue " + key)
 return out

static func number(value: Variant, low: float, high: float) -> bool:
 return (value is int or value is float) and is_finite(float(value)) and float(value) >= low and float(value) <= high

static func safe_id(value: String) -> bool:
 if value.is_empty() or value.length() > 64: return false
 for c: String in value:
  if c not in "abcdefghijklmnopqrstuvwxyz0123456789_-": return false
 return true

static func resolve(data: Dictionary, slot: String) -> IBAttackDef:
 var config: Dictionary = data.moves[slot]
 var p: Array = PRESETS[config.preset]
 var move := IBAttackDef.new()
 move.id = StringName(config.preset)
 move.kind = int(slot.split(":")[1])
 move.startup=p[0]; move.active=p[1]; move.recovery=p[2]
 move.damage_mult=float(p[3])*float(config.damage_scale); move.knockback_scale=float(p[4])*float(config.launch_scale)
 move.reach=p[5]; move.radius=p[6]; move.priority=p[7]
 move.chargeable = config.preset in ["smash", "charge_shot"]
 move.charge_bonus = 1.0 if move.chargeable else 0.0
 if config.preset in ["projectile", "charge_shot"]: move.delivery = &"projectile"
 if config.preset == "spin": move.delivery = &"spin"
 move.dash_speed = 8.0 if config.preset == "dash" else 0.0
 move.recovery_boost = 19.0 if config.preset == "recovery" else 17.0
 move.hit_count = 3 if config.preset in ["multi", "spin"] else 1
 move.presentation = config.duplicate(true)
 return move


static func warnings(data: Dictionary) -> Array[String]:
 var result: Array[String]=[]
 var seen: Dictionary={}
 for move: Dictionary in data.moves.values():
  for key: String in ["cast_particle","hit_particle","cast_sound","hit_sound"]:
   var id:=str(move[key])
   if id in ["","__none__"] or seen.has(id):continue
   seen[id]=true
   if key.ends_with("particle") and ParticlePresetLibrary.load_by_id(id,&"brawl")==null:result.append("Missing particle " + id)
   if key.ends_with("sound") and AudioMgr.sound_path(StringName(id)).is_empty():result.append("Missing sound " + id)
 return result
