"""Exercise the installed game's actual Jassimp importer without starting PZ.

Emits a tiny JVM class directly, so this also works with PZ's JRE (no javac).
"""
import struct
import subprocess
import sys
import tempfile
import shutil
import os
from pathlib import Path

u2 = lambda n: struct.pack('>H', n)
u4 = lambda n: struct.pack('>I', n)
pool = []
def entry(data):
    pool.append(data)
    return len(pool)
def utf(text):
    raw = text.encode()
    return entry(b'\x01'+u2(len(raw))+raw)
def cls(name):
    return entry(b'\x07'+u2(utf(name)))
def member(tag, owner, name, descriptor):
    c = cls(owner)
    n, d = utf(name), utf(descriptor)
    nt = entry(b'\x0c'+u2(n)+u2(d))
    return entry(bytes([tag])+u2(c)+u2(nt))

game = Path(sys.argv[1])
model = Path(sys.argv[2]).resolve()
this, parent = cls('CheckModelImport'), cls('java/lang/Object')
method, desc, code_attr = utf('main'), utf('([Ljava/lang/String;)V'), utf('Code')
out = member(9, 'java/lang/System', 'out', 'Ljava/io/PrintStream;')
load = member(10, 'jassimp/Jassimp', 'importFile', '(Ljava/lang/String;)Ljassimp/AiScene;')
println = member(10, 'java/io/PrintStream', 'println', '(Ljava/lang/Object;)V')
code = b'\xb2'+u2(out)+b'\x2a\x03\x32\xb8'+u2(load)+b'\xb6'+u2(println)+b'\xb1'
body = u2(3)+u2(1)+u4(len(code))+code+u2(0)+u2(0)
binary = b'\xca\xfe\xba\xbe'+u2(0)+u2(49)+u2(len(pool)+1)+b''.join(pool)
binary += u2(0x21)+u2(this)+u2(parent)+u2(0)+u2(0)+u2(1)
binary += u2(9)+u2(method)+u2(desc)+u2(1)+u2(code_attr)+u4(len(body))+body+u2(0)
with tempfile.TemporaryDirectory(prefix='rzhw-import-', dir=Path(__file__).resolve().parent) as directory:
    Path(directory, 'CheckModelImport.class').write_bytes(binary)
    shutil.copyfile(game/'jassimp64.dll', Path(directory, 'jassimp.dll'))
    environment = os.environ.copy()
    environment['PATH'] = str(game)+';'+environment.get('PATH','')
    result = subprocess.run([str(game/'jre64/bin/java.exe'), '--enable-native-access=ALL-UNNAMED', '-Djava.library.path='+directory, '-cp', directory+';'+str(game/'projectzomboid.jar'), 'CheckModelImport', str(model)], capture_output=True, text=True, env=environment)
    if result.returncode:
        # Jassimp errors can contain the complete model; keep diagnostics short.
        print(result.stderr[:1200])
        sys.exit(result.returncode)
    print('PASS: game Jassimp imported', model.name, result.stdout.strip())
