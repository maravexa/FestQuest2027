#!/usr/bin/env python3
"""Join the official structures bounding-box export, Rochester city boundary
and *native* grade verification. Emit one reviewable TSV record per NYSDOT BIN.
Usage: report_rochester_bridge_scope.py inventory.json city-26918.json native.json OUTPUT.tsv
"""
import csv,json,sys,collections
from bake_rochester_bridge_framing import KNOWN,FAMILIES,signatures
def inside(x,y,rings):
    yes=False
    for ring in rings:
        for (ax,ay),(bx,by) in zip(ring,ring[1:]):
            if (ay>y)!=(by>y) and x<(bx-ax)*(y-ay)/(by-ay)+ax:yes=not yes
    return yes
def main():
    src,city,native,output=sys.argv[1:];obs=json.load(open(native)); rings=[ring for f in json.load(open(city))['features'] for ring in f['geometry']['rings']]
    totals=collections.defaultdict(collections.Counter)
    with open(output,'w',newline='') as f:
        w=csv.writer(f,delimiter='\t',lineterminator='\n')
        w.writerow('bin in_city carried crossed disposition grade_before_pct_4m grade_after_pct_4m grade_after_pct_1m median_abs_evidence_error_m split_steps'.split())
        for fea in sorted(json.load(open(src))['features'],key=lambda f:str(f['attributes']['BIN'])):
            a=fea['attributes'];pt=fea['geometry'];bi=str(a['BIN']);v=obs.get(bi,{})
            inc=inside(pt['x'],pt['y'],rings)
            if bi in obs:kind='bound road: '+v['status']
            elif bi in KNOWN:kind='separate bespoke model'
            elif str(a.get('GTMSStructure') or '').split(' ')[0] not in FAMILIES:kind='special structural family / nonbridge: separate audit'
            elif not signatures(a.get('Carried') or '')[0]:kind='nonroad / ambiguous ramp: not bound'
            elif not (7.5<=float(a.get('BridgeLengthft') or 0)*.3048<=340 and 1<=int(a.get('NumberOfSpans') or 0)<=12):kind='outside supported span dimensions'
            else:kind='eligible carrier not securely matched'
            for region in (['regional','city'] if inc else ['regional']):totals[region][kind]+=1
            fields=[bi,'yes' if inc else 'no',a.get('Carried'),a.get('Crossed'),kind]+[v.get(k) for k in ['before_4m_pc','after_4m_pc','after_pc','deck_p50_error_m','port_steps']]
            w.writerow(['-' if value is None else (str(value).strip() or '-') for value in fields])
    print(dict(totals))
if __name__=='__main__':main()
