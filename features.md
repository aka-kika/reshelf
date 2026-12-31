# Features

What **reshelf** does today. Plain-language map of the app — see [README.md](README.md) to run it.

## Main window (what you use daily)

- **Three columns** — sidebar (the owl and its menu in the foot), repo list (a title row over a table), inspector pane. The sidebar and inspector are **user-resizable** by dragging their dividers; the repo list flexes between them.
- **Merged title bar** — the header row doubles as the window title bar; macOS places the traffic lights. The **sidebar** and **inspector** buttons belong to the window (beside the traffic lights, and at the right edge) and stay in place when their panel closes; **Search** (⌘K) sits beside the sidebar button; sort and the **Language** filter are on the column titles. The three columns' top lines and feet each sit on one line, and the sidebar edge is a thin line (not a heavy macOS shadow).
- **Command palette** (⌘K, or the search button beside the sidebar button) — floating sheet with a search field and live project filtering. Paste a GitHub URL → "Capture this repository" row appears → click or press Enter → Quick Capture opens with repo info auto-fetched. Typed words + **Return** search the whole catalog: the list goes to All Repos, as the palette's matches do. **Tags** that match show above the repos (3, with how many repos have each; spaces and dashes do not count, so "menu bar" finds `menu-bar`); picking one opens that tag's list with no list search on top. A leading **#** searches tags only: up to 6 tags, the repos with that exact tag first, and **Return** opens the best matching tag; `#` alone lists the most used tags. Opening a repo from it clears a Language or UI Only filter that would hide that repo. Escape dismisses.
- **What's new** — a sheet with the release notes (`docs/release-notes/<version>.md`) once after each update, and from **Help → What's New in reshelf**.
- **Menu bar** — File (Quick Capture ⌘N / Search / Export / Import / Restore / **Check Clones for Updates** ⌘⇧U / **Pull Clones with Updates** ⌘U / Remove Duplicate Repos), Shelf (moves, Refresh Info, fits runs), View (column toggles + navigation), the app menu (Settings, About, Check for Updates), and Help (reshelf Guide, What's New). No status-bar menu extra.
- **No sign-in** — local app only.
- **Seed library** — on first empty launch, nine repos worth having are inserted once (jade, Seedling, kika-obsidian-mcp, ollama, Handy, zed, excalidraw, lazygit, immich). Only ever when there is nothing to show.

## Data safety

- **Isolated store** — the SwiftData catalog lives at `~/reshelf/catalog.store` (next to the intelligence DB), not the shared `~/Library/Application Support/default.store`. A non-sandboxed app sharing the default store risks a destructive reset from any other SwiftData app or schema-divergent build.
- **Automatic backups** — 2 seconds after the last save (a shelf move, a tag, a note, a folder change, an add or a delete — so a bulk import is still one snapshot), every time the app backgrounds, and on quit, a full-fidelity JSON snapshot is written to `~/reshelf/backups/` (last 30 routine snapshots kept; the newest 40 labelled backups taken before a big change are kept as well). If the backup before a delete or a Yard Sale move cannot be written, that change does not run. Same schema as **File → Export Catalog as JSON** (⌘⇧E), so backups and exports are interchangeable.
- **Auto-restore-on-empty** — on launch, if the catalog is empty but a backup with data exists, it restores from the backup instead of seeding defaults (so a transient empty state can't silently destroy a real catalog). Not when you emptied the shelf yourself: deleting the last repo is remembered, and the next launch stays empty.
- **Manual recovery** — **File → Restore from Backup** lists snapshots (date, count, and a label like "Before moving 12 repos to Yard Sale" for the backup taken before a big change). Restoring adds back the repos the catalog lost; **Also put back changes to repos I still have** also returns changed repos to the backup's shelf, tags, notes (including why you saved it) and folder, with a live count first. Name, links, description and category stay as they are. That is the undo for Yard Sale moves, updating imports and duplicate merges. A backup of the current state is written before every restore. **File → Import GitHub URLs** bulk-adds a pasted list of repos (also the path to rebuild from a recovered URL list); **Stop** ends it after the current repo, and at GitHub's rate limit it stops by itself and keeps the links not imported yet for the next run. A link that failed (offline, or a repo GitHub wouldn't return) stays in the box too.
- **Save by link** — `reshelf://add?url=<GitHub repo URL>` saves a repo into The Collector from another app (another app's "Send to reshelf" button); duplicates are only selected. An optional `&note=<words>` (URL-encoded) saves the words as the repo's **Why I Saved This** note; for a repo already on the shelf the words are added below its note (sent twice, they are not added twice). It never clones.
- **No duplicates** — capture (Quick Capture, Import URLs) detects when a repo is already in the catalog by normalized `owner/repo` (so `https`/`www.`/trailing slash/`.git`/case all match) and blocks the save with an "already in your catalog" notice. **File → Remove Duplicate Repos** cleans up any pre-existing duplicates, keeping the best-filled copy of each (higher shelf, your own "why I saved this", notes and folder, richer data, then the original) and saving a backup first. Nothing typed on a dropped copy is lost: its tags and use cases are joined into the kept one, notes and "why I saved this" are kept side by side when they differ, and empty folder, description, website and license are filled. Local-First and Self-Hosted stay on if either copy had them, and they count when choosing which copy to keep.

## Each repo (SwiftData catalog)

Stored fields you can view and edit:

- Name, short and long description
- GitHub and website links
- Category, license, star count (text)
- Tags and use cases (lists)
- Personal notes (**Why I Saved This** in the inspector opens by itself when it has text, and stays folded when empty; Return saves and folds it, Shift-Return adds a line). A repo with one shows small lines after its name in the list, the note on hover
- **Shelf:** Top Shelf (favorites, a star), The Collector (default landing shelf, a jar of finds, reshelf's own icon), Yard Sale (not sure / on the way out, a wave goodbye); Cloned is a Mac with an arrow. In the list's **Shelf** column: Top Shelf a **star** in sage green, Yard Sale a **wave** in coral (same symbols and soft colors as the sidebar); The Collector, the default, shows none. The inspector header shows the repo's icon, its name (a click opens it on GitHub) and Top Shelf's star or Yard Sale's wave; The Collector, none. With a repo selected, move it with **⌘T** (Top Shelf), **⌘Y** (Yard Sale), **⌘⇧G** (The Collector), or the **Shelf** menu / the shelf icons on top of the right-click menu — so you can sort straight after capturing without the mouse. When a move takes the selected repo off the list you are in, the next row is selected, so you can keep pressing ⌘T / ⌘Y down the list. ⌘-click adds to the row you already selected, and those shortcuts move the whole batch
- **Local-first** and **self-hosted** flags
- Repo **icon** (fetched and cached)
- **Added** and **last checked** dates

## Sidebar

**Library** — shelf + clone filters

- All Repos, Top Shelf, The Collector, Yard Sale, **Cloned**, **Reshelfed** (repos whose code went into one of your projects; see [Reshelfed](#right-click-menu-marks-language-filter))
- **Cloned** is filesystem-derived (which repos actually have a local clone), filtered in-memory; its count updates live as you clone or remove repos

**Categories** — auto-classified filters, shown **dynamically**: a row appears for every category in the set below that actually has repos (with a live count). Empty categories are hidden. A row matches the whole category name, so a category outside the set (one from an import or an older version, like "CLI Tools") is in no sidebar row: the repo shows under All Repos and in search, and Edit keeps the name until you pick one from the menu.

- Full set: Database, Backend, AI / Agent, Computer Use, MCP, Internal Tools, Workspace, Knowledge, macOS, SwiftUI, CLI, Editor, DevOps, Automation, Media, Security, Utility, Frontend, Games, plus Local-First (flag-based). In 1.15.0 three were merged: Coding Agents into AI / Agent, AI Memory into Knowledge, Design into Frontend; existing repos were renamed and their clone folders moved once, after a backup. A custom clone folder is left where it is. Classification is **rule-based** (GitHub topics → description → language), **no AI** — see `CategoryClassifier`. Repos with no clear signal stay uncategorized (visible under All Repos) rather than being mislabeled with a raw language name. Since 1.3.2 the classifier assigns **SwiftUI** too: SwiftUI component/animation/library repos land there (library-shaped wording like "SwiftUI library" / "for SwiftUI" tips cross-platform packages), while mac *apps* that merely use SwiftUI still land in macOS.

**Collapsible sections** — click the **Folders**, **Categories** or **Tags** heading to fold it away; the choice is remembered.

**Sidebar foot menu** — the sidebar's foot is a menu (the owl, what it shows, an up-down mark): All (every section) or one of My Repos, Folders, Categories, Tags under Library; remembered across launches; picking a row of a hidden part (a tag in the inspector, a repo just added) switches to that part.

**Tags** — the last sidebar section: 15 GitHub topics, the cross-cutting view — a repo has one category but many tags, so **swift** finds every Swift repo whatever its category. **Settings → General → Sidebar Tags** picks *Most used* (whole shelf) or *Recently added* (most common among the ~40 newest repos). Noise like open-source/awesome is left out, and spelling twins are merged (menu-bar / menubar). C, C++ and C# stay three tags. Counts always cover the whole shelf, so a row's number matches what clicking it shows. Tag rows show **#**.

**Several tags at once** — a tag list has a bar under its title: the picked tags (each with an x), then the tags most common among the repos shown (**+ name**); each one added keeps only the repos that also have it. An x on the first tag hands the list to the next one; **Reset** goes back to All Repos. Picking another sidebar row clears the bar.

**My Repos** — your own GitHub repos, right under Library, with a **+** in the heading to add them. Clicking one shows its fits in the list. See [My Repos and Project fits](#my-repos-and-project-fits) below.

**Folders** — the section after My Repos, present only once you have a folder. See [Folders](#folders) below.

**Settings** — opens as a standard macOS **Settings window** from the app menu (**reshelf → Settings**, ⌘,), not an in-app panel: one 480 x 540 window for every tab (General, Capture, Library, Layout, Fits, About), with a strip of tabs on top; the Guide is Help > reshelf Guide. **General → Scroll bars** (off to start) brings back scroll bars; without it the sidebar, list, inspector and Settings scroll with no bar.

## List and search

- **A table** — one line a repo, rows shaded in turn (a touch stronger than the system's in light, so they show on a bright screen): **Name** (icon, name, and the owl, the UI brush, the note lines and a new-fit dot when they apply; the description on hover), **Shelf**, **Category**, **Language** (GitHub's), **Stars**, **License** (a warning triangle when there is no clear license; its rule on hover), **Updated** (month and year of GitHub's last change) and the Cloned icon. Tags stay in the details panel. Columns can be made wider or narrower by dragging their edges, and fit the list again when it changes. **Settings → Layout**, its **List** part, shows or hides each column and drags them into order (Name always shows; macOS 14.4 or later). The list's title row and foot have the table's color; the details panel has the sidebar's shade.
- **Change the category** — click the category of the picked repo: a menu of the categories (the same as the sidebar's), and **None**, changes it (None stays None; reshelf sorts it again only when its categories change in an update). With several repos picked it changes them all, after a labelled backup (Restore from Backup can put them back). A clone stays where it is on disk.
- **Back to the top:** click the sidebar row you are already on (All Repos, a shelf, a folder, a tag) and the list scrolls to its top.
- **Up and Down arrows** move the selection through the list whenever nothing else has the keyboard (no field, list or button reached with Tab) (at launch, after a click in the list, a pick in ⌘K, or a new sort or filter), and the list scrolls with it. A field, a sheet or the sidebar keeps its own arrows.
- **Sort** from the column titles: a click on **Name**, **Stars** or **Updated** sorts by it (A to Z, most first, newest first), a second click the other way, and a small arrow on the title shows it. A right-click on any title offers its two directions and **Recently Added** (the default, which has no column); in a fits list, **Best Fit** too. The **Name** title also offers the sort and the Language filter of a column you hid. Star strings like `18.2k`/`1.5M` are parsed. A new sort opens the list at the picked repo. Ties go by Recently Updated (newest first), then Name A to Z, so the order never jumps (many repos have the same star count); repos with no update date or no star count stay at the bottom either way. One setting for every shelf, folder, tag and category, kept across launches; the choice from before this version is carried over once. Fits lists keep their own order, Best Fit to start. List header shows the active sidebar filter title
- **Messages in the foot** — what a clone, a move, a check or a failed fits run says is one line there, with an x (no repo count, so the foot is empty when there is no news, no fits notes and nothing picked); the table never moves. A long one is cut at its end, the whole of it on hover; with several repos picked in a narrow list it gives way to their buttons
- Active search term shows as a dismissible chip in the header (set from command palette)
- Search: name, descriptions, category, GitHub link, website, tags, notes, use cases
- **⌘K** — open command palette to search or capture
- Edit from inspector

## Quick Capture

- **⌘N** — sheet to paste a GitHub URL (the old manual "New Project" form was removed in 1.14.0)
- **⌘V** — with a GitHub repo link on the clipboard and no text field focused, opens Quick Capture with it
- **Already shelved** — no fetch; an "Already on your shelf" card, and **Return** jumps to the repo in the list
- Fetches repo info from the **GitHub API** (name, description, topics, license, stars)
- **Auto-categorizes** the repo into a meaningful category (Database, AI / Agent, macOS, Workspace, Media, etc.) from its GitHub topics, description, and language — not just the raw language name
- **Calm layout** — one large link field on top (Return fetches, no Fetch button), the repo as a flat row (owner, stars, license, language, description), then Shelf, Category, Why and Notes as rows with their names on the left; **More details** and **Cancel / Save** sit in the footer. Fields are soft-filled, without borders, on the window's paper color
- Edit fields, then save into the SwiftData catalog
- **No-mouse flow** — from the command palette (⌘K): paste a URL → **Enter** fetches → **Enter** again saves (Save is the sheet's default button)
- **Capture Assist (on-device)** — on Macs with Apple Intelligence, **Fill with Apple Intelligence** (under More details) fills **use cases, a note, and tags** via guided generation. The note has its own **Notes** field on the form, so you see it before saving; with **auto-generate** on (default) it runs by itself in the background right after save, so the keyboard-only flow is untouched. Fill-only: your typed fields always win

Quick Capture uses a **solid sheet** (readable over any background), not a glass overlay.

Existing projects whose category was empty or just a language name are **re-categorized automatically** on launch, so they land in the right sidebar filter.

## Inspector (detail pane)

- Header, links, shelf
- Metadata, description, use cases, tags, notes
- **Metadata line** — stars, license (with its ⓘ) and GitHub's main language ("★ 349 · Apache-2.0 · Swift"); no category there, since it is the app's guess. In a narrow panel whole pieces move to a second line, never a word inside one
- **No clear license** — rows of repos in the no-clear-license group (no license, one GitHub could not identify such as NOASSERTION, or one reshelf does not know) show a small warning triangle in the License column; the same rule keeps them out of fits and asks before a clone. **Shelf → Move Repos Without a License to Yard Sale** moves only the ones with no license or an unidentified one (NOASSERTION, other) at once, never one reshelf simply does not know (Top Shelf included): it shows the count first, saves a backup, and only changes their shelf — nothing is deleted, clones stay on disk
- **License explainer** — an ⓘ next to the license opens a plain-language popover (what you *can* do, what you *must* do, and the takeaway) for MIT, Apache, BSD, ISC, MPL, LGPL, EPL, GPL, AGPL, EUPL, BUSL, PostgreSQL, CC-BY, WTFPL, public-domain, and more (matched by SPDX id or full name, by whole word); any other license text shows "Unrecognized license: read the LICENSE file" with a caution. When **License warnings** is on (Settings → General), copyleft/source-available repos (GPL, AGPL, MPL, BUSL…) and repos with **no license or an unclear one** (NOASSERTION) also show an automatic caution banner. Plain-language, not legal advice
- **Clickable tags** — click a tag to list every repo that has it
- **Your own tags** — the **+** after the tags adds one (Return; lower case, a space becomes a hyphen, a comma adds another; one already there by spelling is skipped); right-click a tag for **Remove Tag**. A tag half typed when you pick another repo is dropped, never added to the wrong repo. Refresh Info never changes tags
- **Links** — the GitHub link shows owner/repo in full, never cut; left-click opens GitHub / website in the default browser; right-click copies the URL
- **Added / Updated on GitHub** — when you saved it, and when the repo itself last changed on GitHub (not a local edit)
- **Local Copy** — the Cloned icon (a Mac with an arrow) next to the heading when cloned (orange when updates are waiting), clone status, on-disk path, **Reveal in Finder**, and **Open in** (installed editors + Terminal); when not cloned, a one-click **Clone Repo**
- Edit sheet — **Edit** at the left of the inspector's foot, **Delete** alone at the right end
- **Resizable** — drag the divider to set the inspector width (persists)
- **Folder** — the folder a repo belongs to, when it's in one (next to Added / Updated)

Extra metadata stays **inside this pane** (no fourth `.inspector()` column).

## Clone & updates (v1, no AI)

Cloning and update-checking are plain `git` — no analysis pipeline, no AI, and no `git-lfs` requirement (LFS smudge/clean filters are bypassed, so LFS repos like `zotero` still clone).

- **Clone Repo** — from the repo's right-click menu or the inspector's Local Copy section. Full clone into the repo's **category subfolder**: `~/reshelf/repos/<Category>/<repo>` (e.g. `~/reshelf/repos/AI Agent/Glyph`), so clones are grouped the same way the catalog is — point an AI agent at one category folder for focused reference. Falls back to `<owner>-<repo>` only on a name collision with a *different* repo. A clone counts only when reshelf made it (a small marker inside `.git`). Clones already in the default folder are marked when they're seen. In a custom clone folder, clones an older version made are marked once, the first time this version starts, and only where reshelf would have put them for a repo in the catalog. A custom clone folder never treats your own projects as clones, even when a folder is named like one, so Remove Local Clone and Pull leave them alone. Detection scans every category folder, so a clone is still found after you recategorize it. Legacy flat clones are tidied into category folders on launch. Rows show a **spinner while cloning** and a **disk badge** once cloned. Cloning never auto-opens Finder. In the right-click menu, Clone Repo carries the license in one short line ("MIT · fine to reuse", "GPL-3.0 · reuse only if licenses fit", "No license · read only"); the full rule is in the inspector. A repo whose license is not permissive (share-alike, limited use, no clear license) asks once before it is cloned, with its license group and what it allows.
- **Update check** — opening a cloned repo's inspector runs a cheap `git ls-remote` against the checked-out branch's upstream tip (the default branch when detached or when upstream lacks that branch; one read-only round-trip, no fetch, no objects downloaded; skipped when you have already moved on to another repo) and shows **✓ Up to date** or **↑ Updates available**. On-demand only — no background polling.
- **What changed** — under **Updates available**, the details panel lists up to 5 of the newest commits GitHub has and the clone does not (merge commits left out), with **See the changes on GitHub** for the full comparison. One GitHub request per repo and commit pair, kept for the session; it goes away after a Pull.
- **Pull** — when behind, a one-click **Pull** brings the clone level with upstream (also when upstream rewrote its history), then flips back to up-to-date. A clone with uncommitted edits or with commits of its own is skipped, never reset. A clone that is only ahead of upstream counts as up to date. A clone on another branch that upstream has is checked against that branch and stays on it.
- **Refresh Info** (**Shelf → Refresh Info for Top Shelf / for The Collector**) — re-reads GitHub for every repo on that shelf that is **not cloned**: star count, license and last activity are updated (Refresh Info never empties a license: when GitHub cannot tell, the one already there stays); description and website are filled only when empty; tags, notes, category and shelf are never touched. Progress and a summary (stars and licenses changed, repos no longer on GitHub) show in the list's status line. Repos GitHub answers "not found" for are listed by name with an offer to move them to **Yard Sale** (after a backup, never deleted); nothing moves without a yes, because GitHub also answers "not found" for private repos a token can't see. Cloned repos get the same refresh automatically after each **Pull**. One repo, or the picked ones, cloned or not: right-click → **Refresh Info**; there GitHub's description replaces the one shown. With a GitHub token it takes seconds, and a repo that did not change since the last time does not count toward GitHub's hourly limit; without one GitHub allows ~60 requests an hour and the run stops with a note.
- **Check Clones for Updates** (**File** menu, ⌘⇧U) — sweeps every cloned repo at once and flags the ones that are behind with an **orange dot** on their disk badge. Pair it with the **Cloned** sidebar filter to see exactly what needs pulling.
- **Pull Clones with Updates** (**File** menu, ⌘U) — pulls every clone the last check flagged, with the same rules as Pull (clones with local edits or commits of their own are skipped).
- **git** — clone, check and pull use Apple's Command Line Tools git (a plain message says to run `xcode-select --install` when they're missing). git never waits on a login prompt (private repos fail at once with a plain message), update checks stop after 60 s and pulls after 10 min, and a clone cut off midway doesn't count as cloned. The update check for a selected repo is kept for the session.
- **Live clones folder** — reshelf notices clones made or removed outside it (an agent's `shelf.py clone`, Finder) within a second or two, without switching windows; it stops watching while the app is hidden.
- **Local edits** — when a clone has tracked changes (Pull skips such clones), the Cloned column's icon says so on hover, and the inspector's Local Copy says so too. Checked when the repo is selected, during Check Clones for Updates and on Pull, never in the background.
- **Remove Local Clone** — right-click a cloned repo → **Remove Local Clone** (confirm dialog) moves the cloned folder to the **Trash** (recoverable) and removes an emptied category folder. The catalog entry stays; you can clone again anytime. Deleting a clone folder yourself in Finder is also fine — the disk badge and Cloned count notice and update on their own.

reshelf never executes anything on your behalf — clone, pull and update checks are the only git it runs, and a pull never touches edits or commits made in the clone.

## My Repos and Project fits

Which repos on your shelf help a project you are building? Add the project under **My Repos** and reshelf lists them (Kika's design, 10 Nov 2026).

- **Add** — the **+** next to My Repos (or **Shelf → Add Your Repos to the Sidebar**) lists your own GitHub repos, newest first, without forks and archived ones. With a token (Settings → Capture → GitHub) it lists private repos too; without one, type your GitHub user name to see the public ones. Tick and press Add.
- **Only when you ask** — fits are found once when you add a repo, then only when you ask (right-click the repo, the Shelf menu, or the buttons in an empty list). **New Fits** looks only at shelf repos saved or changed since that repo's last run and slots the ones that fit into the saved list by score; with nothing new it makes no calls and says so. **Analyze All Fits** looks at the whole shelf (and New Fits does too after the fits settings changed). Nothing runs on open or in the background. While it runs the list shows the step ("Reading READMEs: 12 of 25") and **Stop**.
- **How it matches** — on your Mac: your repo's README and description against what reshelf stores for every Top Shelf and Collector repo (name, descriptions, category, tags, use cases, notes, GitHub topics, a clone's README on disk), by shared rare words (TF-IDF). Words all your own repos share count less, and a shelf repo that fits many of your repos is pushed down, so the specific ones win. Then today's README of the best few (the fits limit plus 10) from GitHub, scored again. Only real fits are kept (a score cut and at least two strong shared words), best first whichever shelf, up to the limit in **Settings → Fits** (10, 15, 20 or 25; 15 to start); Top Shelf gets a small lift, so it wins a near tie. Yard Sale, your own repo, and any repo with no clear license (unknown licenses included) are never fits. If nothing comes close, it says so.
- **Fits settings** — **Settings → Fits**, for every repo: how many fits at most, **Same language only** (your repo's main language on GitHub), **Updated** (any time, last year, 6 or 3 months), **Licenses** (all, or hide GPL and AGPL), **Hide archived repos**. They apply when a run picks fits and to the saved lists at once; the footer says how many they leave out. One repo can have its own: right-click it → **Filter** opens the same form in a popover, filled from the main filter; any change makes it that repo's own (a small filter mark on its row), **Use Main Filter** undoes it, and Settings → Fits lists such repos with **Reset**. Own filters go into backups and exports.
- **Made room** — when a run's limit pushes saved fits off the list, one quiet line under the list says so ("2 older fits made room: Mantis, Folio. Show"). **Show** lists them in place; **Keep** puts one back for good (later runs keep it) and the weakest fit not kept goes instead. Right-click a kept fit → **Unpin** to let it compete like any other on the next run. They stay until the next run (also after a relaunch) and go into backups and exports.
- **All repos at once** — right-click the **My Repos** heading → **New Fits** or **Analyze All Fits** runs every repo in turn (each with its own filter), with one progress line and **Stop** at the top of the section; **Filter** there opens Settings on the Fits tab. Also in the Shelf menu (**New Fits for All My Repos**, **Analyze All Fits for All My Repos**).
- **The list** — the normal repo table, sorted from its column titles like every list, with **Best Fit** in their right-click menu (the start: best fit first; the other orders have one direction here); the Shelf column shows each fit's shelf, and a GPL or AGPL license says it is not for App Store apps. Search, shelf moves and right-click work as everywhere. A dot marks a fit new since the run before; the header says how many and when it ran; the footer says what is new, what is hidden, and a note when GitHub's limit cut the README reads short.
- **Why it fits** — the inspector shows one line on top of the usual parts, written by Apple Intelligence on your Mac (the shared words when it is not available).
- **Hide** — right-click a fit → **Hide from <repo> Fits**. It stays hidden through later runs; right-click the repo → **Show Hidden Fits** → **Show Again**.
- **Remove from Sidebar** — takes the repo and its list away after a labelled backup. The shelf repos are not touched.
- **Saved and backed up** — each repo keeps its last list, hidden ones and run time (SwiftData tables `MyRepo`, `RepoFit`). Backups and exports carry them (`myRepos`); Restore and Import add the repos this Mac does not have.
- **Sidebar** — your repos show the GitHub mark; after 5, **Show N more** / **Show less** keeps Categories in sight.
- **Agents** — the reshelf skill's `shelf.py fits`, `fits <repo>` and `fits --here` read the saved lists read-only, best fit first, with the same Fits filters. Agents never start a run. After checking a list, an agent clears it: `fits <repo> --hide <name>` for the ones that do not fit, `fits <repo> --used <name> --what "…"` for the ones it borrowed from (a `used` record, then hidden). They add lines to `~/reshelf/fits-inbox.jsonl`; reshelf applies them at launch and whenever it comes to the front, exactly as its own **Hide** (**Show Hidden Fits** brings them back), and `fits` leaves them out at once, so the next session does not read the same list again.

## Right-click menu, marks, Language filter

- **Right-click menu**: a row of icons on top: **Top Shelf**, **The Collector**, **Yard Sale** in their sidebar colors (the current one lit), then the **UI** mark. Then, in a fits list, **Reshelfed in <repo>**, **Unpin** and **Hide**; **Folder ▸** with your folders; **Refresh Info**; the clone group (Clone Repo, or Reveal Clone in Finder and Remove Local Clone); **Remove from Catalog** last and alone. No "…". A batch of rows gets the same menu (a shelf or the UI mark applies to all of them; a batch shelf move writes a backup first), with **Refresh Info for N Repos**.
- **UI mark** — "I like its UI" (a brush). It shows after the repo's name in the list (gray) and in the inspector ("You like its look"). The reshelf skill's `find` and `fits` print "UI: you like its UI", and `find --ui` lists every marked repo, so an agent that designs a screen studies their look first and says which one the idea came from; their code can still be used, by its license group. Backups and exports carry it.
- **Reshelfed** — repos whose code or idea went into one of your projects. Whenever a shelf repo shaped what an agent built (its code copied or adapted, or its idea: a pattern, a layout, an approach), the agent runs `shelf.py used <repo> --what "…"` (`--idea` for an idea) inside that project before it says the work is done, also when it opened a clone without the skill: one thank-you line in the project's `ACKNOWLEDGEMENTS.md` (repo, author, license, what, "idea:" for an idea), and a line in `~/reshelf/used-inbox.jsonl` that reshelf applies at launch and whenever it comes to the front (it never writes the catalog itself; a line for a repo not on the shelf waits). The inspector shows **Reshelfed in** with the projects; the **Reshelfed** row in the Library sidebar (the owl in one color) counts them; a fits row shows the owl when that repo already used it, and right-click → **Reshelfed in <repo>** sets it by hand. An idea can come from any shelf repo outside Yard Sale; code with no license or a limited-use license is refused. Every time `used` records a repo, the agent offers a GitHub star in one line and stars only on your yes; `shelf.py reshelfed` lists them all with license and star.
- **License filter** — right-click the **License** column's title (the **Name** title when License is hidden): **All Licenses**, then each license in the list by its name ("MIT", "No license"; in a fits list without the column's "not for App Store apps" note) with how many repos each. It works with the Language filter and UI Only, shows in the same chip, and a jump from ⌘K clears it when it would hide that repo.
- **Language filter** — right-click the **Language** column's title on any list (fits lists too; the **Name** title when Language is hidden): **All Languages**, then the languages in the list with how many repos each (GitHub's main language from the saved metadata), then **UI Only**. While one is on, it shows in the list's title row with an x that clears it. One setting for every list, like Sort; holding the pointer on it says "3 of 40", and a list it empties says so with **Show All**.
- **Fits** — GPL and AGPL repos rank lower (×0.7) and their row says "not for App Store apps". Why lines name one concrete feature of the shelf repo; one that repeats your own project's README instead is caught and written again.

## Folders

A **folder** is a grouping you make: "everything I cloned for project X". Deliberately not a category (those are a fixed taxonomy describing *what a repo is*) and not a shelf (that says how much you value it) — a project's worth of repos spans all three shelves and a dozen categories.

- **One folder at most** per project, so "what did I get for X" stays unambiguous.
- **Any project qualifies**, cloned or not. Uncloning must not eject a repo from the group that exists to make the cleanup possible.
- **Pull Repos** — right-click a folder → **Pull Repos** checks only that folder's clones against GitHub and updates the ones behind (clones with local edits are skipped).
- **Assign** — right-click a repo → **Folder ▸** lists your folders, marks the one it's in, and offers **New Folder** and **Remove from Folder**.
- **Sidebar** — folders get their own section after My Repos, shown only once one exists. Each row has a folder icon, a live count, and filters the list exactly like a category row.
- **Rename / Delete** — right-click a folder row. Rename refuses a name another folder already has, ignoring capitals. **Deleting a folder only ungroups**: its projects keep their shelf, their clone, their notes and everything else. A labelled backup is written first (the same for moving a batch of repos to a shelf). If that backup cannot be written, nothing changes. The confirmation says how many will be ungrouped and that nothing else changes.
- **Inspector** — a **Folder** row appears next to Added / Updated when a repo is in one.
- **Travels with the catalog** — folders are written into JSON exports *and* automatic backups. On import they're matched by **name**, case-insensitively, so two Macs that each made a "Photos app" converge on one folder instead of two. A file that carries no folder for a project leaves that project's folder alone.

## Batch actions

Select many rows, then act on all of them — built for the case that motivated folders: ~100 repos cloned for one project that have to be retired together.

- **⌘-click** toggles a row into the selection; **⇧-click** (or ⇧ with Up or Down) picks a range; a plain click drops the selection and selects one row.
- The batch is **separate from the inspector's selection**, so assembling one never costs you the detail view of what you were last looking at.
- **Act** — the footer shows "N selected" with an **Actions** menu; right-clicking *inside* the selection gives the same menu. Right-clicking *outside* it acts on that row alone, so a destructive action never lands on rows you weren't pointing at.
- **What you can do** — move them all to a shelf, add them all to a folder, remove their local clones, or remove them from the catalog. Both destructive actions confirm with a count and say what survives: clones go to the Trash and stay in the catalog; catalog removals are backed up first and leave files on disk alone.
- The selection resolves through the **visible list**, so the count can't promise an action over rows that have been filtered away; changing the filter or the search clears it.

## Settings

One 480 x 540 window for every tab (reshelf → Settings, ⌘,): General, Capture, Library, Layout, Fits, About. Flat rows: the label and one line of help on the left, the control on the right, one hairline between sections.

- **General** — **Theme** (System / Light / Dark, applies to every window), **Scroll bars** (off to start), **Sidebar tags** (Most used / Recently added), **License warnings** (inspector caution for copyleft, missing or unclear licenses; the ⓘ explainer is always there)
- **Capture** — **Capture Assist** (on-device Apple Intelligence fill of use cases / note / tags; fill right after each capture; **Fill** for repos without use cases, fill-only) and the optional **GitHub access token** (raises the API limit from ~60 to 5,000 requests/hour, sees private repos; Keychain only, with **Test** / **Remove**)
- **Library** — **Clone folder** (default `~/reshelf/repos`, clones grouped by `<Category>/<repo>`; **Choose** / **Reset**; only clones reshelf made count, and after a change a note says how many clones stay in the old folder), **Last updated dates** read from clones, the **Agent Skill**: **Install** for Claude Code (bundled `reshelf` skill to `~/.claude/skills/reshelf`; an old install is trashed, a symlinked one left alone) and **Save Copy…** for any other agent (the same folder, saved where you pick, never over an existing one)
- **Layout** — one list at a time, picked on top: the **Sidebar** sections, the **List** columns or the **Inspector** sections: drag into order, show or hide each (Library and Name always show), Reset to Default; the sidebar order is carried in backups and exports
- **Fits** — for My Repos: **Most fits** (10 / 15 / 20 / 25) and the filters (same language only, updated, licenses, hide archived); see [My Repos and Project fits](#my-repos-and-project-fits).
- **Guide** — not a tab: **Help → reshelf Guide** opens one screen of what is what: the three shelves, the row icons, the license groups, My Repos and Fits, the main keys, and the steps for using the shelf with an agent
- **About** — app icon, version, one-line description, **Check for Updates** and automatic checks (Sparkle), "Made by Kika" with three icon-only links (akakika.com, X, GitHub), **Acknowledgements** (the packages in the app with their license texts)
- One `AppSettings` row in SwiftData (appearance is stored separately in `@AppStorage`)

## GitHub metadata store

At launch the app also opens a **GRDB SQLite** database (GRDB = a Swift toolkit for SQLite) under `~/reshelf/database/opensource-shelf.sqlite` with tables for:

- **Repositories** — owner, name, URLs, branch, local path, status
- **Repository metadata** — stars, topics, license, language, etc.
- **Clone states** — clone status, path, head, sizes, errors
- **Ingestion jobs** — queued work with status and progress

When a repo is captured or imported, its GitHub metadata is recorded here (`CatalogCaptureIntelligenceService`), and the inspector reads the GitHub topics and description from it. The shelf itself (rows, shelves, folders) is **SwiftData only**; nothing new goes into this database.

## Technical stack

| Piece | Role |
|-------|------|
| SwiftUI | UI |
| SwiftData | Catalog + settings |
| GRDB 7.x | Intelligence SQLite |
| GitHub REST | Quick Capture |
| Apple Intelligence | On-device Capture Assist fills (no key, no cloud) |
| Sparkle | Signed in-app updates from an EdDSA-signed appcast |
