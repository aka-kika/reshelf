# Todo

Near-term work for **reshelf**. Check off as you go. Agents: do not recreate this list elsewhere — update here only. Shipped work is listed in [CHANGELOG.md](CHANGELOG.md), not here.

## Open

- [ ] **Pictures for the next release (31 Dec):** the README and reshelf.dev pictures still show The Collector's cabinet (it is the jar of finds now) and no note mark in the list. Retake them with the next public release, and change "cabinet" in the README's alt text then.
- [ ] **Try by hand (31 Dec):** a real clone's message in the list's foot (moves, checks and a failed fits run were tried on a test Mac, a clone was not).
- [ ] **Return in the note box with a Korean keyboard (review, 31 Dec):** the first Return may only finish the last syllable and add a line, the second one saves. From reading the code, not tried.
- [ ] **VoiceOver for the list's column titles (21 Dec):** sort and the language filter moved from the header buttons to the column titles' click and right-click menu; check that VoiceOver reaches that menu and reads the sort arrow, and that the search button beside the sidebar button has its name.
- [ ] **Right-click menu on macOS 26 (18 Dec):** the one-line menu item used before macOS 27 (a grey item of its own) was not tried on macOS 26. (README and reshelf.dev pictures were retaken on 21 Dec and the site deployed the same day.)
- [ ] **Try by hand on the real shelf (20 and 21 Dec):** the tag bar (take off the first, a middle and the last tag; Reset; the offers after narrowing), adding and removing tags in the details panel (a half-typed tag dropped when another repo is picked), the Metadata line at the narrowest details panel, the even details-panel spacing at a few window sizes, and drag to reorder in Settings → Layout (the test tool could not drag). The table (21 Dec): a My Repos fits list as a table (the dot, the owl, "not for App Store apps", Made room under it; the test shelf has no My Repos), dragging a column edge, and the category menu with a clone that has updates; in a fits list, sorting from the column titles (Best Fit in the right-click menu).
- [ ] **Fits round 2 leftovers** (shipped in 1.17.0):
  - Settings → Layout: **Reset to Default** and drag-reorder were checked by tests only (on m1 the Reset button was not reachable by accessibility, drag was not driven). Try both by hand.
  - **New Fits / Analyze All Fits for all repos** (My Repos heading, Shelf menu) is unit-tested only; run it once live with the GitHub token.
  - The fits list **Sort** (Best Fit, `CatalogSortOrder`) has no test group (the enum lives in `ProjectListView.swift`).
  - On macOS 27.2 the system Settings item's accessibility name still ends in "…" (it shows without on 27.3). Watch it after macOS updates.
- [ ] **⌘⇧U — show clones needing updates first** — after *Check Clones for Updates* runs, sort the repos that have updates available (the orange-dot / "behind" ones) to the **top** of the list, instead of leaving them in place.
- [ ] *[nice-to-have]* **Show changelog on clone update (no AI)** — when pulling updates for a cloned repo, optionally surface the incoming commits using plain git so you can see what changed.
- [ ] **Verify the folder import round-trip on both Macs** — export here, import there, confirm folders match by name rather than duplicating. The export half is proven (the app's own backup writes folders + memberships correctly); the import half has only been reasoned through, not exercised.
- [ ] **The app's docs site** — the how-to/screenshot docs decided to live on the site rather than in-app (no bundled PDF). The repo has no `homepageUrl` set yet either.
- [ ] **GitHub login inside the app** (first v2 item) — in-app "Connect GitHub" flow: OAuth device flow (primary) + fine-grained PAT (fallback), token in **Keychain**, read-only. The plan in [v2.0-roadmap.md](v2.0-roadmap.md) predates the 1.9.x removals and needs a rewrite before any work.
- [ ] UI smoke tests. Logic tests exist since 1.16.0: `bash Tests/run.sh` (swiftc, in-memory stores and temp folders, no Xcode test target so nothing opens the real catalog).

## Dead Intelligence code

The Labs mode and the v2 engine (Queue, Compare, Ecosystems, Workflows, My Stack, Runbooks, graph, embeddings, Explore) were removed in 1.9.x (about 78 files).

- **Removed in 1.15.0:** the dead parts of the old GRDB API, the Ollama and cloud-provider AI code (Capture Assist on-device Apple Intelligence is the only AI left), and the unused refresh-bus events. **In 1.15.2:** the dead `AppSettings` fields, and one shared GitHub link reader instead of four.
- **Still there on purpose:** `IntelligenceDatabase` and its migrations (up to `v13_runbook_freshness_metadata`), set up at launch; `CatalogCaptureIntelligenceService`, which records GitHub topics and description when a repo is captured or imported; and the inspector reads that metadata. The `fitScore` fields stay because export/backup files carry them and older reshelf versions require them when importing.
- [ ] Later, if wanted: move the few GitHub fields still read from GRDB into SwiftData and drop the SQLite file. Needs a migration plan so no one loses data; not urgent.

## Done recently

Full history is in [CHANGELOG.md](CHANGELOG.md).
