"""Offline reproducibility and admissibility checks for the civic-road cohort."""
from collections import defaultdict
import gzip
import hashlib
import json
import math
import re
import unittest

from bake_rochester_civic_roadside import (
    BASE, build, footprint, MAX_CITY_PAGES, PACK, POSTED, PRIORITY, SPACE_M, WATERFRONT,
)
from bake_rochester_signal_catalog import compile_sites

GIS = PACK.read_bytes()
CITY = BASE/"ff27/scripts/roads/rochester_civic_roadside_data.gd"
SIGNALS = BASE/"ff27/scripts/roads/rochester_signal_catalog.gd"


def catalog(path, name):
    m=re.search(r"const "+name+r" := \[\n(.*?)\n\]",path.read_text(),re.S)
    return json.loads("["+m[1].rstrip().removesuffix(",")+"]")


class CivicRoadsides(unittest.TestCase):
    def test_city_manifest_has_hashes_sample_and_real_names(self):
        lights=catalog(CITY,"CITY_LIGHTS")
        names=catalog(CITY,"NAME_SIGNS")
        self.assertIn(hashlib.sha256(GIS).hexdigest(),CITY.read_text())
        self.assertGreater(len(lights),1650)
        self.assertTrue(all(r[7] and r[8] in (0,1) for r in lights))
        self.assertGreater(sum(r[8] for r in lights),400)
        self.assertGreater(sum(r[6] and r[1]<-6200 for r in lights),90)
        self.assertGreater(len({r[5] for r in lights}&set(json.loads(PRIORITY.read_text()))),1200)
        self.assertLessEqual(len(set.union(*(footprint(r[:2],r[2:4]) for r in lights))),MAX_CITY_PAGES)
        self.assertIn(hashlib.sha256(WATERFRONT.read_bytes()).hexdigest(),CITY.read_text())
        self.assertGreater(len({r[4] for r in lights}),100)
        self.assertEqual(len(lights),len({r[5] for r in lights}))
        self.assertGreater(len(names),700)
        self.assertGreater(sum(r[8] and r[1]<-6200 for r in names),100)
        self.assertTrue(all(isinstance(r[6],int) and isinstance(r[7],int) and r[6]!=r[7] for r in names))
        buckets=defaultdict(list)
        for x,z,nx,nz,*_ in lights:
            self.assertAlmostEqual(nx*nx+nz*nz,1.0,places=4)
            u,v=math.floor(x/64),math.floor(z/64)
            for a in range(u-1,u+2):
                for b in range(v-1,v+2):
                    for p in buckets[a,b]:
                        self.assertGreaterEqual(math.dist((x,z),p),SPACE_M-0.03)
            buckets[u,v].append((x,z))

    def test_painted_speed_sign_numbers_have_specific_matching_road_records(self):
        limit=json.loads(POSTED.read_text())
        boards=catalog(CITY,"POSTED_SIGNS")
        self.assertTrue(boards)
        for row in boards:
            observed=limit["events"][limit["event_by_street_id"][row[5]]]["mph"]
            self.assertEqual(row[3],observed)
            self.assertIn(row[6],(0.0,1.0,2.0,3.0))

    def test_controls_require_both_official_names(self):
        rows=[[0,0,dx,dz,0,0,4.2,name,"",str(i)] for i,(dx,dz,name) in enumerate([
            (0,90,"South Goodman Street"),(0,-90,"South Goodman Street"),
            (90,0,"Park Avenue"),(-90,0,"Park Avenue")])]
        sample={"roads":{"0,0":rows}}
        reference="12 PARK AVENUE AND GOODMAN STREET S City of Rochester 3-Color Signal"
        good,_=compile_sites(sample,reference)
        self.assertEqual(len(good),1)
        tee,_=compile_sites({"roads":{"0,0":rows[:3]}},reference)
        self.assertEqual(sorted(tee[0]["axes"].values()),[0,0,1])
        self.assertFalse(compile_sites(sample,reference.replace("3-Color Signal","Flasher"))[0])
        self.assertFalse(compile_sites(sample,reference.replace("GOODMAN","JONES"))[0])
        self.assertFalse(compile_sites(sample,reference.replace("AND","AND BLVD/"))[0])
        for mode in ("deck","oneway","duplicate"):
            changed=json.loads(json.dumps(sample))
            a,b,c,d=changed["roads"]["0,0"]
            if mode=="deck": c[4]=c[5]=1
            if mode=="oneway": c[8]="TF"
            if mode=="duplicate": c[9]=d[9]
            self.assertFalse(compile_sites(changed,reference)[0],mode)

    def test_city_lamp_matching_never_guesses_bad_name_or_roadway_neighbor(self):
        roads=[[4200,50,4400,50,0,0,4.2,"East Elm Street","","1"]]
        raw=gzip.compress(json.dumps({"roads":{"0,0":roads}}).encode(),mtime=0)
        records=[[5,4300,56,"Elm St E","P","S"],[6,4250,56,"Elmwood St E","P","S"],
                 [7,4340,52,"Elm St E","P","S"],[8,4260,56,"Elm St E","B","S"],
                 [9,4380,56,"Elm St E","P","N"]]
        lamps,_,_=build(raw,records,{"road_pack_sha256":""})
        self.assertEqual([r[5] for r in lamps],[5])

    def test_city_name_guides_need_two_official_names_on_real_t_corners(self):
        roads=[[4200,50,4300,50,0,0,4.2,"Park Avenue","","p1"],
               [4300,50,4400,50,0,0,4.2,"Park Avenue","","p2"],
               [4300,50,4300,150,0,0,4.2,"Madison Street","","m"]]
        raw=gzip.compress(json.dumps({"roads":{"0,0":roads}}).encode(),mtime=0)
        only_park=[[101,"Park Avenue","Park Avenue"]]
        _,bad,_=build(raw,[],{"road_pack_sha256":""},only_park)
        _,good,_=build(raw,[],{"road_pack_sha256":""},only_park+[[102,"Madison Street","Madison Street"]])
        self.assertFalse(bad)
        self.assertEqual(len(good),1)
        self.assertGreater(good[0][1],50)
        self.assertEqual({good[0][6],good[0][7]},{101,102})

if __name__=="__main__":
    unittest.main()
