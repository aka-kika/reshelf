#!/usr/bin/env python3
"""Find repos on your reshelf shelf (Top Shelf first) and clone one on approval.

    shelf.py find <terms...>                 Top Shelf matches (step 1)
    shelf.py find --collector <terms...>     The Collector matches (step 2, only if needed)
    shelf.py find --top                      every Top Shelf repo, recently added first
    shelf.py find --ui [terms...]            repos they marked for their UI, Top Shelf first
    shelf.py clone <name-or-github-url>      dry run: shows where it would go + license
    shelf.py clone <name-or-github-url> --yes    actually clone (only after the user said yes)
    shelf.py fits                            the user's own repos under My Repos, with last run
    shelf.py fits <repo>                     the shelf repos that fit one of them, with why
    shelf.py fits --here                     the same for the repo this folder is a clone of
    shelf.py fits <repo> --hide <name> [--hide <name> ...] [--yes]
                                             after checking its fits: hide the ones that do not fit
                                             (dry run without --yes)
    shelf.py fits <repo> --used <name> --what "what you borrowed" [--idea] [--yes]
                                             a fit you used: `used` below, then hidden from the list
    shelf.py used <name-or-github-url> --what "what you borrowed" [--idea] [--project <name>] [--dry-run] [--compatible]
                                             after a shelf repo shaped the work: thank-you line in this
                                             project's ACKNOWLEDGEMENTS.md + "Reshelfed in <project>" in
                                             reshelf. --idea: its idea, no code copied (any license).
                                             Code: no clear license or limited use refused; share-alike
                                             only with --compatible, after the user said their
                                             project's license allows it
    shelf.py reshelfed [--json]              every repo their projects used, by project, with its
                                             license and whether the user starred it on GitHub
    shelf.py reshelfed --star <name> [--star <name> ...] [--yes]
                                             star those on GitHub, ONLY after the user said yes
                                             (dry run without --yes)

Licenses, one rule in four groups (see license_group):
  permissive   (MIT, BSD, Apache 2.0, ISC ...): fine to reuse; keep the notice and license text
  share-alike  (GPL, AGPL, LGPL, MPL ...): read and learn; reuse only in a project under a
               license that allows it
  limited use  (BUSL, SSPL, Elastic, PolyForm, non-commercial, Commons Clause ...): read and
               learn only; reuse needs the author's permission
  no clear license (none, unclear, or a name reshelf does not know): read only, never copy
Cloning to read is fine in every group.

Reads the reshelf app's catalog (live store, or the newest JSON backup) read-only.
Yard Sale is always left out: those repos are on their way out.
`fits` only reads what the app saved the last time fits ran (Find Fits, New Fits or
Analyze All Fits); it
never runs a match itself, and repos the user hid from a list stay out.
Clones exactly like the app does: <clone root>/<Category>/<repo>, falling back to
<owner>-<repo> on a name clash, full clone, git-lfs filters bypassed. A checkout
counts as cloned only with the reshelf marker (.git/reshelf-clone), written when
this script clones. A custom clone folder is never stamped. The app picks the new
clone up the next time its window becomes active.
`used` never writes the app's catalog: it adds a line to ~/reshelf/used-inbox.jsonl,
which the app applies the next time its window is active (or at launch).
`fits --hide` / `--used` do not write it either: they add lines to ~/reshelf/fits-inbox.jsonl,
which the app applies the same way, as its own "Hide from <repo> Fits" (the app backs up
first). `fits` counts those lines as hidden at once, so the next session skips them.
"""
import calendar
import concurrent.futures
import glob
import json
import os
import plistlib
import re
import sqlite3
import subprocess
import sys
import time
from datetime import datetime, timezone

HOME = os.path.expanduser("~")
RESHELF_HOME = os.path.expanduser(os.environ.get("RESHELF_HOME", "~/reshelf"))
STORE = os.path.join(RESHELF_HOME, "catalog.store")
USED_INBOX = os.path.join(RESHELF_HOME, "used-inbox.jsonl")
FITS_INBOX = os.path.join(RESHELF_HOME, "fits-inbox.jsonl")
# Core Data / SwiftData timestamps count seconds from 2001-01-01 UTC.
APPLE_EPOCH = 978307200


def clone_root():
    # RESHELF_CLONE_ROOT is for tests: it keeps the app's setting out of it.
    if os.environ.get("RESHELF_CLONE_ROOT"):
        return os.path.expanduser(os.environ["RESHELF_CLONE_ROOT"])
    try:
        out = subprocess.run(
            ["defaults", "read", "com.kika.opensourceshelf", "reshelf.cloneRootPath"],
            capture_output=True, text=True).stdout.strip()
    except OSError:
        out = ""
    return os.path.expanduser(out or os.path.join(RESHELF_HOME, "repos"))


# --- catalog -------------------------------------------------------------------

def _archived_strings(blob):
    """SwiftData stores [String] as an NSKeyedArchiver plist."""
    if not blob:
        return []
    try:
        v = plistlib.loads(blob)
    except Exception:
        return []
    if isinstance(v, list):
        return [x for x in v if isinstance(x, str)]
    objs = v.get("$objects", []) if isinstance(v, dict) else []
    return [x for x in objs[1:] if isinstance(x, str)]


def _newest_backup():
    """(path, data) of the newest backup that parses, newest first; a broken
    file is skipped. (None, None) when there is none; "unreadable" when every
    one is broken."""
    backups = sorted(glob.glob(os.path.join(RESHELF_HOME, "backups", "catalog-*.json")),
                     key=os.path.getmtime, reverse=True)
    for path in backups:
        try:
            with open(path, encoding="utf-8") as fh:
                return path, json.load(fh)
        except (OSError, ValueError):
            continue
    return ("unreadable" if backups else None), None


def load_catalog():
    if os.path.exists(STORE):
        try:
            db = sqlite3.connect(f"file:{STORE}?mode=ro", uri=True)
            db.row_factory = sqlite3.Row
            cols = {r[1] for r in db.execute("PRAGMA table_info(ZTOOLPROJECT)")}
            added = "ZADDEDDATE" if "ZADDEDDATE" in cols else "0"
            updated = "ZLASTUPDATEDDATE" if "ZLASTUPDATEDDATE" in cols else "NULL"
            likes = "ZLIKESUI" if "ZLIKESUI" in cols else "0"
            used = "ZUSEDIN" if "ZUSEDIN" in cols else "NULL"
            rows = db.execute(f"""SELECT ZNAME, ZSHORTDESCRIPTION, ZLONGDESCRIPTION, ZGITHUBURL,
                ZCATEGORY, ZSTATUSRAW, ZLICENSE, ZSTARS, ZNOTES, ZPERSONALNOTE, ZTAGS, ZUSECASES,
                {added} AS ADDED, {updated} AS UPDATED, {likes} AS LIKESUI, {used} AS USEDIN
                FROM ZTOOLPROJECT""").fetchall()
            return "live catalog", _with_pending_used([dict(
                name=r["ZNAME"] or "", short=r["ZSHORTDESCRIPTION"] or "",
                long=r["ZLONGDESCRIPTION"] or "", url=r["ZGITHUBURL"] or "",
                category=r["ZCATEGORY"] or "", status=r["ZSTATUSRAW"] or "collector",
                license=r["ZLICENSE"] or "", stars=r["ZSTARS"] or "",
                notes=r["ZNOTES"] or "", personal=r["ZPERSONALNOTE"] or "",
                tags=_archived_strings(r["ZTAGS"]), usecases=_archived_strings(r["ZUSECASES"]),
                added=float(r["ADDED"] or 0) + APPLE_EPOCH,
                updated=_apple_time(r["UPDATED"]), likes_ui=bool(r["LIKESUI"]),
                used_in=_archived_strings(r["USEDIN"])) for r in rows])
        except sqlite3.Error:
            pass
    path, data = _newest_backup()
    if path is None:
        sys.exit("No reshelf catalog found. Open the reshelf app once so it writes one.")
    if data is None:
        sys.exit("No readable reshelf catalog: the store did not open and no backup in "
                 f"{os.path.join(RESHELF_HOME, 'backups')} parses. Open the reshelf app once.")
    rows = data.get("projects", []) if isinstance(data, dict) else data
    if not isinstance(rows, list):
        rows = []
    return f"backup {os.path.basename(path)}", _with_pending_used([dict(
        name=p.get("name", ""), short=p.get("shortDescription", ""),
        long=p.get("longDescription", ""), url=p.get("githubURL", ""),
        category=p.get("category", ""), status=p.get("status", "collector"),
        license=p.get("license", ""), stars=p.get("stars", ""), notes=p.get("notes", ""),
        personal=p.get("personalNote", "") or "", tags=p.get("tags", []),
        usecases=p.get("useCases", []), added=_iso_seconds(p.get("addedDate")),
        updated=_iso_seconds(p.get("lastUpdatedDate")) or None,
        likes_ui=bool(p.get("likesUI")), used_in=list(p.get("usedIn") or [])) for p in rows])


def _inbox_entries(path):
    """The good lines of an inbox file: JSON objects only, read up to the last
    newline (a half-written last line waits for the app). Never raises."""
    try:
        with open(path, "rb") as fh:
            data = fh.read()
    except OSError:
        return []
    data = data[:data.rfind(b"\n") + 1]
    out = []
    for line in data.decode("utf-8", errors="replace").splitlines():
        try:
            e = json.loads(line)
        except ValueError:
            continue
        if isinstance(e, dict):
            out.append(e)
    return out


def _pending_used():
    """Lines `used` wrote that the app has not applied yet (it reads them when
    its window is next active): {owner/repo lowercased: [project, ...]}."""
    pending = {}
    for e in _inbox_entries(USED_INBOX):
        repo, project = e.get("repo"), e.get("project")
        if not isinstance(repo, str) or not isinstance(project, str):
            continue
        o = owner_repo("github.com/" + repo) or owner_repo(repo)
        if o and project:
            pending.setdefault(f"{o[0]}/{o[1]}".lower(), []).append(project)
    return pending


def _with_pending_used(catalog):
    pending = _pending_used()
    if pending:
        for p in catalog:
            o = owner_repo(p["url"])
            for project in pending.get(f"{o[0]}/{o[1]}".lower() if o else "", []):
                if project.lower() not in (u.lower() for u in p["used_in"]):
                    p["used_in"] = p["used_in"] + [project]
    return catalog


UI_LINE = "UI: you like its UI - study its look first; its code can still be used"


NOTE_MAX = 400


def note_line(text):
    """The user's own note ("Why I Saved This") on one line, so an agent sees why
    they kept the repo. Read only: agents never write it."""
    flat = " ".join((text or "").split())
    if not flat:
        return None
    return "note: " + (flat if len(flat) <= NOTE_MAX else flat[:NOTE_MAX - 1].rstrip() + "…")


def mark_lines(p):
    """The user's note, the UI mark and where its code was used, for find and fits."""
    lines = []
    note = note_line(p.get("personal"))
    if note:
        lines.append(note)
    if p.get("likes_ui"):
        lines.append(UI_LINE)
    if p.get("used_in"):
        lines.append("reshelfed in: " + ", ".join(p["used_in"]))
    return lines


def _iso_seconds(text):
    """Backup dates are ISO 8601 ("2026-06-23T04:03:49Z"); unknown sorts last."""
    try:
        return datetime.fromisoformat((text or "").replace("Z", "+00:00")).timestamp()
    except ValueError:
        return 0.0


def _github_name(value):
    """Same rule as the app (GitHubRepositoryURL): GitHub's own characters,
    never "." or "..", which would point a clone at its parent folder."""
    return value not in (".", "..") and re.fullmatch(r"[A-Za-z0-9._-]+", value) is not None


def owner_repo(url):
    m = re.search(r"github\.com[/:]([^/\s]+)/([^/\s#?]+)", url or "", flags=re.I)
    if not m:
        return None
    owner, repo = m.group(1), re.sub(r"\.git$", "", m.group(2), flags=re.I)
    if not (_github_name(owner) and _github_name(repo)):
        return None
    return owner, repo


MARKER_NAME = "reshelf-clone"


def marker_path(clone_dir):
    return os.path.join(clone_dir, ".git", MARKER_NAME)


def has_marker(clone_dir):
    return os.path.isfile(marker_path(clone_dir))


def write_marker(clone_dir):
    """Marks a clone this script just made. No-op when .git is not a directory."""
    git_dir = os.path.join(clone_dir, ".git")
    if not os.path.isdir(git_dir) or os.path.exists(marker_path(clone_dir)):
        return
    with open(marker_path(clone_dir), "w") as handle:
        handle.write("reshelf\n")


def _layout_name(folder_name, owner, repo):
    name = folder_name.lower()
    return name == repo.lower() or name == f"{owner}-{repo}".lower()


def _stamps_legacy(root):
    """The default clone folder predates the marker. A custom folder, and the
    RESHELF_CLONE_ROOT test override, must never be stamped."""
    if os.environ.get("RESHELF_CLONE_ROOT"):
        return False
    default = os.path.normpath(os.path.join(RESHELF_HOME, "repos"))
    return os.path.normpath(root) == default


def origin_slug(config_text):
    """(owner, repo) from the origin remote's url in a .git/config, else None.
    Same rule as the app: another remote or a comment naming github.com must
    not decide which repo the folder is."""
    in_origin = False
    for raw in config_text.splitlines():
        line = raw.strip()
        if line.startswith("["):
            in_origin = line.lower() == '[remote "origin"]'
            continue
        if not in_origin or not line.lower().startswith("url") or "=" not in line:
            continue
        url = line.split("=", 1)[1].strip()
        m = re.search(r"github\.com[/:]([^/\s]+)/([^/\s]+?)(?:\.git)?/?$", url, re.I)
        return (m.group(1), m.group(2)) if m else None
    return None


def clone_index(root):
    """owner/repo (lowercased) -> clone folder, only for clones reshelf marked."""
    index = {}
    stamp = _stamps_legacy(root)
    for cfg in glob.glob(os.path.join(root, "*", "*", ".git", "config")):
        try:
            text = open(cfg, errors="ignore").read()
        except OSError:
            continue
        found = origin_slug(text)
        if not found:
            continue
        owner, repo = found
        clone_dir = os.path.dirname(os.path.dirname(cfg))
        if not has_marker(clone_dir):
            if not (stamp and _layout_name(os.path.basename(clone_dir), owner, repo)):
                continue
            write_marker(clone_dir)
            if not has_marker(clone_dir):
                continue
        slug = f"{owner}/{repo}".lower()
        if slug not in index:
            index[slug] = clone_dir
    return index


def clone_path(p, index):
    o = owner_repo(p["url"])
    return index.get(f"{o[0]}/{o[1]}".lower()) if o else None


# --- license -------------------------------------------------------------------

# One table with the app (OpenSourceShelf/Services/LicenseTable.swift and
# LicenseGroup.swift): the same words, the same steps, the same groups.
# Tests/LicenseAgree runs both over one list of names.
_CHOICE_RANK = {"permissive": 0, "publicDomain": 0, "weakCopyleft": 1, "strongCopyleft": 2,
                "restricted": 3, "noLicense": 4, "unknown": 4}
_STRICT_GROUP = {"permissive": "permissive", "publicDomain": "permissive",
                 "weakCopyleft": "share-alike", "strongCopyleft": "share-alike",
                 "restricted": "limited use", "noLicense": "no clear license",
                 "unknown": "no clear license"}
_INFO = {"mit": "permissive", "apache": "permissive", "bsd": "permissive", "isc": "permissive",
         "zlib": "permissive", "boost": "permissive", "postgresql": "permissive",
         "wtfpl": "permissive", "ccBy": "permissive", "publicDomain": "publicDomain",
         "mpl": "weakCopyleft", "lgpl": "weakCopyleft", "epl": "weakCopyleft",
         "ccBySA": "weakCopyleft", "gpl": "strongCopyleft", "agpl": "strongCopyleft",
         "eupl": "strongCopyleft", "busl": "restricted", "sspl": "restricted"}
_BY_ID = {"mit": "mit", "expat": "mit", "x11": "mit", "apache": "apache", "bsd": "bsd",
          "0bsd": "bsd", "ncsa": "bsd", "isc": "isc", "zlib": "zlib", "gpl": "gpl", "agpl": "agpl",
          "lgpl": "lgpl", "mpl": "mpl", "epl": "epl", "eupl": "eupl", "busl": "busl",
          "boost": "boost", "postgresql": "postgresql", "wtfpl": "wtfpl",
          "unlicense": "publicDomain", "cc0": "publicDomain", "sspl": "sspl", "elastic": "sspl",
          "polyform": "sspl"}
_BY_NAME = {"general public": "gpl", "gpl": "gpl", "affero general public": "agpl",
            "lesser general public": "lgpl", "library general public": "lgpl",
            "mozilla public": "mpl", "eclipse public": "epl", "european union public": "eupl",
            "boost software": "boost", "business source": "busl", "apache software": "apache",
            "public domain": "publicDomain", "creative commons zero": "publicDomain",
            "cc by": "ccBy", "creative commons attribution": "ccBy", "cc by sa": "ccBySA",
            "creative commons attribution sharealike": "ccBySA", "server side public": "sspl",
            "elastic": "sspl"}
_LIMITING = {"nc", "nd", "noncommercial", "noderivatives", "sspl", "elastic", "polyform",
             "proprietary"}
_FILLER = {"the", "license", "licence", "version", "only", "or", "later", "and", "any", "gnu",
           "international", "universal"}


def _key_words(k):
    """The app's LicenseInfo.keyWords: lowercased words without versions and filler."""
    out = []
    for word in re.split(r"[^\w.+]|_", k):
        word = word.strip(".+")
        if not word or word in _FILLER:
            continue
        if word in _BY_ID:
            out.append(word)
            continue
        if re.fullmatch(r"v?\d+(\.\d+)*[a-z]?", word):
            continue
        m = re.search(r"v?\d+(\.\d+)*$", word)
        if m and word[:m.start()] in _BY_ID:
            out.append(word[:m.start()])
            continue
        out.append(word)
    return out


def _strictness(raw):
    """The app's LicenseInfo.lookup, as a strictness name."""
    k = (raw or "").strip().lower()
    if k in ("", "none") or k in ("noassertion", "other"):
        return "noLicense"
    # A choice of licenses ("MIT OR GPL-3.0"): the least strict one names it, in
    # any order. "or later" and "or any later version" are not a choice.
    choices = [c.strip("() ") for c in re.split(r"\s+or\s+(?!later\b|any\b)", k)]
    choices = [c for c in choices if c]
    if len(choices) > 1:
        return min((_strictness(c) for c in choices), key=_CHOICE_RANK.get)
    tokens = set(t for t in re.split(r"[^\w]|_", k) if t)
    if tokens & _LIMITING or ("commons" in tokens and "clause" in tokens):
        return "restricted"
    if "and" in tokens and " and " in k and "general" not in k:
        return "unknown"
    if re.match(r"^bsl[ -]?1\.0", k):
        return "permissive"
    if re.match(r"^bsl[ -]?1\.1", k):
        return "restricted"
    words = _key_words(k)
    if " ".join(words) in _BY_NAME:
        return _INFO[_BY_NAME[" ".join(words)]]
    if words[:2] == ["do", "what"]:
        return "permissive"
    if words and words[0] in _BY_ID:
        return _INFO[_BY_ID[words[0]]]
    return "unknown"


def is_missing(raw):
    return (raw or "").strip().lower() in ("", "none")


def license_group(raw):
    """"permissive", "share-alike", "limited use" or "no clear license" (the app's
    LicenseGroup). A license reshelf does not know is never guessed: no clear license."""
    return _STRICT_GROUP[_strictness(raw)]


def license_note(raw):
    """One plain line: the license, its group, and what it lets the user do. The
    app's LicenseGroup.cloneLine words, with a short note added for GPL, AGPL and
    Apache."""
    k = (raw or "").strip().lower()
    group = license_group(raw)
    if is_missing(raw):
        return "No license: Read only. Don't copy its code; the author can add a license"
    if group == "no clear license":
        shown = "Unclear license" if k in ("noassertion", "other") else raw
        return f"{shown}: reshelf does not know this license. Read its LICENSE file; until then, read only"
    if group == "limited use":
        return f"{raw}: limited use. Read and learn only. Its license limits use; reuse needs the author's permission"
    if group == "share-alike":
        extra = ""
        if "agpl" in k or "affero" in k:
            extra = " (for AGPL the whole project under it, even for a web service)"
        elif ("gpl" in k or "general public" in k) and "lgpl" not in k and "lesser" not in k:
            extra = " (for GPL the whole project under it)"
        return (f"{raw}: share-alike. Read and learn. Its code goes only into a project under a "
                f"license that allows it{extra}")
    note = f"{raw}: permissive. Fine to reuse. Keep its copyright notice and license text with the code"
    if "apache" in k:
        note += ", and its NOTICE file and a note of what you changed"
    return note


# --- find ----------------------------------------------------------------------

def match_score(p, terms):
    if not terms:
        return 1
    name = p["name"].lower()
    tags = " ".join(p["tags"]).lower()
    text = " ".join([p["short"], p["long"], p["category"], p["notes"],
                     p["personal"], " ".join(p["usecases"])]).lower()
    score = 0
    for t in terms:
        t = t.lower()
        if t in name:
            score += 4
        if t in tags or t == p["category"].lower():
            score += 3
        if t in text:
            score += 1
    return score


def cmd_find(args):
    collector = "--collector" in args
    list_top = "--top" in args
    # --ui: the repos the user marked for their look (the brush in the app),
    # Top Shelf and The Collector, with or without terms. For design work.
    ui_only = "--ui" in args
    terms = [a for a in args if not a.startswith("--")]
    if not terms and not list_top and not ui_only:
        sys.exit("Give search terms, or --top to list the whole Top Shelf, or --ui for the repos marked for their UI.")
    source, catalog = load_catalog()
    root = clone_root()
    index = clone_index(root)
    status = "collector" if collector else "topShelf"
    hits = []
    for p in catalog:
        if ui_only:
            if not p.get("likes_ui") or p["status"] not in ("topShelf", "collector"):
                continue
        elif p["status"] != status:
            continue
        s = match_score(p, terms) if terms else 1
        if ui_only and s > 0 and p["status"] == "topShelf":
            s += 1000  # Top Shelf first, as everywhere
        if s > 0:
            path = clone_path(p, index)
            hits.append((s, p["added"], path is not None, p, path))
    # Best match first; among equal matches, the most recently added.
    hits.sort(key=lambda h: (h[0], h[1], h[2]), reverse=True)

    label = "Marked for their UI" if ui_only else ("The Collector" if collector else "Top Shelf")
    print(f"{label}: {len(hits)} match(es)   (source: {source}, clones: {root})\n")
    for s, added, is_cloned, p, path in hits[:25]:
        day = datetime.fromtimestamp(added, timezone.utc).strftime("%Y-%m-%d") if added > APPLE_EPOCH else "?"
        where = ({"topShelf": "Top Shelf", "collector": "The Collector"}[p["status"]] + " · ") if ui_only else ""
        print(f"- {p['name']}  [{where}{p['category'] or 'no category'}]  added {day}  "
              f"{'CLONED' if is_cloned else 'not cloned'}")
        if p["short"]:
            print(f"    {p['short'][:140]}")
        print(f"    {path if path else p['url']}")
        print(f"    license: {license_note(p['license'])}")
        if p["tags"]:
            print(f"    tags: {', '.join(p['tags'][:8])}")
        for line in mark_lines(p):
            print(f"    {line}")
    if len(hits) > 25:
        print(f"\n({len(hits) - 25} more; narrow the terms)")
    if ui_only:
        print("\nStudy their look first (screenshots, view code); the license group still decides what code can be copied.")
    elif not collector:
        print("\nNothing that fits? Next step: shelf.py find --collector <terms>")


# --- fits (Project fits, saved by the app) ------------------------------------

def _apple_time(value):
    return float(value) + APPLE_EPOCH if value is not None else None


def load_my_repos():
    """The user's repos under My Repos with their saved fits, from the live store
    (tables ZMYREPO, ZREPOFIT) or the newest JSON backup (`myRepos`)."""
    if os.path.exists(STORE):
        try:
            db = sqlite3.connect(f"file:{STORE}?mode=ro", uri=True)
            db.row_factory = sqlite3.Row
            tables = {r[0] for r in db.execute("SELECT name FROM sqlite_master WHERE type='table'")}
            if "ZMYREPO" in tables and "ZREPOFIT" in tables:
                repos = []
                cols = {c[1] for c in db.execute("PRAGMA table_info(ZMYREPO)")}
                language = "ZLANGUAGE" if "ZLANGUAGE" in cols else "''"
                own = "ZFITSETTINGSJSON" if "ZFITSETTINGSJSON" in cols else "''"
                fit_cols = {c[1] for c in db.execute("PRAGMA table_info(ZREPOFIT)")}
                kept = "ZISPINNED" if "ZISPINNED" in fit_cols else "0"
                score = "ZSCORE" if "ZSCORE" in fit_cols else "0"
                signature = "ZRUNSIGNATURE" if "ZRUNSIGNATURE" in cols else "''"
                bumped = "ZISBUMPED" if "ZISBUMPED" in fit_cols else "0"
                for r in db.execute(f"""SELECT ZID, ZFULLNAME, ZGITHUBURL, ZSUMMARY, ZLASTRUNAT,
                                       ZLASTRUNNOTE, ZSORTINDEX, {language} AS LANGUAGE, {own} AS OWNFILTER,
                                       {signature} AS SIGNATURE
                                       FROM ZMYREPO ORDER BY ZSORTINDEX, ZFULLNAME"""):
                    fits = [dict(key=f["ZREPOKEY"] or "", rank=f["ZRANK"] or 0, why=f["ZWHY"] or "",
                                 new=bool(f["ZISNEW"]), hidden=bool(f["ZISHIDDEN"]),
                                 kept=bool(f["KEPT"]), made_room=bool(f["BUMPED"]),
                                 score=float(f["SCORE"] or 0))
                            for f in db.execute(f"""SELECT ZREPOKEY, ZRANK, ZWHY, ZISNEW, ZISHIDDEN,
                                                    {kept} AS KEPT, {bumped} AS BUMPED, {score} AS SCORE
                                                    FROM ZREPOFIT WHERE ZMYREPOID = ? ORDER BY ZRANK""",
                                                (r["ZID"],))]
                    repos.append(dict(full=r["ZFULLNAME"] or "", url=r["ZGITHUBURL"] or "",
                                      summary=r["ZSUMMARY"] or "", last=_apple_time(r["ZLASTRUNAT"]),
                                      note=r["ZLASTRUNNOTE"] or "", language=r["LANGUAGE"] or "",
                                      own_filter=r["OWNFILTER"] or "", fits=fits,
                                      signature=r["SIGNATURE"] or ""))
                return "live catalog", _with_pending_hides(repos)
            if "ZTOOLPROJECT" in tables:
                return "live catalog", []
        except sqlite3.Error:
            pass
    path, data = _newest_backup()
    if data is None:
        return "no catalog", []
    rows = data.get("myRepos", []) if isinstance(data, dict) else []
    repos = []
    for r in sorted(rows, key=lambda r: (r.get("sortIndex", 0), r.get("fullName", ""))):
        last = r.get("lastRunAt")
        repos.append(dict(
            full=r.get("fullName", ""), url=r.get("githubURL", ""), summary=r.get("summary", ""),
            last=_iso_seconds(last) if last else None, note=r.get("lastRunNote", ""),
            language=r.get("language") or "", own_filter=r.get("fitSettings") or "",
            fits=[dict(key=f.get("repo", ""), rank=f.get("rank", 0), why=f.get("why", ""),
                       new=bool(f.get("isNew")), hidden=bool(f.get("isHidden")),
                       kept=bool(f.get("isPinned")), made_room=bool(f.get("isBumped")),
                       score=float(f.get("score") or 0))
                  for f in sorted(r.get("fits", []), key=lambda f: f.get("rank", 0))]))
    return f"backup {os.path.basename(path)}", _with_pending_hides(repos)


def _pending_hides():
    """Hides `fits --hide` queued that the app has not applied yet:
    {the user's repo owner/name lowercased: {shelf repo key, ...}}."""
    pending = {}
    for e in _inbox_entries(FITS_INBOX):
        if e.get("action", "hide") != "hide":
            continue
        if not isinstance(e.get("myRepo"), str) or not isinstance(e.get("repo"), str):
            continue
        mine, repo = e["myRepo"].strip().lower(), e["repo"].strip().lower()
        if mine and repo:
            pending.setdefault(mine, set()).add(repo)
    return pending


def _with_pending_hides(repos):
    pending = _pending_hides()
    for r in repos:
        keys = pending.get(r["full"].lower(), set())
        for f in r["fits"]:
            if f["key"].lower() in keys and not f["hidden"]:
                f["hidden"] = f["queued"] = True
    return repos


def _origin_of_cwd():
    try:
        out = subprocess.run(["git", "remote", "get-url", "origin"], capture_output=True,
                             text=True, cwd=os.getcwd()).stdout.strip()
    except OSError:
        return None
    return owner_repo(out) if out else None


def _day_time(ts):
    return datetime.fromtimestamp(ts).strftime("%Y-%m-%d %H:%M") if ts else "never"


def _catalog_by_key():
    _, catalog = load_catalog()
    by_key = {}
    for p in catalog:
        o = owner_repo(p["url"])
        if o:
            by_key[f"{o[0]}/{o[1]}".lower()] = p
    return by_key


def _fit_filters():
    """The user's Settings > Fits filters in the app (same for every repo).
    RESHELF_FITS_FILTERS (JSON) is for tests: it keeps the app's settings out."""
    keys = {"sameLanguage": "reshelf.fits.sameLanguage", "updated": "reshelf.fits.updated",
            "hideGPL": "reshelf.fits.hideGPL", "hideArchived": "reshelf.fits.hideArchived",
            "limit": "reshelf.fits.limit"}
    if os.environ.get("RESHELF_FITS_FILTERS"):
        raw = json.loads(os.environ["RESHELF_FITS_FILTERS"])
    else:
        raw = {}
        for name, key in keys.items():
            try:
                raw[name] = subprocess.run(["defaults", "read", "com.kika.opensourceshelf", key],
                                           capture_output=True, text=True).stdout.strip()
            except OSError:
                raw[name] = ""
    on = lambda v: str(v).lower() in ("1", "true", "yes")
    return _filter_dict(on(raw.get("sameLanguage")), str(raw.get("updated", "")), on(raw.get("hideGPL")),
                        on(raw.get("hideArchived")), raw.get("limit"))


LIMITS = (10, 15, 20, 25)


def _filter_dict(same_language, updated, hide_gpl, hide_archived, limit):
    months = {"lastYear": 12, "sixMonths": 6, "threeMonths": 3}.get(updated)
    try:
        limit = int(limit)
    except (TypeError, ValueError):
        limit = 15
    return dict(same_language=bool(same_language), months=months, hide_gpl=bool(hide_gpl),
                hide_archived=bool(hide_archived), limit=limit if limit in LIMITS else 15)


def _own_filter(repo):
    """A repo's own filter (right-click > Filter in the app), or None."""
    try:
        data = json.loads(repo.get("own_filter") or "")
    except ValueError:
        return None
    if not isinstance(data, dict):
        return None
    f = data.get("filters") or {}
    return _filter_dict(f.get("sameLanguage"), str(f.get("updated", "")), f.get("hideStrongCopyleft"),
                        f.get("hideArchived"), data.get("limit"))


def _filter_summary(f):
    parts = []
    if f["same_language"]:
        parts.append("same language only")
    if f["months"]:
        parts.append("updated in the last year" if f["months"] == 12 else f"updated in the last {f['months']} months")
    if f["hide_gpl"]:
        parts.append("no GPL or AGPL")
    if f["hide_archived"]:
        parts.append("no archived repos")
    return (", ".join(parts) or "no filters") + f", at most {f['limit']}"


def _repo_facts():
    """Language, archived flag, last push and licence per owner/repo, from the
    app's GitHub metadata store (read-only). Empty when it is not there."""
    path = os.path.join(RESHELF_HOME, "database", "opensource-shelf.sqlite")
    if not os.path.exists(path):
        return {}
    try:
        db = sqlite3.connect(f"file:{path}?mode=ro", uri=True)
        rows = db.execute("""SELECT lower(r.full_name), m.primary_language, m.archived, m.pushed_at,
                             m.license_spdx FROM repositories r
                             JOIN repository_metadata m ON m.repository_id = r.id""").fetchall()
    except sqlite3.Error:
        return {}
    return {k: dict(language=lang or "", archived=bool(arch), pushed=_iso_seconds(pushed) or None,
                    license=lic or "") for k, lang, arch, pushed, lic in rows}


def _passes(filters, repo, p, facts):
    """The app's FitFilters.allows, for one catalog row."""
    f = facts.get(p["key"], {})
    if filters["same_language"] and repo.get("language") and \
            (f.get("language") or "").lower() != repo["language"].lower():
        return False
    if filters["hide_archived"] and f.get("archived"):
        return False
    lic = (p["license"] or f.get("license") or "").upper()
    # Always, not a setting (Kika, 29 Nov): no clear license is never a fit.
    if license_group(lic) == "no clear license":
        return False
    if filters["hide_gpl"] and "GPL" in lic and "LGPL" not in lic:
        return False
    if filters["months"]:
        when = p.get("updated") or f.get("pushed")
        if not when or when < _months_ago(filters["months"]):
            return False
    return True


def _months_ago(months, now=None):
    """The app's cutoff: the same day `months` calendar months back, local time,
    clamped to the month's last day (31 Aug less 6 months is 28 or 29 Feb)."""
    d = datetime.fromtimestamp(time.time() if now is None else now)
    y, m = d.year, d.month - months
    while m <= 0:
        m += 12
        y -= 1
    day = min(d.day, calendar.monthrange(y, m)[1])
    return d.replace(year=y, month=m, day=day).timestamp()


# The app's FitScorer.version: a list saved by an older scoring ranks GPL and
# AGPL lower when shown (FitScorer.reorderedForCopyleft).
FIT_VERSION = 3
_COPYLEFT_DROP = 0.7


def _strong_copyleft(lic):
    up = (lic or "").upper()
    return "GPL" in up and "LGPL" not in up


def _reordered_for_copyleft(repo, shown):
    """The app's order for a list from an older scoring version: GPL and AGPL
    scores times 0.7, stable, only when every fit has a saved score."""
    sig = repo.get("signature") or ""
    if not sig or sig.startswith(f"v{FIT_VERSION} "):
        return shown
    if not any(_strong_copyleft(p["license"]) for _, p in shown) or \
            not all((f.get("score") or 0) > 0 for f, _ in shown):
        return shown
    def key(item):
        i, (f, p) = item
        return (-(f["score"] * (_COPYLEFT_DROP if _strong_copyleft(p["license"]) else 1)), i)
    return [pair for _, pair in sorted(enumerate(shown), key=key)]


def _shown_fits(repo, by_key, filters=None, facts=None):
    """(fit, catalog row) pairs shown for a repo, best fit first (the app lists
    them by fit, whichever shelf), and how many the Fits filters leave out.
    Hidden by the user, gone from the catalog, or since moved to Yard Sale: out."""
    shown, filtered = [], 0
    for f in sorted(repo["fits"], key=lambda f: f["rank"]):
        p = by_key.get(f["key"])
        if f["hidden"] or f.get("made_room") or not p or p["status"] not in ("topShelf", "collector"):
            continue
        # Never a fit, and not the user's filter's doing: not counted as "left out by the filter".
        if license_group(p["license"] or (facts or {}).get(f["key"], {}).get("license", "")) == "no clear license":
            continue
        if filters and not _passes(filters, repo, dict(p, key=f["key"]), facts or {}):
            filtered += 1
            continue
        shown.append((f, p))
    shown = _reordered_for_copyleft(repo, shown)
    if filters and len(shown) > filters["limit"]:
        filtered += len(shown) - filters["limit"]
        shown = shown[:filters["limit"]]
    return shown, filtered


def _fits_args(args):
    """(here, wanted, hides, used, what, project, yes, compatible, idea) from the fits arguments."""
    here, yes, hides, used, what, project, rest = False, False, [], [], "", "", []
    compatible, idea = False, False
    i = 0
    while i < len(args):
        a = args[i]
        value = args[i + 1] if i + 1 < len(args) else None
        if a in ("--hide", "--used", "--what", "--project"):
            if value is None or value.startswith("--"):
                sys.exit(f"{a} needs a value.")
            {"--hide": hides, "--used": used}.get(a, []).append(value)
            if a == "--what":
                what = value
            elif a == "--project":
                project = value
            i += 2
            continue
        if a == "--here":
            here = True
        elif a == "--yes":
            yes = True
        elif a == "--compatible":
            compatible = True
        elif a == "--idea":
            idea = True
        elif a.startswith("--"):
            sys.exit(f"Unknown option {a}.")
        else:
            rest.append(a)
        i += 1
    return here, " ".join(rest).strip(), hides, used, what, project, yes, compatible, idea


def cmd_fits(args):
    here, wanted, hides, used_names, what, project, yes, compatible, idea = _fits_args(args)
    if (hides or used_names) and not (wanted or here):
        sys.exit("Say which of their repos: shelf.py fits <repo> --hide <name> (or --here).")
    if used_names and not what.strip():
        sys.exit('--used needs --what "what you borrowed".')
    source, repos = load_my_repos()
    if not repos:
        # Also what an older reshelf (no My Repos tables yet) gives.
        print(f"No My Repos yet   (source: {source}).\n"
              "The user adds their own repos in reshelf (the + next to My Repos) and runs "
              "Find Fits there. Nothing to read until then; do not run a match yourself.")
        return
    if not here and not wanted:
        print(f"My Repos: {len(repos)}   (source: {source})\n")
        by_key = _catalog_by_key()
        main, facts = _fit_filters(), _repo_facts()
        for r in repos:
            own = _own_filter(r)
            shown, _ = _shown_fits(r, by_key, own or main, facts)
            print(f"- {r['full']}   last run {_day_time(r['last'])}   {len(shown)} fit(s)"
                  f"{'   own filter' if own else ''}")
            if r["summary"]:
                print(f"    {r['summary'][:140]}")
        print("\nNext: shelf.py fits <repo>   (or --here inside a clone of one of them)")
        return

    if here:
        o = _origin_of_cwd()
        if not o:
            sys.exit("This folder is not a git clone with a GitHub origin.")
        key = f"{o[0]}/{o[1]}".lower()
        repo = next((r for r in repos if r["full"].lower() == key), None)
        if not repo:
            sys.exit(f"{o[0]}/{o[1]} is not under My Repos. The user can add it in reshelf "
                     "(the + next to My Repos).")
    else:
        w = wanted.lower()
        o = owner_repo(wanted)
        repo = next((r for r in repos if r["full"].lower() == w
                     or r["full"].split("/")[-1].lower() == w
                     or (o and r["full"].lower() == f"{o[0]}/{o[1]}".lower())), None)
        if not repo:
            names = ", ".join(r["full"].split("/")[-1] for r in repos) or "none yet"
            sys.exit(f"'{wanted}' is not under My Repos (there: {names}).")

    name = repo["full"].split("/")[-1]
    if hides or used_names:
        _hide_fits(repo, hides, used_names, what, project, yes, compatible, idea)
        return
    if repo["last"] is None:
        print(f"{name}: Find Fits has not run yet. It runs only when the user asks, in the "
              "reshelf app (right-click the repo, Find Fits). Do not run a match yourself.")
        return

    by_key = _catalog_by_key()
    index = clone_index(clone_root())
    hidden = sum(1 for f in repo["fits"] if f["hidden"])
    own = _own_filter(repo)
    used = own or _fit_filters()
    shown, filtered = _shown_fits(repo, by_key, used, _repo_facts())

    print(f"Fits for {repo['full']}: {len(shown)}, best fit first   last run {_day_time(repo['last'])}"
          f"   (source: {source})")
    print(f"  filter: {'its own' if own else 'the main one (Settings > Fits)'}: {_filter_summary(used)}")
    print("  Repos without a clear license are left out of fits.")
    if repo["note"]:
        print(f"  note: {repo['note']}")
    if not shown:
        print("\nNothing on the shelf fit it on the last run.")
    else:
        print()
    shelf_names = {"topShelf": "Top Shelf", "collector": "The Collector"}
    for f, p in shown:
        path = clone_path(p, index)
        here_used = name.lower() in (u.lower() for u in p.get("used_in", []))
        print(f"- {p['name']}  [{shelf_names[p['status']]} · {p['category'] or 'no category'}]  "
              f"{'CLONED' if path else 'not cloned'}{'  NEW since the run before' if f['new'] else ''}"
              f"{'  KEPT by the user' if f.get('kept') else ''}"
              f"{f'  ALREADY USED in {name}' if here_used else ''}")
        if f["why"]:
            print(f"    why: {f['why'][:200]}")
        print(f"    {path if path else p['url']}")
        print(f"    license: {license_note(p['license'])}")
        for line in mark_lines(p):
            print(f"    {line}")
    room = [by_key[f["key"]]["name"] for f in repo["fits"]
            if f.get("made_room") and not f["hidden"] and f["key"] in by_key]
    if room:
        print(f"\n({len(room)} older fit(s) made room in the last run, not listed: {', '.join(room)})")
    if hidden:
        queued = sum(1 for f in repo["fits"] if f.get("queued"))
        print(f"\n({hidden} hidden by the user from this list; not shown)" if not queued else
              f"\n({hidden} hidden from this list, {queued} of them by agents (waiting for the app); not shown)")
    if filtered:
        print(f"({filtered} left out by the Fits filter above; not shown)")
    print("\nSaved by the app the last time fits ran for this repo (New Fits or Analyze All Fits); "
          "not refreshed here.")


def _match_fits(repo, name, by_key):
    """The fits of one of the user's repos that a name means: the shelf repo's name
    (every listing with that name), or owner/repo / a GitHub link."""
    o = owner_repo(name) or owner_repo("github.com/" + name)
    key = f"{o[0]}/{o[1]}".lower() if o and "/" in name else ""
    return [f for f in repo["fits"]
            if (key and f["key"].lower() == key)
            or (f["key"] in by_key and by_key[f["key"]]["name"].lower() == name.strip().lower())]


def _hide_fits(repo, hides, used_names, what, project, yes, compatible=False, idea=False):
    """--hide / --used: queue the app's own Hide for these fits (fits-inbox.jsonl)."""
    by_key = _catalog_by_key()
    mine = repo["full"]
    plan, unknown = [], []
    for name, used in [(n, False) for n in hides] + [(n, True) for n in used_names]:
        found = _match_fits(repo, name, by_key)
        if not found:
            unknown.append(name)
        for f in found:
            plan.append((name, f, used))
    if unknown:
        listed = ", ".join(sorted({by_key[f["key"]]["name"] if f["key"] in by_key else f["key"]
                                   for f in repo["fits"]}, key=str.lower)) or "none"
        sys.exit(f"Not a fit of {mine}: {', '.join(unknown)}. Nothing was written.\n"
                 f"Its fits: {listed}")

    failed = 0
    if used_names:
        # `used` first (thank-you line + Reshelfed); a refused one is not hidden.
        ok = set()
        for name in dict.fromkeys(used_names):
            keys = {f["key"] for n, f, u in plan if u and n == name}
            for key in keys:
                extra = ((["--project", project] if project else []) + (["--compatible"] if compatible else [])
                         + (["--idea"] if idea else []))
                print(f"-- used {key}")
                try:
                    cmd_used([key, "--what", what] + extra + ([] if yes else ["--dry-run"]))
                    ok.add(key)
                except SystemExit as e:
                    print(f"   not recorded: {e.code}")
                    failed += 1
        plan = [(n, f, u) for n, f, u in plan if not u or f["key"] in ok]

    seen, lines = set(), []
    for name, f, used in plan:
        if f["key"] in seen:
            continue
        seen.add(f["key"])
        label = by_key[f["key"]]["name"] if f["key"] in by_key else f["key"]
        if f["hidden"]:
            print(f"- {label} ({f['key']}): already hidden" + (", waiting for the app" if f.get("queued") else ""))
            continue
        print(f"- {label} ({f['key']}): {'hide' if yes else 'would hide'}{' (used)' if used else ''}")
        lines.append({"myRepo": mine, "repo": f["key"], "action": "hide", "name": label,
                      "at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")})
    if not lines:
        print(f"Nothing new to hide for {mine}.")
    elif not yes:
        print(f"Dry run: {len(lines)} fit(s) of {mine} would be hidden. Run again with --yes.")
    else:
        os.makedirs(os.path.dirname(FITS_INBOX), exist_ok=True)
        with open(FITS_INBOX, "a", encoding="utf-8") as fh:
            for line in lines:
                fh.write(json.dumps(line, sort_keys=True) + "\n")
        print(f"Queued: {len(lines)} fit(s) of {mine} hidden. `shelf.py fits` leaves them out now; "
              "reshelf hides them in its list the next time its window is active (or at launch).")
    if failed:
        sys.exit(f"{failed} --used record(s) refused (see above); those fits stay on the list.")


# --- used (thank-you when code or an idea is borrowed) -----------------------------

ACK_FILE = "ACKNOWLEDGEMENTS.md"
ACK_HEADER = ("# Acknowledgements\n\n"
              "Open-source code and ideas this project borrows, with thanks to their authors.\n\n")


def _project_dir():
    """The git top-level folder of the current folder, or "" outside a repo
    (review: it used to fall back to the current folder, even ~)."""
    try:
        return subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True,
                              text=True, cwd=os.getcwd()).stdout.strip()
    except OSError:
        return ""


def _project_name(folder):
    """The project's name as reshelf's My Repos shows it: the repo part of the
    folder's GitHub origin, else the folder's name."""
    o = _origin_of_cwd()
    return o[1] if o else os.path.basename(os.path.abspath(folder))


def ack_line(owner, repo, license_raw, what, idea=False):
    lic = (license_raw or "").strip() or "license not known"
    kind = "idea: " if idea else ""
    return f"- [{owner}/{repo}](https://github.com/{owner}/{repo}) by {owner}, {lic}: {kind}{what.strip()}\n"


def cmd_used(args):
    what, project, dry, compatible, idea = "", "", False, False, False
    rest = []
    i = 0
    while i < len(args):
        a = args[i]
        if a in ("--what", "--project"):
            # A missing value must not turn the next flag into the value.
            if i + 1 >= len(args) or args[i + 1].startswith("--"):
                sys.exit(f"{a} needs a value. Nothing was written.")
            if a == "--what":
                what = args[i + 1]
            else:
                project = args[i + 1]
            i += 2
            continue
        if a == "--dry-run":
            dry = True
        elif a == "--compatible":
            compatible = True
        elif a == "--idea":
            idea = True
        elif a.startswith("--"):
            # A mistyped --dry-run must not write for real.
            sys.exit(f"Unknown option {a}. Nothing was written.")
        else:
            rest.append(a)
        i += 1
    wanted = " ".join(rest).strip()
    if not wanted or not what.strip():
        sys.exit('Usage: shelf.py used <name-or-github-url> --what "what you borrowed" '
                 "[--idea] [--project <name>] [--dry-run]\nRun it inside the project the repo helped.")
    _, catalog = load_catalog()
    want_or = owner_repo(wanted) or owner_repo("github.com/" + wanted)
    matches = [p for p in catalog
               if (want_or and owner_repo(p["url"])
                   and "/".join(owner_repo(p["url"])).lower() == "/".join(want_or).lower())
               or p["name"].lower() == wanted.lower()]
    if not matches:
        sys.exit(f"'{wanted}' is not on the reshelf shelf. Only shelf repos are recorded.")
    if len(matches) > 1:
        sys.exit(f"'{wanted}' names {len(matches)} repos; give the GitHub URL.")
    p = matches[0]
    o = owner_repo(p["url"])
    if not o:
        sys.exit(f"{p['name']} has no GitHub link on the shelf.")
    if p["status"] == "yardSale":
        sys.exit(f"{p['name']} is in the Yard Sale, on its way out of the shelf; nothing was recorded. "
                 "Ask the user to move it back to a shelf in the app first if they still want it.")
    k = (p["license"] or "").strip().lower()
    group = license_group(p["license"])
    # An idea is not code: no license limits taking it, written your own way.
    if idea:
        pass
    elif group in ("no clear license", "limited use"):
        sys.exit(f"{p['name']}: {license_note(p['license'])}. Its code must not be copied, "
                 "so nothing was recorded. Take the idea only, written your own way, and "
                 "record that with --idea.")
    elif group == "share-alike" and not compatible:
        sys.exit(f"{p['name']}: {license_note(p['license'])}. Nothing was recorded. Ask the user "
                 "whether their project is under a license that allows this code; only after "
                 "their yes, run again with --compatible. If not, take the idea only, written "
                 "your own way, and record that with --idea.")

    folder = _project_dir()
    if not folder:
        sys.exit("Run it inside the project the repo helped (a git repo); nothing was written.")
    real = os.path.realpath(folder)
    for off_limits in (RESHELF_HOME, clone_root()):
        base = os.path.realpath(off_limits)
        if real == base or real.startswith(base + os.sep):
            sys.exit(f"{folder} is reshelf's own folder or a shelf clone, not one of the user's projects. "
                     "Run it inside the project the repo helped; nothing was written.")
    if real == os.path.realpath(HOME):
        sys.exit("That is the home folder, not a project. Run it inside the project; nothing was written.")
    project = project or _project_name(folder)
    ack = os.path.join(folder, ACK_FILE)
    line = ack_line(o[0], o[1], p["license"], what, idea=idea)
    existing = open(ack, encoding="utf-8").read() if os.path.exists(ack) else ""
    marker = f"https://github.com/{o[0]}/{o[1]})".lower()
    thanks = [l for l in existing.splitlines() if marker in l.lower()]
    # One line a repo, but code copied after only its idea was thanked gets a
    # line of its own: the file says which code came from where (review, 21 Dec).
    already = bool(thanks) and (idea or any(": idea: " not in l for l in thanks))
    entry = {"repo": f"{o[0]}/{o[1]}", "project": project, "what": what.strip(),
             "kind": "idea" if idea else "code",
             "at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")}
    if dry:
        print(f"Dry run. Would add to {ack}:\n  {line.strip()}" if not already
              else f"Dry run. {ack} already thanks {o[0]}/{o[1]}; no new line.")
        print(f"Would record: {p['name']} reshelfed in {project}.")
        return
    if not already:
        with open(ack, "a", encoding="utf-8") as fh:
            if not existing:
                fh.write(ACK_HEADER)
            elif not existing.endswith("\n"):
                fh.write("\n")
            fh.write(line)
        print(f"Thank-you line added to {ack}:\n  {line.strip()}")
    else:
        print(f"{ack} already thanks {o[0]}/{o[1]}; no new line.")
    os.makedirs(os.path.dirname(USED_INBOX), exist_ok=True)
    with open(USED_INBOX, "a", encoding="utf-8") as fh:
        fh.write(json.dumps(entry, sort_keys=True) + "\n")
    print(f"Recorded: {p['name']} reshelfed in {project} (reshelf shows it the next time its window "
          "is active).")
    if idea:
        print("An idea, written your own way: no code was copied, so its license does not limit it.")
    elif group == "permissive":
        print(f"Keep {p['name']}'s copyright and license notice with the copied code ({p['license']})"
              + (", and its NOTICE file and a note of what you changed." if "apache" in k else "."))
    else:
        print(f"{p['license']} is share-alike: the project must stay under a license that allows it.")
        if "gpl" in k and "lgpl" not in k:
            print("It can't ship in an App Store app.")
    print(f"A GitHub star for {o[0]}/{o[1]} only if the user says yes "
          f"(then: gh api -X PUT user/starred/{o[0]}/{o[1]}).")


# --- reshelfed (what their projects used, and stars) ------------------------------

def _starred(owner, repo):
    """True / False from GitHub (read-only), None when gh can't tell.
    RESHELF_NO_GITHUB=1 skips the call (tests)."""
    if os.environ.get("RESHELF_NO_GITHUB"):
        return None
    try:
        r = subprocess.run(["gh", "api", f"user/starred/{owner}/{repo}", "--silent"],
                           capture_output=True, text=True, timeout=20)
    except (OSError, subprocess.TimeoutExpired):
        return None
    if r.returncode == 0:
        return True
    return False if "404" in (r.stderr + r.stdout) else None


def cmd_reshelfed(args):
    as_json = "--json" in args
    yes = "--yes" in args
    stars = [args[i + 1] for i, a in enumerate(args) if a == "--star" and i + 1 < len(args)]
    _, catalog = load_catalog()
    used = [p for p in catalog if p.get("used_in")]
    rows = []
    for p in used:
        o = owner_repo(p["url"])
        rows.append(dict(name=p["name"], repo=f"{o[0]}/{o[1]}" if o else "", projects=list(p["used_in"]),
                         license=p["license"] or "", group=license_group(p["license"]),
                         note=license_note(p["license"]), starred=None))

    def check_stars(which):
        """Read-only star checks for these rows only, at most 6 at a time."""
        todo = [r for r in which if r["repo"]]
        if not todo:
            return
        with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
            for r, s in zip(todo, pool.map(lambda r: _starred(*r["repo"].split("/", 1)), todo)):
                r["starred"] = s

    if stars:
        wanted = {w.lower() for w in stars}
        picked = [r for r in rows if r["repo"] and (r["name"].lower() in wanted or r["repo"].lower() in wanted)]
        missing = wanted - {r["name"].lower() for r in picked} - {r["repo"].lower() for r in picked}
        if missing:
            sys.exit(f"Not a Reshelfed repo: {', '.join(sorted(missing))}. Nothing was starred.")
        # A bare name two repos share must not star both.
        for w in sorted(wanted):
            named = [r for r in picked if r["name"].lower() == w and r["repo"].lower() != w]
            if len(named) > 1:
                sys.exit(f"'{w}' names {len(named)} Reshelfed repos ("
                         + ", ".join(r["repo"] for r in named) + "). Give owner/repo. Nothing was starred.")
        check_stars(picked)
        failed = False
        for r in picked:
            if r["starred"]:
                print(f"- {r['repo']}: already starred")
            elif not yes:
                print(f"- {r['repo']}: would star")
            else:
                try:
                    done = subprocess.run(["gh", "api", "-X", "PUT", f"user/starred/{r['repo']}", "--silent"],
                                          capture_output=True, text=True, timeout=20)
                    ok = done.returncode == 0
                    why = (done.stderr or done.stdout).strip() or f"gh exited {done.returncode}"
                except subprocess.TimeoutExpired:
                    ok, why = False, "gh timed out after 20 s"
                except OSError as e:
                    ok, why = False, f"gh could not run ({e})"
                failed = failed or not ok
                print(f"- {r['repo']}: {'starred' if ok else 'not starred: ' + why}")
        if not yes:
            print("Dry run: nothing was starred. Star only after the user said yes, then run again with --yes.")
        if failed:
            sys.exit(1)
        return
    check_stars(rows)
    if as_json:
        print(json.dumps(rows, indent=1, sort_keys=True))
        return
    if not rows:
        print("Nothing is Reshelfed yet: no project of theirs has recorded borrowed code.")
        return
    by_project = {}
    for r in rows:
        for proj in r["projects"]:
            by_project.setdefault(proj, []).append(r)
    print(f"Reshelfed: {len(rows)} repo(s) used in {len(by_project)} project(s)\n")
    for proj in sorted(by_project, key=str.lower):
        print(f"{proj}")
        for r in sorted(by_project[proj], key=lambda r: r["name"].lower()):
            star = {True: "starred", False: "not starred", None: "star: unknown"}[r["starred"]]
            print(f"  - {r['name']}  ({r['repo'] or 'no GitHub link'})  {star}")
            print(f"    license: {r['note']}")
    unstarred = [r for r in rows if r["starred"] is False]
    if unstarred:
        print(f"\nNot starred yet: {len(unstarred)}. Offer once: \"Star these {len(unstarred)} on GitHub? "
              "yes / pick / no\", and star only after a yes (reshelfed --star <name> ... --yes).")


# --- clone ---------------------------------------------------------------------

def category_folder(category):
    """Same as the app's CatalogCloneService.folderName(forCategory:)."""
    cleaned = " ".join(re.sub(r"[/:\\]", " ", category or "").split())
    # "." or ".." would put clones in the root or above it.
    return "Uncategorized" if cleaned in ("", ".", "..") else cleaned


def cmd_clone(args):
    yes = "--yes" in args
    wanted = " ".join(a for a in args if not a.startswith("--")).strip()
    if not wanted:
        sys.exit("Usage: shelf.py clone <name-or-github-url> [--yes]")
    _, catalog = load_catalog()
    want_or = owner_repo(wanted)
    matches = [p for p in catalog
               if (want_or and owner_repo(p["url"])
                   and "/".join(owner_repo(p["url"])).lower() == "/".join(want_or).lower())
               or p["name"].lower() == wanted.lower()]
    if not matches:
        sys.exit(f"'{wanted}' is not on the shelf. Capture it in the reshelf app first, "
                 "so the catalog stays the one list of what's collected.")
    if len(matches) > 1:
        sys.exit("More than one repo matches: " + ", ".join(p["url"] for p in matches)
                 + ". Pass the GitHub URL instead.")
    p = matches[0]
    o = owner_repo(p["url"])
    if not o:
        sys.exit(f"{p['name']} has no usable GitHub URL ({p['url'] or 'none'}), so there is nothing to clone.")
    if p["status"] == "yardSale":
        sys.exit(f"{p['name']} is in the Yard Sale. Move it back to a shelf in the app first.")
    root = clone_root()
    existing = clone_index(root).get("/".join(o).lower())
    if existing:
        print(f"Already cloned: {existing}")
        return
    folder = os.path.join(root, category_folder(p["category"]))
    dest = None
    for name in (o[1], f"{o[0]}-{o[1]}"):
        candidate = os.path.join(folder, name)
        if not os.path.exists(candidate) or (
                os.path.isdir(candidate) and not os.path.islink(candidate)
                and not [f for f in os.listdir(candidate) if f != ".DS_Store"]):
            dest = candidate
            break
    if dest is None:
        sys.exit(f"Both {o[1]} and {o[0]}-{o[1]} are taken in {folder}. Sort it out in the app.")
    # Never clone (or clear a leftover folder) anywhere but <root>/<Category>/<repo>.
    if os.path.dirname(os.path.dirname(os.path.normpath(dest))) != os.path.normpath(root):
        sys.exit(f"Refusing to clone outside {root}: {dest}")

    print(f"Repo:     {p['name']}  ({p['status']})")
    print(f"From:     https://github.com/{o[0]}/{o[1]}")
    print(f"To:       {dest}")
    print(f"License:  {license_note(p['license'])}")
    if not yes:
        print("\nDry run. Nothing cloned. Ask the user, then run again with --yes.")
        return
    if os.path.isdir(dest):  # empty leftover folder (or only .DS_Store): git needs it gone
        for f in os.listdir(dest):
            os.remove(os.path.join(dest, f))
        os.rmdir(dest)
    os.makedirs(folder, exist_ok=True)
    lfs = ["-c", "filter.lfs.smudge=", "-c", "filter.lfs.clean=",
           "-c", "filter.lfs.process=", "-c", "filter.lfs.required=false"]
    # As the app: git never waits on a login prompt (a private or deleted repo
    # fails at once), and a download stuck under 1 KB/s for 5 minutes stops.
    env = dict(os.environ, GIT_TERMINAL_PROMPT="0", GIT_ASKPASS="")
    stall = ["-c", "http.lowSpeedLimit=1000", "-c", "http.lowSpeedTime=300"]
    result = subprocess.run(["git", *lfs, *stall, "clone", f"https://github.com/{o[0]}/{o[1]}", dest], env=env)
    if result.returncode != 0:
        sys.exit("git clone failed (see above). A private, renamed or deleted repo fails without asking for a login.")
    write_marker(dest)
    print(f"\nCloned. The reshelf app shows it as cloned next time its window is active.")


def main():
    if len(sys.argv) < 2 or sys.argv[1] in ("-h", "--help"):
        print(__doc__)
        return
    cmd, args = sys.argv[1], sys.argv[2:]
    try:
        run(cmd, args)
    except OSError as e:
        where = f" ({e.filename})" if getattr(e, "filename", None) else ""
        sys.exit(f"shelf.py {cmd} stopped: {e.strerror or e}{where}.")


def run(cmd, args):
    if cmd == "find":
        cmd_find(args)
    elif cmd == "clone":
        cmd_clone(args)
    elif cmd == "fits":
        cmd_fits(args)
    elif cmd == "used":
        cmd_used(args)
    elif cmd == "reshelfed":
        cmd_reshelfed(args)
    else:
        sys.exit(f"Unknown command '{cmd}'. Use find, fits, used, reshelfed or clone.")


if __name__ == "__main__":
    main()
