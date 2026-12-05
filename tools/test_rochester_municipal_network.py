import gzip
import hashlib
import json
import unittest
from collections import defaultdict
from pathlib import Path

from bake_rochester_municipal_network import DATA, OUT, PARENTS, PROOF, City, baked_parts, excluded

def row(x1,x2,ref='1',z=0):
    return [x1,z,x2,z,0,0,4.2,'test','FT',ref]

class MunicipalCoverage(unittest.TestCase):
    def test_partial_source_id_and_seam(self):
        self.assertEqual([r[:4] for r in baked_parts(row(0,40),[row(0,10),row(30,40)])],[[10,0,30,0]])
        self.assertEqual(baked_parts(row(0,40),[row(40,0)]),[])
        self.assertEqual(baked_parts(row(0,40),[row(0,40,z=.3)]),[row(0,40)])
    def test_geographic_filter(self):
        outer=[[0,0],[100,0],[100,100],[0,100],[0,0]]
        hole=[[40,40],[60,40],[60,60],[40,60],[40,40]]
        c=City({'features':[{'geometry':{'rings':[outer,hole]}}]})
        self.assertTrue(c.intersects([[[-1,25],[105,25]]]))
        self.assertFalse(c.intersects([[[51,49],[51,52]]]))
        self.assertFalse(c.intersects([[[-4,50],[-2,51]]]))
        self.assertTrue(c.contains([34,54]))
        self.assertFalse(c.contains([101,103]))
    def test_explicit_motor_filter(self):
        def why(fcc,j='12',status='Active'):
            return excluded({'FCC':fcc,'JURISDICTION':j,'Status':status})
        for f in ('A15','A21','A41','A61','A63','A73'): self.assertEqual(why(f),'')
        for f in ('A54','A66','A71','A74','A75','A78','A77'): self.assertTrue(why(f))
        self.assertTrue(why('A41','14')); self.assertTrue(why('A31',status='Retired'))
    def test_release_data_and_previously_absent_streets(self):
        pack=json.load(gzip.open(DATA/OUT)); proof=json.loads((DATA/PROOF).read_text())
        self.assertEqual(proof['supplement_sha256'],hashlib.sha256((DATA/OUT).read_bytes()).hexdigest())
        self.assertEqual(pack['parents'],{p:hashlib.sha256((DATA/p).read_bytes()).hexdigest() for p in PARENTS})
        self.assertEqual(proof['source_fragments_checked_above_6cm'],24941)
        self.assertEqual(proof['remaining_uncovered_ids'],0)
        self.assertEqual(sum(proof['excluded_by_reason'].values())+proof['accepted_ids'],proof['stats']['municipal_or_intersecting_source_ids'])
        actual=[r for rows in pack['roads'].values() for r in rows]
        self.assertEqual(pack['new_rows'],len(actual))
        ids=defaultdict(list)
        for key,rows in pack['roads'].items():
            for r in rows:
                self.assertIn(r[9],pack['profiles'])
                self.assertEqual(key,'%d,%d'%((r[0]+r[2])//512,(r[1]+r[3])//512))
                ids[r[9]].append(r)
        self.assertEqual(set(ids),set(pack['profiles']))
        for sid,name in [('437630422','Campbell Street'),('442396439','Maple Street'),('437629284','Glide Street'),('437624443','Dewey Avenue'),('437627887','Parsells Avenue'),('437626420','Bay Street'),('437628554','Garson Avenue'),('437622418','Norton Street')]:
            self.assertEqual({r[7] for r in ids[sid]},{name})
        self.assertEqual({r[8] for r in ids['437630422']},{'FT'})
if __name__=='__main__': unittest.main()
