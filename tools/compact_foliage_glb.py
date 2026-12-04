#!/usr/bin/env python3
"""Reduce embedded foliage texture atlases to 512px without changing geometry/UVs."""
import io
import json
import struct
import sys
from pathlib import Path
from PIL import Image


def compact(path):
    data=path.read_bytes()
    n,tag=struct.unpack_from("<II",data,12)
    assert data[:4]==b"glTF" and tag==0x4E4F534A
    g=json.loads(data[20:20+n])
    chips=data[28+n:]
    assert len(g["buffers"])==1 and "uri" not in g["buffers"][0]
    images={r["bufferView"]:r for r in g["images"]}
    blob=bytearray()
    for i,v in enumerate(g["bufferViews"]):
        a=v.get("byteOffset",0)
        part=chips[a:a+v["byteLength"]]
        if i in images:
            image=images[i]
            im=Image.open(io.BytesIO(part))
            im.thumbnail((512,512),Image.Resampling.LANCZOS)
            out=io.BytesIO()
            if "A" in im.getbands():
                im.save(out,"PNG",optimize=True)
                image["mimeType"]="image/png"
            else:
                im.convert("RGB").save(out,"JPEG",quality=88,optimize=True)
                image["mimeType"]="image/jpeg"
            part=out.getvalue()
        v["byteOffset"]=len(blob)
        v["byteLength"]=len(part)
        blob+=part
        blob+=b"\0"*(-len(blob)%4)
    g["buffers"][0]["byteLength"]=len(blob)
    doc=json.dumps(g,separators=(",",":")).encode()
    doc+=b" "*(-len(doc)%4)
    path.write_bytes(struct.pack("<4sIIII",b"glTF",2,28+len(doc)+len(blob),len(doc),0x4E4F534A)+
                     doc+struct.pack("<II",len(blob),0x004E4942)+blob)
    print(path.name,len(data),"→",path.stat().st_size)


if __name__=="__main__":
    for arg in sys.argv[1:]:
        compact(Path(arg))
