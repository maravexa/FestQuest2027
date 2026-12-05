#!/usr/bin/env python3
"""Reproduce exact-port Exit 21 candidate and grade/branch-locked I-490 research."""
from __future__ import annotations

from collections import defaultdict
import argparse
from dataclasses import replace
import gzip
import hashlib
import json
import math
from pathlib import Path
import time

from fit_road_horizontal_chain import (Point, Settings, SourceRow, SOURCE_SCHEMA,
                                       compile_source, fit_chain, load_source,
                                       sub, write_output)

ROOT = Path(__file__).resolve().parents[1]
BASE_PACK = ROOT/'ff27/data/rochester/rochester.gis.gz'
EXIT_21 = 'Exit 21 Interstate 490 Westbound to State Route 590 Northbound'
SOUTH = 'South Avenue to Interstate 490 Eastbound'
MAINLINE = 'I-490'
Node = tuple[Point, float]


def ordered_chain(pool: list[list], name: str, start: Node, end: Node) -> list[list]:
    """No nearest-neighbor splices. Require exactly one permitted named arc."""
    by_port = defaultdict(list)
    for row in pool:
        if row[7] != name or row[8] not in ('FT', 'TF'):
            continue
        source = SourceRow.from_native(row, row[8] == 'TF')
        by_port[source.ends[0]].append((source, row))
    chain, seen = [], set()
    here = start
    while here != end:
        edges = by_port[here]
        if len(edges) != 1 or here in seen:
            raise ValueError(f'{name}: ambiguous, incomplete or cyclic source at {here}')
        seen.add(here)
        source, row = edges[0]
        chain.append(row)
        here = source.ends[1]
    return chain


def chain_input(chain_id: str, rows: list[list], end_next: list | None = None) -> tuple[dict, list[SourceRow]]:
    seq = [SourceRow.from_native(r, r[8] == 'TF') for r in rows]
    right = SourceRow.from_native(end_next, end_next[8] == 'TF') if end_next else seq[-1]
    return (dict(id=chain_id, rows=[dict(row=r, reversed=s.reversed) for r, s in zip(rows, seq)],
                 start_tangent=sub(seq[0].ends[1][0], seq[0].ends[0][0]),
                 end_tangent=sub(right.ends[1][0], right.ends[0][0])), seq)


def survey_anchors(pool: list[list], rows: list[SourceRow]) -> set[int]:
    """Fix branch ports and elevated/transition rows; never infer a layer link."""
    xy_tiers = defaultdict(set)
    incident = defaultdict(set)
    for r in pool:
        a, z = (tuple(r[:2]), r[4]), (tuple(r[2:4]), r[5])
        xy_tiers[a[0]].add(a[1])
        xy_tiers[z[0]].add(z[1])
        k = tuple(r[:6])+ (r[9],)
        incident[a].add(k)
        incident[z].add(k)
    nodes = [rows[0].ends[0]]+[r.ends[1] for r in rows]
    locked = {0, len(nodes)-1}
    for i, (xy, tier) in enumerate(nodes):
        if len(incident[(xy, tier)]) != 2 or len(xy_tiers[xy]) != 1 or tier != 0:
            locked.add(i)
    for i, row in enumerate(rows):
        if row.za != row.zb:
            locked.update((i, i+1))
    return locked


def regularized_knots(raw: list[Point], pinned: set[int], smooth_m4: float) -> list[Point]:
    """Least-squares location + nonuniform second-difference energy.

    Weight both penalties by local source-station spacing so the solution
    is not dominated by many short tile-edge splits. Corrections solve a
    symmetric positive-definite pentadiagonal system. Pinned corrections
    stay zero; neighboring free variables still retain their energy terms.
    """
    n = len(raw)
    h = [math.dist(a, b) for a, b in zip(raw, raw[1:])]
    if min(h) <= .001 or smooth_m4 < 0 or not {0,n-1} <= pinned:
        raise ValueError('invalid regularized source knots')
    diag = [h[0]*.5]+[(a+b)*.5 for a,b in zip(h,h[1:])]+[h[-1]*.5]
    lower1, lower2 = [0.]*n, [0.]*n
    rhs = [[0.,0.] for _ in raw]
    for i in range(1, n-1):
        mean = .5*(h[i-1]+h[i])
        coeff = [1/(mean*h[i-1]), -(1/h[i-1]+1/h[i])/mean, 1/(mean*h[i])]
        k = (i-1,i,i+1)
        raw_second = [sum(coeff[j]*raw[k[j]][axis] for j in range(3)) for axis in (0,1)]
        w = smooth_m4*mean
        for j, node in enumerate(k):
            if node in pinned:
                continue
            c = coeff[j]
            diag[node] += w*c*c
            for axis in (0,1):
                rhs[node][axis] -= w*c*raw_second[axis]
            for z in range(j):
                if k[z] not in pinned:
                    lower = lower1 if node-k[z] == 1 else lower2
                    lower[node] += w*c*coeff[z]
    l00,l10,l20 = [0.]*n,[0.]*n,[0.]*n
    for i in range(n):
        if i >= 2:
            l20[i] = lower2[i]/l00[i-2]
        if i >= 1:
            l10[i] = (lower1[i]-l20[i]*l10[i-1])/l00[i-1]
        l00[i] = math.sqrt(diag[i]-l10[i]**2-l20[i]**2)

    for i in range(n):
        for a in (0,1):
            before = l10[i]*rhs[i-1][a] if i >= 1 else 0.
            before += l20[i]*rhs[i-2][a] if i >= 2 else 0.
            rhs[i][a] = (rhs[i][a]-before)/l00[i]

    for i in range(n-1,-1,-1):
        for a in (0,1):
            after = l10[i+1]*rhs[i+1][a] if i+1 < n else 0.
            after += l20[i+2]*rhs[i+2][a] if i+2 < n else 0.
            rhs[i][a] = (rhs[i][a]-after)/l00[i]
    return [p if i in pinned else (p[0]+d[0],p[1]+d[1]) for i,(p,d) in enumerate(zip(raw,rhs))]


def summarize(c: dict) -> dict:
    s = c['audit'].copy()
    return dict(metres=c['total_m'], certified_radius_m=1/s['curvature_bound_per_m'], **s)


def pilot_view(path: Path, chain: dict, pool: list[list]) -> None:
    """North-up plot of plan geometry, NOT an in-engine or orthophoto image."""
    rows = chain['rows']
    path_samples = [v[2:4] for r in rows for v in r['samples']]
    xlo = min(p[0] for p in path_samples)-40
    xhi = max(p[0] for p in path_samples)+40
    zlo = min(p[1] for p in path_samples)-14
    zhi = max(p[1] for p in path_samples)+14
    scale = 2.0
    w,h = round((xhi-xlo)*scale)+100,round((zhi-zlo)*scale)+135
    def xy(p):
        return ((p[0]-xlo)*scale+50,(p[1]-zlo)*scale+65)
    def poly(pts, stroke, width, dash=''):
        coords = ' L '.join(' '.join(f'{n:.2f}' for n in xy(p)) for p in pts)
        dash_attr = f' stroke-dasharray="{dash}"' if dash else ''
        return (f'<path d="M {coords}" fill="none" stroke="{stroke}" stroke-width="{width}" '
                f'stroke-linejoin="round"{dash_attr}/>')
    surrounds = []
    eps = 10
    for r in pool:
        if (r[7] != EXIT_21 and max(r[0],r[2]) > xlo+eps and min(r[0],r[2]) < xhi-eps and
                max(r[1],r[3]) > zlo+eps and min(r[1],r[3]) < zhi-eps):
            surrounds.append(poly((r[:2],r[2:4]),'#43566a' if max(r[4],r[5]) > 0 else '#334456',1.2))
    old = []
    for r in rows:
        b = r['binding']
        old.append(b[4:6] if r['reversed'] else b[1:3])
    old.append(path_samples[-1])
    symbols = []
    for px,pz in map(xy,old):
        symbols.append(f'<circle cx="{px:.2f}" cy="{pz:.2f}" r="2.4" fill="#e7a861"/>')
    header = (
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}">'
        '<rect width="100%" height="100%" fill="#141e29"/>'
        '<text x="21" y="27" fill="white" font-family="sans-serif" font-size="17">'
        'Exit 21 · I-490 WB → NY-590 NB</text>'
        '<text x="21" y="51" fill="#b6c8da" font-family="sans-serif" font-size="12">'
        'Project GIS alignment diagnostic · north up · not a game capture</text>'
        f'<clipPath id="plot"><rect x="20" y="60" width="{w-40}" height="{h-118}"/></clipPath>'
        '<g clip-path="url(#plot)">')
    legend = (
        f'</g><text x="22" y="{h-34}" font-size="12" font-family="sans-serif" fill="#6aefff">Cyan: fitted curve</text>'
        f'<text x="22" y="{h-16}" font-size="12" font-family="sans-serif" fill="#e7a861">Orange: source knots and chords</text>'
        f'<path stroke="#dbe7f1" d="M {w-90} {h-26} h 40"/>'
        f'<text x="{w-89}" y="{h-12}" font-size="12" font-family="sans-serif" fill="#dbe7f1">20 m</text></svg>')
    with path.open('x') as f:
        f.write(header+''.join(surrounds)+poly(old,'#e7a861',3,'6,3')+
                poly(path_samples,'#6aefff',1.5)+''.join(symbols)+legend)


def tight_ramp_probe(pool: list[list], sid: str, start: Point, end: Point) -> None:
    # One explicit known branch (topology at the upstream fork is ambiguous
    # if selected by the street label alone).
    selected = [r for r in pool if str(r[9])==sid]
    chain = ordered_chain(selected,selected[0][7],(start,0.),(end,0.))
    spec,rows = chain_input(sid,chain)
    for lam in (0,300,1500,10000):
        raw = [rows[0].ends[0][0]]+[r.ends[1][0] for r in rows]
        chosen = regularized_knots(raw,survey_anchors(pool,rows),lam)
        max_shift = max(math.dist(a,z) for a,z in zip(raw,chosen))
        try:
            fit = fit_chain(sid,rows,spec['start_tangent'],spec['end_tangent'],
                            Settings(max_source_error_m=3.,max_chain_stretch=.05),
                            _experiment_adjusted=chosen)
            print('Tight ramp research only',sid,lam,json.dumps(dict(
                maximum_knot_shift=max_shift,**summarize(fit))))
        except ValueError as exc:
            print('Tight ramp research only',sid,lam,'rejected:',exc)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, help='new candidate JSON; includes only Exit 21')
    parser.add_argument('--source-output', type=Path, help='new reproducible input JSON; includes only Exit 21')
    parser.add_argument('--svg', type=Path, help='new private north-up diagnostic SVG for Exit 21')
    parser.add_argument('--pack', type=Path, default=BASE_PACK)
    args = parser.parse_args()
    blob = args.pack.read_bytes()
    digest = hashlib.sha256(blob).hexdigest()
    pool = [r for rows in json.loads(gzip.decompress(blob))['roads'].values() for r in rows]
    exit_21 = ordered_chain(pool, EXIT_21, ((5651.86,1374.31),0.), ((5717.88,1071.07),0.))
    pilot_in, _ = chain_input('i490-wb-exit21-ny590-nb', exit_21)
    cfg = Settings(max_source_error_m=.82,min_radius_m=35.)
    src = dict(schema=SOURCE_SCHEMA, source_pack_sha256={args.pack.name:digest}, chains=[pilot_in])
    original = json.dumps(src,sort_keys=True,separators=(',',':')).encode()
    t = time.perf_counter()
    pilot = compile_source(load_source(original), cfg)
    pilot_ms = 1000*(time.perf_counter()-t)
    pilot['input_sha256'] = hashlib.sha256(original).hexdigest()
    if args.source_output:
        with args.source_output.open('xb') as f:
            f.write(original)
    if args.output:
        write_output(args.output, pilot)
    if args.svg:
        pilot_view(args.svg,pilot['chains'][0],pool)
    print('Exit 21 exact ports', json.dumps(summarize(pilot['chains'][0])), f'bake {pilot_ms:.2f} ms')

    south = ordered_chain(pool, SOUTH, ((437.70,49.16),0.), ((834.55,539.30),0.))
    protected_idx = next(i for i,r in enumerate(south) if str(r[9]) in {'441656500','441656497'})
    ramp, rows = chain_input('south-avenue-eb-prefix', south[:protected_idx], south[protected_idx])
    try:
        print('South ramp prefix (protected taper excluded)',
              json.dumps(summarize(fit_chain(ramp['id'], rows, ramp['start_tangent'],
                                             ramp['end_tangent'], replace(cfg,max_source_error_m=.90)))))
    except ValueError as exc:
        print(exc)

    mainline = ordered_chain(pool, MAINLINE, ((3410.22,1119.33),0.), ((986.25,788.80),0.))
    spec, rows = chain_input('i490-wb-exits19-16', mainline)
    raw = [rows[0].ends[0][0]]+[row.ends[1][0] for row in rows]
    anchors = survey_anchors(pool,rows)
    print('Mainline fixed nodes:', sorted(anchors), 'out of',len(raw))
    for lam in (0, 400, 2500, 10000, 50000, 180000, 800000):
        t = time.perf_counter()
        control = regularized_knots(raw,anchors,lam)
        knot_shift = max(math.dist(x,z) for x,z in zip(raw,control))
        try:
            candidate = fit_chain(spec['id'],rows,spec['start_tangent'],spec['end_tangent'],
                                  replace(cfg,max_source_error_m=5.,max_heading_deg=1.,min_radius_m=0.),
                                  _experiment_adjusted=control)
            print('Mainline experiment',lam, json.dumps(dict(
                max_knots_m=knot_shift,bake_ms=1000*(time.perf_counter()-t),
                **summarize(candidate))))
        except ValueError as exc:
            print('Mainline experiment',lam, 'rejected:',exc)
    tight_ramp_probe(pool,'479064744',(3093.16,1132.94),(3057.73,1101.61))
    tight_ramp_probe(pool,'437636912',(6097.38,1833.03),(6099.24,1879.21))


if __name__ == '__main__':
    main()
