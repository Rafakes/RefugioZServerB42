"""Run a Lua test script using the installed game's Kahlua VM, without PZ startup."""
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

u2=lambda n:struct.pack('>H',n)
u4=lambda n:struct.pack('>I',n)
pool=[]
def entry(data): pool.append(data); return len(pool)
def utf(text):
    data=text.encode(); return entry(b'\x01'+u2(len(data))+data)
def cls(name): return entry(b'\x07'+u2(utf(name)))
def method(owner,name,desc):
    c,n,d=cls(owner),utf(name),utf(desc)
    nt=entry(b'\x0c'+u2(n)+u2(d)); return entry(b'\x0a'+u2(c)+u2(nt))
this,parent=cls('RunLuaTests'),cls('java/lang/Object')
main,desc,attribute=utf('main'),utf('([Ljava/lang/String;)V'),utf('Code')
platform='se/krka/kahlua/j2se/J2SEPlatform'
thread='se/krka/kahlua/vm/KahluaThread'
table='Lse/krka/kahlua/vm/KahluaTable;'
pclass=cls(platform); pinit=method(platform,'<init>','()V')
environment=method(platform,'newEnvironment','()'+table)
tclass=cls(thread); tinit=method(thread,'<init>','(Lse/krka/kahlua/vm/Platform;'+table+')V')
fclass=cls('java/io/FileInputStream'); finit=method('java/io/FileInputStream','<init>','(Ljava/lang/String;)V')
compile_lua=method('se/krka/kahlua/luaj/compiler/LuaCompiler','loadis','(Ljava/io/InputStream;Ljava/lang/String;'+table+')Lse/krka/kahlua/vm/LuaClosure;')
register=method('se/krka/kahlua/luaj/compiler/LuaCompiler','register','('+table+')V')
call=method(thread,'call','(Ljava/lang/Object;Ljava/lang/Object;Ljava/lang/Object;Ljava/lang/Object;)Ljava/lang/Object;')
code=b'\xbb'+u2(pclass)+b'\x59\xb7'+u2(pinit)+b'\x4c'
code+=b'\x2b\xb6'+u2(environment)+b'\x4d'
code+=b'\x2c\xb8'+u2(register)
code+=b'\xbb'+u2(tclass)+b'\x59\x2b\x2c\xb7'+u2(tinit)+b'\x4e'
code+=b'\xbb'+u2(fclass)+b'\x59\x2a\x03\x32\xb7'+u2(finit)+b'\x3a\x04'
code+=b'\x19\x04\x2a\x03\x32\x2c\xb8'+u2(compile_lua)+b'\x3a\x05'
code+=b'\x2d\x19\x05\x01\x01\x01\xb6'+u2(call)+b'\x57\xb1'
body=u2(6)+u2(6)+u4(len(code))+code+u2(0)+u2(0)
binary=b'\xca\xfe\xba\xbe'+u2(0)+u2(49)+u2(len(pool)+1)+b''.join(pool)
binary+=u2(0x21)+u2(this)+u2(parent)+u2(0)+u2(0)+u2(1)
binary+=u2(9)+u2(main)+u2(desc)+u2(1)+u2(attribute)+u4(len(body))+body+u2(0)
game=Path(sys.argv[1])
source=Path(sys.argv[2]).read_text()
module=Path(sys.argv[3]).read_text()
source='local moduleSource = [==[\n'+module+'\n]==]\n'+source
with tempfile.TemporaryDirectory(prefix='rzhw-lua-',dir=Path(__file__).resolve().parent) as directory:
    Path(directory,'RunLuaTests.class').write_bytes(binary)
    test=Path(directory,'test.lua'); test.write_text(source)
    result=subprocess.run([str(game/'jre64/bin/java.exe'),'-cp',directory+';'+str(game/'projectzomboid.jar'),'RunLuaTests',str(test)],capture_output=True,text=True,cwd=game)
    print(result.stdout)
    if result.returncode: print(result.stderr[:2200]); sys.exit(result.returncode)
    print('PASS: Kahlua executed all Lua assertions in '+Path(sys.argv[2]).name)
