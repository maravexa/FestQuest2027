"""Cook physically shared width-preserving road frames from native Godot geometry.

Godot exports the native six XZ coordinates (positive bank, crown, negative bank)
and topology ownership at both ends of every nearby fragment. Each eligible port
is one variable for both source rows, including across tile boundaries. At most
two planar translations and one yaw may change; vertical grades and widths remain
owned by the source. The updates are projected signed-area and edge-advance
constraints. This is an offline numeric tool: players and Godot do not need NumPy.
"""

import argparse
import collections
import gzip
import json
import math
import cmath
import os
from pathlib import Path
import numpy as np

SOURCES = (
    "rochester.gis.gz",
    "rochester-waterfront.gis.gz",
    "rochester-municipal-roads.json.gz",
    "rochester-airport-public-roads.json.gz",
    "rochester-dewitt-public-roads.json.gz",
    "rochester-commodore-public-roads.json.gz",
    "rochester-regional-public-roads.json.gz",
)


def cross(a, b):
    return (a.conjugate() * b).imag


def dot(a, b):
    return (a.conjugate() * b).real


def slope(a, b):
    return math.atan2(cross(a, b), dot(a, b))


def v(p):
    return complex(*p)


def cook(capture, output):
    cards = capture["roads"]
    if capture.get("schema") != 1 or set(capture.get("source_sha256", {})) != set(
        SOURCES
    ):
        raise ValueError("expected source-bound native capture")
    if not isinstance(cards, list) or not cards or len(cards) > 100000:
        raise ValueError("invalid native capture")
    if any(
        not isinstance(v, str) or len(v) != 64
        for v in capture["source_sha256"].values()
    ):
        raise ValueError("invalid source hash")
    # Stable port iteration independent of input tile/dictionary order.
    cards = sorted(
        cards, key=lambda c: (str(c["row"][9]), tuple(c["row"][:6]), str(c["row"][7]))
    )

    ports = collections.defaultdict(list)
    for i, c in enumerate(cards):
        r = c["row"]
        f = c["pts"]
        es = c["ends"]
        for j, p in enumerate(f):
            center = v(p[2:4])
            a = (v(p[:2]) - v(p[4:])) * 0.5
            port = None
            if j in [0, len(f) - 1]:
                ei = int(j > 0)
                e = es[ei]
                port = e[0]
                can = (
                    e[1] == "through"
                    and not e[-1]
                    and not c["protected"]
                    and abs(center - v(r[:2] if ei == 0 else r[2:4])) < 0.005
                    and abs(center - (v(p[:2]) + v(p[4:])) * 0.5) < 0.001
                )
                ports[port].append((a, can))
    angles = {
        k: 0.0
        for k, vs in ports.items()
        if len(vs) == 2
        and all(x[1] for x in vs)
        and min(abs(vs[0][0] + vs[1][0]), abs(vs[0][0] - vs[1][0])) < 0.006
    }

    # node tokens: untrimmed two-sided ports are shared if both eligible; unnamed sharp ambiguous or disconnected terminals are pinned.

    o = collections.defaultdict(list)
    forced = {}
    for i, c in enumerate(cards):
        for ei, e in enumerate(c["ends"]):
            o[e[0]].append((i, ei))

    def reach(i, ei, h):
        p = v(cards[i]["row"][2 * ei : 2 * ei + 2])
        start = p
        for _ in range(96):
            q = v(cards[i]["row"][2 * (1 - ei) : 2 * (1 - ei) + 2])
            dist = abs(q - p)
            if dist < 0.01:
                break
            if dist >= h:
                return p + (q - p) * h / dist - start
            h -= dist
            p = q
            e = cards[i]["ends"][1 - ei]
            nxt = [x for x in o[e[0]] if x[0] != i]
            if (
                len(nxt) != 1
                or e[-1]
                or e[1] not in ("through", "ambiguous")
                or cards[nxt[0][0]]["protected"]
            ):
                break
            i, ei = nxt[0]
        return p - start

    for key, ends in o.items():
        if len(ends) != 2 or any(
            cards[i]["ends"][ei][1] != "ambiguous"
            or cards[i]["row"][9] != cards[ends[0][0]]["row"][9]
            or cards[i]["protected"]
            or cards[i]["ends"][ei][-1]
            for i, ei in ends
        ):
            continue
        if (
            max(abs(v(cards[i]["row"][:2]) - v(cards[i]["row"][2:4])) for i, ei in ends)
            > 2
        ):
            continue
        a, b = [reach(i, ei, 7) for i, ei in ends]
        if min(abs(a), abs(b)) < 4 or dot(a, b) / abs(a * b) > -0.45:
            continue
        hd = a / abs(a) - b / abs(b)
        normal = hd * 1j / abs(hd)
        if abs(cards[ends[0][0]]["row"][6] - cards[ends[1][0]]["row"][6]) > 0.001:
            continue
        for i, ei in ends:
            p = cards[i]["pts"][0 if ei == 0 else -1]
            cc = v(p[2:4])
            off = (v(p[:2]) - v(p[4:])) * 0.5
            z = normal * abs(off) * (1 if dot(normal, off) > 0 else -1)
            forced[i, ei] = z
        angles[key] = 0.0
    print(
        "recover consensus natural tangent at",
        len(forced) // 2,
        "sub-2m quantization corners",
        flush=True,
    )
    from rochester_short_edge_macrocurve import fit_macro, smoothness_report

    rawcards = cards
    cards, macro, curves = fit_macro(cards)
    for key, ends in o.items():
        hit = [
            (i, 0 if ei == 0 else len(cards[i]["pts"]) - 1) in macro for i, ei in ends
        ]
        if any(hit):
            if len(ends) != 2 or not all(hit):
                raise ValueError("unpaired macro seam " + str(key))

            def off(x):
                i, ei = x
                p = cards[i]["pts"][0 if ei == 0 else -1]
                return (v(p[:2]) - v(p[4:])) * 0.5

            a, b = map(off, ends)
            if min(abs(a - b), abs(a + b)) < 0.006:
                angles[key] = 0.0
            for x in ends:
                forced.pop(x, None)

    pcoords = []
    pwidth = []
    stations = []
    nodes = {}
    free = []
    maxmov = []
    cidx = []
    stripmeta = []
    for i, c in enumerate(cards):
        f = c["pts"]
        indexes = []
        for j, p in enumerate(f):
            cc = v(p[2:4])
            left = v(p[:2])
            r = v(p[4:])
            (left + r) * 0.5
            port = None
            mutable = False
            key = (i, j)
            center_allowed = False
            if j in [0, len(f) - 1] and (i, int(j > 0)) in forced:
                off = forced[i, int(j > 0)]
                left = cc + off
                r = cc - off
            if j in [0, len(f) - 1]:
                ei = int(j > 0)
                e = c["ends"][ei]
                k = e[0]
                if k in angles and not e[-1] and not c["protected"]:
                    key = ("seam", k)
                    mutable = True
                    center_allowed = True
            elif not c["protected"]:
                mutable = True
                center_allowed = True
            # field per node: cx,cz rotation offset only, original widths fixed.
            if key not in nodes:
                idx = len(nodes)
                nodes[key] = idx
                free.append(mutable)
                maxmov.append(0.45 if center_allowed else 0)
            idx = nodes[key]
            indexes.append((idx, left, cc, r))
        for j, (start, end) in enumerate(zip(indexes, indexes[1:])):
            ix, al, am, ar = start
            iy, bl, bm, br = end
            if abs(bm - am) < 0.001:
                continue
            stripmeta.append((i, j))
            for tri in [
                ((ix, al, am), (ix, am, am), (iy, bl, bm)),
                ((ix, am, am), (iy, bm, bm), (iy, bl, bm)),
                ((ix, am, am), (ix, ar, am), (iy, bm, bm)),
                ((ix, ar, am), (iy, br, bm), (iy, bm, bm)),
            ]:
                cidx.append([o[0] for o in tri])
                pcoords.append([o[2] for o in tri])
                pwidth.append([o[1] - o[2] for o in tri])
    triangle_nodes = np.array(cidx)
    centres = np.array(pcoords)
    local_banks = np.array(pwidth)
    free = np.array(free)
    maxmov = np.array(maxmov)
    node_count = len(nodes)
    yaw = np.zeros(node_count)
    motion = np.zeros(node_count, complex)
    cap = 38.0
    translation_weight = 0.7

    def areas(P):
        return np.imag(np.conj(P[:, 1] - P[:, 0]) * (P[:, 2] - P[:, 0]))

    def state():
        return (
            centres
            + motion[triangle_nodes]
            + local_banks * np.exp(1j * yaw[triangle_nodes])
        )

    orig = areas(state())
    act = np.flatnonzero(orig < -0.005)
    sticky = set(act.tolist())
    for it in range(1200):
        P = state()
        ar = areas(P)
        err = ar < -0.005
        if it in [0, 50, 200, 500, 1000, 2000, 4999]:
            print(
                "iteration",
                it,
                sum(err.reshape(-1, 4).any(axis=1)),
                ar.min(),
                sum(
                    (
                        (orig.reshape(-1, 4).min(axis=1) >= -0.005)
                        & err.reshape(-1, 4).any(axis=1)
                    )
                ),
                flush=True,
            )
        # Constrain ordinary edge advance and tiny-interval lateral width steps directly.
        # Unlike blindly rotating or shortening cross sections, this treats the shared
        # center and left/right bank frame in the same variables as signed triangle areas.
        dl = (
            centres[1::4, 1]
            - centres[1::4, 0]
            + motion[triangle_nodes[1::4, 1]]
            - motion[triangle_nodes[1::4, 0]]
        )
        ll = abs(dl)
        q = dl / np.maximum(ll, 1.0e-8)
        ii = triangle_nodes[1::4, :2]
        s0 = local_banks[0::4, 0] * np.exp(1j * yaw[ii[:, 0]])
        s1 = local_banks[0::4, 2] * np.exp(1j * yaw[ii[:, 1]])
        z = s1 - s0
        pr = (np.conj(q) * z).real
        ci = (np.conj(q) * z).imag
        # margin for ordinary taper: forbid an actual edge running backwards; a few
        # projections just below zero can be valid, but target a positive 5mm margin.
        error_b = np.abs(pr) - ll + 0.009
        error_w = np.where(ll < 0.52, np.abs(ci) - 0.719, -1)
        extras = int(np.count_nonzero(error_b > 0.005)) + int(
            np.count_nonzero(error_w > 0.001)
        )

        def relax(mask, sb):
            ind = np.flatnonzero(mask)
            if not len(ind):
                return
            ddir = q[ind]
            lls = ll[ind]
            w = z[ind]
            ia = ii[ind, 0]
            ib = ii[ind, 1]
            if sb:
                sign = np.sign(pr[ind])
                vc = (w - ddir * pr[ind]) / lls * sign - ddir
                ga = -sign * (np.conj(ddir) * 1j * s0[ind]).real
                gb = sign * (np.conj(ddir) * 1j * s1[ind]).real
                err = error_b[ind]
            else:
                sign = np.sign(ci[ind])
                w = -1j * w
                proj = (np.conj(ddir) * w).real
                vc = (w - ddir * proj) / lls * sign
                ga = -sign * (np.conj(ddir) * s0[ind]).real
                gb = sign * (np.conj(ddir) * s1[ind]).real
                err = error_w[ind]
            ga *= free[ia]
            gb *= free[ib]
            ca = -vc * free[ia]
            cb = vc * free[ib]
            den = ga * ga + gb * gb + translation_weight * (abs(ca) ** 2 + abs(cb) ** 2)
            coef = err / np.maximum(1e-8, den)
            iaa = np.r_[ia, ib]
            count = np.maximum(1.0, np.bincount(iaa, minlength=node_count))
            ang = np.r_[ga * coef, gb * coef]
            cen = np.r_[ca * coef, cb * coef] * translation_weight
            yaw[:] -= np.bincount(iaa, weights=ang, minlength=node_count) * 0.35 / count
            yaw[:] = np.clip(yaw, -math.radians(cap), math.radians(cap))
            motion[:] -= (
                (
                    np.bincount(iaa, weights=cen.real, minlength=node_count)
                    + 1j * np.bincount(iaa, weights=cen.imag, minlength=node_count)
                )
                * 0.35
                / count
            )
            motion[:] *= np.minimum(1, maxmov / np.maximum(1e-8, abs(motion)))

        relax(error_b > 0.004, True)
        relax(error_w > 0.001, False)

        if (
            extras == 0
            and not err.any()
            and (not sticky or np.min(ar[list(sticky)]) > 0.0055)
        ):
            break
        sticky.update(np.flatnonzero(ar < 0.006).tolist())
        targets = np.array(sorted(sticky), int)
        act = targets[ar[targets] < 0.012]
        PP = P[act]
        active_nodes = triangle_nodes[act]
        fr = free[active_nodes]
        G = (
            np.stack(
                [
                    (PP[:, 2] - PP[:, 1]) * 1j,
                    (PP[:, 0] - PP[:, 2]) * 1j,
                    (PP[:, 1] - PP[:, 0]) * 1j,
                ],
                axis=1,
            )
            * fr
        )
        # derivative rotation local width against the signed-area gradient.
        da = (np.conj(1j * local_banks[act] * np.exp(1j * yaw[active_nodes])) * G).real
        dc = G
        # A given node owns two of the three vertices, hence add same-variable derivatives.
        dup01 = active_nodes[:, 0] == active_nodes[:, 1]
        dup12 = active_nodes[:, 1] == active_nodes[:, 2]
        dup02 = active_nodes[:, 0] == active_nodes[:, 2]
        for jj, kk, m in [(0, 1, dup01), (1, 2, dup12), (0, 2, dup02)]:
            da[m, jj] += da[m, kk]
            da[m, kk] = 0
            dc[m, jj] += dc[m, kk]
            dc[m, kk] = 0
        den = (da**2 + translation_weight * abs(dc) ** 2).sum(axis=1)
        coef = (0.02 - ar[act]) / np.maximum(den, 1e-8)
        coef = np.minimum(coef, 1.0)
        stepA = (da * coef[:, None]).ravel()
        stepC = (dc * coef[:, None] * translation_weight).ravel()
        ix = active_nodes.ravel()
        count = np.maximum(
            1,
            np.bincount(
                ix, weights=((abs(da) + abs(dc)) > 1e-8).ravel(), minlength=node_count
            ),
        )
        yaw += np.bincount(ix, weights=stepA, minlength=node_count) / count * 0.75
        yaw = np.clip(yaw, -math.radians(cap), math.radians(cap))
        motion += (
            (
                np.bincount(ix, weights=stepC.real, minlength=node_count)
                + 1j * np.bincount(ix, weights=stepC.imag, minlength=node_count)
            )
            / count
            * 0.75
        )
        motion *= np.minimum(1, maxmov / np.maximum(1e-8, abs(motion)))
    # Emit a sparse candidate with source-station preconditions and float32/Godot proof.
    rows_out = []
    final_points = []
    folded0 = 0
    folded1 = 0
    extra = 0
    total = 0
    worst = 1e9
    min_progress = 1e9
    seams = collections.defaultdict(list)
    width_err = 0.0
    backward = steps = 0
    for i, c in enumerate(cards):
        f = c["pts"]
        g = []
        stations = []
        for j, p in enumerate(f):
            cc = v(p[2:4])
            left = v(p[:2])
            right = v(p[4:])
            key = (i, j)
            off = (left - right) * 0.5
            if j in [0, len(f) - 1]:
                ei = int(j > 0)
                e = c["ends"][ei]
                k = e[0]
                if k in angles and not e[-1] and not c["protected"]:
                    key = ("seam", k)
                if (i, ei) in forced:
                    off = forced[i, ei]
            idx = nodes[key]
            delta = motion[idx]
            frame_yaw = yaw[idx]
            changed = (
                (i, j) in macro
                or abs(delta) + abs(frame_yaw) > 1e-8
                or ((j in (0, len(f) - 1)) and (i, int(j > 0)) in forced)
            )
            if changed:
                if j in [0, len(f) - 1] and c["ends"][int(j > 0)][-1]:
                    raise Exception("changed owned junction")
                new_c = cc + delta
                new_l = new_c + off * cmath.exp(1j * frame_yaw)
                new_r = new_c - off * cmath.exp(1j * frame_yaw)

                def f32(z):
                    return complex(float(np.float32(z.real)), float(np.float32(z.imag)))

                nl, nc, nr = map(f32, (new_l, new_c, new_r))
                width_err = max(width_err, abs(abs(nl - nr) - abs(left - right)))
                if j in [0, len(f) - 1]:
                    seams[c["ends"][int(j > 0)][0]].append((nl, nr))
                origin = rawcards[i]["pts"][j]
                original = [round(x, 4) for x in origin]
                oc = v(origin[2:4])
                rawrow = c["row"]
                axis = v(rawrow[2:4]) - v(rawrow[:2])
                nearest = v(rawrow[:2]) + axis * max(
                    0, min(1, dot(nc - v(rawrow[:2]), axis) / (abs(axis) ** 2))
                )
                if max(abs(nc - oc), abs(nc - nearest)) > 2.0005:
                    raise ValueError("out-of-envelope center")
                for before_offset, after_offset in [
                    (v(origin[:2]) - oc, nl - nc),
                    (v(origin[4:]) - oc, nr - nc),
                ]:
                    if (
                        abs(after_offset) < min(rawrow[6], abs(before_offset)) - 0.0035
                        or abs(after_offset) > abs(before_offset) + 0.0035
                        or dot(before_offset, after_offset) < 0
                    ):
                        raise ValueError(
                            "projected width violates original/physical bounds"
                        )
                stations.append(
                    [
                        j,
                        original,
                        [
                            round(val, 4)
                            for zz in (nl, nc, nr)
                            for val in (zz.real, zz.imag)
                        ],
                    ]
                )
            else:
                nl, nc, nr = left, cc, right
            g.append([nl, nc, nr])
        final_points.append([[n for z in arr for n in (z.real, z.imag)] for arr in g])
        for j, (p, q) in enumerate(zip(g, g[1:])):
            al, am, ar = p
            bl, bm, br = q
            d = bm - am
            if abs(d) < 0.001:
                continue
            raw = rawcards[i]["pts"]
            srcd = v(raw[j + 1][2:4]) - v(raw[j][2:4])
            progress = dot(d, srcd) / abs(srcd) ** 2
            if (i, j) in macro or (i, j + 1) in macro:
                if progress < 0.15 or abs(d) / abs(srcd) < 0.75:
                    raise ValueError(
                        "macro centerline reverses or collapses a source station"
                    )
            elif progress < 0.55:
                raise ValueError("centerline reverses a source station")
            min_progress = min(min_progress, dot(d, srcd) / abs(srcd) ** 2)
            # match exact native 4 signed triangles and final truncation scale
            area = (
                min(
                    cross(am - al, bl - al),
                    cross(bm - am, bl - am),
                    cross(ar - am, bm - am),
                    cross(br - ar, bm - ar),
                )
                * 0.5
            )
            forward = d / abs(d)
            backward += int(min(dot(forward, bl - al), dot(forward, br - ar)) < -0.025)
            step = max(
                abs(cross(forward, (bl - bm) - (al - am))),
                abs(cross(forward, (br - bm) - (ar - am))),
            )
            steps += int(abs(d) < 0.5 and step > max(0.75, 1.25 * abs(d)))
            bmin = min(orig[4 * total : 4 * total + 4]) * 0.5
            folded0 += int(bmin < -0.0025)
            folded1 += int(area < -0.0025)
            extra += int(area < -0.0025 and bmin >= -0.0025)
            worst = min(worst, area)
            total += 1
        if stations:
            rows_out.append([c["row"][:10], len(f), stations])
    seam_err = 0.0
    single = 0
    for k, pairs in seams.items():
        if len(pairs) != 2:
            single += 1
            continue
        (left, r), (ol, orr) = pairs
        seam_err = max(
            seam_err,
            min(max(abs(left - ol), abs(r - orr)), max(abs(left - orr), abs(r - ol))),
        )
    # Never publish a partial fit. Positive width is not sufficient: check the native
    # winding, forward progress, mating banks, and actual width *after* float32 storage.
    if (
        folded1
        or extra
        or backward
        or steps
        or min_progress < 0.15
        or single
        or seam_err > 0.003
        or width_err > 0.003
    ):
        raise ValueError("fit violates winding, seam, width, or centerline-order gate")
    smooth = smoothness_report(rawcards, final_points, macro)
    if any(x["p95"] > 4 or x["p100"] > 8 for x in smooth.values()):
        raise ValueError(f"dense-run bank tangent changes remain excessive: {smooth}")
    print("Dense-run angular QA:", smooth)
    print("macrocurves:", curves)
    out = {"schema": 2, "source_sha256": capture["source_sha256"], "rows": rows_out}
    raw = json.dumps(
        out, sort_keys=True, separators=(",", ":"), allow_nan=False
    ).encode()
    packed = gzip.compress(raw, compresslevel=9, mtime=0)
    tmp = output.with_name(output.name + ".tmp")
    tmp.write_bytes(packed)
    os.replace(tmp, output)
    print(
        "candidate native-f32 strips",
        total,
        "inverted",
        folded1,
        "new",
        extra,
        "min triangle area",
        worst,
        "centerline min projected progress ratio",
        min_progress,
        "max width delta",
        width_err,
        "changed seam pairs",
        len(seams),
        "unpaired",
        single,
        "max shared seam XZ distance",
        seam_err,
        "encoded rows",
        len(rows_out),
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("capture", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    capture = json.loads(args.capture.read_text())
    cook(capture, args.output)
