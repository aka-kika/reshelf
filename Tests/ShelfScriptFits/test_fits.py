"""shelf.py fits: reads the app's saved fits read-only, live store or backup.
Usage: test_fits.py <shelf.py> <work dir> <live reshelf home>"""
import json
import os
import subprocess
import sys

script, work, live = sys.argv[1], os.path.abspath(sys.argv[2]), sys.argv[3]
os.makedirs(work, exist_ok=True)
failures = 0


def fail(msg):
    global failures
    failures += 1
    print("FAIL:", msg)


def run(home, *args, cwd=None, filters="{}"):
    env = dict(os.environ, RESHELF_HOME=home, RESHELF_CLONE_ROOT=os.path.join(home, "repos"), HOME=work,
               RESHELF_FITS_FILTERS=filters)
    return subprocess.run([sys.executable, "-I", script, *args], env=env, cwd=cwd,
                          capture_output=True, text=True)


# 1. Live store: the list of her repos.
store = os.path.join(live, "catalog.store")
before = os.path.getmtime(store)
out = run(live, "fits").stdout
if "kika/Sipple" not in out or "kika/Karvel" not in out:
    fail("list names both repos: " + out)
if "2 fit(s)" not in out:
    fail("list counts shown fits only (hidden left out): " + out)

# 2. One repo: best fit first whichever shelf (round 2), the shelf named per
#    row, why lines, NEW, license; hidden, Yard Sale and deleted out.
r = run(live, "fits", "Sipple")
out = r.stdout
if r.returncode != 0:
    fail("fits Sipple failed: " + r.stderr)
if not (0 <= out.find("- uninstally") < out.find("- Mole")):
    fail("saved fit order, not shelf order: " + out)
if "[Top Shelf · macOS]" not in out or "[The Collector · macOS]" not in out:
    fail("shelf named on each row: " + out)
for want in ("Mole", "why: Finds leftover files", "NEW since the run before", "GPL-3.0: share-alike",
             "note: GitHub's limit", "(1 hidden by the user"):
    if want not in out:
        fail(f"'{want}' missing: " + out)
for not_want in ("hiddenone", "gone", "deleted"):
    if not_want in out:
        fail(f"'{not_want}' should be left out: " + out)
if os.path.getmtime(store) != before:
    fail("the store was written to")

# 2b. Settings > Fits filters apply to the saved list, and say how many.
out = run(live, "fits", "Sipple", filters='{"hideGPL": "1"}').stdout
if "- Mole" in out or "- uninstally" not in out or "1 left out by the Fits filter" not in out:
    fail("GPL filter: " + out)
if "filter: the main one (Settings > Fits): no GPL or AGPL, at most 15" not in out:
    fail("says which filter it used: " + out)
out = run(live, "fits", "Sipple", filters='{"limit": "10"}').stdout
if "at most 10" not in out:
    fail("main limit read: " + out)
out = run(live, "fits", "Sipple", filters='{"sameLanguage": "1"}').stdout
if "- uninstally" in out or "2 left out" not in out:
    fail("same language with no language known for the shelf repos leaves them out: " + out)
out = run(live, "fits", filters='{"hideGPL": "1"}').stdout
if "1 fit(s)" not in out:
    fail("list count follows the filters: " + out)

# 2c. A repo's own filter (right-click > Filter) wins over the main one.
out = run(live, "fits", "Mocker").stdout
if "- Mole" in out or "- uninstally" not in out or "filter: its own: no GPL or AGPL, at most 10" not in out:
    fail("own filter used and named: " + out)
if "own filter" not in run(live, "fits").stdout:
    fail("list marks repos with their own filter")
if "KEPT by the user" not in out or "- hiddenone" in out or "1 older fit(s) made room in the last run, not listed: hiddenone" not in out:
    fail("kept and made-room fits: " + out)

# 3. Never-run repo says so and does not match by itself.
out = run(live, "fits", "karvel").stdout
if "has not run yet" not in out:
    fail("never-run repo: " + out)

# 4. Unknown repo: clear message, exit 1.
r = run(live, "fits", "nope")
if r.returncode == 0 or "not under My Repos" not in r.stderr:
    fail("unknown repo: " + r.stdout + r.stderr)

# 5. --here inside a clone of kika/Sipple (a local git folder with that origin).
clone = os.path.join(work, "Sipple")
os.makedirs(clone, exist_ok=True)
subprocess.run(["git", "init", "-q", clone], check=True)
subprocess.run(["git", "-C", clone, "remote", "add", "origin", "git@github.com:kika/Sipple.git"], check=True)
out = run(live, "fits", "--here", cwd=clone).stdout
if "Fits for kika/Sipple" not in out:
    fail("--here finds the repo from origin: " + out)
other = os.path.join(work, "other")
os.makedirs(other, exist_ok=True)
subprocess.run(["git", "init", "-q", other], check=True)
subprocess.run(["git", "-C", other, "remote", "add", "origin", "https://github.com/kika/Elsewhere"], check=True)
r = run(live, "fits", "--here", cwd=other)
if r.returncode == 0 or "not under My Repos" not in r.stderr:
    fail("--here in another repo: " + r.stdout + r.stderr)

# 6. No store: the newest backup's myRepos is read.
home2 = os.path.join(work, "backup-home")
os.makedirs(os.path.join(home2, "backups"), exist_ok=True)
json.dump({"projects": [dict(name="Mole", githubURL="https://github.com/tw93/Mole", category="CLI",
                             status="topShelf", license="MIT")],
           "myRepos": [dict(fullName="kika/Sipple", githubURL="https://github.com/kika/Sipple", summary="",
                            addedAt="2026-11-10T10:00:00Z", sortIndex=0, lastRunAt="2026-11-10T18:40:00Z",
                            lastRunNote="", fits=[dict(repo="tw93/mole", name="Mole", githubURL="",
                                                       shelf="topShelf", rank=0, why="from the backup",
                                                       isNew=False, isHidden=False)])]},
          open(os.path.join(home2, "backups", "catalog-2026-11-10-184000.json"), "w"))
out = run(home2, "fits", "Sipple").stdout
if "why: from the backup" not in out or "source: backup" not in out:
    fail("backup fallback: " + out)

# 6b. Her note (Why I Saved This) shows as a "note:" line, from a backup too,
#     on one line and cut when long.
long_note = "idea " * 200
data = json.load(open(os.path.join(home2, "backups", "catalog-2026-11-10-184000.json")))
data["projects"][0]["personalNote"] = "Saved for\nthe menu bar code"
data["projects"].append(dict(name="Longnote", githubURL="https://github.com/x/longnote", category="CLI",
                             status="topShelf", license="MIT", personalNote=long_note))
json.dump(data, open(os.path.join(home2, "backups", "catalog-2026-11-10-184000.json"), "w"))
out = run(home2, "fits", "Sipple").stdout
if "    note: Saved for the menu bar code\n" not in out:
    fail("note line in fits from a backup: " + out)
out = run(home2, "find", "longnote").stdout
line = next((l for l in out.splitlines() if l.startswith("    note: ")), "")
if not line.endswith("…") or len(line) > len("    note: ") + 400 or "\n" in line:
    fail("a long note is cut to one line: " + out)
out = run(home2, "find", "menu", "bar").stdout
if "- Mole" not in out or "note: Saved for the menu bar code" not in out:
    fail("find searches the note and prints it: " + out)

# 7. An older catalog without the tables: no My Repos, no crash.
home3 = os.path.join(work, "old-home")
os.makedirs(os.path.join(home3, "backups"), exist_ok=True)
json.dump({"projects": []}, open(os.path.join(home3, "backups", "catalog-2026-01-01.json"), "w"))
for args in (["fits"], ["fits", "Sipple"], ["fits", "--here"]):
    r = run(home3, *args, cwd=clone)
    if r.returncode != 0 or "No My Repos yet" not in r.stdout or "Find Fits" not in r.stdout:
        fail(f"old catalog, {args}: " + r.stdout + r.stderr)

# 8. Round 3: the UI mark and Reshelfed in show in fits and find.
out = run(live, "fits", "Sipple").stdout
if "    note: Kept for the cleanup ideas\n" not in out:
    fail("her note in fits, live store: " + out)
if out.count("    note: ") != 1:
    fail("only the repo with a note gets a note line: " + out)
r = run(live, "find", "cleanup")
if "- Mole" not in r.stdout or "    note: Kept for the cleanup ideas\n" not in r.stdout:
    fail("her note in find, live store: " + r.stdout + r.stderr)
if "UI: you like its UI - study its look first" not in out:
    fail("UI mark line in fits: " + out)
if "ALREADY USED in Sipple" not in out or "reshelfed in: Sipple" not in out:
    fail("a fit already used in this repo is marked: " + out)
out = run(live, "find", "--top").stdout
if "UI: you like its UI" not in out:
    fail("UI mark line in find: " + out)
# find --ui: only repos marked for their UI, from Top Shelf and The Collector.
out = run(live, "find", "--ui").stdout
if "Marked for their UI: 1 match(es)" not in out or "- Mole  [Top Shelf · macOS]" not in out:
    fail("find --ui lists the marked repo with its shelf: " + out)
if "uninstally" in out or "gone" in out:
    fail("find --ui leaves out repos without the mark: " + out)
out = run(live, "find", "--ui", "nothingmatches").stdout
if "Marked for their UI: 0 match(es)" not in out:
    fail("find --ui with terms filters by them: " + out)

# 9. `used`: thank-you line + an inbox line, never the store; no license refused.
proj = os.path.join(work, "Localpen")
os.makedirs(proj, exist_ok=True)
subprocess.run(["git", "init", "-q", proj], check=True)
subprocess.run(["git", "-C", proj, "remote", "add", "origin", "https://github.com/kika/Localpen"], check=True)
before = os.path.getmtime(store)
inbox = os.path.join(live, "used-inbox.jsonl")
r = run(live, "used", "x/uninstally", "--what", "the dry-run list", "--dry-run", cwd=proj)
if r.returncode != 0 or "Dry run" not in r.stdout or os.path.exists(os.path.join(proj, "ACKNOWLEDGEMENTS.md")) \
        or os.path.exists(inbox):
    fail("dry run writes nothing: " + r.stdout + r.stderr)
r = run(live, "used", "uninstally", "--what", "the dry-run list", cwd=proj)
ack = open(os.path.join(proj, "ACKNOWLEDGEMENTS.md")).read() if r.returncode == 0 else ""
if not ack.startswith("# Acknowledgements") or \
        "- [x/uninstally](https://github.com/x/uninstally) by x, MIT: the dry-run list" not in ack:
    fail("thank-you line: " + ack + r.stdout + r.stderr)
lines = open(inbox).read().splitlines() if os.path.exists(inbox) else []
if len(lines) != 1 or json.loads(lines[0]).get("project") != "Localpen" \
        or json.loads(lines[0]).get("repo") != "x/uninstally":
    fail("inbox line names the repo and the project from origin: " + str(lines))
if "Keep uninstally's copyright and license notice" not in r.stdout or "only if the user says yes" not in r.stdout:
    fail("notice and star reminders: " + r.stdout)
r = run(live, "used", "uninstally", "--what", "more", cwd=proj)
if open(os.path.join(proj, "ACKNOWLEDGEMENTS.md")).read().count("x/uninstally") != 2 or "already thanks" not in r.stdout:
    fail("second use adds no second line: " + r.stdout)
out = run(live, "fits", "Sipple").stdout
if "reshelfed in: Sipple, Localpen" not in out:
    fail("a pending inbox line shows before the app applies it: " + out)
r = run(live, "used", "nolicense", "--what", "x", cwd=proj)
if r.returncode == 0 or "must not be copied" not in r.stderr:
    fail("no license refused: " + r.stdout + r.stderr)
r = run(live, "used", "x/notonshelf", "--what", "x", cwd=proj)
if r.returncode == 0 or "not on the reshelf shelf" not in r.stderr:
    fail("repo not on shelf refused: " + r.stdout + r.stderr)
plain = os.path.join(work, "not-a-repo")
os.makedirs(plain, exist_ok=True)
r = run(live, "used", "uninstally", "--what", "x", cwd=plain)
if r.returncode == 0 or os.path.exists(os.path.join(plain, "ACKNOWLEDGEMENTS.md")):
    fail("outside a git repo: refused, nothing written: " + r.stdout + r.stderr)
shelf_clone = os.path.join(live, "repos", "macOS", "someclone")
os.makedirs(shelf_clone, exist_ok=True)
subprocess.run(["git", "init", "-q", shelf_clone], check=True)
r = run(live, "used", "uninstally", "--what", "x", cwd=shelf_clone)
if r.returncode == 0 or "shelf clone" not in r.stderr or os.path.exists(os.path.join(shelf_clone, "ACKNOWLEDGEMENTS.md")):
    fail("inside a shelf clone: refused: " + r.stdout + r.stderr)
if os.path.getmtime(store) != before:
    fail("used wrote the store")

# 10. `fits --hide` / `--used` (22 Nov): queue the app's own Hide in
#     fits-inbox.jsonl, never the store; dry run without --yes; `fits` leaves
#     queued ones out at once.
before = os.path.getmtime(store)
fits_inbox = os.path.join(live, "fits-inbox.jsonl")
inbox_lines = lambda path: open(path).read().splitlines() if os.path.exists(path) else []
r = run(live, "fits", "Sipple", "--hide", "Mole")
if r.returncode != 0 or "would hide" not in r.stdout or "--yes" not in r.stdout or os.path.exists(fits_inbox):
    fail("hide dry run writes nothing: " + r.stdout + r.stderr)
r = run(live, "fits", "Sipple", "--hide", "Mole", "--hide", "nope", "--yes")
if r.returncode == 0 or "Not a fit of kika/Sipple: nope" not in r.stderr or os.path.exists(fits_inbox):
    fail("an unknown name stops the whole write: " + r.stdout + r.stderr)
r = run(live, "fits", "--hide", "Mole")
if r.returncode == 0 or os.path.exists(fits_inbox):
    fail("hide without a repo refused: " + r.stdout + r.stderr)
r = run(live, "fits", "Sipple", "--hide", "Mole", "--yes")
lines = [json.loads(x) for x in inbox_lines(fits_inbox)]
if r.returncode != 0 or len(lines) != 1 or lines[0]["myRepo"] != "kika/Sipple" or lines[0]["repo"] != "tw93/mole" \
        or lines[0]["action"] != "hide":
    fail("hide line names her repo and the fit's key: " + str(lines) + r.stdout + r.stderr)
out = run(live, "fits", "Sipple").stdout
if "- Mole" in out or "- uninstally" not in out or "2 hidden from this list, 1 of them by agents (waiting for the app)" not in out:
    fail("a queued hide is left out at once: " + out)
if "1 fit(s)" not in run(live, "fits").stdout.split("kika/Karvel")[0]:
    fail("the list count leaves queued hides out")
r = run(live, "fits", "Sipple", "--hide", "mole", "--hide", "hiddenone", "--yes")
if "already hidden, waiting for the app" not in r.stdout or "hiddenone (x/hiddenone): already hidden" not in r.stdout \
        or len(inbox_lines(fits_inbox)) != 1:
    fail("already hidden ones add no line: " + r.stdout)
r = run(live, "fits", "Mocker", "--hide", "tw93/Mole", "--yes")
if r.returncode != 0 or len(inbox_lines(fits_inbox)) != 2:
    fail("hide by owner/repo: " + r.stdout + r.stderr)
r = run(live, "fits", "Mocker", "--used", "uninstally")
if r.returncode == 0 or "--what" not in r.stderr:
    fail("--used needs --what: " + r.stdout + r.stderr)
used_before = len(inbox_lines(inbox))
r = run(live, "fits", "Mocker", "--used", "uninstally", "--what", "the list", cwd=plain)
if r.returncode == 0 or "not recorded" not in r.stdout or len(inbox_lines(fits_inbox)) != 2:
    fail("a refused --used is not hidden: " + r.stdout + r.stderr)
r = run(live, "fits", "Mocker", "--used", "uninstally", "--what", "the list", cwd=proj)
if r.returncode != 0 or "Dry run" not in r.stdout or len(inbox_lines(inbox)) != used_before \
        or len(inbox_lines(fits_inbox)) != 2:
    fail("--used dry run writes nothing: " + r.stdout + r.stderr)
r = run(live, "fits", "Mocker", "--used", "uninstally", "--what", "the list", "--yes", cwd=proj)
lines = [json.loads(x) for x in inbox_lines(fits_inbox)]
if r.returncode != 0 or len(inbox_lines(inbox)) != used_before + 1 or len(lines) != 3 \
        or lines[-1]["myRepo"] != "kika/Mocker" or lines[-1]["repo"] != "x/uninstally" or "(used)" not in r.stdout:
    fail("--used records Reshelfed and hides the fit: " + r.stdout + r.stderr)
out = run(live, "fits", "Mocker").stdout
if "- uninstally" in out or "- Mole" in out:
    fail("used and hidden fits left out of Mocker: " + out)
if os.path.getmtime(store) != before:
    fail("fits --hide wrote the store")

# 11. Licenses, one rule in four groups (Kika, 29 Nov; review L1-L5).
out = run(live, "fits", "Sipple").stdout
if "- nolicense" in out or "Repos without a clear license are left out of fits." not in out:
    fail("a fit with no clear license is never shown, and the line says so: " + out)
if "license: MIT: permissive" not in out or "Keep its copyright notice" not in out:
    fail("every fit carries its license group: " + out)
out = run(live, "find", "--collector", "oddlicense").stdout
if "reshelf does not know this license" not in out or "author can add" in out:
    fail("an unknown license name is read only, never guessed: " + out)
r = run(live, "used", "oddlicense", "--what", "x", cwd=proj)
if r.returncode == 0 or "must not be copied" not in r.stderr:
    fail("used refuses an unknown license: " + r.stdout + r.stderr)
r = run(live, "used", "Mole", "--what", "x", "--dry-run", cwd=proj)
if r.returncode == 0 or "--compatible" not in r.stderr or "Nothing was recorded" not in r.stderr:
    fail("used stops on share-alike and asks: " + r.stdout + r.stderr)
r = run(live, "used", "Mole", "--what", "x", "--dry-run", "--compatible", cwd=proj)
if r.returncode != 0 or "Dry run" not in r.stdout:
    fail("used goes on for share-alike with --compatible: " + r.stdout + r.stderr)

# 11a. An idea is recorded from any license (no code copied), and the line says so (21 Dec).
r = run(live, "used", "nolicense", "--what", "the menu layout", "--idea", cwd=proj)
ack = open(os.path.join(proj, "ACKNOWLEDGEMENTS.md")).read()
if r.returncode != 0 or "nolicense" not in ack or "idea: the menu layout" not in ack:
    fail("an idea from a repo with no license is recorded: " + r.stdout + r.stderr)
if "its license does not limit it" not in r.stdout or "Keep" in r.stdout.split("Recorded:")[-1].split("A GitHub star")[0]:
    fail("an idea gets no code notice: " + r.stdout)
inbox_lines = [json.loads(l) for l in open(os.path.join(live, "used-inbox.jsonl")) if l.strip()]
if not any(e.get("kind") == "idea" and e["repo"].endswith("/nolicense") for e in inbox_lines):
    fail("the inbox line says idea: " + str(inbox_lines))
r = run(live, "used", "uninstally", "--what", "its look", "--idea", cwd=proj)
if "already thanks" not in r.stdout:
    fail("an idea after code adds no line: " + r.stdout)
r = run(live, "used", "Mole", "--what", "the panel layout", "--idea", cwd=proj)
r = run(live, "used", "Mole", "--what", "the panel code", "--compatible", cwd=proj)
ack = open(os.path.join(proj, "ACKNOWLEDGEMENTS.md")).read()
if "idea: the panel layout" not in ack or "the panel code" not in ack:
    fail("code after an idea gets its own line: " + r.stdout + r.stderr + ack)
r = run(live, "used", "ncrepo", "--what", "x", cwd=proj)
if "record that with --idea" not in r.stderr:
    fail("a refusal points at --idea: " + r.stderr)

# 11b. Limited use (non-commercial, no derivatives) is refused even with --compatible.
r = run(live, "used", "ncrepo", "--what", "x", "--compatible", cwd=proj)
if r.returncode == 0 or "must not be copied" not in r.stderr:
    fail("used refuses a non-commercial repo even with --compatible: " + r.stdout + r.stderr)

# 12. reshelfed: the list, and stars only with --yes (gh is a fake that logs).
fakebin = os.path.join(work, "fakebin")
os.makedirs(fakebin, exist_ok=True)
ghlog = os.path.join(work, "gh.log")
with open(os.path.join(fakebin, "gh"), "w") as fh:
    fh.write('#!/bin/bash\necho "$@" >> "%s"\n[ "$3" = "user/starred/x/uninstally" ] && exit 1\nexit 0\n' % ghlog)
os.chmod(os.path.join(fakebin, "gh"), 0o755)
os.environ["PATH"] = fakebin + os.pathsep + os.environ.get("PATH", "")
os.environ["RESHELF_NO_GITHUB"] = "1"
out = run(live, "reshelfed").stdout
if "Sipple" not in out or "- uninstally" not in out or "license: MIT: permissive" not in out:
    fail("reshelfed lists repos by project with the license: " + out)
rows = json.loads(run(live, "reshelfed", "--json").stdout or "[]")
if not any(r["repo"] == "x/uninstally" and "Sipple" in r["projects"] for r in rows):
    fail("reshelfed --json: " + str(rows))
r = run(live, "reshelfed", "--star", "uninstally")
if r.returncode != 0 or "Dry run: nothing was starred" not in r.stdout or \
        (os.path.exists(ghlog) and "PUT" in open(ghlog).read()):
    fail("no star without --yes: " + r.stdout + r.stderr)
r = run(live, "reshelfed", "--star", "uninstally", "--yes")
if r.returncode != 0 or "PUT user/starred/x/uninstally" not in (open(ghlog).read() if os.path.exists(ghlog) else ""):
    fail("--yes stars with one gh call: " + r.stdout + r.stderr)
r = run(live, "reshelfed", "--star", "notused", "--yes")
if r.returncode == 0 or "Nothing was starred" not in r.stderr:
    fail("a repo that is not Reshelfed is refused: " + r.stdout + r.stderr)

# 13. A failed star is reported and exits non-zero (fake gh fails the PUT).
with open(os.path.join(fakebin, "gh"), "w") as fh:
    fh.write('#!/bin/bash\necho "$@" >> "%s"\n[ "$3" = "PUT" ] && { echo "boom: forbidden" >&2; exit 1; }\nexit 0\n' % ghlog)
r = run(live, "reshelfed", "--star", "uninstally", "--yes")
if r.returncode == 0 or "not starred: boom: forbidden" not in r.stdout or "uninstally: starred" in r.stdout:
    fail("a failed star says not starred and exits non-zero: " + r.stdout + r.stderr)

# 14. A bad line and a half-written last line in both inboxes never crash a
#     read command; the good lines still count.
with open(inbox, "a") as fh:
    fh.write('this is not json\n[1, 2]\n{"repo": 5, "project": null}\n'
             '{"repo": "x/uninstally", "project": "GoodProj"}\n{"repo": "x/uninstally", "project": "Half')
with open(fits_inbox, "a") as fh:
    fh.write('garbage{\n"just a string"\n{"action": "hide", "myRepo": 7, "repo": []}\n'
             '{"action": "hide", "myRepo": "kika/Sipple", "repo": "x/uninstally')
for cmd in (["find", "uninstally"], ["fits", "kika/Sipple"], ["reshelfed"], ["reshelfed", "--json"]):
    r = run(live, *cmd)
    if "Traceback" in r.stderr:
        fail(f"{cmd[0]} survives a bad inbox line: " + r.stderr)
out = run(live, "reshelfed").stdout
if "GoodProj" not in out or "Half" in out:
    fail("good inbox line counts, half line does not: " + out)

print("ShelfScriptFits: all passed" if failures == 0 else f"ShelfScriptFits: {failures} failed")
sys.exit(1 if failures else 0)
