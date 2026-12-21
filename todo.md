# Todo

Near-term work for **reshelf**. Check off as you go. Agents: do not recreate this list elsewhere — update here only. Shipped work is listed in [CHANGELOG.md](CHANGELOG.md), not here.

## Open

- [ ] **VoiceOver names for the list header's Sort and Language buttons:** both show their help ("Sort: Stars, Most First") but have no accessibility name (checked on vm2, macOS 27; `.accessibilityLabel` on the menu and on its icon label did not reach it). The sidebar's foot menu, which has a text label, is named. Find where the title-bar header loses it.
- [ ] **Next release (18 Dec changes):** retake the README's right-click menu pair (`assets/reshelf-menu-*.png`, demo shelf, macOS 27, 2x) with the short license line, and update its alt text (README lines 84 to 87) to match. The one-line menu item before macOS 27 (a grey item of its own) was not tried on macOS 26. The new shelf and Cloned icons (heart, tray, box, Mac with an arrow) change every README and site picture that shows the sidebar, rows or that menu: retake them all, and fix the menu picture's alt text ("Top Shelf books", "Yard Sale tag"). The 20 and 21 Dec changes add to the retake list: # on the sidebar's tag rows, the gray Cloned icon, star and UI brush, the tag bar under a tag list's title, and the Metadata line with the language and no category.
- [ ] **Try by hand on the real shelf (20 and 21 Dec):** the tag bar (take off the first, a middle and the last tag; Reset; the offers after narrowing), adding and removing tags in the details panel (a half-typed tag dropped when another repo is picked), the Metadata line at the narrowest details panel, the even details-panel spacing at a few window sizes, and drag to reorder in Settings → Layout (the test tool could not drag).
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
