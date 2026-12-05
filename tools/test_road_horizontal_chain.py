#!/usr/bin/env python3
"""CPU checks for the offline horizontal alignment and exact Rochester inputs."""
import gzip
import hashlib
import json
import math
from pathlib import Path
import tempfile
import unittest

from fit_road_horizontal_chain import (Settings, SourceRow, SOURCE_SCHEMA,
                                       arc_length, break_bezier, certified_source_bound,
                                       clamped_beziers, compile_source, curvature_abs,
                                       derivatives, dist_to_segment, fit_chain, lerp, mul,
                                       norm, sample_bezier, sub, unit, velocity, write_output)
from probe_rochester_i490_horizontal_chain import (BASE_PACK, EXIT_21, MAINLINE, chain_input,
                                                  ordered_chain, regularized_knots, survey_anchors)


def evaluate(b, t):
    while len(b) > 1:
        b = [lerp(a, z, t) for a, z in zip(b, b[1:])]
    return b[0]


class FitMathTest(unittest.TestCase):
    def test_endpoint_pose_and_c2_across_irregular_spans(self):
        p = [(11000.,-32.), (11020.,-29.), (11024.,-27.5), (11090.,-8.)]
        b = clamped_beziers(p, (3.,.2), (4.5,1.1))
        self.assertEqual(b[0][0],p[0])
        self.assertEqual(b[-1][-1],p[-1])
        self.assertLess(norm(sub(unit(derivatives(b[0])[0]),unit((3.,.2)))),1e-11)
        self.assertLess(norm(sub(unit(derivatives(b[-1])[-1]),unit((4.5,1.1)))),1e-11)
        for left,right in zip(b,b[1:]):
            self.assertEqual(left[-1],right[0])
            dl,dr = derivatives(left),derivatives(right)
            ul,ur = math.dist(left[0],left[-1]), math.dist(right[0],right[-1])
            self.assertLess(norm(sub(mul(dl[-1],1/ul),mul(dr[0],1/ur))),1e-11)
            al = mul(sub(dl[-1],dl[-2]),2/ul**2)
            ar = mul(sub(dr[1],dr[0]),2/ur**2)
            self.assertLess(norm(sub(al,ar)),1e-11)

    def test_true_arc_station_and_chord_bounds(self):
        radius = 20.
        k = radius*4/3*(math.sqrt(2)-1)
        b = ((radius,0.),(radius,k),(k,radius),(0.,radius))
        cfg = Settings(max_station_step_m=8.,max_heading_deg=3.,max_chord_error_m=.02)
        fitted,k_bound = sample_bezier(b,cfg)
        self.assertNotAlmostEqual(fitted[-1][0],math.dist(b[0],b[-1]),places=1)
        # Standard cubic approximation to the quarter circle is never an exact circle.
        self.assertAlmostEqual(fitted[-1][0], math.pi*radius/2, delta=.005)
        self.assertAlmostEqual(fitted[-1][0],arc_length(b),places=9)
        self.assertAlmostEqual(sum(arc_length(x) for x in break_bezier(b,.25)),arc_length(b),places=9)
        for left,right in zip(fitted,fitted[1:]):
            self.assertGreater(right[0],left[0])
            self.assertLessEqual(right[0]-left[0],cfg.max_station_step_m)
            subts = [left[1]+(right[1]-left[1])*i/32 for i in range(33)]
            angles = []
            for t in subts:
                pt = evaluate(b,t)
                self.assertLessEqual(dist_to_segment(pt,left[2:4],right[2:4]),cfg.max_chord_error_m)
                v = velocity(derivatives(b),t)
                angles.append(math.degrees(math.atan2(v[1],v[0])))
                self.assertLessEqual(curvature_abs(derivatives(b),t),k_bound+1e-12)
            self.assertLessEqual(max(angles)-min(angles),cfg.max_heading_deg)
        # Even splitting avoids rounding a straight to a power of two.
        straight = ((0.,0.),(10.,0.),(20.,0.),(30.,0.))
        pts,_ = sample_bezier(straight,cfg)
        self.assertEqual(len(pts)-1,4)
        self.assertAlmostEqual(pts[-1][0],30.,places=10)

    def test_move_bound_even_if_experiment_endpoints_are_relocated(self):
        b = ((-.6,.3),(2.,3.),(4.,-2.),(6.,.5))
        a,z = (0.,0.),(7.,0.)
        bound = certified_source_bound(b,a,z)
        for i in range(2001):
            t = i/2000
            self.assertLessEqual(math.dist(evaluate(b,t),lerp(a,z,t)),bound+1e-14)

    def test_does_not_cross_tier_or_mutate_native_indexing(self):
        a = SourceRow('A',(10.,0.),.68,(0.,0.),0.,True)
        b = SourceRow('B',(10.,0.),.68,(25.,0.),1.,False)
        result = fit_chain('forward',[a,b],(1.,0.),(1.,0.))
        ra,rb = result['rows']
        self.assertEqual(ra['binding'], ['A',10.,0.,.68,0.,0.,0.])
        self.assertEqual(ra['span_m'][1],rb['span_m'][0])
        self.assertEqual(ra['samples'][0][1],1.)
        self.assertEqual(ra['samples'][-1][1],0.)
        self.assertEqual(rb['samples'][0][1],0.)
        self.assertEqual(rb['samples'][-1][1],1.)
        self.assertAlmostEqual(result['total_m'],25.)
        wrong = SourceRow('Wrong',(10.,0.),0.,(25.,0.),0.,False)
        with self.assertRaisesRegex(ValueError,'grade tier'):
            fit_chain('crosses-grade',[a,wrong],(1.,0.),(1.,0.))

    def test_rejects_excess_deviation_radius_and_zero_span(self):
        a = SourceRow('a',(0.,0.),0.,(5.,0.),0.)
        b = SourceRow('b',(5.,0.),0.,(10.,5.),0.)
        with self.assertRaisesRegex(ValueError,'source envelope'):
            fit_chain('cornery',[a,b],(1.,0.),(1.,1.),Settings(max_source_error_m=.05))
        with self.assertRaisesRegex(ValueError,'minimum radius'):
            fit_chain('too-tight',[a,b],(1.,0.),(1.,1.),Settings(max_source_error_m=2.,min_radius_m=10.))
        zero = SourceRow('zero',(0.,0.),0.,(0.,0.),0.)
        with self.assertRaisesRegex(ValueError,'source span'):
            fit_chain('zero',[zero],(1.,0.),(1.,0.))


class RochesterFixtureTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        pack = BASE_PACK.read_bytes()
        cls.sha = hashlib.sha256(pack).hexdigest()
        cls.pool = [r for rows in json.loads(gzip.decompress(pack))['roads'].values() for r in rows]

    def test_exit21_binding_determinism_and_scale(self):
        raw = ordered_chain(self.pool, EXIT_21, ((5651.86,1374.31),0.), ((5717.88,1071.07),0.))
        chain,_ = chain_input('i490-wb-exit21-ny590-nb',raw)
        cfg = Settings(max_source_error_m=.82,min_radius_m=35.)
        spec = dict(schema=SOURCE_SCHEMA,source_pack_sha256={BASE_PACK.name:self.sha},chains=[chain])
        out = compile_source(spec,cfg)
        c = out['chains'][0]
        self.assertEqual(len(c['rows']),18)
        self.assertEqual(len({r['binding'][0] for r in c['rows']}),5)
        self.assertAlmostEqual(c['total_m'],346.791848736,places=6)
        self.assertLess(c['audit']['source_error_bound_m'],.80)
        self.assertLess(c['audit']['stretch_m'],.21)
        for r0,r1 in zip(c['rows'],c['rows'][1:]):
            self.assertEqual(r0['samples'][-1][2:4],r1['samples'][0][2:4])
            self.assertLess(math.dist(r0['samples'][-1][4:],r1['samples'][0][4:]),1e-11)
        with tempfile.TemporaryDirectory() as folder:
            a,z = Path(folder)/'a.gz', Path(folder)/'b.gz'
            write_output(a,out)
            write_output(z,compile_source(spec,cfg))
            self.assertEqual(a.read_bytes(),z.read_bytes())
            with self.assertRaises(FileExistsError):
                write_output(a,out)

    def test_wb_regularization_only_moves_degree_two_nodes(self):
        native = ordered_chain(self.pool, MAINLINE, ((3410.22,1119.33),0.), ((986.25,788.8),0.))
        spec,rr = chain_input('westbound',native)
        points = [rr[0].ends[0][0]]+[r.ends[1][0] for r in rr]
        pinned = survey_anchors(self.pool,rr)
        self.assertEqual(len(pinned),11)
        smooth = regularized_knots(points,pinned,180000.)
        self.assertTrue(all(smooth[i]==points[i] for i in pinned))
        self.assertLess(max(math.dist(a,z) for a,z in zip(points,smooth)),.54)
        c = fit_chain(spec['id'],rr,spec['start_tangent'],spec['end_tangent'],
                      Settings(max_source_error_m=1.23,min_radius_m=200.),
                      _experiment_adjusted=smooth)
        self.assertLess(abs(c['audit']['stretch_m']),.08)
        self.assertLessEqual(c['audit']['curvature_bound_per_m'],.005)


if __name__ == '__main__':
    unittest.main()
