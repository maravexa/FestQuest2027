"""True-width, distance-filtered shared frames for oversampled ordinary road runs.

No road names or IDs selected. Raw identities only prevent guessing connections.
Source road/grade topology, station order, owned mouths and exact joins are retained.
"""

import collections
import math
import numpy as np


def _p(obj):
    return complex(float(obj[0]), float(obj[1]))


def _dot(a, b):
    return (a.conjugate() * b).real


def _smooth(x):
    x = min(max(float(x), 0.0), 1.0)
    return x * x * x * (x * (x * 6 - 15) + 10)


def fit_macro(cards):
    ans = [dict(c, pts=[list(p) for p in c["pts"]]) for c in cards]
    owners = collections.defaultdict(list)
    for i, c in enumerate(cards):
        for e, port in enumerate(c["ends"]):
            owners[port[0]].append((i, e))
    allowed = {}
    graph = {}
    for k, pair in owners.items():
        if len(pair) != 2:
            continue
        (i, e), (j, f) = pair
        if i == j:
            continue
        c, d = cards[i], cards[j]
        a, b = c["ends"][e], d["ends"][f]
        if (
            c["protected"]
            or d["protected"]
            or any(not len(t["pts"]) for t in (c, d))
            or a[1] not in ("through", "ambiguous")
            or b[1] not in ("through", "ambiguous")
            or a[-1]
            or b[-1]
        ):
            continue
        if (
            str(c["row"][9]) != str(d["row"][9])
            or abs(c["row"][6] - d["row"][6]) > 0.005
            or min(c["row"][6], d["row"][6]) < 1
        ):
            continue
        za, zb = [_p(t["pts"][0 if x == 0 else -1][2:4]) for t, x in ((c, e), (d, f))]
        if abs(za - zb) > 0.0025:
            continue
        graph[i, e] = (j, f)
        graph[j, f] = (i, e)
    visited = set()
    curves = []
    for i, c in enumerate(cards):
        if i in visited or c["protected"] or len(c["pts"]) < 2:
            continue
        # Find open chain endpoint. Ignore ambiguous loops without stable boundary anchors.
        ori = i, 0
        used = set()
        while ori in graph and ori[0] not in used:
            used.add(ori[0])
            j, f = graph[ori]
            ori = j, 1 - f
        if ori[0] in used:
            visited.update(used)
            continue
        s = ori
        chain = []
        while s[0] not in visited:
            visited.add(s[0])
            chain.append(s)
            if (s[0], 1 - s[1]) not in graph:
                break
            s = graph[s[0], 1 - s[1]]
        if len(chain) < 5:
            continue
        # Combine welded station centers; every physical station maps to one or two row anchors.
        pts = []
        ptr = []
        small = []
        w0 = cards[chain[0][0]]["row"][6]
        for i, e in chain:
            c = cards[i]
            pts0 = c["pts"]
            js = list(range(len(pts0)))[:: 1 if e == 0 else -1]
            for n, j in enumerate(js):
                pc = _p(pts0[j][2:4])
                if n == 0 and pts:
                    ptr[-1].append((i, j))
                    continue
                pts.append(pc)
                ptr.append([(i, j)])
                if len(pts) > 1:
                    small.append(abs(_p(c["row"][:2]) - _p(c["row"][2:4])) <= 2.0)
        P = np.array(pts)
        ds = np.abs(np.diff(P))
        S = np.r_[0, np.cumsum(ds)]
        if len(S) < 7 or S[-1] < 14 or ds.min() < 0.04:
            continue
        U = np.diff(P) / ds
        turn = np.r_[0, np.abs(np.angle(U[1:] * U[:-1].conjugate())), 0]
        signed = np.r_[0, np.angle(U[1:] * U[:-1].conjugate()), 0]
        mids = (S[1:] + S[:-1]) * 0.5
        short = np.array(small, dtype=bool)
        marks = []
        # Alternating high-frequency source heading plus oversampling OR a sharp short transition.
        # Typical digitized runs contain several 20-40 cm derivatives tracing a broad physical arc.
        for n, s in enumerate(S[1:-1], 1):
            nearby = np.abs(mids - s) < 4.5
            ng = np.abs(S - s) < 4.5
            jitter = turn[ng].sum() - abs(signed[ng].sum())
            if (nearby & short).sum() >= 5 and jitter > 0.52:
                marks.append(s)
        if not marks:
            continue
        # Compact Gaussian convolution in metres, on uniform samples (not per GIS record).
        # An oversampled fragment never weighs more than an equal length of ordinary road.
        T = np.linspace(0, S[-1], max(2, math.ceil(S[-1] / 0.22) + 1))
        grid = np.interp(T, S, P)
        step = T[1] - T[0]
        sig = 2.4
        half = int(math.ceil(3.8 * sig / step))
        offs = np.arange(-half, half + 1) * step
        kw = np.exp(-0.5 * (offs / sig) ** 2)
        kw /= kw.sum()
        filt = np.convolve(np.pad(grid, half, mode="edge"), kw, mode="valid")
        deriv = np.gradient(filt, step)
        M0 = np.array(marks)
        touched = []
        for n, (s, z, refs) in enumerate(zip(S, P, ptr)):
            if n == 0 or n == len(S) - 1:
                continue
            # Non-canonical mouth / chain endpoint stays invariant, with a 10 m smoothstep taper.
            amount = _smooth(min(s, S[-1] - s) / 10) * _smooth(
                (18 - min(abs(M0 - s))) / 10
            )
            if amount <= 1e-6:
                continue
            cp = np.interp(s, T, filt)
            h = np.interp(s, T, deriv)
            amount *= _smooth((abs(h) - 0.45) / 0.25)
            # Sustained tight bends are not quantization; don't replace their envelope at will.
            amount *= _smooth((1.35 - abs(cp - z)) / 0.55)
            if amount <= 1e-6:
                continue
            norm = 1j * h / abs(h)
            cn = z + (cp - z) * amount
            for i, j in refs:
                c = cards[i]
                p = c["pts"][j]
                v = (_p(p[:2]) - _p(p[4:])) * 0.5
                if abs(v) < 0.1 or abs(_dot(norm, v) / abs(v)) < 0.1:
                    continue
                target = norm * w0 * (1 if _dot(norm, v) > 0 else -1)
                # Taper original miter to the true surveyed perpendicular half-width.
                off = target if amount >= 0.999999 else v + (target - v) * amount
                mut = [
                    q
                    for zz in [cn + off, cn, cn - off]
                    for q in (float(zz.real), float(zz.imag))
                ]
                if max(abs(aa - bb) for aa, bb in zip(p, mut)) > 1e-6:
                    ans[i]["pts"][j] = mut
                    allowed[i, j] = (amount, abs(cn - z), abs(off) - abs(v), w0)
                    touched.append(n)
        if touched:
            curves.append(
                dict(name=cards[chain[0][0]]["row"][7], stations=len(set(touched)))
            )
    return ans, allowed, curves


def smoothness_report(rawcards, final_points, manifest):
    """Heading QA, including any skipped single station surrounded by fitted neighbors.
    final_points[i] is the final ordered list of native-layout sixes for row i.
    """
    touched = {str(rawcards[i]["row"][9]) for i, j in manifest}
    by_port = collections.defaultdict(list)
    for i, c in enumerate(rawcards):
        r = c["row"]
        f = final_points[i]
        gid = str(r[9])
        if gid not in touched or len(f) != 2 or abs(_p(r[:2]) - _p(r[2:4])) >= 2.0:
            continue
        a = [_p(f[0][k : k + 2]) for k in (0, 2, 4)]
        b = [_p(f[1][k : k + 2]) for k in (0, 2, 4)]
        L, C, R = [bb - aa for aa, bb in zip(a, b)]
        if min(abs(L), abs(C), abs(R)) < 0.001:
            raise ValueError("collapsed dense macro bank segment")
        for e, p in enumerate(c["ends"]):
            if p[1] not in ("through", "ambiguous") or p[-1]:
                continue
            by_port[gid, p[0]].append((C, L, R) if e == 0 else (-C, -R, -L))
    angles = collections.defaultdict(list)
    for (gid, k), arms in by_port.items():
        if len(arms) != 2:
            continue
        (_, left, right), (_, left2, right2) = arms
        for a, b in ((left, -right2), (right, -left2)):
            angles[gid].append(float(abs(np.angle(a * b.conjugate(), deg=True))))
    return {
        gid: dict(n=len(v), p95=float(np.percentile(v, 95)), p100=max(v))
        for gid, v in angles.items()
    }
