import struct
import unittest
import tempfile
import zipfile
from pathlib import Path
from repair_android_export import repair_manifest, repair


def fixture(utf8):
    strings=['provider','name','authorities','androidx.startup.InitializationProvider','com.example.fileprovider','androidx.core.content.FileProvider']
    body=b''; offsets=[]
    for s in strings:
        offsets.append(len(body)); b=s.encode('utf-8' if utf8 else 'utf-16le')
        body+=(bytes([len(s),len(b)])+b+b'\0') if utf8 else (struct.pack('<H',len(s))+b+b'\0\0')
    body+=b'\0'*(-len(body)%4)
    pool=struct.pack('<HHIIIIII',1,28,28+4*len(strings)+len(body),len(strings),0,256 if utf8 else 0,28+4*len(strings),0)+struct.pack('<6I',*offsets)+body
    def provider(name):
        attrs=b''.join(struct.pack('<IIIHBBI',0xffffffff,k,v,8,0,3,v) for k,v in [(1,name),(2,4)])
        return struct.pack('<HHIII',0x102,16,36+len(attrs),1,0xffffffff)+struct.pack('<IIHHHHHH',0xffffffff,0,20,20,2,0,0,0)+attrs
    body=pool+provider(3)+provider(5)
    return struct.pack('<HHI',3,8,8+len(body))+body


class RepairTests(unittest.TestCase):
    def test_encodings_target_only_idempotence(self):
        for utf8 in (False,True):
            with self.subTest(utf8=utf8):
                source=fixture(utf8); repaired=repair_manifest(source,'com.example')
                self.assertNotEqual(source,repaired)
                self.assertEqual(repair_manifest(repaired,'com.example'),repaired)
                self.assertEqual(source[-76:],repaired[-76:])
                self.assertIn('com.example.androidx-startup'.encode('utf-8' if utf8 else 'utf-16le'),repaired)
    def test_zip_preserves_payload_restores_icon_and_removes_signature(self):
        with tempfile.TemporaryDirectory() as directory:
            root=Path(directory); source=root/'source.apk'; template=root/'template.apk'; output=root/'fixed.apk'
            with zipfile.ZipFile(source,'w') as z:
                z.writestr('AndroidManifest.xml',fixture(True))
                z.writestr('res/mipmap-anydpi-v26/icon.xml',b'compiled-icon')
                z.writestr('classes.dex',b'unchanged-payload')
                z.writestr('META-INF/CERT.RSA',b'stale-signature')
            with zipfile.ZipFile(template,'w') as z:
                z.writestr('res/mipmap-anydpi-v26/icon.xml',b'compiled-icon')
                z.writestr('res/mipmap-anydpi-v26/themed_icon.xml',b'compiled-themed-icon')
            original=source.read_bytes()
            repair(source,template,output,'com.example')
            self.assertEqual(source.read_bytes(),original)
            with zipfile.ZipFile(output) as z:
                self.assertEqual(z.read('classes.dex'),b'unchanged-payload')
                self.assertEqual(z.read('res/mipmap-anydpi-v26/themed_icon.xml'),b'compiled-themed-icon')
                self.assertNotIn('META-INF/CERT.RSA',z.namelist())
            with self.assertRaises(ValueError):repair(source,template,source,'com.example')
            with self.assertRaises(ValueError):repair(source,template,output,'com.example')

    def test_wrong_package_rejected(self):
        with self.assertRaises(ValueError):repair_manifest(fixture(True),'other')
    def test_invalid_xml_rejected(self):
        with self.assertRaises(ValueError):repair_manifest(b'\0'*8,'com.example')


if __name__=='__main__':unittest.main()
