"""Audit the checked-in manifest and actual foliage geometry, offline."""
import hashlib
import json
import struct
import unittest
from pathlib import Path

PATH = Path(__file__).resolve().parents[1] / "ff27/assets/rochester_greenery"
RECORDS = json.loads((PATH/"MANIFEST.json").read_text())


class RochesterGreenery(unittest.TestCase):
    def test_manifest_matches_every_glb(self):
        self.assertEqual({r["file"] for r in RECORDS},{p.name for p in PATH.glob("*.glb")})
        for row in RECORDS:
            self.assertEqual(row["license"],"CC0-1.0")
            data=(PATH/row["file"]).read_bytes()
            self.assertEqual(hashlib.sha256(data).hexdigest(),row["sha256"])
            self.assertEqual(data[:4],b"glTF")
            size,n=struct.unpack_from("<II",data,8)
            self.assertEqual(size,len(data))
            if row["file"].startswith("roc-"):
                g=json.loads(data[20:n+20])
                meshes=[p for m in g["meshes"] for p in m["primitives"]]
                self.assertLessEqual(len(meshes),3)
                self.assertEqual(row["triangles"],sum(g["accessors"][p["indices"]]["count"]//3 for p in meshes))
                self.assertLessEqual(row["triangles"],1000 if "-far" in row["file"] else 7000)
            self.assertLess(len(data),512*1024)

    def test_no_far_mesh_is_brighter_different_material(self):
        for tree in ("oak","pine"):
            color_sets=[]
            for lod in ("","-far"):
                data=(PATH/f"roc-{tree}{lod}.glb").read_bytes()
                n=struct.unpack_from("<I",data,12)[0]
                g=json.loads(data[20:n+20])
                color_sets.append(sorted(tuple(m["pbrMetallicRoughness"].get("baseColorFactor",[1]*4)) for m in g["materials"]))
            self.assertEqual(*color_sets)


if __name__=="__main__":
    unittest.main()
