import re, os, json, glob, collections

ROOT = "/home/mara/git/FestQuest2027"
CARD_DIR = os.path.join(ROOT, "shared/data/cards/s25")
RARITY = {0:"COMMON",1:"ODD",2:"RARE",3:"EXOTIC"}
CLASS = {0:"ICON",1:"MINION",2:"GEAR",3:"SPECIAL"}
FACTION = {0:"imperial_legion",1:"mages_guild",2:"trashfighters",3:"bards_college",4:"gourmet_guild",5:"shadow_legion"}

def parse_card(path):
    txt = open(path).read()
    # Only the [resource] section holds top-level fields; sub_resources hold abilities.
    res = txt.split("\n[resource]\n",1)[1] if "\n[resource]\n" in txt else txt
    def field(name, default=None, section=res):
        m = re.search(r'^%s = (.+)$' % name, section, re.M)
        return m.group(1) if m else default
    cid = field("id","&\"?\"").strip('&"')
    rarity = int(field("rarity","0"))
    cclass = int(field("card_class","1"))
    faction = int(field("faction","0"))
    subclass = (field("subclass",'""') or '""').strip('"')
    hp = int(field("hp","0")); atk = int(field("attack","0"))
    kw = re.search(r'^keywords = Array\[StringName\]\(\[(.*)\]\)$', res, re.M)
    keywords = re.findall(r'&"([A-Z_]+)"', kw.group(1)) if kw else []
    # also collect ability keywords + element from whole file
    abil_kw = sorted(set(re.findall(r'keyword = &"([A-Z_]+)"', txt)))
    return dict(id=cid, rarity=RARITY[rarity], cls=CLASS[cclass], faction=FACTION.get(faction,str(faction)),
                subclass=subclass, hp=hp, atk=atk, keywords=sorted(set(keywords+abil_kw)))

cards = []
for p in sorted(glob.glob(CARD_DIR + "/*/*.tres")):
    c = parse_card(p)
    c["file"] = os.path.relpath(p, ROOT)
    cards.append(c)

json.dump(cards, open(os.path.join(os.path.dirname(__file__), "s25_cards.json"), "w"), indent=1)

# summary per guild
by_g = collections.defaultdict(lambda: collections.Counter())
for c in cards:
    by_g[c["faction"]]["%s/%s" % (c["cls"], c["rarity"])] += 1
for g in sorted(by_g):
    print(g, dict(sorted(by_g[g].items())))

# support pool capacity per guild under XL caps
XL_CAP_SUPPORT = {"COMMON":10,"ODD":6,"RARE":1,"EXOTIC":1}
print("\nXL support capacity (max copies of all gear+specials):")
for g in sorted(by_g):
    cap = sum(XL_CAP_SUPPORT[c["rarity"]] for c in cards if c["faction"]==g and c["cls"] in ("GEAR","SPECIAL"))
    n = sum(1 for c in cards if c["faction"]==g and c["cls"] in ("GEAR","SPECIAL"))
    print(f"  {g}: {n} unique support, XL max copies = {cap}")
