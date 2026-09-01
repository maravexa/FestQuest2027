#!/usr/bin/env python3
"""Gear/Special composition audit, joined against the round-17 sweep."""
import re, json, glob, os, statistics
from collections import defaultdict

ROOT = "/home/mara/git/FestQuest2027"

# ---------------------------------------------------------------- card parsing
def parse_card(path):
    s = open(path).read()
    def field(name, default=None):
        m = re.search(rf'^{name} = (.+)$', s, re.M)
        return m.group(1).strip() if m else default
    cid = field("id", "").strip('&"')
    cls = int(field("card_class", "1"))
    rar = int(field("rarity", "0"))
    tgt = int(field("special_target_type", "2"))          # default ALL_ENEMIES
    splash_r = int(field("splash_radius", "0"))
    card = {
        "id": cid, "name": (field("card_name", "") or "").strip('"'),
        "class": cls, "rarity": rar, "target": tgt, "splash_radius": splash_r,
        "subclass": (field("subclass", "") or "").strip('"'),
        "atk": int(field("attack", "0")), "defense": int(field("defense", "0")),
        "hp": int(field("hp", "0")), "speed": int(field("speed", "0")),
        "keywords": re.findall(r'&"([A-Z_0-9]+)"', field("keywords", "") or ""),
        "path": path,
    }
    # sub-resource abilities: collect every ability block's stat modifiers + keyword
    card["ability_kw"] = re.findall(r'keyword = &"([A-Z_0-9]+)"', s)
    for stat in ("damage_modifier", "shield_modifier", "speed_modifier", "hp_modifier"):
        card[stat] = sum(int(x) for x in re.findall(rf'{stat} = (-?\d+)', s))
    return card

cards = {}
for p in glob.glob(f"{ROOT}/shared/data/cards/s25/**/*.tres", recursive=True):
    c = parse_card(p)
    if c["id"]:
        cards[c["id"]] = c

# ------------------------------------------------- special effect kind (truth)
# Parsed from SpecialResolver's `match card_def.id:` block: each arm's id(s) ->
# the special_effect string that arm sets.
src = open(f"{ROOT}/icons_tcg/scripts/effects/special_resolver.gd").read()
body = src[src.index("match card_def.id:"):]
effect_of = {}
pending = []
for line in body.splitlines():
    t = line.strip()
    ids = re.findall(r'&"([a-z0-9_]+)"\s*[,:]', t)
    if t.endswith(":") and ids:
        pending = ids
    elif 'special_effect"] = "' in t and pending:
        eff = re.search(r'special_effect"\] = "([a-z_]+)"', t).group(1)
        for i in pending:
            effect_of.setdefault(i, eff)

# Arms whose effect is set inside a HELPER (_recall_creature / _steal_gear) rather than by a
# literal in the arm itself, so the text scan above cannot see them. Both are disruption: Recall
# bounces a body back to hand, Steal takes its gear — neither deals damage.
effect_of.setdefault("mg_special_recall", "recall")
effect_of.setdefault("sl_special_steal", "steal")

# SPECIAL_PREVIEW gives damage / heal / buffs per card
prev = {}
pv = src[src.index("const SPECIAL_PREVIEW"):]
pv = pv[:pv.index("\n}")]
for m in re.finditer(r'&"([a-z0-9_]+)": \{(.+?)\},?\n', pv):
    cid, blob = m.group(1), m.group(2)
    prev[cid] = {
        "damage": int(re.search(r'"damage": (\d+)', blob).group(1)) if '"damage"' in blob else 0,
        "heal":   int(re.search(r'"heal": (\d+)', blob).group(1)) if '"heal"' in blob else 0,
        "buffs":  '"buffs"' in blob,
    }

# ------------------------------------------------------------- classification
TGT = {0:"SINGLE_ENEMY",1:"SINGLE_ALLY",2:"ALL_ENEMIES",3:"ALL_ALLIES",
       4:"SPLASH_ENEMY",5:"SPLASH_ALLY",6:"SELF_PLAYER",7:"ENEMY_PLAYER",8:"SINGLE_ANY"}
TEMPO_EFFECTS = {"stun","lullaby","dispel","recall","steal"}

def classify_special(c):
    """Primary category. A special that deals damage is categorised by its TARGET SHAPE even when
    it also stuns (Ring Toss) — the damage is the body of the card and the stun is a rider. Only a
    special with no damage at all is categorised by its effect kind. `also_tempo` tracks the riders
    so a dual-purpose card is not double-counted but is not invisible either."""
    eff = effect_of.get(c["id"], "")
    p = prev.get(c["id"], {})
    t = TGT[c["target"]]
    has_damage = p.get("damage", 0) > 0
    if eff in TEMPO_EFFECTS and not has_damage:
        return "tempo_control"
    if not has_damage and (eff in ("heal","feast","buff","blood_ritual") or p.get("heal") or p.get("buffs")):
        return "friendly_buff"
    if t in ("SINGLE_ENEMY","SINGLE_ANY") or eff in ("single_damage","assassinate"):
        return "offense_single"
    if t == "SPLASH_ENEMY" or c["splash_radius"] > 0:
        return "offense_splash"
    if t == "ALL_ENEMIES":
        return "offense_multi"
    if t in ("ALL_ALLIES","SPLASH_ALLY","SELF_PLAYER"):
        return "friendly_buff"
    if t == "ENEMY_PLAYER":
        return "offense_single"
    return "other"

def _registry_families():
    """{family: {ids}} parsed from Constants.KEYWORD_REGISTRY, so these buckets follow the registry."""
    import re, os
    src = open(os.path.join(os.path.dirname(__file__), "..", "..", "autoloads", "constants", "tcg_constants.gd")).read()
    fam = {}
    for kid, family in re.findall(r'\{"id": &"([A-Z_0-9]+)"(?:, "status": &"[A-Z_]+")?, "family": &"([A-Z_]+)"', src):
        fam.setdefault(family, set()).add(kid)
    return fam
_FAM = _registry_families()
OFFENSE_KW = _FAM.get("OFFENSE", set()) | _FAM.get("TRIGGER", set()) | _FAM.get("SCALING", set())
DEFENSE_KW = _FAM.get("MITIGATION", set()) | _FAM.get("TARGETING", set()) | _FAM.get("SUPPORT", set())
UTILITY_KW = (_FAM.get("SUSTAIN", set()) | _FAM.get("AURA", set()) | _FAM.get("GEAR", set())
              | _FAM.get("ECONOMY", set()) | _FAM.get("ACTION", set()))

def classify_gear(c):
    kws = set(c["keywords"]) | set(c["ability_kw"])
    sub = c["subclass"].lower()
    if sub == "potion":
        return "utility"
    off = c["damage_modifier"] + c["atk"] + c["speed_modifier"] + c["speed"]
    dfn = c["shield_modifier"] + c["defense"] + c["hp"] + c["hp_modifier"]
    if kws & OFFENSE_KW and not kws & DEFENSE_KW:
        return "offense"
    if kws & DEFENSE_KW and not kws & OFFENSE_KW:
        return "defense"
    if kws & UTILITY_KW and not (kws & OFFENSE_KW or kws & DEFENSE_KW):
        return "utility"
    if off > dfn: return "offense"
    if dfn > off: return "defense"
    return "utility"

# ------------------------------------------------------------------ per deck
def also_tempo(c):
    """True when a damage special ALSO applies a stun / dispel / steal / recall rider."""
    return effect_of.get(c["id"], "") in TEMPO_EFFECTS and prev.get(c["id"], {}).get("damage", 0) > 0

def deck_cards(path):
    s = open(path).read()
    name = re.search(r'deck_name = "(.+?)"', s).group(1)
    ids = re.findall(r'&"([a-z0-9_]+)"', re.search(r'card_ids = .+', s).group(0))
    return name, ids

rows = {}
for p in sorted(glob.glob(f"{ROOT}/shared/data/decks/exotic/*.tres")):
    name, ids = deck_cards(p)
    g = defaultdict(int); sp = defaultdict(int)
    for cid in ids:
        c = cards.get(cid)
        if not c: continue
        if c["class"] == 2: g[classify_gear(c)] += 1
        elif c["class"] == 3:
            sp[classify_special(c)] += 1
            if also_tempo(c): sp["_rider_tempo"] += 1
    rows[name] = {"gear": dict(g), "special": dict(sp)}

json.dump({"decks": rows,
           "special_class": {cid: classify_special(c) for cid, c in cards.items() if c["class"] == 3},
           "gear_class": {cid: classify_gear(c) for cid, c in cards.items() if c["class"] == 2}},
          open(f"{ROOT}/tools/tcg_sim/out/composition_audit.json","w"), indent=1)
print(f"parsed {len(cards)} S25 cards; "
      f"{sum(1 for c in cards.values() if c['class']==2)} gear, "
      f"{sum(1 for c in cards.values() if c['class']==3)} specials; "
      f"{len(effect_of)} effect arms, {len(prev)} preview entries")
