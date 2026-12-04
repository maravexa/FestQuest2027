"""Bounded roadmap crossing fits from inventory BIN and two distinct GIS tiers.

Only accept a single identified upper course across mapped lower roads, with
unambiguous corridor collars at ordinary ground level. These are game fits,
not surveyed decks. All ambiguous and unsupported sites retain their warnings.
"""
from collections import defaultdict
import math
import json
from bake_rochester_ordinary_alignment import grid, SOUTH_BASE, NORTH_WATERFRONT
from bake_rochester_south_broad_pilot import record_key


def propose(rows,base,north,data,manual):
    raw=[grid(base['heights'],SOUTH_BASE),grid(north['road_heights'],NORTH_WATERFRONT)]
    def dem(p):return raw[p[1]<-SOUTH_BASE](p[:2])+.25
    bound=json.loads((data/'rochester_bridge_frame_records.gd').read_text().split('const ROWS := ')[1].replace(',\n}', '\n}'))
    bins=defaultdict(set)
    for ident,parts in bound.items():
        for r in parts:
            for seg in r[8]:bins[tuple(r[:6])+(r[6],str(ident))].add(seg[4])
    owned=set()
    for _,route,_,_,edges in manual:
        for e in edges:
            owned.add(str(e[6]))
    ports=defaultdict(list);levels=defaultdict(set)
    for i,r in enumerate(rows):
        for j in (0,2):
            p=tuple(r[j:j+2])+(r[4+j//2],);ports[p].append(i);levels[p[:2]].add(p[2])
    specs=[];covered=set()
    for p,legs in sorted(ports.items()):
        if p[2]!=1 or len(legs)!=2 or levels[p[:2]]!={0,1}:continue
        r=rows[legs[0]]; route=r[7]
        ids=set.union(*(bins[record_key(rows[i])] for i in legs))
        if len(ids)!=1:continue
        bin_=ids.pop()
        if bin_ in covered:continue
        if any(str(rows[i][9]) in owned for i in legs):continue
        def walk(i):
            here=p;ns=[here];edges=[];dist=0
            while i not in edges and dist<460:
                edge=rows[i];a=tuple(edge[:2])+(edge[4],);b=tuple(edge[2:4])+(edge[5],)
                there=b if a==here else a
                if edge[7]!=route or edge[9] in owned or bin_ not in bins[record_key(edge)] and bins[record_key(edge)]:return
                if there[2]<0 or there[2]>1: return
                ns.append(there);edges.append(i);dist+=math.dist(here[:2],there[:2])
                if there[2]==0 and (dist>=145 or len(ports[there])!=2):
                    if dist>=36:return ns,edges
                    return
                near=ports[there]
                if len(near)!=2:return
                i=near[1] if near[0]==i else near[0];here=there
            return
        arms=[walk(i) for i in legs]
        if any(a is None for a in arms):continue
        nodes=arms[0][0][::-1]+arms[1][0][1:];used=arms[0][1]+arms[1][1]
        if len(set(nodes))!=len(nodes) or any(len(levels[n[:2]])>1 and levels[n[:2]]!={0,1} for n in nodes):continue
        # A lower crossing along either approach, or unidentified upper course,
        # requires joint engineering rather than guessing a clearance here.
        if any(n[2]!=1 and len(levels[n[:2]])>1 for n in nodes):continue
        hubs=[i for i,n in enumerate(nodes) if n[2]==1 and len(levels[n[:2]])>1]
        if not hubs:continue
        if any(not ports.get(n[:2]+(0,)) for n in [nodes[i] for i in hubs]):continue
        # Existing surveyed lower route or multi-level fork needs an independent
        # measured surface; don't infer its height from DEM in this automatic pass.
        if any(rows[j][9] in owned or max(abs(rows[j][4]),abs(rows[j][5]))>.01
               for k in hubs for j in ports[nodes[k][:2]+(0,)]):continue
        # Midspan clearances use the worst local lower-road support within 9 m
        # along every participating lower arm, including the lower edge crown.
        floor=max(dem(nodes[k]) for k in hubs)
        for k in hubs:
            xy=nodes[k][:2]
            for j in ports[xy+(0,)]:
                rr=rows[j];a=tuple(rr[:2]);b=tuple(rr[2:4]);far=b if xy==a else a
                ll=math.dist(xy,far)
                if ll>.1:
                    f=min(1,9/ll);floor=max(floor,dem(tuple(x+(y-x)*f for x,y in zip(xy,far))))
        h=round(max(floor+6.65,dem(nodes[0]),dem(nodes[-1])),2)
        # Put a flat deck between the outer mapped crossings. Transition through
        # neighbouring abutment/approach ports; don't terrace the terrain below.
        start,end=min(hubs),max(hubs)
        for off in [-1,1]:
            ix=start if off==-1 else end
            orig=ix
            while 0<ix+off<len(nodes)-1 and math.dist(nodes[orig][:2],nodes[ix][:2])<9:
                nxt=nodes[ix+off]
                if nxt[2]<.3:break
                ix+=off
            if off==-1:start=ix
            else:end=ix
        if start<=0 or end>=len(nodes)-1:continue
        stations=[0]
        for a,b in zip(nodes,nodes[1:]):stations.append(stations[-1]+math.dist(a[:2],b[:2]))
        # Loose numerical safety allowance covers actual street cuts, Hermite
        # tangents and edge crown variation that the runtime validates again.
        grade=.038 if route.startswith('I-') else .072
        margins=(stations[start],stations[-1]-stations[end])
        if min(margins)<12 or max((h-dem(nodes[i]))/m for i,m in zip((0,-1),margins))>grade*.65:continue
        if h-min(dem(nodes[k]) for k in hubs)>10:continue
        controls=[(nodes[0],None),(nodes[start],h)]
        if end!=start:controls.append((nodes[end],h))
        controls.append((nodes[-1],None))
        # A fitted deck is not a license to suspend its ground-level approaches.
        # Evaluate the same flat-topped Hermite ramps as the game curve: an
        # endpoint has chord slope, the other end is level with the crossing.
        # Two-control arms sharing a single hub have zero tangent at their peak.
        knots=[stations[nodes.index(point)] for point,_ in controls]
        heights=[dem(point) if y is None else y for point,y in controls]
        def fitted(s):
            for j,(lo,hi) in enumerate(zip(knots,knots[1:])):
                if s<=hi or j==len(knots)-2:
                    u=max(0,min(1,(s-lo)/(hi-lo)));dy=heights[j+1]-heights[j]
                    return heights[j]+dy*(u*u*(3-2*u)+u*(1-u)*((1-u if j==0 else 0)-(u if j==len(knots)-2 else 0)))
        grounded=True
        for j,(a,b) in enumerate(zip(nodes,nodes[1:])):
            run=stations[j+1]-stations[j]; steps=max(1,math.ceil(run/2))
            for n in range(steps+1):
                f=n/steps
                if a[2]+(b[2]-a[2])*f>.1:continue
                xy=tuple(x+(y-x)*f for x,y in zip(a[:2],b[:2]))
                delta=fitted(stations[j]+run*f)-(dem(xy)-.25)
                if not -2.1<=delta<=.95:
                    grounded=False;break
            if not grounded:break
        if not grounded:continue
        # Existing imported unprotected streets may sit up to .48 m below DEM.
        # The runtime validates exact identity, port links and grade before use.
        specs.append(('bin'+bin_+'_fitted',route,grade,controls))
        covered.add(bin_)
        owned.update(str(rows[i][9]) for i in used)
    return specs
