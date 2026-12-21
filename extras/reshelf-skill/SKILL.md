---
name: reshelf
description: "Use the open-source repos the user saved in their reshelf app as a code reference: Top Shelf first, then The Collector, with a license check on every pick; clones into ~/reshelf/repos/<Category>/ only after their yes. Use before a web search whenever they point at their own collection or a collected category, and whenever you read code in their clone folder (~/reshelf/repos): a shelf repo whose code or idea shaped the work is recorded with shelf.py used. Not for building the reshelf app, cloning repos not on the shelf, or finding new projects on the web."
---

# reshelf: your shelf as a working reference library

The user runs **reshelf**, a macOS app that catalogs open-source repos onto three shelves:

- **Top Shelf**: their picks. Look here first.
- **The Collector**: kept, but not promoted. Look here only if Top Shelf has nothing that fits.
- **Yard Sale**: on the way out. Never use it.

Most of their keepers are cloned to disk, grouped by category:

```
~/reshelf/repos/<Category>/<repo>/      e.g. ~/reshelf/repos/macOS/maestral
```

That is the default clone folder; they can pick another one in the app (Settings > Library >
Clone folder). The scripts read it, and `find` and the `clone` dry run print the real path:
use that path, not the default.

Your job: find the best fit for what they are doing, **Top Shelf first**, read real code
(or the README when it isn't cloned yet), recommend one, and help them **learn** from it
or **use** it. When the pick isn't cloned and they want to go deeper, offer to clone it,
and clone only after they say yes.

## Record every use: never skip this

When a shelf repo shaped what you built for the user, record it **before you say the work is
done**. Shaped means you copied or adapted its code, or you took its idea: a pattern, a
layout, a structure, an approach. A repo you only opened to compare, and then did not
follow, is not a use.

```bash
python3 $S/shelf.py used <name> --what "what you took" --idea   # its idea, written your own way
python3 $S/shelf.py used <name> --what "what you took"          # its code, copied or adapted
```

Run it inside the project that got the work. This holds however you reached the repo: through
this skill, or by opening a clone in their clone folder (default `~/reshelf/repos`) on your
own. The user sees it in the app as **Reshelfed**, and it adds a thank-you line to the
project. An idea can come from any shelf repo outside the Yard Sale, whatever its license;
code follows the license rule below (step 7).

## The tools

`S` is the `scripts` folder beside this SKILL.md: `~/.claude/skills/reshelf/scripts`
when the app installed it for Claude Code. A copy saved for another agent (Settings >
Library > Save Copy) has its own folder written on the `S=` line below.

```bash
S=~/.claude/skills/reshelf/scripts
python3 $S/shelf.py find <terms...>              # step 1: Top Shelf matches
python3 $S/shelf.py find --collector <terms...>  # step 2: The Collector, only if needed
python3 $S/shelf.py find --top                   # the whole Top Shelf, recently added first
python3 $S/shelf.py find --ui [terms...]         # repos they marked for their UI, for design work
python3 $S/shelf.py clone <name-or-github-url>   # dry run: destination + license
python3 $S/shelf.py clone <name-or-github-url> --yes   # clone, ONLY after the user said yes
python3 $S/shelf.py fits                         # their own repos under My Repos, last run
python3 $S/shelf.py fits <repo>                  # shelf repos that fit one of them, with why
python3 $S/shelf.py fits --here                  # the same for the repo you are working in
python3 $S/shelf.py used <name> --what "..."      # after borrowing code: thank-you line + record
python3 $S/shelf.py used <name> --what "..." --idea   # after taking its idea (any license)
        # options: --dry-run (show, write nothing), --project <name> (when the folder's
        # name is not the project's), --compatible (share-alike, only after the user said
        # their project's license allows it)
python3 $S/shelf.py reshelfed                    # what their projects used, license, starred or not
python3 $S/shelf.py reshelfed --json             # the same as JSON
python3 $S/shelf.py reshelfed --star <name> --yes   # star on GitHub, ONLY after the user said yes
python3 $S/shelf.py fits <repo> --hide <name> [--hide <name> ...] --yes   # after checking its fits
python3 $S/shelf.py fits <repo> --used <name> --what "..." --yes         # a fit you borrowed from (add --idea for an idea)
bash    $S/shelf-map.sh ["<Category>" | --all]   # browse what's on disk by category
```

`fits` reads what the app saved the last time fits ran (**Find Fits**, **New Fits** or
**Analyze All Fits**) for one of
their own repos (My Repos in the sidebar): best fit first, each row naming its shelf, a
why line per repo, `NEW` for fits new since the run before. Repos they hid, and repos
the Fits filter leaves out (language, last update, GPL/AGPL, archived, how many), stay
out. A `filter:` line says which filter the repo uses: its own (set in the app with
right-click > Filter) or the main one (Settings > Fits). `KEPT by the user` marks a fit they kept; fits the last run's limit
pushed off are named in one line at the end, not listed. It never runs a match: only the user does that, in the app.
`ALREADY USED in <repo>` marks a fit whose code that repo already borrowed.

**After checking a repo's fits, clear them** so the next session does not read the same
list again: hide every fit that is not relevant with `fits <repo> --hide <name>` (repeat
`--hide`; a name hides every listing with it, `owner/repo` picks one), and mark the ones
whose code or idea went into the project with `fits <repo> --used <name> --what "..."`
(add `--idea` when only its idea went in), run
inside that project (it does what `used` does, then hides the fit). Leave the ones worth
a look later on the list. Both are dry runs until you add `--yes`. They never write the
app's catalog: the lines go to `~/reshelf/fits-inbox.jsonl`, `fits` leaves them out at
once, and reshelf hides them in its own list the next time its window is active (the
user can show them again there).

Under a repo in `find` and `fits`, `note: ...` is the user's own note (Why I Saved This in
the app), on one line: why they kept it, often the idea they had for it. Read it before you
pick: it can say what the repo is for in their eyes better than its description. Agents
never write it.

Two marks the user sets in the app show under a repo in `find` and `fits`:

- `UI: you like its UI` (the brush in the app): they like how its app looks. When the
  task designs or changes a screen (layout, controls, colors, motion), run
  `shelf.py find --ui` first (add terms to narrow it) and study those repos' look before
  anything else, from their screenshots and view code, and say which one the idea came
  from. Their code can still be used for anything else, like any shelf repo, by its
  license group.
- `reshelfed in: <your project>, ...`: their projects that already borrowed code from it. A repo
  that already worked in one of their projects is a safer pick for the next one.

`find` prints, per repo: category, the **date it was added**, `CLONED` + path or
`not cloned` + GitHub URL, a **license note**, tags, and their note. It reads the app's catalog
read-only (live store, or the newest JSON backup). Search terms match name, tags,
category, description, their note, notes and use cases. Use several short terms ("markdown editor
swiftui"), not a sentence.

Results are ordered by how well they match the terms, then by **most recently added**
(what they saved lately is usually closest to what they are working on now). Use the
date as a tiebreaker, never over real relevance.

## Licenses: one rule, said first

Every license falls in one of four groups, the same as in the app. `find`, `fits`, `clone`
and `reshelfed` print the group in the license line. Cloning to read is fine in every group.

1. **Permissive** (MIT, BSD, Apache 2.0, ISC, zlib, public domain): fine to reuse. Keep
   the copyright notice and the license text with the code; for Apache also its NOTICE
   file and a note of what was changed.
2. **Share-alike** (GPL, AGPL, LGPL, MPL, EPL, EUPL, CC-BY-SA): read and learn. Its code
   goes only into a project under a license that allows it (for GPL and AGPL, the whole
   project under that license; for LGPL, MPL and EPL, changes to their own files stay open).
3. **Limited use** (BUSL, SSPL, Elastic, PolyForm, non-commercial or no-derivatives
   Creative Commons, Commons Clause, proprietary): read and learn only. No license of
   your own project makes reuse allowed; it needs the author's permission.
4. **No clear license**: none at all (read only, never copy; the author can add a license),
   or one reshelf does not know or GitHub could not match (read its LICENSE file; until
   then, read only). Never a fit.

Every time you name, recommend, clone or record a repo, say its group in one plain line
before anything else about reuse. A recommendation never comes without it. "Can I use
this?" is answered by the group, never by a guess. Be plain and kind, never scolding.
The way it sounds:

- Permissive: "MIT, so you can reuse it. Keep its copyright line and license text with
  the code you take."
- Share-alike: "GPL-3.0: great to learn from. Its code can only go into a project that is
  GPL too, so for your app take the idea and write it your own way."
- Limited use: "BUSL-1.1, so it is learn-only. The license limits how it can be used;
  copying its code would need the author's permission."
- No clear license: "No license, so it is read only. Learn from it, but don't copy its
  code; the author would need to add a license first."

## How to work through a request

### 1. Top Shelf first

Working inside one of the user's own repos? Run `shelf.py fits --here` first: if it is
under My Repos, its saved fits are the best starting list. Then search as below.

Turn their goal into a few search terms and run `shelf.py find <terms>`. Try 2 or 3 term
sets (synonyms, the likely category, the stack) before deciding Top Shelf has nothing.
For a broad ask, `find --top` and scan it.

### 2. The Collector only if needed

Only when Top Shelf has no real fit, run `shelf.py find --collector <terms>`. Say plainly
that you went there: "Nothing on your Top Shelf fits; from The Collector: ...".

### 3. Survey the candidates

Read enough to actually reason. Don't recommend from the one-line description.

- **Cloned**: read the source on disk. README, the manifest (`package.json`,
  `Package.swift`, `pyproject.toml`, `Cargo.toml`, `go.mod`...), the top-level layout
  (`git -C <repo> ls-files | sed 's#/.*##' | sort -u`), then the files that answer their
  question. Recency: `git -C <repo> log -1 --date=short`.
- **Not cloned**: no clone needed to decide. Read the README from GitHub
  (`gh api repos/<owner>/<repo>/readme -H "Accept: application/vnd.github.raw"`, or
  WebFetch on the raw README). Only clone when they want to go into the code (step 5).

### 4. Recommend the best fit

Give one clear pick with reasons, and a runner-up. **Always include the license line.**

```
Best fit for <goal>: <repo>  (Top Shelf, cloned at <the path find printed>)
  Why: <relevance, stack fit, clarity, recency>
  License: <note from find>
  Look at: <specific files or dirs>

Runner-up: <repo>, <when you'd pick this instead>
```

If nothing fits well, say so. A weak forced pick is worse than "none of these really
fit; here's the closest, and here's what you could capture next".

### 5. Clone on approval (when the pick isn't cloned)

When they want to learn from or use a repo that isn't cloned yet:

1. Run the dry run: `shelf.py clone <name>`. It shows where the clone would go and the
   license.
2. Ask them in one line: "Clone <repo> into <the folder the dry run printed>? License: <note>."
3. Only after a clear yes: `shelf.py clone <name> --yes`. One yes covers one repo.
4. Then read the source from the new folder and carry on.

The script only clones repos that are already on their shelf, and never Yard Sale ones.
If they want a repo that isn't on the shelf, tell them to capture it in the reshelf app
first (the catalog is the one list of what they collected). The app shows the new clone
as cloned the next time its window is active.

### 6. Learn or Use

Close every recommendation by offering both paths:

- **Learn**: walk the specific files and functions, explain the pattern and the *why*,
  and pull out the reusable technique from *this* code, not a generic tutorial.
- **Use**: adapt it into their current project, by its license group. Permissive: borrow
  the pattern or the code, keep the notice. Share-alike: only into a project under a
  license that allows it; otherwise the idea, written their own way. Limited use: the
  idea only, unless the author gave permission. No clear license: the idea only, never
  the code.

If they haven't said which, infer from context (mid-build: likely Use; exploring: likely
Learn) or ask.

### 7. Record what you used, and say thank you

When a shelf repo's code or idea goes into their project, run, inside that project:

```bash
python3 $S/shelf.py used <name> --what "the folder watcher, adapted"           # code
python3 $S/shelf.py used <name> --what "the two-pane layout of its settings" --idea   # idea
```

It adds one line to the project's `ACKNOWLEDGEMENTS.md` (repo, author, license, what was
borrowed, "idea:" for an idea; the file is made if missing, a repo already thanked gets no
second line), and records "Reshelfed in <project>" for reshelf, which shows it the next time
its window is active. `--dry-run` shows both without writing.

- **An idea** (`--idea`): from any shelf repo outside the Yard Sale, whatever its license,
  because no code is copied. Write it your own way. Code copied later from a repo thanked for
  its idea gets a line of its own.
- **Code** follows the license groups: no clear license and limited use are refused (that
  code must not be copied: take the idea instead and record it with `--idea`); share-alike
  stops and asks, and goes on with `--compatible` only after the user said their project's
  license allows it.
Recording a use never replaces the license check: a permissive notice still travels with
the copied code. Writing to `~/reshelf/used-inbox.jsonl` yourself is not a way around
`used`: always record through `used`.

**Every time** `used` (or `fits --used`) records a repo, offer a GitHub star for it in the
same reply, in one line: "Star <owner>/<repo> on GitHub to thank its author? yes / no".
A star is the user's call: star only after they say yes
(`shelf.py reshelfed --star <name> --yes`, or `gh api -X PUT user/starred/<owner>/<repo>`).

### 8. What their projects used

When they ask what is Reshelfed, or which repos their apps use, run `shelf.py reshelfed`.
It lists every repo by their project, with its license line and whether they starred it on
GitHub (it reads GitHub, changes nothing). Say each repo's license group, then end with
one line offering stars for the ones not starred yet: "Star these 6 on GitHub? yes /
pick / no". Star only after their yes, only the ones they named (`reshelfed --star <name>
... --yes`, one star per repo), and say which you starred.

### Source as context: ground new code in a cloned repo

When they're writing code against a library that is on their shelf, lean on the **real
source**, not memory of its API:

1. Find it (`shelf.py find <library>`); clone on approval if needed (step 5).
2. Search the source before writing: the real API, type signatures, a working example.
3. Implement the minimal change: the smallest function plus one caller.
4. Cite the exact files and functions you took the pattern from.
5. Don't install a substitute. If the library isn't on the shelf, say so.

## Guardrails

- **Clones are read-only.** Don't edit, build, run, `git pull`, or modify anything in the
  clone folder (default `~/reshelf/repos`). Updating clones is the app's job.
- **The writes are `shelf.py clone --yes`, only after the user said yes** in this
  conversation, for that repo (never clone in bulk, never clone "to check"), and
  `shelf.py used`, after a repo's code or idea really went into their project, and every
  time it did (never a direct write to the inbox file), `shelf.py reshelfed --star ... --yes` after their yes, and
  `shelf.py fits <repo> --hide` / `--used` for fits you checked (`--hide` only hides;
  `--used` records the borrowing exactly as `used` does, thank-you line included, then
  hides the fit).
- **Saving a repo they asked you to save** goes through the app's link, never the store:
  `open "reshelf://add?url=<GitHub URL>&note=<their words, URL-encoded>"`. It lands in
  The Collector. `note` is optional and only ever their own words from this conversation
  (why they save it, an idea they had), never your summary. A repo already on the shelf
  stays as it is and gets the note added below its note. Nothing is cloned.
- **Never set `RESHELF_HOME` or `RESHELF_CLONE_ROOT`.** They are for tests: the app reads
  only `~/reshelf`, so lines written elsewhere are never applied.
- **Never star a repo on GitHub without the user's yes.**
- **Don't execute repo code or install its dependencies** just to inspect it.
- **Never use the Yard Sale.**
- **Stay on the shelf.** If they clearly want the open web instead, that's a different
  task.
