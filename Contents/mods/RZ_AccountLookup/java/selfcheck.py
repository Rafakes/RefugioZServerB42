"""Compila src + test e roda o teste offline rz.accountguard.SelfCheck (sem servidor).

Uso:  python selfcheck.py   (mesmas opcoes --jdk/--pz/--storm do build.py)
"""

import glob
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build  # noqa: E402


def main():
    import argparse
    ap = argparse.ArgumentParser()
    ap.add_argument("--jdk")
    ap.add_argument("--pz", default=build.DEF_PZ)
    ap.add_argument("--storm", default=build.DEF_STORM)
    a = ap.parse_args()
    jdk = build.find_jdk(a.jdk)
    cp = [os.path.join(a.pz, "projectzomboid.jar")] + glob.glob(os.path.join(a.storm, "lib", "*.jar"))
    srcs = glob.glob(os.path.join(HERE, "src", "**", "*.java"), recursive=True)
    srcs += glob.glob(os.path.join(HERE, "test", "**", "*.java"), recursive=True)
    with tempfile.TemporaryDirectory() as tmp:
        r = subprocess.run([os.path.join(jdk, "bin", "javac"), "--release", "25", "-encoding", "UTF-8",
                            "-proc:none", "-Xlint:-options", "-d", tmp, "-cp", os.pathsep.join(cp)] + srcs)
        if r.returncode != 0:
            sys.exit(r.returncode)
        # Roda da pasta do jogo (natives e arquivos que o jogo procura relativos a ela).
        # RZ_KEYFIXTURE=arquivo com "steamid=chave do Lua" confere o formato com chaves reais.
        props = ["-Drz.keyfixture=" + os.environ["RZ_KEYFIXTURE"]] if os.environ.get("RZ_KEYFIXTURE") else []
        r = subprocess.run([os.path.join(jdk, "bin", "java"), "-Xverify:all"] + props + ["-cp",
                            os.pathsep.join([tmp] + cp), "rz.accountguard.SelfCheck"], cwd=a.pz)
        sys.exit(r.returncode)


if __name__ == "__main__":
    main()
