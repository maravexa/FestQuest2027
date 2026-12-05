#!/usr/bin/env python3
"""Compile a review-only source-station and lane-ownership ledger. Does not publish road geometry."""
import argparse
from collections import defaultdict, deque, Counter
import gzip, hashlib, json, math
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
def canonical(obj):
    return json.dumps(obj, sort_keys=True,separators=(',',':'),allow_nan=False).encode()
def sha(data):
    return hashlib.sha256(data).hexdigest()
def xy(port):
    x,z,_=map(int,port.split(','));return x*.01,z*.01
def length(e):
    return math.dist(xy(e['a']),xy(e['b']))
def select(edges):
    """Seed every actual same-grade branch, including unnamed entries; stop at network boundaries."""
    ports=defaultdict(set)
    for k,e in edges.items():
        for p in (e['a'],e['b']):ports[p].add(k)
    mains={k for k,e in edges.items() if e['road']=='I-490'}
    main_ports={p for k in mains for p in (edges[k]['a'],edges[k]['b'])}
    sites={edges[k]['fork'] for k in mains if edges[k]['fork']}
    selected=set(mains); seeds={};queue=deque()
    def add(k,reason):
        if k not in selected:
            selected.add(k);seeds[k]=reason;queue.append(k)
    for p in sorted(main_ports):
        for k in sorted(ports[p]-mains):add(k,'grade_verified_mainline_port')
    for k,e in sorted(edges.items()):
        if e['fork_role']=='ramp' and e['fork'] in sites:add(k,'registered_fork')
    boundaries=set()
    while queue:
        k=queue.popleft();e=edges[k]
        for p in [e['a'],e['b']]:
            if p in main_ports:continue
            neighborhood=ports[p]-{k}
            for j in sorted(neighborhood-selected):
                n=edges[j]
                if n['class']=='ramp' or (n['fork_role']=='ramp' and n['fork'] in sites):
                    add(j,'connected_ramp_class');continue
                if len(neighborhood)==1 and n['road']==e['road'] and e['class']!='freeway':
                    add(j,'same_trace_continuation');continue
                boundaries.add((p,k,j))
    boundaries=sorted({(p,k,j) for p,k,j in boundaries if j not in selected})
    return mains,selected,seeds,boundaries

def directed(edges,selected):
    arcs={};incoming=defaultdict(list);outgoing=defaultdict(list)
    for k in sorted(selected):
        e=edges[k];ways=[(1,e['a'],e['b']),(-1,e['b'],e['a'])]
        for sign,a,b in ways:
            if (e['flow']=='FT' and sign<0) or (e['flow']=='TF' and sign>0):continue
            u=f'{k}/{sign:+d}';arcs[u]=(k,sign,a,b);incoming[b].append(u);outgoing[a].append(u)
    return arcs,incoming,outgoing

def ordered_chains(arcs,mains,incoming,outgoing):
    """Break only at true degree/role decisions; orientation-independent source fragments are not station owners."""
    def peers(u,paths):
        this=arcs[u][0];return [v for v in paths if (arcs[v][0] in mains)==(this in mains) and arcs[v][0]!=this]
    successors,predecessors={},{}
    for u,(k,_,a,b) in arcs.items():
        successors[u]=peers(u,outgoing[b]);predecessors[u]=peers(u,incoming[a])
    starts=sorted(u for u,p in predecessors.items() if len(p)!=1 or len(successors[p[0]])!=1)
    seen=set();chains=[]
    for u in starts+sorted(arcs):
        if u in seen: continue
        chain=[]
        while u not in seen:
            chain.append(u);seen.add(u);p=successors[u]
            if len(p)!=1 or len(predecessors[p[0]])!=1:break
            u=p[0]
        chains.append(chain)
    return chains

def build(edges,native,branch=None):
    mains,selected,seeds,boundaries=select(edges)
    arcs,inc,out=directed(edges,selected)
    groups=ordered_chains(arcs,mains,inc,out)
    records=defaultdict(list)
    for data in [native,branch or {}]:
        for s in data.get('all_records',[]):records[s['source_row']].append(s)
    by_id,arc_data,chains={},{},{}
    for route in groups:
        first,last=arcs[route[0]],arcs[route[-1]]
        main=first[0] in mains
        dx=xy(last[3])[0]-xy(first[2])[0]
        chain_id=('main-' if main else 'branch-')+sha('|'.join(route).encode())[:16]
        chain={'id':chain_id,'class':'mainline' if main else 'branch','start_port':first[2],'end_port':last[3],'direction':('eastbound' if dx>0 else 'westbound') if main and abs(dx)>100 else 'local-directed','arcs':route}
        chains[chain_id]=chain
        dist=0.
        for u in route:
            k,sign,a,b=arcs[u];l=length(edges[k])
            by_id[u]=chain_id
            arc_data[u]={'row':k,'a':a,'b':b,'sign':sign,'s0_m':round(dist,4),'s1_m':round(dist+l,4),
                          'owner':chain_id,'source':edges[k]['source'],'name':edges[k]['road'],'basis':seeds.get(k,'source_mainline'),
                          'native_slices':[],'road_successors':sorted(v for v in out[b] if arcs[v][0]!=k)}
            dist+=l
        chain['length_m']=round(dist,4)
    blocked=Counter()
    for u,art in arc_data.items():
        k,sign,a,b=arcs[u];l=length(edges[k]);owner=art['owner'];ss=records.get(k,[])
        if not ss:
            blocked['no_native_ribbon']+=1
        for s in sorted(ss,key=lambda s:sign*s['station_fraction']):
            fr0,fr1=s['from_fraction'],s['to_fraction']
            t0,t1=(fr0,fr1) if sign>0 else (1-fr1,1-fr0)
            a0=round(art['s0_m']+t0*l,4);b0=round(art['s0_m']+t1*l,4)
            count=s['native_through_lanes'];src=s['source_lanes']
            issue=list(s['flags'])
            if s.get('native_reverse_lanes',0)>0 or edges[k]['flow'] not in ('FT','TF'):
                issue.append('bidirectional_lane_ownership_unverified')
            if s['fork'] and 'fork_evidence_review' not in issue:issue.append('fork_evidence_review')
            if src<0 and 'missing_registered_RIS' not in issue:issue.append('missing_registered_RIS')
            if ((src>0 and count!=src) or s['native_aux_joined']) and 'lane_connectivity_review' not in issue:issue.append('lane_connectivity_review')
            edge_ids=[f'{owner}:boundary:{i}' for i in range(count+1)]
            # Normalize both sets to the inner through-paint edge; official widths are
            # known, while observed lateral placement is a separate required witness.
            lanes=[]
            for i in range(max(count,src)):
                current=[round(i*s['native_lane_width_m'],4),round((i+1)*s['native_lane_width_m'],4)] if i<count else None
                wanted=[round(i*s['source_lane_width_m'],4),round((i+1)*s['source_lane_width_m'],4)] if i<src else None
                lanes.append({'lane':f'{owner}:through:{i}','boundary_ids':edge_ids[i:i+2] if i<count else [],
                              'native_interval_m':current,'inventory_interval_m':wanted})
            art['native_slices'].append({'station_m':[a0,b0],'compiled_centers_xz_m':[s['frame_start_xz'],s['frame_end_xz']][::sign],
                'registered_oid':s['ris_oid'],'source_lane_count':src,'native_lane_count':count,
                'native_outer_to_outer_m':s['native_perpendicular_paved_width_m'],'registered_outer_to_outer_m':s['source_total_paved_width_m'] if src>=0 else None,
                'expected_and_native_lane_intervals':lanes,'roadside_paint_offset_m':s['native_positive_shift_m'],
                'native_paint_code':s['native_strip_code'],'auxiliary_configured':s['native_aux_configured'],'issues':issue})
        # Source rows may terminate at an actual junction apron rather than the
        # strip; report uncovered station intervals without labeling them holes.
        start,end=art['s0_m'],art['s1_m'];cursor=start;gaps=[]
        for p0,p1 in sorted(p['station_m'] for p in art['native_slices']):
            p0,p1=max(start,min(p0,p1)),min(end,max(p0,p1))
            if p1<=p0: continue
            if p0>cursor+.01:gaps.append([cursor,p0])
            cursor=max(cursor,p1)
        if end>cursor+.01:gaps.append([cursor,end])
        art['uncovered_strip_stations_m']=gaps
        if gaps:blocked['rows_with_apron_or_unverified_strip_coverage']+=1
    decisions=[]
    for u,art in sorted(arc_data.items()):
        pp=art['road_successors'];k=arcs[u][0];port=arcs[u][3]
        if len(pp)==1 and by_id[pp[0]]==by_id[u] and len(inc[port])==1:
            prev=art['native_slices'];nxt=arc_data[pp[0]]['native_slices']
            if prev and nxt and prev[-1]['native_lane_count']==nxt[0]['native_lane_count'] and not prev[-1]['issues'] and not nxt[0]['issues']:
                art['lane_successors']=[(i,i) for i in range(prev[-1]['native_lane_count'])]
                art['lane_successor_basis']='unbranched_matching_ordinal_assumption'
                continue
        art['lane_successors']=None
        # Never invent lane-to-ramp permission from an endpoint. Physical mouth differs from GIS node.
        if pp:
            reason='branch_lane_mapping_unproven' if len(pp)>1 or len(inc[port])>1 else 'needs_lane_evidence'
            decisions.append({'from':u,'port':port,'candidate_roads':pp,'reason':reason});blocked[reason]+=1
    seams=[]
    for chain in chains.values():
        if chain['class']!='mainline':continue
        first,last=chain['arcs'][0],chain['arcs'][-1]
        for side,port,u,links in [('start',chain['start_port'],first,inc[chain['start_port']]),('end',chain['end_port'],last,out[chain['end_port']])]:
            next_main=sorted(v for v in links if arcs[v][0] in mains and arcs[v][0]!=arcs[u][0])
            seams.append({'chain':chain['id'],'side':side,'port':port,'potential_same_direction_mainline':next_main,
                          'reason':'ambiguous_mainline_successor' if next_main else 'source_boundary_or_discontinuity'})
    return {'schema':'fq-i490-review-1','default_authority':False,'chains':chains,'arcs':arc_data,
            'mainline_chain_boundaries':seams,'out_of_scope_receiving_roads':boundaries,'unresolved_connections':decisions,
            'summary':{'mainline_rows':len(mains),'branch_rows':len(selected-mains),'directed_arcs':len(arcs),'chains':len(chains),
                       'mainline_chains':sum(c['class']=='mainline' for c in chains.values()),'mainline_boundary_ports':len(seams),'receiving_road_contacts':len(boundaries),
                       'native_branch_strips':len((branch or {}).get('all_records',[])), 'open_decisions':dict(blocked),'coverage_by_discovery':dict(Counter(seeds.values())),
                       'mainline_directional_m':round(sum(e['length_m'] for e in chains.values() if e['class']=='mainline'),3),
                       'branch_directional_m':round(sum(e['length_m'] for e in chains.values() if e['class']=='branch'),3)}}

def connector_issues(ledger, expectations):
    """External, directed turn witnesses. Alternate graph reachability cannot satisfy these."""
    errors=[]
    for row in expectations:
        prev=None
        for hop in row['ordered_arcs']:
            target=hop['arc'];art=ledger['arcs'].get(target)
            if not art or (prev and target not in prev['road_successors']):
                errors.append({'expectation':row['id'],'missing_or_changed_hop':target})
                break
            prev=art
    return errors

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('network',type=Path);p.add_argument('native',type=Path);p.add_argument('output',type=Path)
    p.add_argument('--connector-witnesses',type=Path);p.add_argument('--branches',type=Path);p.add_argument('--branch-ids',type=Path);p.add_argument('--summary',type=Path)
    a=p.parse_args();network={}
    for line in a.network.read_bytes().splitlines():
        e=json.loads(line);key=e['id']
        if key in network and e!=network[key]:raise ValueError('conflicting native edge '+key)
        network[key]=e
    native=json.loads(a.native.read_bytes());branch=json.loads(a.branches.read_bytes()) if a.branches else {}
    data=build(network,native,branch)
    data['sources']={'effective_network_sha256':sha(canonical(sorted(network.values(),key=lambda e:e['id']))),
                     'native_main_sha256':sha(canonical(sorted(native['all_records'],key=lambda s:(s['source_row'],s['station_fraction'])))),
                     'native_branch_sha256':sha(canonical(sorted(branch.get('all_records',[]),key=lambda s:(s['source_row'],s['station_fraction'])))) if branch else None}
    for rel in [
        'tools/compile_rochester_i490_ledger.py','tools/audit_rochester_i490_lane_truth.gd',
        'ff27/data/rochester/rochester.gis.gz','ff27/data/rochester/rochester-waterfront.gis.gz',
        'ff27/data/rochester/rochester-municipal-roads.json.gz','ff27/data/rochester/rochester-regional-public-roads.json.gz',
        'ff27/data/rochester/rochester_highway_lane_records.gd','ff27/data/rochester/rochester_i490_corridor_forks.gd',
        'ff27/data/rochester/rochester-i490-horizontal-pilot.json.gz','ff27/data/rochester/rochester_i490_clinton_fork.gd',
        'ff27/scripts/roads/rochester_road_surface.gdshader','ff27/scripts/roads/rochester_road_sections.gd',
        'ff27/scripts/roads/rochester_highway_lanes.gd','ff27/scripts/roads/rochester_motorway_fork.gd',
        'ff27/scripts/roads/rochester_motorway_fork_corridor.gd']:
        data['sources'][rel]=sha((ROOT/rel).read_bytes())
    if a.branch_ids:a.branch_ids.write_bytes(canonical(sorted({e['row'] for e in data['arcs'].values() if e['basis']!='source_mainline'})))
    if a.connector_witnesses:
        data['sources']['independent_connector_witness_sha256']=sha(a.connector_witnesses.read_bytes())
        data['connector_witness_failures']=connector_issues(data,json.loads(a.connector_witnesses.read_bytes()))
    raw=canonical(data);digest=sha(raw)
    a.output.write_bytes(gzip.compress(raw,compresslevel=4,mtime=0))
    summary={'schema':data['schema'],'ledger_sha256':digest,'sources':data['sources'],'summary':data['summary']}
    if a.summary:a.summary.write_text(json.dumps(summary,indent=2,sort_keys=True)+'\n')
    print(json.dumps(summary,sort_keys=True))
    if data.get('connector_witness_failures'):raise SystemExit(1)
if __name__=='__main__':main()
