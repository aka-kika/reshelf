"""shelf.py safety checks. Usage: test_safety.py <shelf.py> <work dir>"""
import json
import os
import shutil
import subprocess
import sys
import time

script, work = sys.argv[1], os.path.abspath(sys.argv[2])
shutil.rmtree(work, ignore_errors=True)
home = os.path.join(work, "reshelf")
root = os.path.join(home, "repos")
fakebin = os.path.join(work, "bin")
project = os.path.join(work, "code", "quiet-notes")
for d in (os.path.join(home, "backups"), root, fakebin, project):
    os.makedirs(d)
starlog = os.path.join(work, "gh.log")
with open(os.path.join(fakebin, "gh"), "w") as f:
    f.write('#!/bin/bash\necho "$@" >> "%s"\n[ "$2" = "-X" ] && exit 0\necho "HTTP 404"; exit 1\n' % starlog)
with open(os.path.join(fakebin, "git"), "w") as f:
    f.write('#!/bin/bash\nif [ "$1" = rev-parse ]; then echo "%s"; exit 0; fi\n'
            'if [ "$1" = config ]; then exit 1; fi\n'
            'echo "PROMPT=$GIT_TERMINAL_PROMPT ASKPASS=[$GIT_ASKPASS] $*" >> "%s"\n'
            'for last; do :; done\nmkdir -p "$last/.git"\n' % (project, os.path.join(work, "git.log")))
for n in ("gh", "git"):
    os.chmod(os.path.join(fakebin, n), 0o755)

rows = [
    dict(name="tiptap", githubURL="https://github.com/ueberdosis/tiptap", status="topShelf", license="MIT",
         category="Editor", usedIn=["quiet-notes"]),
    dict(name="kit", githubURL="https://github.com/one/kit", status="topShelf", license="MIT",
         category="CLI", usedIn=["quiet-notes"]),
    dict(name="kit", githubURL="https://github.com/two/kit", status="collector", license="MIT",
         category="CLI", usedIn=["quiet-notes"]),
    dict(name="oldie", githubURL="https://github.com/old/oldie", status="yardSale", license="MIT", category="CLI"),
    dict(name="blocked", githubURL="https://github.com/acme/blocked", status="topShelf", license="MIT",
         category="Media"),
]
good = os.path.join(home, "backups", "catalog-2026-12-01-100000.json")
json.dump({"projects": rows}, open(good, "w"))
broken = os.path.join(home, "backups", "catalog-2026-12-12-100000.json")
open(broken, "w").write('{"projects": [')
now = time.time()
os.utime(good, (now - 100, now - 100))
os.utime(broken, (now, now))

env = dict(os.environ, RESHELF_HOME=home, RESHELF_CLONE_ROOT=root, HOME=work,
           PATH=fakebin + os.pathsep + "/usr/bin:/bin")
failures = 0


def run(*args, cwd=None):
    return subprocess.run([sys.executable, "-I", script, *args], env=env, cwd=cwd or work,
                          capture_output=True, text=True)


def fail(msg):
    global failures
    failures += 1
    print("FAIL:", msg)


def plain(r):
    return "Traceback" not in r.stderr


# A6: the broken newest backup is skipped.
r = run("find", "--top")
if r.returncode != 0 or "tiptap" not in r.stdout or not plain(r):
    fail(f"broken newest backup: {r.stdout}{r.stderr}")
os.rename(good, good + ".off")
r = run("find", "--top")
if r.returncode == 0 or not plain(r) or "No readable reshelf catalog" not in r.stderr:
    fail(f"only a broken backup: {r.stdout}{r.stderr}")
os.rename(good + ".off", good)

# A7: an unknown flag writes nothing.
inbox = os.path.join(home, "used-inbox.jsonl")
ack = os.path.join(project, "ACKNOWLEDGEMENTS.md")
r = run("used", "tiptap", "--what", "the editor model", "--dryrun", cwd=project)
if r.returncode == 0 or "Unknown option --dryrun" not in r.stderr or os.path.exists(inbox) or os.path.exists(ack):
    fail(f"used with a mistyped flag: {r.stdout}{r.stderr}")
r = run("used", "tiptap", "--what", "--dry-run", cwd=project)
if r.returncode == 0 or os.path.exists(inbox):
    fail(f"used --what without a value: {r.stdout}{r.stderr}")
r = run("used", "tiptap", "--what", "the editor model", "--dry-run", cwd=project)
if r.returncode != 0 or "Dry run" not in r.stdout or os.path.exists(inbox):
    fail(f"used --dry-run: {r.stdout}{r.stderr}")

# A10: a Yard Sale repo is not recorded.
r = run("used", "oldie", "--what", "a parser", cwd=project)
if r.returncode == 0 or "Yard Sale" not in r.stderr or os.path.exists(inbox):
    fail(f"used on a Yard Sale repo: {r.stdout}{r.stderr}")

# A8: a bare name two repos share stars nothing.
r = run("reshelfed", "--star", "kit", "--yes")
stars = open(starlog).read() if os.path.exists(starlog) else ""
if r.returncode == 0 or "Give owner/repo" not in r.stderr or "-X PUT" in stars:
    fail(f"star by a shared name: {r.stdout}{r.stderr}")
r = run("reshelfed", "--star", "two/kit", "--yes")
stars = open(starlog).read() if os.path.exists(starlog) else ""
if r.returncode != 0 or "two/kit: starred" not in r.stdout or "one/kit" in stars.replace("user/starred/one/kit --silent\n", ""):
    fail(f"star by owner/repo: {r.stdout}{r.stderr}")
if "PUT user/starred/one/kit" in stars:
    fail("one/kit was starred")

# A9: a file where the clone goes is taken, not a crash.
os.makedirs(os.path.join(root, "Media"))
open(os.path.join(root, "Media", "blocked"), "w").write("a file")
r = run("clone", "blocked", "--yes")
want = os.path.join(root, "Media", "acme-blocked")
if r.returncode != 0 or not plain(r) or f"To:       {want}" not in r.stdout:
    fail(f"file at the clone path: {r.stdout}{r.stderr}")
# Review C (M35): the clone never waits on a login prompt and stops a stalled download.
gitlog = open(os.path.join(work, "git.log")).read() if os.path.exists(os.path.join(work, "git.log")) else ""
if "PROMPT=0 ASKPASS=[] " not in gitlog or "http.lowSpeedLimit=1000" not in gitlog:
    fail(f"clone without the no-prompt git setup: {gitlog}")
# Review C (M36): an upper-case GitHub link is read like the app reads it.
r = run("clone", "HTTPS://GITHUB.COM/ueberdosis/tiptap")
if r.returncode != 0 or "not on" in (r.stdout + r.stderr).lower() or "Dry run" not in r.stdout:
    fail(f"upper-case github.com link: {r.stdout}{r.stderr}")

# A9: an unwritable inbox is one plain line.
os.makedirs(inbox)
r = run("used", "tiptap", "--what", "the editor model", cwd=project)
if r.returncode == 0 or not plain(r) or "stopped" not in r.stderr:
    fail(f"unwritable inbox: {r.stdout}{r.stderr}")

# Review C (M31): the skill's month cutoff and old-list order are the app's.
import importlib.util
spec = importlib.util.spec_from_file_location("shelf", script)
shelf = importlib.util.module_from_spec(spec)
sys.argv = [script]
spec.loader.exec_module(shelf)
import datetime as _dt
aug31 = _dt.datetime(2026, 8, 31, 12, 0).timestamp()
if _dt.datetime.fromtimestamp(shelf._months_ago(6, aug31)).date() != _dt.date(2026, 2, 28):
    fail("31 Aug less 6 months should be 28 Feb")
if _dt.datetime.fromtimestamp(shelf._months_ago(3, _dt.datetime(2026, 1, 15, 9).timestamp())).date() != _dt.date(2025, 10, 15):
    fail("15 Jan less 3 months should be 15 Oct")
gpl = (dict(key="a/gpl", score=1.0), dict(license="GPL-3.0"))
mit = (dict(key="b/mit", score=0.9), dict(license="MIT"))
old = shelf._reordered_for_copyleft(dict(signature="v2 limit 15"), [gpl, mit])
if [f["key"] for f, _ in old] != ["b/mit", "a/gpl"]:
    fail(f"an old list should rank GPL lower: {old}")
cur = shelf._reordered_for_copyleft(dict(signature=f"v{shelf.FIT_VERSION} limit 15"), [gpl, mit])
if [f["key"] for f, _ in cur] != ["a/gpl", "b/mit"]:
    fail("a current list keeps its order")
nosig = shelf._reordered_for_copyleft(dict(signature=""), [gpl, mit])
if [f["key"] for f, _ in nosig] != ["a/gpl", "b/mit"]:
    fail("no signature keeps the order, as the app")
app_version = open(os.path.join(os.path.dirname(script), "../../../OpenSourceShelf/Services/ProjectFits/FitScorer.swift")).read()
import re as _re
m = _re.search(r"static let version = (\d+)", app_version)
if not m or int(m.group(1)) != shelf.FIT_VERSION:
    fail("shelf.py FIT_VERSION differs from the app's FitScorer.version")

print("ShelfScriptSafety: all passed" if failures == 0 else f"ShelfScriptSafety: {failures} failed")
sys.exit(1 if failures else 0)
