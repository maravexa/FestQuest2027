import json, os, collections
SCRATCH = os.path.dirname(os.path.abspath(__file__))
ROOT = "/home/mara/git/FestQuest2027"
cards = {c["id"]: c for c in json.load(open(os.path.join(SCRATCH, "s25_cards.json")))}
syn = json.load(open(os.path.join(SCRATCH, "rainbow_synergies.json")))
XL_SUPPORT_CAP = {"COMMON":10,"ODD":6,"RARE":1,"EXOTIC":1}
MINION_CAP = {"COMMON":20,"ODD":10,"RARE":1,"EXOTIC":1}
ok = True
for s in syn:
    total = sum(s["cards"].values())
    errs = []
    if total != 80: errs.append(f"total {total}")
    factions = set()
    for cid, n in s["cards"].items():
        c = cards.get(cid)
        if not c: errs.append(f"unknown {cid}"); continue
        factions.add(c["faction"])
        cap = 1 if c["cls"]=="ICON" else (MINION_CAP if c["cls"]=="MINION" else XL_SUPPORT_CAP)[c["rarity"]] if c["cls"]!="ICON" else 1
        if n > cap: errs.append(f"{cid} x{n} > {cap}")
    print(s["key"], "OK" if not errs else errs, f"({len(factions)} guilds)")
    if errs: ok = False
if not ok: raise SystemExit(1)

# write tres
def write_tres(path, deck_name, counts):
    order = []
    def rank(cid):
        c = cards[cid]; return ({"ICON":0,"GEAR":1,"SPECIAL":2,"MINION":3}[c["cls"]], cid)
    for cid in sorted(counts, key=rank): order += [cid]*counts[cid]
    ids = ", ".join('&"%s"' % cid for cid in order)
    open(path,"w").write('''[gd_resource type="Resource" script_class="DeckDefinition" load_steps=2 format=3]

[ext_resource type="Script" path="res://shared/types/deck_definition.gd" id="1_deckdef"]

[resource]
script = ExtResource("1_deckdef")
deck_name = "%s"
card_ids = Array[StringName]([%s])
''' % (deck_name, ids))

outdir = os.path.join(ROOT, "shared/data/decks/xl/rainbow")
os.makedirs(outdir, exist_ok=True)
for s in syn:
    write_tres(os.path.join(outdir, s["key"]+".tres"), "XL RAINBOW - " + s["name"], s["cards"])
print("rainbow decks written:", len(syn))
