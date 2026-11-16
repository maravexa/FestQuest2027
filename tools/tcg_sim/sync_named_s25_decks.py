#!/usr/bin/env python3
"""Generate/check named S25 encounters. JSON owns identities; card resources own legality."""
from pathlib import Path
import re, json, collections, argparse
ROOT=Path(__file__).resolve().parents[2]
def main():
 ap=argparse.ArgumentParser();ap.add_argument('--write',action='store_true');args=ap.parse_args()
 cards={}
 for p in (ROOT/'shared/data/cards/s25').rglob('*.tres'):
  d=dict(re.findall(r'^(\w+) = (.*)$',p.read_text().split('[resource]')[-1],re.M));cards[d['id'].strip('&"')]=d
 specs=json.loads((ROOT/'tools/tcg_sim/named_s25_decks.json').read_text());drift=[]
 titles=json.loads((ROOT/'tools/tcg_sim/named_s25_deck_titles.json').read_text())
 assert set(titles)==set(specs)
 for name,(prefix,icons,mins,gear,specials) in specs.items():
  base=[]
  for part,extra in [(icons,''),(mins,''),(gear,''),(specials,'special_')]:
   for item in part.split():
    cid,_,n=item.partition(':');base += [prefix+'_'+extra+cid]*int(n or 1)
  leader=base[0]
  for tier,difficulty,odd_cap,icon_cap,premium in [('common',1,4,3,0),('odd',2,7,3,2),('rare',3,10,4,6),('exotic',4,10,9,40),('tournament',4,10,9,40)]:
   ids=[];counts=collections.Counter();premium_used=0
   def admit(cid):
    nonlocal premium_used
    d=cards[cid];cl=int(d.get('card_class',1));rar=int(d.get('rarity',0));cap=1 if cl==0 else ([10,odd_cap,1,1][rar] if cl==1 else [5,3,1,1][rar])
    if counts[cid]>=cap:return False
    if cl==0 and sum(int(cards[i].get('card_class',1))==0 for i in ids)>=icon_cap:return False
    if rar>=2 and cl!=0 and premium_used>=premium:return False
    if cl==0 and cid!=leader and rar==3 and tier in ['common','odd']:return False
    ids.append(cid);counts[cid]+=1
    if rar>=2 and cl!=0:premium_used+=1
    return True
   rejected=[cid for cid in base if not admit(cid)]
   admitted=len(ids)
   # Fill dropped teaching-tier slots with thematic affordable bodies/support, using every local pillar if necessary.
   candidates=list(dict.fromkeys(base[ len(icons.split()):]))
   candidates += [i for i,d in sorted(cards.items()) if i.startswith(prefix+'_') and int(d.get('rarity',0))<2 and int(d.get('card_class',1))!=0]
   while len(ids)<40:
    if not any(admit(cid) for cid in candidates):raise ValueError('Cannot fill '+name+' '+tier)
   assert len(ids)==40,(name,tier,len(ids))
   if tier=="exotic" and (rejected or admitted<40):
    distribution=collections.Counter(int(cards[cid].get("card_class",1)) for cid in ids)
    print(f"NOTE {name} Exotic: {len(rejected)} requested copies excluded by caps; {40-admitted} slots filled; actual Icons/Minions/Gear/Specials="+"/".join(str(distribution[i]) for i in range(4)))
   display=titles[name]
   text='[gd_resource type="Resource" script_class="DeckDefinition" format=3]\n\n[ext_resource type="Script" path="res://shared/types/deck_definition.gd" id="1"]\n\n[resource]\nscript = ExtResource("1")\ndeck_name = '+json.dumps(tier.upper()+' - '+display,ensure_ascii=False)+'\ncampaign_difficulty = '+str(difficulty)+'\nprofile_card_id = &"'+leader+'"\ncard_ids = Array[StringName](['+', '.join('&"'+i+'"' for i in ids)+'])\n'
   path=ROOT/'shared/data/decks'/tier/('named_'+name+'.tres')
   if not path.exists() or path.read_text()!=text:
    drift.append(str(path.relative_to(ROOT)))
    if args.write:path.write_text(text)
 print(('WROTE' if args.write else 'CHECK')+': '+str(len(drift))+' named deck differences')
 if drift and not args.write:raise SystemExit(1)
if __name__=='__main__':main()
