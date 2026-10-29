#!/usr/bin/env python3
"""Repair known Godot 4.7.2 non-Gradle APK defects before alignment/signing.

Input remains immutable. Output is unsigned; run zipalign and sign afterward.
Only the Startup provider authority and missing themed-icon entry are changed.
"""
import argparse
import struct
import zipfile
from pathlib import Path


def u16(b, p): return struct.unpack_from('<H', b, p)[0]
def u32(b, p): return struct.unpack_from('<I', b, p)[0]
def put(b, p, v): struct.pack_into('<I', b, p, v)


def length(b, p, utf8):
    unit = 1 if utf8 else 2
    n = b[p] if utf8 else u16(b, p)
    mask = 128 if utf8 else 32768
    if n & mask:
        return ((n & (mask - 1)) << (7 if utf8 else 16)) | (b[p+unit] if utf8 else u16(b, p+unit)), p+2*unit
    return n, p+unit


def repair_manifest(data, package):
    if u16(data, 0) != 3 or u32(data, 4) != len(data):
        raise ValueError('Invalid binary XML')
    chunks = []; pos = u16(data, 2)
    while pos < len(data):
        size = u32(data, pos+4)
        if size < 8 or pos+size > len(data): raise ValueError('Invalid XML chunk')
        chunks.append(bytearray(data[pos:pos+size])); pos += size
    pools = [c for c in chunks if u16(c, 0) == 1]
    if len(pools) != 1: raise ValueError('Expected one string pool')
    pool = pools[0]; header = u16(pool, 2); count = u32(pool, 8)
    styles = u32(pool, 12); start = u32(pool, 20); style_start = u32(pool, 24)
    utf8 = bool(u32(pool, 16) & 256); strings = []
    for i in range(count):
        p = start + u32(pool, header+4*i)
        n, p = length(pool, p, utf8)
        if utf8: n, p = length(pool, p, True)
        strings.append(bytes(pool[p:p+n*(1 if utf8 else 2)]).decode('utf-8' if utf8 else 'utf-16le'))
    targets = []
    for c in chunks:
        if u16(c, 0) != 0x102: continue
        ext = u16(c, 2)
        if strings[u32(c, ext+4)] != 'provider': continue
        attrs = {}
        for i in range(u16(c, ext+12)):
            p = ext + u16(c, ext+8) + i*u16(c, ext+10)
            if c[p+15] == 3: attrs[strings[u32(c,p+4)]] = (strings[u32(c,p+16)], p)
        if attrs.get('name', ('',))[0] == 'androidx.startup.InitializationProvider':
            targets.append((c, attrs.get('authorities')))
    if len(targets) != 1 or targets[0][1] is None: raise ValueError('Expected one Startup authority')
    c, (old, p) = targets[0]; expected = package+'.androidx-startup'
    if old == expected: return data
    if old != package+'.fileprovider': raise ValueError('Unexpected Startup authority')
    encoded = expected.encode('utf-8' if utf8 else 'utf-16le')
    if len(expected) >= 128 or len(encoded) >= 128: raise ValueError('Authority too long for repair')
    entry = bytes([len(expected), len(encoded)])+encoded+b'\0' if utf8 else struct.pack('<H',len(expected))+encoded+b'\0\0'
    end = style_start or len(pool)
    body = pool[start:end] + entry
    body += b'\0' * (-len(body) % 4)
    offsets = pool[header:header+4*count] + struct.pack('<I', end-start)
    style_offsets = pool[header+4*count:header+4*(count+styles)]
    new = pool[:header] + offsets + style_offsets + body + (pool[style_start:] if style_start else b'')
    put(new,8,count+1); put(new,16,u32(new,16)&~1); put(new,20,start+4)
    put(new,24,start+4+len(body) if style_start else 0); put(new,4,len(new))
    chunks[chunks.index(pool)] = new
    put(c,p+8,count); put(c,p+16,count)
    result = bytearray(data[:u16(data,2)]) + b''.join(chunks)
    put(result,4,len(result)); return bytes(result)


def repair(source, template, output, package):
    if output.resolve() in (source.resolve(), template.resolve()) or output.exists():
        raise ValueError('Output must be a new file')
    icon = 'res/mipmap-anydpi-v26/themed_icon.xml'
    with zipfile.ZipFile(source) as src, zipfile.ZipFile(template) as tmpl:
        if len(src.namelist()) != len(set(src.namelist())): raise ValueError('Duplicate ZIP entries')
        manifest = repair_manifest(src.read('AndroidManifest.xml'), package)
        # Compiled XML references must use the same resource IDs as this template.
        # Require matching foreground/background assets referenced by themed icon.
        for name in ('res/mipmap-anydpi-v26/icon.xml',):
            if src.read(name) != tmpl.read(name): raise ValueError('Icon resource mapping differs from template')
        with zipfile.ZipFile(output,'x') as dst:
            for info in src.infolist():
                if info.filename.upper().startswith('META-INF/') and info.filename.upper().endswith(('.SF','.RSA','.DSA','.EC','.MF')): continue
                dst.writestr(info, manifest if info.filename=='AndroidManifest.xml' else src.read(info.filename))
            if icon not in src.namelist(): dst.writestr(tmpl.getinfo(icon),tmpl.read(icon))


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('source',type=Path); p.add_argument('template',type=Path); p.add_argument('output',type=Path)
    p.add_argument('--package',default='com.maravexa.iconsmini2d')
    a=p.parse_args(); repair(a.source,a.template,a.output,a.package)
