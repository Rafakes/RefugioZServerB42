"""Build the optional client bridge without modifying Viewpoint or game files."""
from pathlib import Path
import subprocess
import tempfile
import zipfile
import sys

root=Path(__file__).resolve().parents[1]
game=Path(sys.argv[1]); compiler=Path(sys.argv[2]); viewpoint=Path(sys.argv[3])
buddy=game/'ZombieBuddy.jar'
java=game/'jre64/bin/java.exe'
sources=list((root/'tools/viewpoint/src').rglob('*.java'))
cp=';'.join(map(str,(game/'projectzomboid.jar',buddy,viewpoint)))
with tempfile.TemporaryDirectory(prefix='rzhw-build-',dir=root/'tools') as temporary:
    classes=Path(temporary)/'classes'; classes.mkdir()
    subprocess.run([str(java),'-jar',str(compiler),'-17','-proc:none','-warn:none','-cp',cp,'-d',str(classes),*map(str,sources)],check=True)
    tests=Path(temporary)/'tests'; tests.mkdir()
    testsource=root/'tools/viewpoint/test/FaceLightTest.java'
    subprocess.run([str(java),'-jar',str(compiler),'-17','-proc:none','-warn:none','-cp',str(classes)+';'+cp,'-d',str(tests),str(testsource)],check=True)
    subprocess.run([str(java),'-cp',str(tests)+';'+str(classes)+';'+cp,'FaceLightTest'],check=True)
    output=root/'42/media/java/client/RZHWViewpoint.jar'; output.parent.mkdir(parents=True,exist_ok=True)
    with zipfile.ZipFile(output,'w',zipfile.ZIP_DEFLATED) as jar:
        jar.writestr('META-INF/MANIFEST.MF','Manifest-Version: 1.0\r\nImplementation-Version: 1.4.3\r\n\r\n')
        for source in classes.rglob('*.class'): jar.write(source,source.relative_to(classes).as_posix())
    print('Built',output)
