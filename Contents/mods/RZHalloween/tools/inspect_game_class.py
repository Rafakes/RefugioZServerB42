"""Inspect signatures and member references in the locally installed B42 jar."""
import struct
import sys
import zipfile

class Reader:
    def __init__(self, data): self.data, self.pos = data, 0
    def take(self, n):
        result=self.data[self.pos:self.pos+n]; self.pos+=n; return result
    def num(self, n): return int.from_bytes(self.take(n),'big')

def inspect(jar, name, match=''):
    r=Reader(zipfile.ZipFile(jar).read(name.replace('.','/')+'.class'))
    r.take(8); count=r.num(2); cp=[None]*count; i=1
    while i<count:
        tag=r.num(1)
        if tag==1: cp[i]=r.take(r.num(2)).decode('utf8','replace')
        elif tag in (7,8,16,19,20): cp[i]=(tag,r.num(2))
        elif tag in (9,10,11,12,17,18): cp[i]=(tag,r.num(2),r.num(2))
        elif tag in (3,4): cp[i]=struct.unpack('>f' if tag==4 else '>i',r.take(4))[0]
        elif tag in (5,6): r.take(8); i+=1
        elif tag==15: r.take(3)
        else: raise ValueError(tag)
        i+=1
    def value(idx):
        v=cp[idx]
        if isinstance(v,str): return v
        if isinstance(v,tuple): return ' '.join(value(i) for i in v[1:])
        return str(v)
    r.take(6); r.take(2*r.num(2))
    print(name)
    for section in ('FIELD','METHOD'):
        for _ in range(r.num(2)):
            access,n,d=r.num(2),r.num(2),r.num(2)
            attrs=[]
            for _ in range(r.num(2)):
                attr=cp[r.num(2)]; data=r.take(r.num(4)); attrs.append((attr,data))
            if match.lower() in cp[n].lower():
                print(section,cp[n],cp[d])
                for attr,data in attrs:
                    if attr=='Code' and '--refs' in sys.argv:
                        cr=Reader(data); cr.take(4); code=cr.take(cr.num(4))
                        refs=[]
                        for j,op in enumerate(code[:-2]):
                            if op in range(0xb2,0xba) or op in (0xbb,0xc0,0xc1):
                                idx=int.from_bytes(code[j+1:j+3],'big')
                                if 0<idx<len(cp) and isinstance(cp[idx],tuple) and cp[idx][0] in (7,9,10,11):
                                    refs.append(f'{j}: {value(idx)}')
                        print('\n'.join(refs))
                    if attr=='Code' and '--bytes' in sys.argv:
                        cr=Reader(data); cr.take(4); code=cr.take(cr.num(4))
                        selected=next((v.split('=',1)[1] for v in sys.argv if v.startswith('--byte-range=')),None)
                        if selected:
                            start,end=map(int,selected.split(':')); print(code[start:end].hex(' '))
                        else: print(code.hex(' '))
                        print({i:v for i,v in enumerate(cp) if isinstance(v,float)})

if __name__=='__main__': inspect(*sys.argv[1:4])
