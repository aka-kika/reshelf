# Changelog

All notable changes to **reshelf** are documented here. This project follows
[Semantic Versioning](https://semver.org/) loosely while pre-1.0.

## [Unreleased]

### Planned (v2 — first up)
- **GitHub login inside the app** — connect your GitHub account (read-only) to
  improve recommendations. See [v2.0-roadmap.md](v2.0-roadmap.md).

## [1.21.0] — 2026-12-31

### Important
- **Your GitHub token stays in the Keychain.** macOS's own cache of web answers also saved it, as plain text, in reshelf's folder under `~/Library/Caches` on your Mac. reshelf no longer uses that cache for GitHub, and deletes the old one the first time this version opens. If you want to be extra safe, make a new token on GitHub and delete the old one.
- **"Create a read-only token" opens the right GitHub page,** filled in: read-only, for one year. It opened the page for older tokens, where the box for private repos gives full control of them.

### Changed
- **Refresh Info asks GitHub "did it change?" for the whole shelf.** With a token, a repo that did not change no longer counts toward GitHub's hourly limit. Before, that worked only for the last few hundred repos asked about. Idea from gitdrive.
- **The Collector has its own icon:** a jar of finds, drawn for reshelf (it was a cabinet).
- **Messages sit in the list's foot.** What a clone, a move, a check or a failed fits run says shows there, on one line, with an x to close it. Before, it opened over the table and pushed the list down. A long message is cut at the end; hold the pointer on it to read it all. With several repos picked in a narrow list, the message gives way to their buttons. The foot no longer counts the repos: the sidebar has the number beside each row. With a filter on, hold the pointer on it in the title row for "3 of 40".
- **Why I Saved This:** Return saves the note and folds it; Shift-Return adds a line. Opening an empty note puts the cursor in it.

### Added
- **Acknowledgements in Settings > About:** the open-source work inside reshelf (GRDB, Sparkle, the Git logo) with its full license texts. They were missing from the app.
- **A mark for your notes in the list:** a repo with a Why I Saved This note shows small lines after its name; hold the pointer on them to read the note.

### Fixed
- **The sidebar slides open.** On macOS 27 it slid closed but came back in one jump; now it moves both ways, like the details panel. With Reduce Motion on it changes at once.
- **An erased note is gone.** A note erased down to a line break still showed the note mark. Notes are now saved without the spaces and line breaks around them. Restore from Backup and Remove Duplicate Repos follow the same rule.
- **Why it fits names the other repo's feature, not yours.** Some reasons described your own project (a "one-click Pull" for a notes app). New reasons no longer see your README, and a saved one that repeats it is written again the next time New Fits finds something new, or with Analyze All Fits.
- **A clicked row turns blue in every list, and ⇧ with Up or Down picks more rows from it.** Both worked only in the list open at launch; in the others the row stayed gray.
- **A note typed back to its older words is saved.** When the note had been changed in Edit or by another app since you opened the repo, Return closed the box without saving.
- **Selected text shows.** With the Graphite accent color, text selected in Why I Saved This, a new tag, Quick Capture and search had the gray of its box and looked unselected. It is blue now, with every accent color.
- **The main button of a sheet has reshelf's blue in light mode** (Save, Import, Done); it was the system's bright blue on macOS 27.

## [1.20.0] — 2026-12-21

### Changed
- **The repo list is a table.** One line a repo, with columns for the name, shelf, category, language, stars, license, when GitHub last saw a change, and whether it is cloned; rows are shaded in turn. The description shows when you hold the pointer on a name, and tags stay in the details panel. Picking rows works as in Finder: ⌘-click, ⇧-click, and ⇧ with Up or Down.
- **Change a repo's category in the list:** click the category of the repo you picked and choose another from the list, or None. With several repos picked it changes them all, after a backup.
- **Sort and filter from the column titles.** Click Name, Stars or Updated to sort by it, and again for the other way; a small arrow shows which. Right-click any title for its sort and Recently Added (Best Fit in a fits list); right-click Language to show one language or UI Only (with Language hidden, right-click Name). A filter that is on shows in the list's title row with an x. The Sort and Language buttons are gone.
- **Search sits beside the sidebar button**, in the same place whatever list you are in (⌘K as before).
- **New shelf icons:** Top Shelf a star (sage), The Collector a cabinet, Yard Sale a wave goodbye (coral).
- **Calmer colors:** the list's title row and foot have the table's color, and the details panel has the sidebar's softer shade.
- **Straight rows:** the table's shaded rows and the picked row run edge to edge, without rounded ends. In light mode the shaded rows are a touch stronger, so they show on a bright screen.
- **Details panel:** the repo's name opens it on GitHub; the text sits 20 pt from the column line on both sides (the left was 28); the header icon is 24 pt beside the 15 pt name; the use-case marks sit on the middle of their first line.
- **Settings:** Layout shows one list at a time (Sidebar, List or Inspector), so each fits without scrolling; the Library tab has the Git logo, as All Repos in the sidebar; the clone folder reads `~/reshelf/repos`.
- **Smoother scrolling** through a long list (about half the work per scroll).
- **Click the list you are in again** (All Repos, a shelf, a folder, a tag) to go back to the top of it.

### Added
- **Refresh one repo:** right-click a repo → Refresh Info reads its stars, license, language, last update and description from GitHub again (Refresh Info for 3 Repos with several picked). With several repos a backup is saved first. Before, only a whole shelf could be refreshed.
- **Reshelfed counts ideas too:** the agent skill records a repo whose idea shaped your project (a pattern, a layout, an approach), not only copied code, from any license, with "idea:" in the thank-you line. Agents record it before they say the work is done, also when they open a clone without the skill.
- **Filter by license:** right-click the License title (the Name title when License is hidden) for each license in the list with how many repos have it, like the Language filter.
- **Choose the list's columns:** Settings → Layout → List shows or hides each column and drags them into your order, like the sidebar and the details panel (Name always shows; macOS 14.4 or later).

## [1.19.0] — 2026-12-21

### Added
- **Several tags at once.** Pick a tag, and a bar under the list title offers the tags most common among those repos; each one you add keeps only the repos that have it too. Each picked tag has an x, and **Reset** goes back to All Repos.
- **Add your own tags** with the **+** after a repo's tags in the details panel; right-click a tag to remove it.
- **What a Pull would bring:** under "Updates available", the details panel lists the newest commits GitHub has and your clone does not, with a link to every change on GitHub.
- **Tags in ⌘K:** tags that match what you type show above the repos; pick one to open its list. Start with **#** to search tags only (`#swift`), and Return opens the best matching tag. "menu bar" finds `menu-bar`.
- **The language** GitHub gives a repo shows on the Metadata line ("★ 349 · Apache-2.0 · Swift").

### Changed
- **Tags show #** in the sidebar and in Settings, instead of a tag shape.
- **No category on the Metadata line:** it is the app's guess, not a fact about the repo. The list row still shows it.
- **Stepping through clones with Up and Down is lighter:** a clone you only pass over is no longer checked against GitHub.
- **Even spacing in the details panel.** Every heading has the same room under it, and every line between sections has the same room above and below it, in the same quiet line color as the columns. The message line over the list starts on the rows' edge.
- **Fewer colors.** The Cloned icon, the UI brush in the list and GitHub's star are gray; the blue, the sage heart and the coral box stay. The right-click menu keeps its colored icons.

### Fixed
- **A full disk no longer half-saves:** moving several repos, the UI mark, Reshelfed, folders and My Repos go back to how they were when the save fails, with no "Moved" or "Added" line. Import and Restore change nothing else then (not My Repos, not the sidebar order), and an import's new folders are saved with its repos or not at all. A launch that cannot put the newest backup back adds no sample repos.
- **Deleting a repo while it starts to clone** can no longer crash the app; the clone still lands.
- **A repo added under My Repos keeps its language** even when Find Fits is stopped right away.
- **Why I saved this stays marked as edited** when it could not be saved, so leaving the box tries again.
- **Stop on Find Fits shows no error:** stopping while GitHub was still answering said "Couldn't reach GitHub: cancelled".
- **Refresh Info and Pull update GitHub's language, topics and archived flag** too, so the Metadata line, the Language filter and Fits see them.
- **A GitHub link changed in Edit** gets the new owner's icon and the new repo's GitHub info.
- **Less waiting after a clone, a capture or a backup:** a clone change no longer reads all of GitHub's info again (only a real write does), the clone folder is read once at launch and off the main thread, Quick Capture looks up duplicates in a table instead of reading every link per key press, a "Before…" backup no longer reads itself back, and the unused fetch log in the GitHub info store is no longer written (its old rows are cleared at launch).
- **A tag list with no repos left says so** ("No repos tagged #…") instead of "Your shelf is empty".
- **Taking a tag off the bar** no longer keeps rows you had picked with ⌘-click while they are hidden.
- **A clone that fails while you look at another repo** still shows why when you go back to it.
- **A tag that cannot be saved is put back** as it was, so the panel and the counts agree.
- **Clicks and the sidebar are quicker on a big shelf.** Picking a repo, Up and Down, and picking a sidebar row no longer sort the whole list and recount every shelf, folder and tag again; that happens only when the shelf changes. The details panel is no longer rebuilt for every repo you pick. On a test shelf of 1,155 repos the app does about half the work per click. Nothing on screen changes.
- **The Edit window and the Remove question stay with the repo they were opened for,** even if a link from another app picks a different repo while they are open.

## [1.18.0] — 2026-12-18

### Added
- **Save by link takes a note:** `reshelf://add?url=<GitHub URL>&note=<words>` saves the words as the repo's Why I Saved This. A repo already on the shelf gets the words added below its note. The plain link works as before.
- **The skill shows your notes:** `shelf.py find` and `fits` print a `note:` line under each repo with your Why I Saved This, on one line. The skill's docs explain the note link.

### Changed
- **Sort has a direction.** The Sort menu has two parts: Sort by (Recently Added, Recently Updated, Name, Stars) and Direction (Newest First / Oldest First, A to Z / Z to A, Most First / Fewest First). Equal rows go by Recently Updated, then Name, so the order stays put. The setting is kept across launches, the same for every shelf; your old choice is carried over. Fits lists keep their own Sort.
- **The license under Clone Repo in the right-click menu is one short line**, like "MIT · fine to reuse". The full rule stays in the inspector.
- **No copy button beside the GitHub link** in the inspector. Right-click the link to copy it.
- **New icons for the shelves and Cloned**, each its own sign: Top Shelf a heart (sage), The Collector a full tray, Yard Sale a box (coral), Cloned a Mac with an arrow. Yard Sale no longer shares the tag with Tags, The Collector no longer shares the stack with Categories, Top Shelf no longer shares the books with Library.
- **Quick Capture is calmer.** One large link field on top (Return fetches), the repo as a flat row with no box, Shelf, Category, Why and Notes as rows with their names on the left, and More details, Cancel and Save in the footer. Fields have a soft fill instead of borders, on the window's paper color, light and dark. More details holds Name, Website, Summary, About, Use cases, Tags and Flags, and "Fill with Apple Intelligence" in the link color.

### Fixed
- **Quick Capture no longer folds away while you type.** More details had a second GitHub link field; typing in it cleared the fetched repo and closed the form. It is gone; the link is at the top, and More details keeps Website.
- **Up and Down arrows move through the list**, once you clicked a row; it scrolls only when the row would leave the screen.
- **Search Return looks everywhere.** Words typed in ⌘K and Return search all repos (the list goes to All Repos), not only the shelf or folder you were in. Opening a repo from ⌘K (or Show in List) clears a Language or UI Only filter that would hide it.
- **The details panel says the license in plain words:** "No license" when GitHub found none (it showed nothing), "Unclear license" for GitHub's NOASSERTION, the same words as the right-click menu. The category shows even without stars or a license.
- **The Sort button says the order** when it is not the default ("Name, Z to A"), and the Direction choices are words only (the arrows read the wrong way round).
- **A row's description shows in full on hover.**
- **⌘T / ⌘Y go on down the list.** When a move takes the selected repo off the list you are in, the next row is selected. Before, the moved repo stayed selected while hidden, and the next ⌘Y moved it again.
- **Why I Saved This has the same heading as the other sections** in the inspector (small capitals, the fold arrow at the end of the line, a small mark when folded with a note inside), and its text box no longer shows a scroll bar.
- **Why I Saved This opens when it has text**, and saves if you pick another repo while typing. Its empty hint says "The reason you saved this" (it said "cloned"), here and in Edit.

## [1.17.3] — 2026-12-12

### Added
- **Save Copy of the agent skill** (Settings → Library → Agent Skill) for agents other than Claude Code: the same folder Install uses, saved where you pick.
- **The skill:** `shelf.py find --ui [terms]` lists the repos marked for their UI, Top Shelf first, for design work; after every `used` the agent offers a GitHub star in one line (stars only on a yes).

### Fixed
- **The sidebar button works when the sidebar is closed**, at any window size.
- **Each sidebar section opens at its top.** Switching from a long list to a short one no longer lands deep in the new list.
- **Sidebar rows no longer show through behind the top row** when you scroll.
- **The list title sits in place from the start:** after launch or entering full screen it no longer starts too far to the right until the window is resized.
- **GitHub emoji codes** like ":cherry_blossom:" no longer show as text in repo descriptions.
- **Settings:** long tabs end above the window's edge, Capture Assist's rows dim together on a Mac without Apple Intelligence, and About has even spacing, readable small text and a switch for automatic updates.
- **Agent lines wait instead of being lost:** a fits line naming a renamed repo two shelf repos share waits for her pick, and a line written with only a repo's name finds its one repo.
- **A license choice ("MIT OR GPL-3.0") counts as the freest of its licenses**, in the app and the skill.
- **Shortcuts and the search panel stay with the window in front:** shelf shortcuts do nothing while Settings is in front, and a click in another window closes the search panel without acting there.
- **Remove from Sidebar on an empty shelf** still writes its backup, and Restore puts its My Repos back.
- **The skill** reads months as calendar months like the app, sorts an older fits list as the app does, and its clone never waits on a login prompt.
- **Faster on a big shelf:** a clone or a remove no longer rescans the clone folder, returning to the app no longer reloads everything, the sidebar counts in one pass, and launch, restore, the search panel, Recent tags, Hidden Fits and fits runs do less work. Nothing on screen changes.

### Changed
- **Softer colors:** a soft dark and a linen light, with one quiet blue for switches, picked segments and links. Titles are no longer bright white; thin lines stop at the content's edges.
- **A calmer top row:** macOS places the traffic lights; the sidebar and inspector buttons stay in place when a panel closes; the icons above the list share one dim color; the list title moves with the sidebar.
- **Pick what the sidebar shows:** the menu at the sidebar's foot shows everything, or only My Repos, Folders, Categories or Tags under Library.
- **Recent searches:** the search panel (Cmd-K) lists your last searches first, and its list scrolls.
- **One word, repo:** All Repos, Clone Repo, "29 repos".
- **The inspector** shows a repo's shelf as its icon, and Edit and Delete sit in a foot on the list foot's line, Delete alone at the right. The GitHub link shows owner/repo in full with a copy button; "Updated" reads "Updated on GitHub"; Use Cases no longer opens with a filler line.
- **New marks:** Top Shelf is `books.vertical.fill` in sage (one color with a light and a dark value) wherever it was the amber star: sidebar, list row, inspector, menus, Guide. The yellow star stays only for GitHub's star count. All Repos shows the official Git logomark in one color (Git Logo by Jason Long, CC BY 3.0; ACKNOWLEDGEMENTS.md).
- **The right-click menu is narrower:** the license under Clone Repo is on short lines. Before macOS 27, where a menu item cut a long second line short, the lines are grey items of their own, so every word shows.
- **The clone's path** in the inspector starts with ~ and goes on a second line instead of cutting its category folder; the copy button sits beside the GitHub link; use-case icons are ink, not a second blue.
- **Settings → Library:** "reshelf skill for other agents" and Choose… for the clone folder.
- **The Guide** says how to get the skill for another agent, and that your agent offers a star when it uses code.
- **Settings in one size:** every tab in the same window, a Layout tab for the sidebar and inspector lists, and the Guide under Help.
- **Licenses in plain groups,** the same words in the app and for your agent. The license shows when you clone, and a repo you may only learn from or only read asks once before it is cloned.
- **Fits leave out repos with no clear license.**
- **No scroll bars** unless Settings, General, Scroll bars brings them back.
- **The agent skill** says each repo's license group first, refuses to record borrowed code the license does not allow, and lists what your projects used with an offer to star them on GitHub, only after you say yes.

## [1.17.2] — 2026-11-22 (build 45)

### Added
- **Agents clear the fits they checked.** After reading one of your repos' fits, an agent hides the ones that do not fit (`shelf.py fits <repo> --hide <name>`) and marks the ones it borrowed from (`--used`, which also records Reshelfed), so the next session does not read the same list again. reshelf hides them in its own list the next time it comes to the front, exactly like Hide from <repo> Fits; Show Hidden Fits brings any of them back. The agent skill says to do this after every fits check.

## [1.17.1] — 2026-11-11 (build 44)

### Fixed
- **The agent skill no longer names the app's maker.** `shelf.py` showed "UI: Kika likes its UI" for repos with the UI mark, and the skill's notes used one of her projects as the Reshelfed example. It now says "UI: you like its UI" and "reshelfed in: <your project>". Install the skill again from Settings → Library → Agent Skill.

## [1.17.0] — 2026-11-11 (build 43)

### Added in build 43 (round 3, 11 Nov)
- **Reshelfed: a thank-you when code is borrowed.** When an agent copies code from a shelf repo into one of your projects, the reshelf skill's `shelf.py used` adds a line to that project's ACKNOWLEDGEMENTS.md (repo, author, license, what was borrowed) and tells reshelf, which shows "Reshelfed in <project>" in the inspector. A **Reshelfed** row in the Library sidebar, with the owl in one color, counts those repos. It refuses a repo with no clear license; a GitHub star only on your yes.
- **The UI mark.** One toggle per repo for "I like its UI" (the brush). It shows on the row, in the inspector, and the skill tells agents you like its UI so they study its look first and can still use its code.
- **Language filter** next to Sort, on every list (fits lists too): Any Language, then the languages in that list with counts, then UI Only. Just the icon until you pick; then the name shows beside it.
- **New right-click menu:** Top Shelf, The Collector and Yard Sale as colored icons on top (the current one lit) with the UI mark after them; then Folder with your folders, the clone group, and Remove from Catalog last and alone. In a fits list it also has **Reshelfed in <repo>**, to mark a fit you already used.
- Backups, exports, Restore's put back and Remove Duplicate Repos carry both marks.

### Changed in build 43
- **Fits:** GPL and AGPL repos rank lower (they can't ship in App Store apps) and their row says so. Why lines name one concrete feature; your lists get new why lines and a full check on the next run. A fit already used in that repo shows the owl.
- **Clones folder:** watched as soon as it exists (after the first clone, or when you come back to the app), not only after a relaunch. Check Clones for Updates looks for local edits only in clones that are behind (one git status each), not in every clone.

### Fixed in build 42 (review of build 41, 10 Nov)
- **Crash:** Check Clones for Updates no longer crashes when a repo is removed while its check runs (the inspector had the same, rarer case).
- **Backups:** fits activity (a run, Hide, Keep, a filter) replaces the newest routine backup instead of adding one, so it no longer pushes your shelf history out of the 30 routine backups. "Before …" backups are never replaced.
- **Analyze All Fits keeps the why lines** already written; only fits new on the list get one.
- **A failed run says so** above a saved list (it was silent), and the saved list stays. A search with no hits in a fits list says No search results, and the header counts matches ("1 of 5 fits match"), never "0 fits".
- **Remove from Sidebar** removes nothing when its backup can't be written, and says so. **Stop** after adding several repos stops all of them, not only the first.
- **New Fits** keeps a saved fit whose repo changed but was not looked at again this run (it used to drop off with no way back).
- **Speed:** the clone watcher ignores git's own writes in a clone (git status, fetch); shelf keys are remembered instead of parsed on every redraw; a backup fetches the catalog once; the menu bar is checked only when it changes; a run over all your repos reads each shelf README once.

### Changed in builds 36 to 41
- **Best fit first, real fits only.** No fixed 10 and no fixed Top Shelf slots: a list holds the repos that really fit, best first whichever shelf, up to the limit you pick. Top Shelf gets a small lift and wins a near tie; each row names its shelf instead of shelf headings.
- **Specific fits win.** Words all your own repos share count less, and a shelf repo that fits many of your repos is pushed down. On a real shelf of 11 own repos, shelf repos listed for 3 or more of them went from 11 to 2. GitHub topics now count; Apple's sentence embedding is no longer used (for a Mac cleanup app it ranked a notes app above the uninstallers that fit).
- **New Fits looks only at what is new** (shelf repos saved or changed since the last run) and slots them into the saved list; with nothing new it says so without asking GitHub. **Analyze All Fits** looks at the whole shelf.
- **Settings → Fits:** most fits (10, 15, 20, 25), same language only, updated lately, hide GPL and AGPL, hide archived. They apply to runs and to the saved lists at once.
- **My Repos** shows the GitHub mark, and its first 5 with Show more / Show less.
- **Settings tabs fit their content** (no more mostly empty window), and the Guide tab explains My Repos and Find Fits.
- **New Fits** (only repos new since the last run) and **Analyze All Fits** (the whole shelf) are the menu names.
- **No "…" in any menu item or button**: File, Shelf, right-click menus, Settings buttons, Start Dictation. The app menu keeps the system's one Settings item (⌘,). Progress text like "Cloning…" stays.
- **A filter per repo:** right-click a repo under My Repos → **Filter** (same form as Settings → Fits, in a popover); **Use Main Filter** goes back; Settings → Fits lists repos with their own filter, each with **Reset**. Saved in backups; the agents' `fits` says which filter a repo used.
- **All repos at once:** right-click the My Repos heading → **New Fits** / **Analyze All Fits** (one after another, one progress line, Stop), and **Filter** to open Settings → Fits. Also in the Shelf menu.
- **Made room:** a run that pushes saved fits off because of the limit says so under the list ("2 older fits made room: … Show"); **Keep** puts one back for good and the weakest other fit goes instead. Right-click a kept fit → **Unpin** undoes it.
- **Sort in fits lists:** the same Sort button as every other list, with **Best Fit** first (and the start).
- **Live clones folder:** reshelf watches its clone folder (FSEvents, coalesced, off while the app is hidden), so a clone an agent made or a folder trashed in Finder shows without switching windows. Idea from SkillDeck (MIT); no code taken.
- **Local edits mark:** a cloned row says "local edits" (and the inspector explains it) when the clone has tracked changes, so Pull skipping it is no surprise. Checked when you select the repo, with Check Clones for Updates, and on Pull; never a scan of every clone. Idea from cortex (MIT); no code taken.
- **Sidebar order in Settings:** Settings → General → Sidebar lists the sections (Library, My Repos, Folders, Categories, Tags) to drag into order and show or hide, with the same list as the Inspector's (one shared component); Reset to Default. Backups and exports carry it.
- **No sparkle icons:** the Capture tab shows a tray, Quick Capture's AI Suggestions a lightbulb.
- The skill's `shelf.py fits` follows the new order and the Fits filters.

### Added
- **My Repos and Project fits.** Add your own GitHub repos to the sidebar (the + next to My Repos: a popup lists your repos; without a token, your public ones by user name). Click one and the list shows the repos on your shelf that fit it: Top Shelf first, then The Collector, with a dot on fits that are new since the run before. The inspector shows **Why it fits** on top, one line written on your Mac by Apple Intelligence (the shared words when it is not available).
- **Runs only when you ask.** Fits are found once when you add a repo, then only with **New Fits** (right-click the repo, or the Shelf menu). It reads your repo's README, compares it with everything on Top Shelf and The Collector, reads today's README of the best 25, and saves the list with the time it ran. Nothing runs on open or in the background. **Stop** ends a run and keeps the saved list.
- **Hide from <repo> Fits** (right-click a fit) keeps a repo out of that list through later runs; **Show Hidden Fits** brings it back. **Remove from Sidebar** takes the repo and its list away, after a backup; the shelf repos are untouched.
- Your repos, their fits and hidden ones go into backups and exports, and come back with Restore and Import.
- **Agents see the fits:** the reshelf skill's `shelf.py fits`, `fits <repo>` and `fits --here` read the saved lists, read-only.

## [1.16.1] — 2026-10-25

Fixes from the 24 October review (Grok's pass), its second check, and the seven leftovers on the Runway card.

### Fixed
- **Clones in a custom clone folder made before 1.16.1 keep their Cloned badge.** On the first launch, a clone at the exact folder reshelf would have used for a catalog repo, with that repo as its origin, gets the marker. Clone no longer makes a second copy of it, and Remove Local Clone reaches it. A clone folder set to the default path by hand counts as the default.
- **Update checks and Pull follow the checked-out branch.** A clone on another branch that upstream has is compared with that branch and stays on it after Pull. Tags are fetched only after the safety checks, and a tag moved onto a local commit still protects it.
- **Labelled "Before …" backups stop at the newest 40,** told apart by file name, so pruning no longer opens every backup. A labelled backup from 1.16.0 is renamed, not deleted, when it ages out.
- **Backups written in the same second keep their order.** A new one is numbered above the others instead of into a gap a prune left, where it sorted as older and was pruned at once.
- **A timed-out git command no longer closes pipes another thread is reading.** The 1.16.0-review change that did is reverted; the readers finish on their own.
- **Import GitHub URLs, Import Catalog and Restore use the save result.** A repo that could not be saved is not counted, the run stops and keeps the links, and the unsaved rows are taken back out. Edit puts the repo back as it was on a failed save, so Cancel keeps nothing.
- **The save-failed alert is a sheet on the front window,** not a modal run from async code that could freeze with a sheet open.
- **Refresh Info keeps a hand-typed license** when GitHub reports none or NOASSERTION. A real license from GitHub still replaces it.
- **Coming back to reshelf rescans the clone folder off the main thread.** A scan that started before a clone or a removal does not overwrite the newer index.
- **Icons fit inside 64 pt** (wide ones were larger) and are resized with ImageIO, safe off the main thread.
- **An avatar that failed is not asked for again for a day,** one entry per owner, so a relaunch or a bulk import does not ask once per repo.
- **Quick Capture's second fetch clears the first repo's "Why you're saving this" too,** and keeps anything typed while the fetch ran.
- **⌘T, ⌘Y and ⌘⇧G move only the batch rows the list shows,** clear the batch afterwards, and a batch of one moves that row.
- **A clone cut off before any data arrived is replaced by the next Clone.** A hidden file beside the target marks a clone reshelf started; a checkout someone made with no commits is still left alone.
- **A blank folder rename is ignored** instead of saying the name is already used.
- **The agent skill reads a clone's identity from the origin remote only,** like the app.
- **features.md says where a category outside the sidebar set shows** (All Projects and search).
- **The restore preview reads the backup file off the main thread.** Choosing a backup no longer decodes it on the thread that draws the window.
- **Clone no longer replaces a checkout that has no commits yet.** Only a clone that never wrote its index is moved to the Trash. Anything else is left in place and reported as in the way.
- **The metadata lookup no longer has a dead second URL check.** It matches the GitHub link, then owner and name. The docs say the same.
- **Edit refuses a name that is only spaces.** Save stays off, so a row cannot become blank.
- **A repo named like a compound topic is categorized from that name.** browser-use lands in Computer Use even when GitHub sent no topics.
- **Renaming a folder onto an existing name is refused.** Capitals do not make it a different folder, same as creating one.
- **Move N Clones to Trash lists every failure.** An earlier clone that could not be moved is no longer replaced by the last message.
- **Send to reshelf stops when the save fails.** It no longer fetches an icon or runs Capture Assist for a repo that was not saved. Quick Capture already stopped.
- **A failed Send to reshelf link says why.** The list status line shows the reason instead of only beeping.
- **Why I saved this reports a failed save.** Leaving the field saves through the same path as the rest of the catalog, so a full disk shows the alert.
- **A failed save no longer finishes the one-time category merge.** Clone folders stay put, and the merge runs again next launch.
- **Remove Duplicate Repos keeps Local-First and Self-Hosted.** A flag set on either copy stays set, and it counts when choosing which copy to keep.
- **Emptying the shelf is remembered immediately.** A quit in that moment no longer lets the next launch restore every repo.
- **Picking a repo in Search shows it, even when a filter was hiding it.** The list goes back to All Projects and the search box clears.
- **The inspector no longer shows another owner's description when this repo has no metadata row yet.** The lookup matches owner and name, not the bare repo name.
- **Two quick Send to reshelf links for the same repo save it once.** The duplicate check runs again after the GitHub fetch.
- **Fetching a second link in Quick Capture clears the first repo's note, use cases and flags.**
- **Return while Quick Capture is still fetching does not start a second request.**
- **A catalog restored at launch is classified.** The one-time category tidy no longer marks itself done while it is still looking at the empty list from before the restore.
- **Import GitHub URLs writes a labelled backup before it adds anything.** If that backup cannot be written, nothing is imported and the links stay in the box.
- **The agent skill's folder map cannot be pointed outside the clone folder.** A category name is cleaned the same way the app cleans one, so "." and ".." and slashes stay inside the clone root.
- **Refresh Info no longer says every repo is cloned when some have no GitHub link.** It says so.
- **A clone is recognized from its origin remote only.** Another github.com link in the git config no longer decides which repo the folder is.
- **Saving a repo and deleting it in the same moment no longer crashes.** The metadata step checks the row is still there before it reads it.
- **C, C++ and C# stay three tags.** The sidebar no longer folds + and # out of a tag.
- **Search finds a repo by its owner or its website.** Both links are part of the search.
- **A custom category is no longer filed under a shorter one.** Client does not show under CLI, and Multimedia does not show under Media. The sidebar matches the whole category name.
- **A repo or an owner named tree or blob can be captured.** Those words are only skipped when they come after the repo, as in a link to a file or a branch.
- **A backup taken before you had any folders can take a repo back out of a folder.** The file now records an empty folder list instead of leaving the list out.
- **GitHub's second rate limit stops Refresh.** A 403 that carries Retry-After is treated as the limit, so Refresh does not keep asking.
- **Quick Capture does not fetch a README.** The docs no longer say it can.
- **A few doc lines now match the app.** ⌘K does not keep recent searches. The agent skill installs from Settings → Library, and it is the only skill in extras. The GitHub token is already in Settings → Capture. An emptied shelf is not refilled from a backup.
- **Restore no longer brings back a folder you deleted when it has nothing to restore.** A folder is created only when a repo coming back from that backup uses it.
- **Clone no longer deletes a file that is sitting where the clone would go.** An empty leftover folder goes to the Trash. Anything else stops the clone and stays put.
- **Quick Capture has a Notes field.** The note Capture Assist writes is on the form before you save.
- **⌘-click adds to the row you already clicked.** The batch count matches the rows that look selected, and ⌘T, ⌘Y and ⌘⇧G move that batch.
- **Put back changes restores the shelf, tags, notes and folder only.** Name, links, description and category stay as they are. The restore sheet already said this.
- **A backup taken before a big change is not deleted when the 30 routine snapshots fill up.** Restore from Backup can still find that undo point.
- **Import GitHub URLs keeps a link that failed.** Offline, or with a bad token, the links that didn't import stay in the box for the next try. Duplicates that were skipped do not.
- **The one-time category merge no longer moves folders inside a custom clone folder.** That folder can hold your own projects, and the merge does not check that a folder is a clone.
- **Moving a batch of repos to a shelf, and deleting a folder, write a labelled backup first.** If that backup cannot be written, nothing changes. Restore from Backup can undo either one.
- **A backup that cannot be written no longer says it was saved.** Delete, Remove Duplicate Repos and the Yard Sale moves stop, and say to check the disk has free space.
- **The Website link opens only web pages.** A homepage set to `file://` or `smb://` is no longer handed to Finder.
- **Shelf moves, tags, notes and folder changes are backed up within 2 seconds,** the same as adding or deleting a repo. Before, those waited until you quit.
- **Deleting a repo while it is cloning no longer crashes.** The status line keeps the repo's name from before the clone started.
- **A custom clone folder no longer treats your own projects as clones.** Remove Local Clone and Pull only touch clones reshelf made (a marker written when the clone finishes). Clones already in the default folder are marked the first time they're seen. A checkout in a folder you chose is left alone, and the agent skill follows the same rule.

### Cleanup (2026-10-20, no change in what the app does)
- Removed dead code left from the old intelligence engine: the unused status
  pipeline (`CatalogIntelligenceStatus` and the resolver's snapshot path), the
  AI insight and score record types, unused database, git, folder, bridge and
  updater helpers, and the unused `extras/afm-harness` script. Database tables
  stay, so the store does not change.
- Clones: the never-used partial-clone (`blobless`) option is gone; clones are
  the same full clones as before.
- Fixed outdated code comments and three stale doc lines.

## [1.16.0] — 2026-10-20

Fixes from the 2026-10-20 code review (28 findings from three reviewers, each checked in the code; 27 fixed, one waits for a decision), plus a What's new sheet.

### New
- **Restore from Backup can undo a change** ("Also put back changes to repos I still have"), and backups taken before a big change say what they were for. Details under Fixed.
- **What's new:** this list, once after each update, and from **Help → What's New in reshelf**.

### Fixed (urgent)
- **Restore from Backup can now undo a change, not only bring back deleted repos.** Turn on **Also put back changes to repos I still have** and the repos that changed since the backup get their shelf, tags, notes and folder back; the sheet counts them first. Backups taken before a big change say what they were taken before ("Before moving 12 repos to Yard Sale"), so the right one is easy to pick. Restoring writes a backup of the current state first.
- **Refresh Info asks before moving repos GitHub can't find to Yard Sale**, and lists them. GitHub also says "not found" for private repos your token can't see, so nothing moves without your yes.
- **Remove Duplicate Repos keeps everything you wrote on either copy:** tags and use cases are joined, two different notes are both kept, and empty fields are filled from the dropped copy.
- **No more crash when you delete a repo while reshelf is still working on it** (Capture Assist, Refresh Info, Pull, Read from Clones, Check Clones for Updates). The work simply skips the deleted repo.
- **Pull keeps a commit you made in a clone even when you also tagged it.** Before, a local tag made the commit look like upstream's and Pull reset it away.

### Fixed (everything else)
- **You can empty your shelf.** Deleting every repo used to bring them all back from a backup at the next launch; now an emptied shelf stays empty (no backup restore, no sample repos). A catalog file that can't be opened still gets your newest backup.
- **The "catalog restored" alert tells the truth:** it says so when no backup was found instead of claiming one was restored. If the catalog file can't be opened or created at all, reshelf opens with a temporary catalog and says changes won't be kept, instead of crashing at every launch.
- **A save that fails now says so** ("Couldn't save … check the disk has free space") instead of looking fine and losing the change after relaunch. Quick Capture and Edit stay open so you can try again.
- **Check Clones for Updates no longer says "All clones are up to date" when it couldn't check** (offline, or git missing). It says "Couldn't check 3 (…). Are you online?". Folder **Pull Repos** does the same.
- **The inspector's clone status follows Check Clones for Updates** and pulls from the list, instead of showing an older answer.
- **GitHub links pasted as `git@github.com:owner/repo` are saved as normal https links.** Rows saved broken by earlier versions are fixed at launch and can clone, open, get an icon and be caught as duplicates again.
- **Restoring an older backup after editing a repo's link no longer makes two rows share one id.**
- **Settings tells you when the GitHub token couldn't be saved or removed** in the Keychain, instead of saying "Saved".
- **git never hangs on a login prompt:** a private repo fails at once with a plain message (reshelf clones public repos only). Update checks stop after 60 seconds and pulls after 10 minutes, so one stuck repo can't hold up the rest; a clone stops when the download stalls for 5 minutes.
- **A clone cut off midway is no longer shown as Cloned;** cloning again replaces it. Clicking Clone twice no longer starts two downloads.
- **A custom clone folder can't adopt your own projects:** only folders in reshelf's own layout (`<Category>/<repo>`) count as clones, so Remove Local Clone and Pull never touch your working copies.
- **Without Apple's Command Line Tools,** Clone, Check and Pull say to run `xcode-select --install` instead of showing a raw git error.
- **Changing the clone folder tells you how many clones stay in the old one** (reshelf doesn't move them), and Remove Local Clone says so when there's nothing to remove.
- **Selecting a cloned repo again doesn't ask GitHub again:** the update check is kept for the session and refreshed by Check, Pull and Check Clones for Updates.
- **Import GitHub URLs has a Stop button,** and stops at GitHub's limit with a clear message, keeping the links it didn't get to for later.
- **Quick Capture saves only a real GitHub repo link,** and a fetch that finishes after you changed the link is ignored.
- **Backups wait until the catalog is still for 2 seconds,** so a big import no longer fills all 30 backup slots, and Restore from Backup opens without a pause.
- **License info knows more licenses** (EUPL, PostgreSQL, CC-BY, WTFPL, spelled-out names) and says "read the LICENSE file" for any it doesn't know.
- **The reshelf agent skill refuses "." and ".." as names,** so a clone can't land outside the clones folder.
- **Old `~/OpenSourceShelf` data is merged** into `~/reshelf` when both exist, never overwriting, with a note about what stayed behind.
- **SECURITY.md** now describes the GitHub token that ships (Keychain only, sent only to api.github.com, not to git) instead of AI provider keys.

## [1.15.3] — 2026-10-14

Fixes from the 2026-10-14 code review (checked one by one, tested in the test VM).

### Fixed
- **Pull never throws away your own commits.** A clone with commits made in it (that upstream never had) is now skipped, like one with unsaved edits, instead of being reset to upstream. A clone that is only *ahead* of upstream shows "Up to date", not "Updates available". Clones whose upstream rewrote its history still update as before.
- **Delete in the inspector asks first** and writes a backup before removing. When the repo is cloned, the dialog offers **Remove Local Clone Only** (keeps the entry) next to Remove from Catalog.
- **Remove from Catalog (one repo or a batch) writes a backup first**, as the dialog always said.
- **Remove Duplicate Repos keeps what you wrote:** a "Why I saved this", notes or folder on a dropped copy moves to the copy that stays (only into empty fields), and copies with them are preferred as the keeper.
- **A broken catalog file no longer crashes reshelf at every launch.** The file is kept aside (`catalog-unreadable-<date>.store`), a new one is started and your newest backup is restored into it, with a note saying so. An unrelated app's shared `default.store` is no longer adopted on first launch.
- **Odd links can't crash the app:** links with spaces, quotes, broken `%` codes or `..` as a name are refused. All 960 saved links read exactly as before.
- **The sidebar Cloned count and the row disk badges update right after a clone is added or removed.**
- **List rows update right after an edit** (name, description, category, icon).
- **Captures and URL imports ask GitHub once per repo, not twice** (better for the 60-an-hour limit without a token), and Quick Capture no longer fetches a throwaway icon.
- **Bulk URL import keeps the last-updated date and the Local-First / Self-Hosted flags**, like Quick Capture.
- **The Edit sheet picks the category from the list** instead of free text, so a typo can't drop a repo out of the sidebar categories.
- **⌘K spots every GitHub link form** (`www.`, `http://`, `git@github.com:`) through the shared link reader, and no longer offers to capture a bare `github.com/`.
- **Backups:** two written in the same second now sort in the right order and show their date in Restore from Backup; creating, renaming or reordering a folder is now saved in the automatic backups; and an unchanged catalog no longer writes another identical copy (about a third of the 30 kept backups were copies of the one before, so the history reached back less far).
- **README:** Capture Assist is in Settings → Capture and the agent skill in Settings → Library; the privacy section lists every time reshelf talks to GitHub.

## [1.15.2] — 2026-10-10

### Changed
- **One GitHub link reader.** The four places that each read GitHub links their own way now share one. Checked against all 1,474 links in the catalog and its backups and all 143 clones: every answer is the same as before. It also understands `git@github.com:` and `ssh://` links and capital letters in `GitHub.com`.
- **Leftover settings removed from the saved data:** the old AI-provider, semantic-search, runbook and Personal Fit settings. The catalog file drops them by itself on first launch; repos, folders and your other settings are untouched (tested on a copy, and an older reshelf still opens the file).

## [1.15.1] — 2026-10-10

### Changed
- **Refresh Info moves repos that are gone from GitHub to Yard Sale** by itself (a backup is saved first; nothing is deleted). This needs a GitHub token in Settings → Capture: without one GitHub also says "not found" for private repos, so those are only listed.

## [1.15.0] — 2026-10-10

### Added
- **Refresh Info for Top Shelf / The Collector** (Shelf menu). Re-reads GitHub for repos that aren't cloned: star counts, licenses and last activity get updated, and the status line says what changed and which repos are gone from GitHub. Your descriptions, tags, notes, categories and shelves are never touched. Cloned repos refresh by themselves after each pull.
- **A disk icon in the inspector's Local Copy heading** when a repo is cloned (orange when updates are waiting), the same icon the list row shows.
- **A nicer install window.** The download DMG now opens a calm window: drag reshelf into Applications, nothing else.

### Changed
- **Fewer, broader categories.** Coding Agents joined AI / Agent, AI Memory joined Knowledge, Design joined Frontend. Your repos were moved over once (a backup is saved first), and their clone folders followed.
- **Shelf badges match the sidebar colors** in the inspector too, and stay readable in light mode.
- **New screenshots** in the README.

### Removed
- **Leftover code from features that were already gone:** the Ollama and cloud AI providers (only on-device Apple Intelligence remains), the unused parts of the old intelligence database, and a Settings check that quietly contacted a local Ollama server every time Settings opened.

### Fixed
- **The GitHub token is read from the Keychain once**, not for every request.

## [1.14.0] — 2026-10-10

### Added
- **A warning icon for repos without a clear license.** Rows whose license GitHub reports as none or unclear show a small triangle on the right, next to the shelf and clone icons. Study those repos, but don't copy their code.
- **Move every repo without a license to Yard Sale at once.** Shelf → Move Repos Without a License to Yard Sale… shows how many (and how many are from Top Shelf) before anything moves, saves a backup first, and only changes their shelf.
- **A Guide tab in Settings.** One short screen: the three shelves, the row icons, the main keys, and how to use your shelf with the agent skill.

### Changed
- **⌘N opens Quick Capture.** The manual "New Project" form is gone: Quick Capture fills everything in from the GitHub link.
- **Calmer Settings.** A fixed 560-wide window, no grey boxes, the label left and the control right, one short line of help each.
- **About looks like Kika's other apps.** Icon, version, one line, update controls, and three icon-only links (akakika.com, X, GitHub).

## [1.13.1] — 2026-10-10

### Fixed
- **No more freezes when you select several repos.** With a few rows selected, each one's right-click menu re-sorted the whole catalog, which froze the window for up to 3 seconds. The list is now sorted once per update, and sorting reads each repo once instead of on every comparison.
- **Clicking between repos is faster.** The sidebar no longer recounts every category and tag on each click — only when your catalog actually changes. A window-chrome check that ran on every mouse move now runs a few times a second at most.

### Changed
- **Shelf icons on the right of each row.** Top Shelf shows a star and Yard Sale a tag, next to the clone icon (side by side when a repo is both), in the sidebar's colors. The text badge under the name is gone.

### Removed
- **Personal Fit.** The 1–5 stars are gone from the inspector, Quick Capture, Add and Edit, and so is the automatic scoring (which also re-ran over the whole catalog every time you came back to the app). Scores you had stay in your catalog file, untouched.
- **reshelf skill:** results are now ordered by match, then **most recently added**, instead of by fit. Click **Settings → General → Agent Skill → Install reshelf Skill** again to get the update.

## [1.13.0] — 2026-10-03

### Changed
- **A sidebar that feels like macOS 26.** On macOS 26 the sidebar now shows the system's Liquid Glass instead of the flat grey the rest of the window uses, so it reads as its own surface. On macOS 14 and 15 it looks as before.
- **Lighter rows.** Counts are plain light numbers, no grey boxes. Top Shelf, Cloned and Yard Sale get one soft color each; the rest stay grey.
- **A shorter tag list.** Tags show the top 8, then "Show 7 more" (and "Show less"). A tag you picked stays visible even past the cut. The tag icon replaces the `#`.
- **Signed with the new Developer ID certificate** (G2, valid to 2031).

## [1.12.2] — 2026-09-25

### Added
- **Save from another app with a link.** `reshelf://add?url=<GitHub repo URL>` saves the repo straight into The Collector — same steps as Quick Capture's Save, no sheet. Repos you already have are just selected, nothing is added twice. another app's "Send to reshelf" button uses it. The open window is reused; no second window opens.

## [1.12.1] — 2026-09-24

### Fixed
- **Command palette search shows the right results again.** Since 1.11 the list could keep showing the repos from before you typed (it said "1 result" but showed the wrong repo). Rows now follow the repo, not their position. Arrow keys still work.
- **Repo links open again.** Links saved without https:// (some came in through Import URLs) opened a Finder error "-50" instead of the browser. They open now, new saves add https:// for you, and existing links were fixed once on launch.
- **Pull Repos no longer fails when a project re-releases a version.** When a project moved one of its version tags (Loop, Mole, Aiassistant did), the update failed with "would clobber existing tag". Your clones now take the project's tags as they are.

## [1.12.0] — 2026-09-24

### Update your agent skill (please do this)
- **The reshelf skill for Claude Code is new, and your agent keeps the old one until you reinstall it.** Open Settings → General → Agent Skill and click Install reshelf Skill again. That's all.
- **Three skills became one.** The old reshelf-catalog and reshelf-collector skills are now part of the reshelf skill. Reinstalling moves the old ones to the Trash, so your agent can't pick them by mistake. Installed them by hand? Delete reshelf-catalog and reshelf-collector from ~/.claude/skills.
- **Top Shelf first.** When you ask your agent about something you saved, it looks at your Top Shelf first, and at The Collector only if nothing there fits. Never the Yard Sale.
- **No clone needed to decide.** For a repo you haven't cloned, the agent reads its README from GitHub.
- **It asks before it clones.** If the best pick isn't cloned yet, the agent offers to clone it into your repos folder, in the same place the app would, and only does it after you say yes. One yes, one repo.
- **License warnings.** Every recommendation says what the license allows, and warns you when a repo has no license, an unclear one, or a copyleft one.

### Added
- **Personal Fit fills itself in.** reshelf reads your Top Shelf and cloned repos: tags and categories you keep a lot earn a repo more stars, 1 to 5, ranked against the rest of your shelf. The inspector says why, for example "Like your Top Shelf and cloned repos: swiftui, macos". No AI, instant, and it updates when your shelf changes.
- **Click the stars to rate a repo yourself.** A rating you set is never overwritten. Use auto hands it back to reshelf.
- **Click a tag in the inspector** to list every repo with that tag.
- **No-license warning.** Repos with no license, or one GitHub can't identify, get a red caution in the inspector: fine to study, don't copy the code. The Settings switch is now called Warn about strict or missing licenses.

### Note
- After updating, don't open an older reshelf version on the same catalog. It would forget which star ratings you set yourself.

## [1.11.0] — 2026-09-23

### Added
- **⌘V to capture.** With a GitHub repo link on the clipboard and no text
  field focused, ⌘V anywhere in the main window opens Quick Capture with it.
- **Already shelved? Jump to it.** Capturing a repo you already have skips the
  fetch and shows an "Already on your shelf" card; Return (or **Show in
  List**) closes the sheet and selects + scrolls to it in All Projects.
- **Collapsible sidebar sections.** Click the **Folders**, **Categories** or
  **Tags** heading to hide/show it; remembered between launches.
- **Tags in the sidebar.** A new **Tags** section lists 15 GitHub topics —
  the easy way to find, say, every Swift repo whatever its category. Which
  ones is a setting (**Settings → General → Sidebar Tags**): *Most used* on
  the whole shelf, or *Recently added*. Spelling twins merge
  (menu-bar = menubar). Click one to filter the list.
- **Pull a folder's repos.** Right-click a folder → **Pull Repos** checks just
  that folder's clones against GitHub and updates the ones that are behind.
  Same safety as ⌘U: clones with local edits are skipped, never overwritten.
- **Tidier Quick Capture.** The sheet hugs its content (no blank band at the
  bottom, scrolls only when More details is long), Category is a menu of the
  real categories instead of free text.

### Fixed
- **Typing in search no longer rebuilds the whole list per keystroke.** The
  filter now runs once per pause (200ms debounce) while the field echoes every
  character; clearing skips the delay. Pattern borrowed from Applite — a repo
  on the shelf, found by the reshelf skill.
- **⌘K palette works from the keyboard.** Down enters the results, up/down
  move the highlight, Return opens the highlighted row (Return without
  arrowing still applies the text as the list search).

## [1.10.2] — 2026-08-19

### Fixed
- **Backups can't eat their own safety net.** The pre-delete snapshot Remove
  Duplicate Repos writes was overwritten seconds later by the post-delete
  snapshot landing on the same second-resolution filename; snapshot names are
  now never reused. The change fingerprint also covers every exported field —
  edits touching only description, license, website, local-first/self-hosted,
  or added date used to be judged "unchanged", never snapshotted, and silently
  reverted by a later restore.
- **Two SwiftData crash classes.** The icon fetcher's download completion now
  re-fetches its project by id instead of mutating a captured model that may
  have been deleted mid-flight, and the clone/capture services keep all model
  reads on the main actor instead of racing them from the cooperative pool.
- **Clone identity.** Origin matching compares exact `owner/repo` slugs — a
  substring check used to let a fork's checkout be adopted as upstream's clone.
  Parsed GitHub URLs also strip a trailing `.git`, so pasting GitHub's
  copy-clone URL into Quick Capture no longer fails with a bogus 404.
- **Capture and import correctness.** Editing the URL after a fetch
  invalidates the fetched metadata (no more saving repo A's data under repo
  B's address); both import paths dedupe with the same normalized key as
  Quick Capture and the bulk sheet dedupes within its own run; metadata
  ingestion no longer fails permanently when a renamed repo sits on the shelf
  under both slugs; the empty-state Add Project button goes through the sheet
  wedge guard.
- **Hardening.** No force-unwrapped URLs from the user-edited Ollama base
  URL; the titlebar backdrop KVO guards no longer accumulate forever;
  intelligence-database initialization is serialized; deleting from the
  inspector clears the selection.

### Removed
- A dead-code sweep: the unreachable quick-action center, collapsed-sidebar
  rail, catalog menu notifications, catalog ingestion service, vector math,
  and a dozen orphaned functions and types. No behavior changes — nothing
  removed was reachable from any code path.

## [1.10.1] — 2026-08-19

### Fixed
- **Intermittent stuck UI after captures and intelligence refreshes.** The
  refresh bus posted its notification on whatever thread called it, and
  NotificationCenter delivers to SwiftUI's `onReceive` on the posting thread.
  The capture and ingestion services emit from background tasks, so every
  capture save or metadata ingest mutated the app's published refresh state
  off the main thread — SwiftUI's "Publishing changes from background threads
  is not allowed" fault, and the source of the app occasionally freezing in
  day-to-day use. The bus now always delivers on the main thread, which fixes
  every emitter at once. Verified live: the capture → fetch → save → ingest
  path runs with zero faults where it used to fire one per save.
- **`--oss-db-smoke` actually works now.** The debug smoke command read the
  schema summary without ever opening the database, so it failed on every run
  since it shipped. It now initializes (and migrates) the database first, which
  is the check it was meant to be.

## [1.10.0] — 2026-08-01

### Added
- **GitHub token in Settings → Capture.** Without a token GitHub allows about 60
  API requests per hour per IP, so bulk imports and busy capture sessions could
  hit "rate limit reached". Paste a personal access token (a fine-grained,
  read-only one is enough) and the limit rises to 5,000/hour — and Quick Capture
  can see your own private repos. The token lives in the macOS Keychain and is
  sent only to the GitHub API; a Test button confirms it works, and the
  rate-limit error now points at the setting when no token is saved.

## [1.9.1] — 2026-07-28

### Fixed
- **Quick Capture from the ⌘K palette no longer closes without opening.** Paste a
  GitHub URL, press Enter, and the palette would dismiss while the capture sheet
  never appeared — after which capture wouldn't open again until you relaunched.

  The cause was the wedge-recovery watchdog added in 1.3.3. After asking for a
  sheet it waited 1.2 seconds and, if no sheet window was on screen *at that
  instant*, declared the app wedged and cleared every sheet binding — including
  the request it had just made. Capture from the palette is the slow path: it can
  spend up to 600ms waiting for the autofill popup to detach, and then a second
  sheet cannot appear until the palette finishes dismissing. A perfectly healthy
  presentation could cross 1.2 seconds and be cancelled by its own watchdog, and
  clearing state mid-presentation left the presenter wedged for good.

  A real wedge is permanent; a slow presentation is not. The watchdog now polls
  instead of sampling once — any check that sees a sheet stands down, and only a
  sheet that never arrives at all is treated as a wedge. A recovery check also
  stands down if a newer request has been made since, so it can no longer cancel
  someone else's sheet.

## [1.9.0] — 2026-07-28

### Added
- **Folders for the shelf.** A folder is a grouping you make — "everything I cloned for
  project X" — deliberately separate from categories (a fixed taxonomy describing what a
  repo *is*) and from shelf status (how much you value it), because a project's worth of
  repos spans all three shelves and a dozen categories. Right-click a project →
  **Add to Folder ▸** (or **New Folder…**). Folders appear in their own sidebar section
  between Library and Categories, shown only once you have one; each row carries a folder
  icon and a live count and filters the list like a category row. Rename and delete from
  the row's context menu. **Deleting a folder only ungroups its projects** — they keep
  their shelf, their clone, their notes and everything else, and the confirmation says
  so. The inspector shows a **Folder** row next to Added / Updated when a project is in
  one. A project belongs to at most one folder, and any project qualifies whether or not
  it's cloned: uncloning must not eject a repo from the group that exists to make the
  cleanup possible.
- **Folders travel with the catalog** — written into JSON exports *and* automatic
  backups, so moving a catalog between Macs (or restoring one) no longer silently drops
  the grouping. On import folders are matched by **name**, case-insensitively, not by id,
  so two Macs that each created a "Photos app" converge on one folder rather than two
  identical ones. An older export that carries no folder for a project leaves that
  project's folder alone.
- **Batch actions.** **⌘-click** toggles a row into a selection, **⇧-click** extends from
  the last plain click, and the footer then shows "N selected" with an **Actions** menu:
  move them all to a shelf, add them all to a folder, remove their local clones, or
  remove them from the catalog. Right-clicking *inside* the selection gives the same
  menu; right-clicking *outside* one still acts on that row alone, so a destructive
  action never lands on rows you weren't pointing at. Both destructive actions confirm
  with a count and say what survives — clones go to the Trash and stay in the catalog,
  catalog removals are backed up first and leave files on disk untouched. The selection
  is kept separate from the inspector's, so building a batch never costs you the detail
  view of what you were last looking at.

### Removed
- **The v2 Intelligence scaffolding is gone** — 78 files. It had been unreachable behind
  a Labs flag since 1.7.0 retired the toggle, so nothing you could use went with it. What
  the shelf actually does is unchanged.

### Changed
- Sorting a project into a folder now counts as a change worth backing up, so a regrouped
  catalog can't look identical to the previous snapshot and go unrecorded.

### Note on updating
This adds a field and a model to the catalog store. Once you're on 1.9.0, **don't open an
older reshelf build** — it can migrate the store backwards and drop them. If you run
reshelf on two Macs, update both.

## [1.8.0] — 2026-07-28

### Fixed
- **Backups no longer miss edits that don't change the project count.** Two things
  were wrong at once. The "has anything changed?" check compared file *sizes*, so
  swapping one value for another of the same length looked identical and nothing
  was written. And nothing reliably ran on quit, so an edit made in a session that
  didn't add or remove a project could go unrecorded entirely. Both fixed: the
  check now compares actual content, and a snapshot is written as the app quits.

### Changed
- **A fresh install starts with nine repos worth having** instead of eight
  internal-tools platforms: jade, Seedling, kika-obsidian-mcp, ollama, Handy, zed,
  excalidraw, lazygit and immich. Existing shelves are untouched — the starter set
  only ever appears when there's nothing to show. (immich is AGPL on purpose, so
  the copyleft caution introduces itself rather than surprising you later.)
- Removed the last of the cloud-AI plumbing left behind in 1.7.0. Nothing to see —
  it was already unreachable.

## [1.7.0] — 2026-07-28

### Changed
- **Settings is four short tabs instead of one long scroll.** General holds
  Appearance, Licenses and the Agent Skill installer; **Capture** holds Capture
  Assist; **Library** holds where repos are cloned and how the inspector is laid
  out; About is unchanged. The window also opens large enough that the fullest
  tab fits without scrolling.
- **There's no AI provider to choose any more — reshelf generates on-device, full
  stop.** The AI Providers settings are gone. In practice this changes nothing
  about what you got: Capture Assist always used on-device Apple Intelligence and
  never consulted that setting. The picker was offering a choice it didn't make.

### Added
- **The inspector shows when a project last changed.** An **Updated** row sits
  under **Added**, so the date the *Recently Updated* sort orders by is one you
  can actually see. Entries whose date isn't known yet simply don't show the row.

## [1.6.0] — 2026-07-27

### Added
- **Sort by what's actually alive.** A new **Recently Updated** sort orders the
  shelf by when each project last changed upstream, not by when you happened to
  save it — so the things still moving float to the top and the abandoned ones
  sink. New captures pick the date up automatically.
- **Fill it in for everything you've already cloned, in one click.** Settings ▸
  General ▸ **Fill "Last Updated" from Clones** reads each cloned repo's last
  commit straight off your disk. Offline, instant, no GitHub rate limit. Repos
  you haven't cloned fill in the next time their details are fetched; until then
  they sort to the bottom rather than pretending to be ancient.
- The date rides along in your exported catalog JSON, so it survives the trip to
  another Mac.

### Fixed
- **The top of the sidebar isn't blurry any more.** macOS 26 already tried to
  paint a frosted band over the first rows and reshelf pushed back; macOS 27
  started drawing a second one from a different place, and it slipped past. Both
  are handled now, so "All Projects" and the rows under it stay sharp.

## [1.5.1] — 2026-07-27

### Fixed
- Housekeeping release. Nothing to see — it exists to prove the new in-app
  update path works end to end, by being something for 1.5.0 to update to.

## [1.5.0] — 2026-07-27

### Added
- **reshelf updates itself.** New versions arrive in the app instead of as a DMG
  you download and drag. reshelf checks once a day in the background, shows you
  what changed, and installs only when you say so — nothing happens behind your
  back. There's a **Check for Updates…** item in the reshelf menu for when you're
  impatient, and a switch in Settings ▸ About to turn the automatic checking off.
  Update checks send nothing about your machine.

  One catch, once: 1.4.0 has no updater in it, so 1.5.0 is the last version you
  install by hand.

## [1.4.0] — 2026-07-27

### Added
- **Import Catalog from JSON (⇧⌘I).** Export has always written a portable
  catalog file, but nothing could read one back — so moving a shelf to another
  Mac was a one-way trip. File ▸ Import Catalog from JSON… now takes any
  reshelf export (or any automatic backup — same format) and shows what it will
  do before touching anything: how many projects are new, how many you already
  have. New projects are always added; matching ones are left alone unless you
  tick **Also update the projects I already have**, which replaces their details
  with the file's version. Projects are matched by GitHub URL, so importing the
  same file twice never duplicates. A backup is taken first, so any import can
  be undone from Restore from Backup.
- **Exports now carry "Why I Saved This."** `personalNote` was missing from the
  export format, so a round-trip through JSON silently dropped every personal
  note. It's included now. Older exports that predate the field still import
  fine, and importing one never blanks a note already on the project.

## [1.3.3] — 2026-07-23

### Fixed
- **Sheets can no longer wedge the app.** The rare macOS ViewBridge exception
  (an autofill popup still attached to a text field while a sheet presents)
  could leave SwiftUI convinced a sheet was open when none was — after which
  Quick Capture, Add, Edit, and the palette silently never appeared again until
  a force-quit. Rapid serial Quick Captures could trigger it. Two-layer fix:
  presentation now *waits until the autofill popup has actually detached*
  (instead of hoping one runloop turn is enough), and a watchdog detects a
  sheet that was requested but never appeared and resets the phantom state, so
  the very next attempt works.

## [1.3.2] — 2026-07-23

### Added
- **SwiftUI is a category the classifier can actually produce.** The sidebar
  has had a SwiftUI shelf all along, but every SwiftUI repo scored as macOS and
  landed there instead. A new SwiftUI rule (ranked just above macOS) sends
  SwiftUI component/animation/library repos to the SwiftUI shelf, while mac
  *apps* that merely use SwiftUI still win macOS. Library-shaped wording
  ("SwiftUI library", "for SwiftUI", renderer/component/framework) tips
  cross-platform packages whose platform tags used to drag them into macOS.

### Fixed
- **Cloning several repos in a row no longer freezes the app.** Every git call
  parked a Swift-concurrency thread for its whole run and read git's output
  only after waiting for exit — so a chatty clone or fetch could deadlock on a
  full pipe and each one ate a thread for good. Git output is now drained while
  the process runs, off the concurrency pool, and exit is awaited without
  blocking anything.
- **Clone status can't silently go stale anymore.** The per-launch clone index
  only self-healed when an indexed clone disappeared — a clone that *appeared*
  behind its back (restored from the Trash, cloned outside the app) showed as
  un-cloned, and re-cloning it failed with a confusing error. The index now
  rescans when the app returns to the foreground, Clone re-checks the disk
  before hitting the network, and a checkout of the same repo already sitting
  at the destination is adopted instead of refused.

## [1.3.1] — 2026-07-18

### Added
- **"Why I saved this" — a personal note on every repo.** You clone things for a
  reason; now the reason is saved with them. A quiet collapsed row in the
  Inspector (click to read or edit inline — saves as you type), a **Why** field
  in Quick Capture for the moment you shelve it, and a matching field in the
  Edit sheet. Searchable, with its own visibility toggle in
  **Settings → Inspector**. Yours alone: Capture Assist and every other
  automated fill never touch it.

### Fixed
- Sheets (Quick Capture, Add/Edit, palette) now present after ending text
  editing, avoiding a rare macOS ViewBridge freeze when a sheet opened while an
  autofill popup was attached to a focused text field.

## [1.3.0] — 2026-07-17

### Added
- **SwiftUI category** — a sidebar shelf for SwiftUI/iOS UI libraries (swift
  icon, exact `SwiftUI` category match). Sidebar and Categories menu only; the
  auto-classifier is untouched ("swiftui" stays a macOS signal — assign this
  category manually via Edit).
- **Capture Assist — the one AI feature in the main app, fully on-device.**
  Quick Capture can now fill **use cases, a note, and tags** using **Apple
  Intelligence** (FoundationModels guided generation). Zero setup, no API keys,
  nothing leaves your Mac. Controlled from **Settings → General → Capture Assist**:
  - **Auto-generate on every capture** (on by default) — runs in the background
    right after you save, so capture stays paste → Enter → Enter; results appear
    on the entry a couple of seconds later.
  - **Fill Missing Entries** — backfills use cases for already-shelved entries
    that have none. Strictly fill-only: entries with use cases are skipped, and
    fields you typed are never overwritten.
  - A manual **Generate** step stays in Quick Capture's More Details for
    pre-save control. Requires a Mac with Apple Intelligence (macOS 26+);
    the app runs fine without it — the section simply doesn't appear.
- **About tab in Settings** — app icon, version, tagline, and links
  (akakika.com, GitHub, X).
- **Install the reshelf skill from Settings** — Settings → General → Agent Skill
  copies the bundled `reshelf` Claude Code skill to `~/.claude/skills/reshelf`
  (a previous install goes to the Trash first, never deleted).
- **Apple Intelligence is a real AI provider** — the Labs provider stub is now
  wired to on-device FoundationModels for suggestions and repo analysis
  (guided generation, no JSON-parsing failure mode).

### Changed
- **Inspector de-duplicated** — stars/language/license no longer repeat in the
  GitHub section; the Metadata section on top is the single source. The GitHub
  section now only appears when it has something the catalog entry doesn't
  (fresh topics, a distinct description), and its row in Inspector settings is
  renamed **GitHub Topics**.

### Fixed
- **Empty Format menu removed** from the menu bar (pruned at the AppKit level,
  and it stays gone when the menu bar rebuilds).

## [1.2.1] — 2026-07-03

### Added
- **Frontend and Games categories** — motion-style web libraries and game engines
  (godot) finally have shelves, in the sidebar and the classifier.

### Changed
- **Auto-categorization got smarter and safer.** New signals: terminal emulators
  → CLI, journaling → Knowledge, task trackers / Trello alternatives / office
  suites → Workspace, speech-to-text → AI / Agent, CSS frameworks & styling
  systems → Design, social-media scheduling → Automation, file management →
  Utility; plus fewer stack-tag misfires (a Postgres-backed app is no longer
  "Database", a React-built app is no longer "Frontend"). And the important one:
  **the classifier never overwrites an existing category** — your manual sorting
  is untouchable; upgrades only fill uncategorized rows (backup taken first).

## [1.2.0] — 2026-07-03

### Added
- **Third Claude Code skill: `reshelf-collector`**
  ([`extras/reshelf-collector-skill/`](extras/reshelf-collector-skill)) — completes
  the trio: `reshelf` reads cloned source, `reshelf-catalog` indexes the whole
  shelf, and this one resurfaces **the rest** — The Collector middle (Yard Sale
  always excluded), with clone status and shelf age, leading with the
  longest-shelved picks you never cloned.

### Changed
- **Quick Capture redesigned** — after Fetch you get a repo identity card (owner
  avatar, name, ★ stars, license in plain words with the ⓘ explainer, language
  chip, one description, website link) plus the only two capture-time decisions
  (Shelf — never truncates — and Category); everything else collapses behind a
  full-row **More details** toggle. Short sheet before fetch, card-sized after.
  Paste → Enter → Enter unchanged.
- The ⌘K command palette closes on a click anywhere outside it (not just Escape).
- Quick Capture header dropped the bolt icon.

## [1.1.0] — 2026-07-03

### Added
- **Remove Local Clone** — right-click a cloned repo → *Remove Local Clone…* moves
  the cloned folder to the Trash (recoverable, with a confirm dialog) and tidies an
  emptied category folder. The catalog entry stays and can be cloned again anytime.
- **Quick shelf moves** — ⌘T → Top Shelf, ⌘Y → Yard Sale, ⌘⇧G → The Collector for
  the selected repo (plus a **Shelf** menu), so you can sort right after capturing.
- **List sorting** — header sort menu: Recently Added (default), Name (A–Z), Most Stars.
- **Cloned sidebar filter** — see only repos you've cloned to disk.
- **Clones grouped by category** — `~/reshelf/repos/<Category>/<repo>`, so you can
  point an AI agent at one category folder. Existing flat clones migrate on launch.
- **Dynamic categories** — the sidebar shows a row for every category in use (live
  count), and the classifier was hardened (no more raw language names as categories).
- **License explainer** — an ⓘ next to any license opens a plain-language popover
  (what you *can* / *must* do); an optional Settings toggle auto-cautions for
  copyleft / source-available licenses (GPL, AGPL, MPL, BUSL…).
- **Duplicate protection** — capture blocks a repo already in the catalog;
  **File → Remove Duplicate Repos…** cleans up existing duplicates (keeps the best
  copy, backs up first).
- **Enter-to-save** in Quick Capture (paste → Enter → Enter, no mouse).
- **Claude Code skill** ([`extras/reshelf-skill/`](extras/reshelf-skill)) that uses
  your clone library as a working reference (learn / use).

### Changed
- **Shelf badge colors** — Top Shelf blue (keeper), The Collector gray (neutral),
  Yard Sale amber (needs review).
- **More precise auto-categories** — the classifier now scores weighted signals
  from topics, description, and repo name (word-boundary matched) instead of
  taking the first keyword hit, so strong signals ("airtable-alternative",
  "menubar") beat broad ones ("api", "dashboard"). Fixes misfires like the topic
  "storage" landing in AI / Agent.
- **Sidebar brand header** — just the owl + "reshelf", no "repo shelf" subtitle.

### Fixed
- **Header buttons finally click** — the merged title-bar/header row looked right
  but its controls (sidebar toggle, sort, search, inspector toggle) ignored real
  mouse clicks: the system title-bar layer claimed them as window drags before
  they could reach the buttons (keyboard shortcuts always worked). An invisible
  click-router now lives in the title-bar layer itself — transparent catchers
  over each control fire the button's own action (menus open natively), empty
  header space still drags the window, and the design didn't move a pixel.
- **Header dividers align again** — on macOS 26+ ("Liquid Glass") the system
  re-imposed a top inset per split column, pushing the list/detail headers below
  the title bar and breaking the one-line divider. All three columns now lay out
  from the window top by construction (no measured nudge constants).
- **Dark mode gray band** — the macOS 26+ title-bar backdrop (`NSScrollPocket`)
  painted a gray strip over the header row; it's now hidden and kept hidden, in
  both appearances and across light/dark switches.
- **Sidebar divider line is back** — macOS 26+ renders the split view's own
  divider zero-width, leaving no line between sidebar and list; the sidebar now
  draws the same 1px hairline the inspector divider uses.
- **Deleting a clone in Finder updates the app** — the Cloned badge, count, and
  sidebar filter now notice a manually deleted clone folder right away (stale
  clone-index entries self-heal) instead of waiting for a relaunch.
- App icon rendered generic — regenerated a complete `.icns` (all sizes).
- Clicking felt slow — the clone lookup is now a cached index (O(1)), not a
  filesystem walk per row.
- The "updates available" row dot now clears immediately after a pull.

## [1.0] — 2026-06-03 (v1: the Catalog)

First testing release. v1 is a clean, local-first **catalog** with zero setup;
the Intelligence engine ships dormant behind a Labs flag (off by default).

### Added
- **Catalog** — capture repos from GitHub (Quick Capture, ⌘⇧N / ⌘K palette),
  auto-categorized; organize onto shelves: **Top Shelf**, **The Collector**
  (default), **Yard Sale**.
- **Sidebar filters** — All Projects, the three shelves, **Cloned**, plus
  auto-classified category filters.
- **Local clone (no AI, no git-lfs)** — clone a full copy to `~/reshelf/repos`
  from the row menu or inspector; cloning spinner + disk badge; LFS filters
  bypassed so LFS repos still clone.
- **Update checks / pull** — read-only `git ls-remote` shows *up to date* vs
  *updates available* with a one-click **Pull**; **File → Check Clones for
  Updates** (⌘⇧U) sweeps all clones and flags behind ones with a dot.
- **Data safety** — isolated SwiftData store, automatic JSON backups (last 30),
  auto-restore-on-empty, manual Restore from Backup, and Import GitHub URLs.
- **Export** catalog as JSON (⌘⇧E).
- **Settings** — Appearance (System/Light/Dark), inspector section show/hide +
  drag-reorder, Repository Storage folder, and the Labs (v2 preview) toggle.
- App icon (owl).
- **Signed & notarized universal DMG** (Apple Silicon + Intel) on the
  [Releases](https://github.com/aka-kika/reshelf/releases) page — built by
  `scripts/release.sh`.

### Notes
- The **Intelligence engine** (clone + AI analysis, runbooks, Compare,
  Ecosystems) is a **v2 preview** behind **Settings → Enable Intelligence**
  (off by default). No engine code is removed; it's dormant for v1.
