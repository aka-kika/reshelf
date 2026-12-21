# reshelf skill (for Claude Code and other agents)

A [Claude Code](https://claude.com/claude-code) **agent skill** that turns your
reshelf shelf into a working code reference. When you ask your agent about
something you saved, it:

1. looks at your **Top Shelf** first (the source on disk if cloned, the README
   from GitHub if not),
2. looks at **The Collector** only if nothing on Top Shelf fits (never the Yard Sale),
3. recommends the best fit and always says its **license group** first: permissive (reuse
   it, keep the notice), share-alike (learn from it; its code only in a project under a
   license that allows it), limited use (read and learn only; reuse needs the author's
   permission) or no clear license (read only, never copy),
4. offers to **clone** a pick that isn't cloned yet, into
   your clone folder (default `~/reshelf/repos/<Category>/<repo>`), and clones **only after
   you say yes**,
5. helps you **learn** the approach or **use**/borrow the code, as far as its license allows,
6. when code from a shelf repo goes into your project, thanks its author in the project's
   `ACKNOWLEDGEMENTS.md`, marks it **Reshelfed** in the app, and offers a GitHub star
   every time (it stars only on your yes); `reshelfed` lists them all,
7. when you design a screen, looks first at the repos you marked for their **UI** (the
   brush in the app, `find --ui`),
8. reads the saved **Project fits** for your own repos (`fits`) and hides the ones it
   checked that do not fit,
9. shows your own note (Why I Saved This) under each repo it finds, so it knows why you
   kept it, and saves a repo you ask it to save through `reshelf://add?url=...&note=...`
   with your words as its note.

It never changes the files in a clone. What it can write: a new clone of a repo that is
already on your shelf, after you approve it, plus a marker inside `.git` so the app knows
reshelf made it; a thank-you line in your project's `ACKNOWLEDGEMENTS.md` and a line in
`~/reshelf/used-inbox.jsonl` when a shelf repo's code or idea went into your project; a line in `~/reshelf/fits-inbox.jsonl`
for each fit it checked; and a GitHub star, only after your yes. In the default clone folder it adds that marker to clones
that predate it. A checkout in a custom clone folder counts only when it already has
the marker, and this script never adds one there.

## Install or update

In the app: **Settings → Library → Agent Skill → Install**. Click it again after every
reshelf update that changes the skill; the old copy goes to the Trash. If
`~/.claude/skills/reshelf` is a link to your own copy, Install leaves it alone.

**Another agent?** **Settings → Library → Agent Skill → Save Copy…** saves this folder
wherever you pick, with that folder's own path on the `S=` line of its `SKILL.md`
(the commands are `$S/shelf.py` and `$S/shelf-map.sh`). Point your agent's instructions
at that `SKILL.md`. The scripts need Python 3; reading READMEs and stars uses the
GitHub CLI, `gh`.

Or by hand:

```bash
cp -R extras/reshelf-skill ~/.claude/skills/reshelf
chmod +x ~/.claude/skills/reshelf/scripts/*
```

Restart your Claude Code session so the skill is picked up.

**Upgrading from reshelf 1.11 or earlier?** The old `reshelf-catalog` and
`reshelf-collector` skills are now part of this one. Remove them so your agent
doesn't pick the old ones:

```bash
mv ~/.claude/skills/reshelf-catalog ~/.claude/skills/reshelf-collector ~/.Trash/
```

## Use

In any Claude Code session try:

- "look at my shelf: what have I collected for note-taking, and which should I learn from?"
- "I'm building a menu-bar mac app; what's the best reference I saved and how does it wire up the menu bar?"
- "anything I saved for markdown rendering in SwiftUI? clone the best one if it isn't yet"
- "how do my macOS clones handle global hotkeys?"

Or invoke it explicitly with `/reshelf`.

## What's inside

- `SKILL.md`: the skill (workflow + triggering description)
- `scripts/shelf.py`: finds repos (Top Shelf first, then The Collector, or the ones
  marked for their UI) with clone status, the date added, a license line and your note, and clones
  one on approval exactly like the app does (dry run unless `--yes`). Also `fits`,
  `used` and `reshelfed`. Reads your catalog read-only; what it records goes through
  small inbox files the app applies.
- `scripts/shelf-map.sh`: maps what's on disk by category, with origin, last-commit
  date, stack guess and README preview; honors a custom clone folder (Settings → Library → Clone folder), and counts only clones reshelf made.
