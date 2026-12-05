"""Audit the checked-in manifest and actual foliage geometry, offline."""
import hashlib
import json
import struct
import unittest
from pathlib import Path

from PIL import Image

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

    def test_runtime_atlases_have_eight_grounded_unique_silhouettes(self):
        atlases=json.loads((PATH/"TREE_ATLASES.json").read_text())
        self.assertEqual(len(atlases),2)
        for row in atlases:
            path=PATH/row["file"]
            self.assertEqual(hashlib.sha256(path.read_bytes()).hexdigest(),row["sha256"])
            self.assertEqual(row["license"],"CC0-1.0")
            self.assertEqual(row["azimuth_degrees"],list(range(0,360,45)))
            im=Image.open(path).convert("RGBA")
            self.assertEqual(im.size,(1536,768))
            silhouettes=set()
            for i in range(8):
                x,y=(i%4)*384,(i//4)*384
                a=im.crop((x,y,x+384,y+384)).getchannel("A")
                silhouettes.add(hashlib.sha256(a.tobytes()).hexdigest())
                left,top,right,bottom=a.getbbox()
                self.assertGreater(left,2,"frame borders must not bleed into other views")
                self.assertLess(right,382)
                self.assertGreater(top,2)
                self.assertGreater(bottom,364,"the tree trunk must reach the ground consistently")
                self.assertLess(bottom,384)
            self.assertEqual(len(silhouettes),8)
            self.assertIn("mipmaps/generate=true",Path(str(path)+".import").read_text())

    def test_variety_atlas_packs_seven_cc0_sources_in_one_texture(self):
        book = json.loads((PATH/"SPECIES_ATLAS.json").read_text())
        path = PATH/book["file"]
        self.assertEqual(hashlib.sha256(path.read_bytes()).hexdigest(),book["sha256"])
        self.assertLess(path.stat().st_size,1024*1024)
        self.assertEqual(book["azimuth_degrees"],list(range(0,360,45)))
        self.assertEqual([slot["kind"] for slot in book["slots"]],
                         ["maple","birch","spruce","scots","redmaple","shrub_01","shrub_02"])
        image = Image.open(path).convert("RGBA").getchannel("A")
        self.assertEqual(image.size,(768,2688))
        for index, row in enumerate(book["slots"]):
            self.assertEqual(row["slot"],index)
            self.assertEqual(row["license"],"CC0-1.0")
            self.assertTrue(row["upstream_files_sha256"])
            masks = set()
            for i in range(8):
                x, y = (i % 4) * 192, (2*index + i//4) * 192
                a = image.crop((x,y,x+192,y+192)).point(lambda a:255 if a>=86 else 0)
                masks.add(hashlib.sha256(a.tobytes()).hexdigest())
                left,top,right,bottom = a.getbbox()
                self.assertGreaterEqual(left,1)
                self.assertGreaterEqual(top,1)
                self.assertLessEqual(right,191)
                self.assertGreaterEqual(bottom,185)
                self.assertLessEqual(bottom,192)
            self.assertEqual(len(masks),8)
        self.assertIn("mipmaps/generate=true",Path(str(path)+".import").read_text())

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
