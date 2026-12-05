#!/usr/bin/env python3
import gzip
import json
import math
import unittest
from collections import Counter

from bake_rochester_residential_boundaries import (
    DENSITY, E0, N0, PACK, DATA, TILE, build, chosen_lines, source_edges, tile_pieces,
)


def ring(x,z,width,depth):
    # Positive x/z signed area (clockwise Esri E/N shell).
    return [[E0+a,N0-b] for a,b in (
        (x,z),(x+width,z),(x+width,z+depth),(x,z+depth),(x,z))]


def cache(rows):
    return {"schema":1,"epsg":26918,"coverage":"pilot","residential":rows}


class BoundaryTest(unittest.TestCase):
    def test_only_opposite_exact_two_lot_edges_once(self):
        rows=[[10,210,[ring(0,0,20,20)]],[15,220,[ring(20,0,25,20)]]]
        edges,stats=source_edges(cache(rows))
        self.assertEqual(len(edges),7)
        edges_shared={a for a,owners in edges.items() if len(owners)==2}
        self.assertEqual(edges_shared,{((2000,0),(2000,2000))})
        shared_stats=Counter()
        list(chosen_lines(edges,shared_stats))
        self.assertEqual(shared_stats["shared_residential_boundaries"],1)
        self.assertEqual(shared_stats["unshared_or_ambiguous_segments"],6)
        # Duplicate assessment geometry or three owners is not a clean lot seam.
        rows.append([17,215,[ring(0,0,20,20)]])
        overlap,_=source_edges(cache(rows))
        triad_stats=Counter()
        self.assertEqual(list(chosen_lines(overlap,triad_stats)),[])
        self.assertEqual(triad_stats["shared_residential_boundaries"],0)
        self.assertEqual(stats["outer_rings"],2)

    def test_polygon_holes_and_slivers_omit(self):
        sliver=ring(0,0,4,3)
        hole=ring(3,3,10,10)
        hole.reverse()
        edges,stats=source_edges(cache([[17,210,[ring(0,0,20,20),sliver,hole]]]))
        self.assertEqual(len(edges),4)
        self.assertEqual(stats["holes_or_slivers"],2)

    def test_negative_tile_seam_keeps_identical_measured_endpoints(self):
        records=list(tile_pieces((-263.0,22.0,-247.0,22.0,1,715)))
        self.assertEqual(records,[("-2,0",[-263.0,22.0,-256.0,22.0,1,715,0.0]),
                                  ("-1,0",[-256.0,22.0,-247.0,22.0,1,715,7.0])])

    def test_authority_disallows_unknown_property_class_and_duplicate_ids(self):
        with self.assertRaisesRegex(ValueError,"Unknown residential"):
            build(cache([[17,411,[ring(0,0,20,20)]]]))
        with self.assertRaisesRegex(ValueError,"Duplicate"):
            build(cache([[17,210,[ring(0,0,20,20)]],[17,210,[ring(100,0,20,20)]]]))

    def test_weighting_is_repeatable_and_bounded(self):
        edges={((i*2,0),(i*2,650)):[(i*2,1),(i*2+1,-1)] for i in range(1000)}
        a=Counter()
        selected=list(chosen_lines(edges,a))
        self.assertEqual(selected,list(chosen_lines(dict(reversed(list(edges.items()))),Counter()))[::-1])
        self.assertLess(abs(len(selected)-10*DENSITY),50)
        self.assertEqual({x[4] for x in selected},{0,1,2})
        self.assertTrue(all(0<=x[5]<=2**31-1 for x in selected))

    def test_game_pack_geometry_only_and_full_ownership(self):
        with gzip.open(DATA/PACK,"rb") as stream:
            obj=json.load(stream)
        self.assertEqual(set(obj),{"schema","epsg","origin","tiles"})
        self.assertEqual(obj["schema"],1)
        self.assertEqual(obj["epsg"],26918)
        self.assertEqual(obj["origin"],[E0,N0])
        seen=set()
        for tile,rows in obj["tiles"].items():
            tx,tz=map(int,tile.split(","))
            for row in rows:
                self.assertEqual(len(row),7)
                ax,az,bx,bz,style,group,chainage=row
                self.assertEqual((math.floor((ax+bx)*.5/TILE),math.floor((az+bz)*.5/TILE)),(tx,tz))
                self.assertGreater(math.dist((ax,az),(bx,bz)),.005)
                self.assertIn(style,(0,1,2))
                self.assertGreaterEqual(group,0)
                self.assertGreaterEqual(chainage,0)
                self.assertNotIn(tuple(row[:4]),seen)
                seen.add(tuple(row[:4]))
        self.assertGreater(len(seen),85)


if __name__=="__main__":
    unittest.main()
