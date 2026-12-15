"""Compila o lado Java do RZ_PerfStorm e grava 42/RZ_PerfStorm.jar.

Uso:  python build.py [--jdk CAMINHO_DO_JDK] [--pz PASTA_DO_JOGO] [--storm PASTA_DO_STORM]

Precisa de um JDK 25 (o jogo roda em Java 25). Compila contra o projectzomboid.jar do jogo e os jars
do Storm instalados pela Workshop (id 3670772371); nada disso entra no jar final.
"""

import argparse
import glob
import os
import shutil
import subprocess
import sys
import tempfile
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
MOD_DIR = os.path.dirname(HERE)
OUT_JAR = os.path.join(MOD_DIR, "42", "RZ_PerfStorm.jar")

STEAM = r"C:\Program Files (x86)\Steam\steamapps"
DEF_PZ = os.path.join(STEAM, "common", "ProjectZomboid")
DEF_STORM = os.path.join(STEAM, "workshop", "content", "108600", "3670772371", "mods", "storm", "42")


def find_jdk(arg):
    cands = [arg] if arg else []
    if os.environ.get("JAVA_HOME"):
        cands.append(os.environ["JAVA_HOME"])
    cands += sorted(glob.glob(os.path.expanduser(r"~\.jdks\jdk-25*")), reverse=True)
    for c in cands:
        if c and os.path.isfile(os.path.join(c, "bin", "javac.exe")):
            return c
    sys.exit("JDK 25 nao encontrado (use --jdk ou JAVA_HOME)")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--jdk")
    ap.add_argument("--pz", default=DEF_PZ)
    ap.add_argument("--storm", default=DEF_STORM)
    a = ap.parse_args()

    jdk = find_jdk(a.jdk)
    cp = [os.path.join(a.pz, "projectzomboid.jar")]
    cp += glob.glob(os.path.join(a.storm, "lib", "storm-*.jar"))
    cp += glob.glob(os.path.join(a.storm, "lib", "byte-buddy-*.jar"))
    missing = [p for p in cp if not os.path.isfile(p)]
    if missing or len(cp) < 3:
        sys.exit("faltam jars para compilar: %s" % (missing or cp))

    srcs = glob.glob(os.path.join(HERE, "src", "**", "*.java"), recursive=True)
    with tempfile.TemporaryDirectory() as tmp:
        cmd = [os.path.join(jdk, "bin", "javac"), "--release", "25", "-encoding", "UTF-8",
               "-proc:none", "-Xlint:-options", "-d", tmp, "-cp", os.pathsep.join(cp)] + srcs
        r = subprocess.run(cmd)
        if r.returncode != 0:
            sys.exit(r.returncode)
        os.makedirs(os.path.dirname(OUT_JAR), exist_ok=True)
        tmp_jar = OUT_JAR + ".tmp"
        with zipfile.ZipFile(tmp_jar, "w", zipfile.ZIP_DEFLATED) as z:
            z.writestr("META-INF/MANIFEST.MF", "Manifest-Version: 1.0\r\nCreated-By: RZ_PerfStorm build.py\r\n\r\n")
            for root, _, files in os.walk(tmp):
                for f in sorted(files):
                    full = os.path.join(root, f)
                    z.write(full, os.path.relpath(full, tmp).replace(os.sep, "/"))
            lic = os.path.join(MOD_DIR, "LICENSE-ZBGamePerf.txt")
            if os.path.isfile(lic):
                z.write(lic, "META-INF/LICENSE-ZBGamePerf.txt")
        shutil.move(tmp_jar, OUT_JAR)
    print("ok:", OUT_JAR)


if __name__ == "__main__":
    main()
