extends RefCounted
## Season-owned policy: reuse the six playable Original reward rows, never its saved state.
const Loot=preload("res://mods/iconic_elements/scripts/loot_policy.gd")
const Economy=preload("res://mods/iconic_elements/scripts/economy_policy.gd")
const LEGACY_LEVELS=[0,1,2,3,4,6]
const LEVEL_NAMES=["Legend","Demi God","Younger God","Neo God","Elder God","Void Mother"]
static func whole(value:Variant,low:int,high:int)->bool:
 return (value is int or value is float) and is_finite(float(value)) and float(value)==floorf(float(value)) and value>=low and value<=high
static func entry_cost(tier:int)->int:return Loot.LEVEL_COSTS[LEGACY_LEVELS[tier]] if tier>=0 and tier<6 else -1
static func reward(tier:int,hp:int,max_hp:int,won:bool)->Dictionary:
 if tier<0 or tier>5 or max_hp<1:return {}
 var row:int=LEGACY_LEVELS[tier]
 var electrum:int=Loot.currency(row,maxi(0,hp),max_hp) if won else 0
 return {"version":1,"tier":tier,"label":LEVEL_NAMES[tier],"won":won,"hp":hp,"max_hp":max_hp,"base":Loot.BASE_REWARDS[row] if won else 0,"hp_bonus":int(Loot.HP_REWARDS[row]*maxi(0,hp)/100.0) if won else 0,"mastery":won and hp>=max_hp,"electrum":electrum,"score_delta":electrum if won else -maxi(1,Loot.LEVEL_COSTS[row])}
static func buy_price(card:Dictionary)->int:return Economy.buy_price(card)
static func sell_price(card:Dictionary)->int:return Economy.sell_price(card)
