import json, os, re, glob, collections

ROOT = "/home/mara/git/FestQuest2027"
SCRATCH = os.path.dirname(os.path.abspath(__file__))
cards = {c["id"]: c for c in json.load(open(os.path.join(SCRATCH, "s25_cards.json")))}

GUILDS = ["imperial_legion","mages_guild","trashfighters","bards_college","gourmet_guild","shadow_legion"]
SHORT = {"imperial_legion":"il","mages_guild":"mg","trashfighters":"tf","bards_college":"bc","gourmet_guild":"gg","shadow_legion":"sl"}
NICE = {"imperial_legion":"Imperial Legion","mages_guild":"Mages Guild","trashfighters":"Trashfighters",
        "bards_college":"Bards College","gourmet_guild":"Gourmet Guild","shadow_legion":"Shadow Legion"}

# MINION_PILLARS from autoloads/constants/core_enums.gd (designer-set, do not "correct")
PILLARS = {
 "imperial_legion": {"Merc":["il_huntress","il_sellsword"],"Soldier":["il_legion_recruit","il_royal_guard"],"Slayer":["il_vampire_hunter","il_vampire_slayer"]},
 "mages_guild": {"Flame":["mg_novice_flame_mage","mg_flame_elemental"],"Frost":["mg_novice_frost_mage","mg_frost_elemental"],"Storm":["mg_novice_storm_mage","mg_storm_elemental"]},
 "trashfighters": {"Herd":["tf_deer_herd","tf_trashcat_litter"],"Vengeance":["tf_rotborn_possum","tf_mama_trash_cat"],"Bruiser":["tf_scraphopper","tf_armored_wolf"]},
 "bards_college": {"Fire":["bc_firebreather","bc_firedancer"],"Acrobat":["bc_jester","bc_flowdancer"],"Minstrel":["bc_common_bard","bc_skydancer"]},
 "gourmet_guild": {"Griller":["gg_griller_apprentice","gg_pit_boss"],"Chef":["gg_line_cook","gg_sous_chef"],"Forager":["gg_gourmet_forager","gg_barkeep"]},
 "shadow_legion": {"Assassin":["sl_minor_vampire","sl_shadow_assassin"],"Pirate":["sl_pirate_grunt","sl_pirate_corsair"],"Undead":["sl_skeleton_warrior","sl_giant_skeleton"]},
}

# --- archetype usage (icon + support preference ordering) from the tuned exotic decks ---
usage = collections.defaultdict(collections.Counter)  # guild -> Counter(card_id -> total copies)
for p in glob.glob(os.path.join(ROOT, "shared/data/decks/exotic/*.tres")):
    txt = open(p).read()
    m = re.search(r'card_ids = Array\[StringName\]\(\[(.*)\]\)', txt, re.S)
    ids = re.findall(r'&"([a-z0-9_]+)"', m.group(1))
    for cid in ids:
        c = cards.get(cid)
        if c: usage[c["faction"]][cid] += 1

def guild_cards(g, cls, rarity=None):
    out = [c for c in cards.values() if c["faction"]==g and c["cls"]==cls and (rarity is None or c["rarity"]==rarity)]
    # order: archetype usage desc, then id (stable)
    return sorted(out, key=lambda c: (-usage[g][c["id"]], c["id"]))

def icons_for(g, n_exotic, n_rare):
    ex = [c["id"] for c in guild_cards(g,"ICON","EXOTIC")][:n_exotic]
    ra = [c["id"] for c in guild_cards(g,"ICON","RARE")][:n_rare]
    return ex + ra

XL_SUPPORT_CAP = {"COMMON":10,"ODD":6,"RARE":2,"EXOTIC":2}

def support_fill(g, quota):
    """Deterministic support package: all RARE/EXOTIC singles first, then round-robin
    ODD specials+gear to cap 6, then COMMON gear to cap 10."""
    picks = collections.Counter()
    singles = [c for c in guild_cards(g,"GEAR") + guild_cards(g,"SPECIAL") if c["rarity"] in ("RARE","EXOTIC")]
    singles.sort(key=lambda c: (c["rarity"]!="EXOTIC", -usage[g][c["id"]], c["id"]))
    for c in singles:
        if sum(picks.values()) >= quota: break
        picks[c["id"]] += 1
    tiers = [
        [c for c in guild_cards(g,"SPECIAL","ODD")] + [c for c in guild_cards(g,"GEAR","ODD")],
        [c for c in guild_cards(g,"GEAR","COMMON")] + [c for c in guild_cards(g,"SPECIAL","COMMON")],
    ]
    for tier in tiers:
        tier.sort(key=lambda c: (-usage[g][c["id"]], c["id"]))
        progress = True
        while sum(picks.values()) < quota and progress:
            progress = False
            for c in tier:
                if sum(picks.values()) >= quota: break
                if picks[c["id"]] < XL_SUPPORT_CAP[c["rarity"]]:
                    picks[c["id"]] += 1
                    progress = True
    return picks

def bodies(pillar_pairs, common_n, odd_n):
    picks = collections.Counter()
    for common_id, odd_id in pillar_pairs:
        picks[common_id] += common_n
        picks[odd_id] += odd_n
    return picks

def make_deck(name, counters):
    total = collections.Counter()
    for c in counters: total.update(c)
    n = sum(total.values())
    assert n == 80, f"{name}: {n} cards"
    # cap sanity
    for cid, cnt in total.items():
        c = cards[cid]
        if c["cls"]=="ICON": cap = 2
        elif c["cls"]=="MINION": cap = {"COMMON":20,"ODD":20,"RARE":2,"EXOTIC":2}[c["rarity"]]
        else: cap = XL_SUPPORT_CAP[c["rarity"]]
        assert cnt <= cap, f"{name}: {cid} x{cnt} > cap {cap}"
    return total

def write_tres(path, deck_name, total):
    order = []
    def cls_rank(cid):
        c = cards[cid]
        return ({"ICON":0,"GEAR":1,"SPECIAL":2,"MINION":3}[c["cls"]], c["id"])
    for cid in sorted(total, key=cls_rank):
        order += [cid]*total[cid]
    ids = ", ".join('&"%s"' % cid for cid in order)
    body = '''[gd_resource type="Resource" script_class="DeckDefinition" load_steps=2 format=3]

[ext_resource type="Script" path="res://shared/types/deck_definition.gd" id="1_deckdef"]

[resource]
script = ExtResource("1_deckdef")
deck_name = "%s"
card_ids = Array[StringName]([%s])
''' % (deck_name, ids)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path,"w").write(body)

OUT = os.path.join(ROOT, "shared/data/decks/xl")
made = []

# --- PILLARMAX: 18 ---
for g in GUILDS:
    for pname, pair in PILLARS[g].items():
        total = make_deck(f"pillarmax {g} {pname}", [
            collections.Counter(dict.fromkeys(icons_for(g,5,3), 1)),
            bodies([pair], 20, 10),
            support_fill(g, 42)])
        f = f"{OUT}/pillarmax/{SHORT[g]}_{pname.lower()}.tres"
        write_tres(f, f"XL PILLARMAX - {NICE[g]} {pname}", total)
        made.append(f)

# --- MONO-DUO: 18 ---
for g in GUILDS:
    ps = list(PILLARS[g].items())
    for i in range(3):
        for j in range(i+1,3):
            (p1, pair1), (p2, pair2) = ps[i], ps[j]
            total = make_deck(f"monoduo {g} {p1}+{p2}", [
                collections.Counter(dict.fromkeys(icons_for(g,5,3), 1)),
                bodies([pair1, pair2], 12, 8),
                support_fill(g, 32)])
            f = f"{OUT}/mono_duo/{SHORT[g]}_{p1.lower()}_{p2.lower()}.tres"
            write_tres(f, f"XL MONO-DUO - {NICE[g]} {p1}+{p2}", total)
            made.append(f)

# --- MONO-TRIO: 6 ---
for g in GUILDS:
    pairs = list(PILLARS[g].values())
    b = bodies(pairs, 8, 5)  # 39
    total = make_deck(f"monotrio {g}", [
        collections.Counter(dict.fromkeys(icons_for(g,5,3), 1)), b, support_fill(g, 33)])
    f = f"{OUT}/mono_trio/{SHORT[g]}_trio.tres"
    write_tres(f, f"XL MONO-TRIO - {NICE[g]}", total)
    made.append(f)

# --- DUO: 135 (15 guild pairs x 9 pillar combos) ---
for a in range(6):
    for bidx in range(a+1,6):
        g1, g2 = GUILDS[a], GUILDS[bidx]
        for p1, pair1 in PILLARS[g1].items():
            for p2, pair2 in PILLARS[g2].items():
                total = make_deck(f"duo {g1}/{p1} {g2}/{p2}", [
                    collections.Counter(dict.fromkeys(icons_for(g1,2,2)+icons_for(g2,2,2), 1)),
                    bodies([pair1], 12, 8), bodies([pair2], 12, 8),
                    support_fill(g1, 16), support_fill(g2, 16)])
                f = f"{OUT}/duo/{SHORT[g1]}_{p1.lower()}__{SHORT[g2]}_{p2.lower()}.tres"
                write_tres(f, f"XL DUO - {NICE[g1]} {p1} x {NICE[g2]} {p2}", total)
                made.append(f)

print(f"{len(made)} decks written under {OUT}")
