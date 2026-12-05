#!/usr/bin/env python3
"""Offline, deterministic horizontal alignment prototype. Never writes source packs."""
from __future__ import annotations

import argparse
from dataclasses import dataclass
import gzip
import hashlib
import json
import math
from pathlib import Path
from typing import Sequence

Point = tuple[float, float]
Bezier = tuple[Point, Point, Point, Point]
SOURCE_SCHEMA = "road-horizontal-chain-input-v1"
OUTPUT_SCHEMA = "road-horizontal-chain-v1"

# Symmetric five-point Gauss–Legendre nodes and weights.
GL5 = ((0.0, .5688888888888889), (.5384693101056831, .4786286704993665),
       (-.5384693101056831, .4786286704993665),
       (.9061798459386640, .2369268850561891),
       (-.9061798459386640, .2369268850561891))


def add(a: Point, b: Point) -> Point:
    return a[0]+b[0], a[1]+b[1]


def sub(a: Point, b: Point) -> Point:
    return a[0]-b[0], a[1]-b[1]


def mul(a: Point, k: float) -> Point:
    return a[0]*k, a[1]*k


def dot(a: Point, b: Point) -> float:
    return a[0]*b[0]+a[1]*b[1]


def cross(a: Point, b: Point) -> float:
    return a[0]*b[1]-a[1]*b[0]


def norm(a: Point) -> float:
    return math.hypot(*a)


def unit(a: Point) -> Point:
    length = norm(a)
    if not math.isfinite(length) or length < 1e-9:
        raise ValueError("invalid or zero tangent")
    return mul(a, 1/length)


def lerp(a: Point, b: Point, t: float) -> Point:
    # Preserve exact controls at interval boundaries (including across tiles).
    if t == 0:
        return a
    if t == 1:
        return b
    return add(a, mul(sub(b, a), t))


def point(v: Sequence[float]) -> Point:
    if len(v) != 2 or any(not isinstance(x, (float, int)) or
                          isinstance(x, bool) or not math.isfinite(x) for x in v):
        raise ValueError("expected a finite 2-D point")
    return float(v[0]), float(v[1])


@dataclass(frozen=True)
class SourceRow:
    source_id: str
    a: Point
    za: float
    b: Point
    zb: float
    reversed: bool = False

    @classmethod
    def from_native(cls, r: Sequence, reversed_: bool) -> SourceRow:
        if (len(r) < 10 or type(reversed_) is not bool
                or type(r[9]) not in (str, int) or not str(r[9])
                or (r[8] == "FT" and reversed_) or (r[8] == "TF" and not reversed_)):
            raise ValueError("expected a native road row and its permitted traversal")
        za, zb = point(r[4:6])
        return cls(str(r[9]), point(r[:2]), za, point(r[2:4]), zb, reversed_)

    @property
    def binding(self) -> list:
        return [self.source_id, *self.a, self.za, *self.b, self.zb]

    @property
    def ends(self) -> tuple[tuple[Point, float], tuple[Point, float]]:
        if self.reversed:
            return (self.b, self.zb), (self.a, self.za)
        return (self.a, self.za), (self.b, self.zb)


@dataclass(frozen=True)
class Settings:
    max_source_error_m: float = 0.65
    max_chord_error_m: float = 0.025
    max_heading_deg: float = 1.0
    max_station_step_m: float = 4.8
    max_chain_stretch: float = 0.005
    min_radius_m: float = 0.0

    def __post_init__(self) -> None:
        if not (all(math.isfinite(x) and x > 0 for x in (
                self.max_source_error_m, self.max_chord_error_m, self.max_heading_deg,
                self.max_station_step_m, self.max_chain_stretch))
                and self.max_heading_deg < 90 and math.isfinite(self.min_radius_m)
                and self.min_radius_m >= 0):
            raise ValueError("invalid fit bounds")


def clamped_beziers(p: list[Point], start_tangent: Point, end_tangent: Point) -> list[Bezier]:
    """C2 interpolating cubic spline; chord-length metres are the fit parameter."""
    n = len(p)
    h = [norm(sub(b, a)) for a, b in zip(p, p[1:])]
    if any(x < .001 for x in h):
        raise ValueError("zero/sub-millimetre source span")
    slope = [mul(sub(p[i+1], p[i]), 1/h[i]) for i in range(n-1)]
    rhs = [mul(sub(slope[0], unit(start_tangent)), 6)]
    diag = [2*h[0]]
    for i in range(1, n-1):
        rhs.append(mul(sub(slope[i], slope[i-1]), 6))
        diag.append(2*(h[i-1]+h[i]))
    rhs.append(mul(sub(unit(end_tangent), slope[-1]), 6))
    diag.append(2*h[-1])

    # Solve the two independent components with the same tridiagonal matrix.
    for i in range(1, n):
        ratio = h[i-1]/diag[i-1]
        diag[i] -= ratio*h[i-1]
        rhs[i] = sub(rhs[i], mul(rhs[i-1], ratio))
    m = [(0.0, 0.0)]*n
    m[-1] = mul(rhs[-1], 1/diag[-1])
    for i in range(n-2, -1, -1):
        m[i] = mul(sub(rhs[i], mul(m[i+1], h[i])), 1/diag[i])

    beziers = []
    for i, du in enumerate(h):
        # Compute the two forward derivatives w.r.t. chord-length metres.
        left = sub(slope[i], mul(add(mul(m[i], 2), m[i+1]), du/6))
        right = add(slope[i], mul(add(m[i], mul(m[i+1], 2)), du/6))
        beziers.append((p[i], add(p[i], mul(left, du/3)),
                        sub(p[i+1], mul(right, du/3)), p[i+1]))
    return beziers


def derivatives(b: Bezier) -> tuple[Point, Point, Point]:
    return tuple(mul(sub(y, x), 3) for x, y in zip(b, b[1:]))


def velocity(d: tuple[Point, Point, Point], t: float) -> Point:
    return lerp(lerp(d[0], d[1], t), lerp(d[1], d[2], t), t)


def break_bezier(b: Bezier, t: float = .5) -> tuple[Bezier, Bezier]:
    a, c, d = (lerp(x, y, t) for x, y in zip(b, b[1:]))
    e, f = lerp(a, c, t), lerp(c, d, t)
    mid = lerp(e, f, t)
    return (b[0], a, e, mid), (mid, f, d, b[3])


def dist_to_segment(p: Point, a: Point, b: Point) -> float:
    chord = sub(b, a)
    den = dot(chord, chord)
    t = dot(sub(p, a), chord)/den if den else 0.0
    return norm(sub(p, lerp(a, b, max(0.0, min(1.0, t)))))


def control_polygon_length(b: Bezier) -> float:
    return sum(norm(sub(y, x)) for x, y in zip(b, b[1:]))


def certified_source_bound(b: Bezier, source_a: Point, source_z: Point) -> float:
    """Threefold-subdivided correspondence bound, paired to original source chord."""
    diff = tuple(sub(v, lerp(source_a, source_z, i/3)) for i, v in enumerate(b))
    segments = [diff]
    for _ in range(3):
        segments = [half for child in segments for half in break_bezier(child)]
    return max(norm(p) for child in segments for p in child)


def curvature_abs(d: tuple[Point, Point, Point], t: float) -> float:
    v = velocity(d, t)
    a = lerp(mul(sub(d[1], d[0]), 2), mul(sub(d[2], d[1]), 2), t)
    return abs(cross(v, a))/norm(v)**3


def curvature_bound(d: tuple[Point, Point, Point], forward: Point) -> float:
    # Bézier derivative controls bound all velocity projections. Each pairwise
    # cross(v_i, a_j) bounds the determinant because both bases are convex.
    min_speed = min(dot(v, forward) for v in d)
    if min_speed <= 0:
        return math.inf
    accel = (mul(sub(d[1], d[0]), 2), mul(sub(d[2], d[1]), 2))
    return max(abs(cross(v, a)) for v in d for a in accel)/min_speed**3


def arc_length(b: Bezier) -> float:
    d = derivatives(b)

    def integral(a: float, z: float) -> float:
        mid, half = (a+z)*.5, (z-a)*.5
        return half*sum(w*norm(velocity(d, mid+half*x)) for x, w in GL5)

    def refine(a: float, z: float, total: float, depth: int) -> float:
        mid = (a+z)*.5
        left, right = integral(a, mid), integral(mid, z)
        if abs(left+right-total) < 1e-9*(1+left+right):
            return left+right
        if depth == 16:
            raise ValueError("arc integration did not converge")
        return refine(a, mid, left, depth+1)+refine(mid, z, right, depth+1)

    return refine(0.0, 1.0, integral(0.0, 1.0), 0)


def sample_bezier(b: Bezier, cfg: Settings) -> tuple[list[list[float]], float]:
    """Bound lateral chord error and all tangent headings between each pair."""
    out = []
    s = 0.0
    max_k_bound = 0.0
    heading_limit = math.radians(cfg.max_heading_deg)
    out.append([s, 0.0, *b[0], *unit(derivatives(b)[0])])

    def descend(c: Bezier, a: float, z: float, depth: int) -> None:
        nonlocal s, max_k_bound
        dc = derivatives(c)
        f = unit(sub(c[3], c[0]))
        angles = [math.atan2(cross(f, v), dot(f, v)) for v in dc]
        polygon_length = control_polygon_length(c)
        # If all derivative controls are in the same narrow convex cone, so
        # are ALL derivative vectors, not only those at the render vertices.
        curvature = curvature_bound(dc, f)
        angular_width = max(angles)-min(angles)
        shape_ok = (polygon_length <= cfg.max_station_step_m
                    and max(abs(a0) for a0 in angles) < math.pi/2
                    and angular_width <= heading_limit
                    and max(dist_to_segment(p, c[0], c[3]) for p in c[1:3])
                    <= cfg.max_chord_error_m)
        radius_ok = cfg.min_radius_m == 0 or curvature <= 1/cfg.min_radius_m
        if shape_ok and radius_ok:
            s += arc_length(c)
            max_k_bound = max(max_k_bound, curvature)
            out.append([s, z, *c[3], *unit(dc[-1])])
            return
        if cfg.min_radius_m and max(curvature_abs(dc, t) for t in (0., .5, 1.)) > 1/cfg.min_radius_m:
            raise ValueError("source knots conflict with the requested minimum radius")
        if depth == 18:
            raise ValueError("could not certify geometric sampling bounds")
        l, r = break_bezier(c)
        m = (a+z)*.5
        descend(l, a, m, depth+1)
        descend(r, m, z, depth+1)

    # Pre-seed even intervals on long straights instead of rounding station
    # density up to the next power of two. Only curvature forces refinement.
    sections = max(1, math.ceil(control_polygon_length(b)/cfg.max_station_step_m))
    rem = b
    for i in range(sections):
        if i+1 == sections:
            leaf = rem
        else:
            leaf, rem = break_bezier(rem, 1/(sections-i))
        descend(leaf, i/sections, (i+1)/sections, 0)
    return out, max_k_bound


def fit_chain(chain_id: str, rows: list[SourceRow], start_tangent: Point,
              end_tangent: Point, cfg: Settings = Settings(), *,
              _experiment_adjusted: list[Point] | None = None) -> dict:
    if not chain_id or not rows:
        raise ValueError("expected a named nonempty ordered chain")
    if len({tuple(r.binding) for r in rows}) != len(rows):
        raise ValueError("duplicate native row binding")
    previous = rows[0].ends[0]
    p = [previous[0]]
    for r in rows:
        a, b = r.ends
        if previous != a:
            raise ValueError(f"{chain_id}: discontinuity in XY or grade tier at {r.binding}")
        previous = b
        p.append(b[0])
    controls = p if _experiment_adjusted is None else _experiment_adjusted
    if len(controls) != len(p) or controls[0] != p[0] or controls[-1] != p[-1]:
        raise ValueError("non-matching terminal ports")
    beziers = clamped_beziers(controls, start_tangent, end_tangent)
    result, station, source_total = [], 0., 0.
    stats = dict(source_error_bound_m=0.0, curvature_bound_per_m=0.0,
                 source_rows=len(rows), samples_including_row_seams=0,
                 fitted_intervals=0, comparable_4p8m_intervals=0)
    for idx, (r, b) in enumerate(zip(rows, beziers)):
        source_error = certified_source_bound(b, p[idx], p[idx+1])
        if source_error > cfg.max_source_error_m:
            raise ValueError(f"{chain_id}: row {idx} ({r.source_id}) exceeds source envelope "
                             f"({source_error:.3f} m > {cfg.max_source_error_m:.3f} m)")
        forward = unit(sub(p[idx+1], p[idx]))
        if min(dot(d, forward) for d in derivatives(b)) <= 0:
            raise ValueError(f"{chain_id}: row {idx} has possible longitudinal backtracking")
        samples, curvature = sample_bezier(b, cfg)
        if r.reversed:
            for item in samples:
                item[1] = 1-item[1]
        end_station = station+samples[-1][0]
        result.append(dict(binding=r.binding, reversed=r.reversed, span_m=[station, end_station],
                           samples=samples))
        station = end_station
        chord_len = norm(sub(p[idx+1], p[idx]))
        source_total += chord_len
        stats["source_error_bound_m"] = max(stats["source_error_bound_m"], source_error)
        stats["curvature_bound_per_m"] = max(stats["curvature_bound_per_m"], curvature)
        stats["samples_including_row_seams"] += len(samples)
        stats["fitted_intervals"] += len(samples)-1
        stats["comparable_4p8m_intervals"] += math.ceil(chord_len/4.8)
    if abs(station/source_total-1) > cfg.max_chain_stretch:
        raise ValueError(f"{chain_id}: fitted length stretches source by too much")
    stats["source_polyline_m"] = source_total
    stats["stretch_m"] = station-source_total
    return dict(id=chain_id, total_m=station, rows=result, audit=stats)


def load_source(blob: bytes) -> dict:
    payload = json.loads(gzip.decompress(blob) if blob[:2] == b'\x1f\x8b' else blob)
    if payload["schema"] != SOURCE_SCHEMA:
        raise ValueError("wrong source specification schema")
    return payload


def compile_source(src: dict, cfg: Settings) -> dict:
    chains = []
    bindings = set()
    ids = set()
    for raw in src["chains"]:
        if raw["id"] in ids:
            raise ValueError("duplicate chain ID")
        ids.add(raw["id"])
        rows = [SourceRow.from_native(item["row"], item["reversed"]) for item in raw["rows"]]
        for row in rows:
            key = tuple(row.binding)
            if key in bindings:
                raise ValueError("native row reused between chains")
            bindings.add(key)
        chains.append(fit_chain(raw["id"], rows, point(raw["start_tangent"]),
                                point(raw["end_tangent"]), cfg))
    if not chains:
        raise ValueError("no chains compiled")
    return dict(schema=OUTPUT_SCHEMA, axes="projected_xz_m",
                source_pack_sha256=src.get("source_pack_sha256", {}),
                settings=cfg.__dict__, chains=chains)


def write_output(target: Path, payload: dict) -> None:
    serialized = (json.dumps(payload, sort_keys=True, separators=(",", ":"), allow_nan=False)+"\n").encode()
    if target.suffix == ".gz":
        serialized = gzip.compress(serialized, mtime=0)
    # This unintegrated tool must not replace a good artifact or source pack.
    with target.open("xb") as stream:
        stream.write(serialized)


def main() -> None:
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("source", type=Path, help="ordered input chain JSON")
    cli.add_argument("output", type=Path, help="new candidate JSON or JSON.gz")
    cli.add_argument("--source-error", type=float, default=.65)
    cli.add_argument("--chord-error", type=float, default=.025)
    cli.add_argument("--heading", type=float, default=1.)
    cli.add_argument("--step", type=float, default=4.8)
    cli.add_argument("--radius", type=float, default=0.)
    args = cli.parse_args()
    cfg = Settings(args.source_error, args.chord_error, args.heading, args.step,
                   min_radius_m=args.radius)
    blob = args.source.read_bytes()
    try:
        payload = compile_source(load_source(blob), cfg)
        payload["input_sha256"] = hashlib.sha256(blob).hexdigest()
        write_output(args.output, payload)
    except (ValueError, KeyError, OSError) as exc:
        cli.exit(2, f"{exc}\n")
    print(json.dumps([dict(id=c["id"], metres=c["total_m"], **c["audit"])
                      for c in payload["chains"]], indent=2))


if __name__ == "__main__":
    main()
