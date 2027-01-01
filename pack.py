"""Reassemble the locally tested archive from unchanged Godot assets and a patch."""
import ctypes as ct
import mmap
import struct
from pathlib import Path
from io import BytesIO

def entries(index):
    f = BytesIO(index)
    for i in range(struct.unpack('<I', f.read(4))[0]):
        name = f.read(struct.unpack('<I', f.read(4))[0])
        off, size, digest, flags = struct.unpack('<QQ16sI', f.read(36))
        yield off, (size,digest)

def directory(f):
    f.seek(24)
    base, start = struct.unpack('<QQ', f.read(16))
    f.seek(start)
    return {key:off+base for off,key in entries(f.read())}

def assemble():
    header = Path('header').read_bytes()
    base, start = struct.unpack_from('<QQ', header,24)
    index = Path('directory').read_bytes()
    with open('previous.pck','rb') as old, open('patch','rb') as patch, open('client.pck','wb') as new:
        lookup = directory(old)
        new.write(header)
        for off, key in sorted(entries(index)):
            source = patch
            if key in lookup:
                source = old
                old.seek(lookup[key])
            new.seek(base+off)
            data = source.read(key[0])
            assert len(data)==key[0]
            new.write(data)
        assert not patch.read(1)
        new.seek(start)
        new.write(index)

def archive():
    # Match the compressor version, level and ZIP metadata of the tested package.
    lib=ct.CDLL('libdeflate.so.0')
    P=ct.c_void_p
    L=ct.c_size_t
    def fn(n,r,*a):
        f=getattr(lib,'libdeflate_'+n)
        f.restype=r
        f.argtypes=a
        return f
    obj=fn('alloc_compressor',P,ct.c_int)(1)
    compress=fn('deflate_compress',L,P,P,L,P,L)
    size=fn('deflate_compress_bound',L,P,L)
    with open('FrontierCorp-Inventory68-x64.zip','wb') as out, open('client.pck','rb') as f,mmap.mmap(f.fileno(),0,access=mmap.ACCESS_COPY) as src:
        out.write(Path('prefix').read_bytes())
        a=ct.addressof(ct.c_char.from_buffer(src))
        b=size(obj,len(src))
        with mmap.mmap(-1,b) as dst:
            n=compress(obj,a,len(src),ct.addressof(ct.c_char.from_buffer(dst)),b)
            assert n>0
            out.write(memoryview(dst)[:n])
        out.write(Path('suffix').read_bytes())

if __name__=='__main__':
    assemble()
    archive()
