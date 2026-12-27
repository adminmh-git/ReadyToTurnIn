"""Zip the addon and publish it as a GitHub release.

    python -I release.py              zip to dist/
    python -I release.py --release    also commit, tag v<version>, push and create the GitHub release

The addon is the folder with the .toc next to this file; its version comes from the .toc, the notes from the
"## <version>" section of CHANGELOG.md. After a release the Discord post follows (discord-tools_repo/sync.py).
"""
import glob, json, os, re, subprocess, sys, zipfile

ROOT = os.path.dirname(os.path.abspath(__file__))
TOC = glob.glob(os.path.join(ROOT, "*", "*.toc"))[0]
SRC, NAME = os.path.dirname(TOC), os.path.basename(TOC)[:-4]
REPO = "adminmh-git/" + NAME
SYNC = os.path.join(os.path.dirname(ROOT), "discord-tools_repo", "sync.py")


def run(*a):
    subprocess.run(a, cwd=ROOT, check=True)


toc = open(TOC, encoding="utf-8").read()
ver = re.search(r"^## Version:\s*(\S+)", toc, re.M)[1]
os.makedirs(os.path.join(ROOT, "dist"), exist_ok=True)
zname = "%s-%s-forever.zip" % (NAME, ver)
zpath, rj = os.path.join(ROOT, "dist", zname), os.path.join(ROOT, "dist", "release.json")
with zipfile.ZipFile(zpath, "w", zipfile.ZIP_DEFLATED) as z:
    for base, _, files in os.walk(SRC):
        for f in sorted(files):
            if ".bak" not in f:
                full = os.path.join(base, f)
                z.write(full, os.path.join(NAME, os.path.relpath(full, SRC)))
json.dump({"releases": [{"name": NAME, "version": ver, "filename": zname, "nolib": False,
                         "metadata": [{"flavor": "forever", "interface": 16001}]}]}, open(rj, "w", encoding="utf-8"), indent=2)
print("built", zpath)
if "--release" in sys.argv:
    m = re.search(r"^## " + re.escape(ver) + r"[^\n]*\n(.*?)(?=^## |\Z)", open(os.path.join(ROOT, "CHANGELOG.md"), encoding="utf-8").read(), re.M | re.S)
    if not m:
        sys.exit("no '## %s' section in CHANGELOG.md" % ver)
    run("git", "add", "-A")
    if subprocess.run(["git", "diff", "--cached", "--quiet"], cwd=ROOT).returncode:
        run("git", "commit", "-q", "-m", "%s %s\n\nCo-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>" % (NAME, ver))
    run("git", "tag", "v" + ver)
    run("git", "push", "-q", "origin", "HEAD:main", "v" + ver)
    run("gh", "release", "create", "v" + ver, zpath, rj, "-R", REPO, "--title", "%s %s" % (NAME, ver), "--notes", m[1].strip(), "--verify-tag")
    if os.path.exists(SYNC):
        subprocess.run([sys.executable, "-I", SYNC])
