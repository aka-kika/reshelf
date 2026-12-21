<p align="center">
  <img src="assets/reshelf-icon.png" alt="reshelf: the app icon, an owl whose eyes are angle brackets" width="128" height="128">
</p>

<h1 align="center">reshelf</h1>

<p align="center">
  <img src="https://img.shields.io/badge/platform-macOS%2014%2B-blue" alt="platform: macOS 14 or later">
  <img src="https://img.shields.io/badge/universal-arm64%20%2B%20x86__64-555" alt="universal: Apple Silicon and Intel">
  <img src="https://img.shields.io/badge/Swift-SwiftUI%20%2B%20SwiftData-F05138" alt="Swift, SwiftUI and SwiftData">
  <img src="https://img.shields.io/badge/signed%20%26%20notarized-Developer%20ID-4c1" alt="signed and notarized with a Developer ID">
  <img src="https://img.shields.io/badge/auto--update-Sparkle-orange" alt="updates through Sparkle">
  <img src="https://img.shields.io/badge/AI-on--device%20only-8a63d2" alt="AI runs on-device only">
  <a href="https://github.com/aka-kika/reshelf/releases/latest"><img src="https://img.shields.io/badge/version-1.20.0-1f8fff" alt="version 1.20.0"></a>
  <img src="https://img.shields.io/badge/license-MIT-green" alt="license: MIT">
</p>

<p align="center">
  <a href="https://aka-kika.github.io/reshelf/">aka-kika.github.io/reshelf</a> · <a href="https://github.com/aka-kika/reshelf/releases/latest">latest release</a>
</p>

A local-first macOS app for cataloging the open-source GitHub repos you save. Paste a GitHub link and reshelf fetches it, sorts it into a category and puts it on a shelf; clone the ones you use into one tidy folder, and it tells you when a clone has updates to pull. No account and no cloud: your catalog and clones live on your Mac.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/reshelf-catalog-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/reshelf-catalog-light.png">
    <img src="assets/reshelf-catalog-light.png" alt="reshelf: a sidebar of shelves, My Repos, folders and categories, the repo list as a table (name, shelf, category, language, stars, license, updated, cloned), and an inspector showing tiptap with its GitHub link, use cases, tags, a note and a Clone Repo button" width="900">
  </picture>
</p>

- macOS 14 or later, one universal app for Apple Silicon and Intel, signed and notarized.
- Swift, SwiftUI and SwiftData, with GRDB (SQLite) for GitHub metadata records and Sparkle for signed updates.
- AI only on the device (Apple Intelligence), never a cloud provider.
- An agent skill lets your coding agents read the repos you saved: one click installs it for Claude Code, and Save Copy hands the same folder to any other agent.

## In one minute

1. Open reshelf: a **sidebar**, a **repo list** and an **inspector**.
2. Press **⌘K** and paste a GitHub URL. Quick Capture opens; **Enter** fetches, **Enter** again saves (no mouse needed).
3. Put it on a shelf (**⌘T** Top Shelf, **⌘Y** Yard Sale), or filter the sidebar by category, folder or **Cloned**.
4. Right-click a repo → **Clone Repo**. The inspector shows **up to date** or **updates available**, with a one-click **Pull**.

## How you run it

Download `reshelf-<version>.dmg` from [Releases](https://github.com/aka-kika/reshelf/releases/latest), open it and drag **reshelf** to Applications. Or install it with Homebrew:

```bash
brew install --cask aka-kika/tap/reshelf
```

Either way it is signed and notarized, so it opens with no Gatekeeper warning, and it updates itself through Sparkle (**Check for Updates**). Needs macOS 14 or later; one universal app for Apple Silicon and Intel.

To build it yourself you need Xcode 16 or later (Swift 6). Open `OpenSourceShelf.xcodeproj`, pick the scheme **OpenSource Shelf** and press ⌘R, or from Terminal:

```bash
bash build.sh          # Debug build into .build/reshelf.app
xcodebuild -project OpenSourceShelf.xcodeproj -scheme "OpenSource Shelf" -destination 'platform=macOS' build
```

The first build fetches **GRDB** through Swift Package Manager. The Dock and menu bar say **reshelf**; the Xcode project, scheme and module keep the old name `OpenSourceShelf`.

## Paste a link, it sorts itself

Copy a GitHub link and press **⌘V** anywhere in the window (or paste into **⌘K** or **⌘N**). reshelf fetches the repo's details and puts it in a category (Database, AI / Agent, macOS and so on) without any AI. If it is already on your shelf, you get an "Already on your shelf" card and Return jumps to it; **Remove Duplicate Repos** cleans up older doubles.

**⌘K** is also the search: with an empty field it lists your recent searches and the repos you added last, and typing searches the whole shelf: names, descriptions, categories, tags and your notes. Tags that match show on top; pick one to open its list. Start with **#** (`#swift`) to search tags only, and **Return** opens the best matching tag.

<p align="center">
  <img src="assets/reshelf-search-dark.png" alt="reshelf: the search panel over the window, with a field that says Search repos, #tags, or paste a GitHub link, a Recently Searched list and the recently added repos, in dark mode" width="900">
</p>

On Macs with Apple Intelligence, **Capture Assist** can fill in use cases, a note and tags right after you save, and a one-click backfill fills entries that have none. It runs on the device, needs no key, and never overwrites what you typed (Settings → Capture → Capture Assist).

## Shelves, folders and filters

- **Three shelves:** **Top Shelf** for keepers, **The Collector** (the default) and **Yard Sale** for maybe or let go. Move a repo with **⌘T**, **⌘Y** or **⌘⇧G**.
- **Folders for a project:** clone thirty repos for one project and group them (right-click → **Folder**). Folders are separate from categories (what a repo *is*) and shelves (how much you value it). Deleting a folder only ungroups.
- **A table of repos:** one line a repo with its shelf, category, language, stars, license, last update on GitHub and clone. Click the category of the repo you picked to change it.
- **Many at once:** **⌘-click** rows (or **⇧-click** a range), then move them to a shelf, change their category, add them to a folder, or remove their clones together.
- **Browse by anything:** shelf, live category list, folders, tags (most used or recently added) or Cloned. Sort by Recently Added, Recently Updated, Name or Stars, either way round (click a column title, or right-click it), and filter any list by language or **UI Only** (right-click the Language title).
- **Several tags at once:** on a tag list, the bar under the title offers the tags most common among those repos; each one you add keeps only the repos that have it too, and **Reset** goes back to All Repos. Add your own tags with the **+** in the details panel; right-click a tag to remove it.
- **One part at a time:** the menu at the foot of the sidebar shows every section, or only My Repos, Folders, Categories or Tags under the Library.
- **The UI mark:** right-click a repo whose app looks good and press the brush: the row shows a small brush, the inspector says "You like its look", and **UI Only** (right-click the Language column's title) filters any list to them.

Right-click any repo for its shelf, the UI mark, its folder and Clone Repo, with the license on short lines right under it:

<p align="center">
  <img src="assets/reshelf-menu-light.png" alt="reshelf: the right-click menu on tiptap, with four icons on top (Top Shelf star, The Collector cabinet, Yard Sale wave, the UI brush), Folder, Refresh Info, Clone Repo with its license line (MIT, fine to reuse) and Remove from Catalog" width="900">
</p>

| Shortcut | Action |
|----------|--------|
| ⌘K | Command palette: search, or paste a GitHub URL |
| ⌘N | Quick Capture (GitHub URL) |
| ⌘V | Paste a copied GitHub link into Quick Capture (no text field focused) |
| ⌘T / ⌘Y / ⌘⇧G | Move the selected repo to Top Shelf / Yard Sale / The Collector |
| ⌘⇧U | Check clones for updates |
| ⌘U | Pull clones with updates |
| ⌘⇧E | Export the catalog as JSON |
| ⌘⇧I | Import a catalog from JSON |
| ⌘S / ⌘I | Show or hide the sidebar / inspector |

reshelf follows macOS between light and dark, or you set it in **Settings → General**, where you can also turn scroll bars on. Every picture on this page comes in both: GitHub shows the one that matches your theme. Drag the sidebar and inspector edges to resize them; **Settings → Layout** shows, hides and reorders the sidebar's and the inspector's sections and the list's columns. With Increase Contrast on in macOS, lines, labels and icons get stronger.

## Clones in one tidy folder

### When does anything get cloned?

Only when you say so. Nothing is cloned to look at your shelf:

- **In the app**, a repo is cloned only when you click **Clone Repo** (in the inspector or the right-click menu). Fits, search, update checks and Refresh Info read GitHub's details and READMEs; they never clone.
- **Your agent** reads your catalog, the source of the repos you already cloned, and the README from GitHub for the rest. Once it has picked the repo that fits, it asks you ("Clone tiptap into ~/reshelf/repos/Editor/? License: MIT, fine to reuse") and clones only after your yes: one yes, one repo, only repos on your shelf, never the Yard Sale.

### Where clones go

Right-click a repo → **Clone Repo**. Full clones land at `~/reshelf/repos/<Category>/<repo>`, so you can point an AI agent at one category. It works without `git-lfs`; cloning uses git from Apple's Command Line Tools (run `xcode-select --install` once if they are missing).

A read-only `git ls-remote` tells you which clones are behind, and the details panel lists the newest commits a Pull would bring. **Pull** updates one, **Check Clones for Updates** (⌘⇧U) sweeps them all, and right-click a folder → **Pull Repos** updates one project's clones. Remove Local Clone moves a clone to the Trash.

<p align="center">
  <img src="assets/reshelf-cloned-dark.png" alt="reshelf: the Cloned filter with three cloned repos, one with an orange dot for updates waiting, and the inspector's Local Copy for cortex saying Up to date, with Reveal in Finder and Open in, in dark mode" width="900">
</p>

A clone that is behind shows **Updates available** with a **Pull** button, and under it the newest commits a Pull would bring, with a link to every change on GitHub:

<p align="center">
  <img src="assets/reshelf-changelog-dark.png" alt="reshelf: the Cloned filter with claude-status picked; its Local Copy says Updates available, with a Pull button and a Changelog of the five newest upstream commits and a link to see all changes on GitHub, in dark mode" width="900">
</p>

## Licenses in plain words

Every license falls in one of four groups, and reshelf and its agent skill use the same words for them:

- **Permissive** (MIT, BSD, Apache 2.0, ISC): fine to reuse. Keep the copyright notice and the license text with the code.
- **Share-alike** (GPL, AGPL, LGPL, MPL): read and learn. Its code goes only into a project under a license that allows it.
- **Limited use** (BUSL, SSPL, non-commercial or no-derivatives licenses): read and learn only. Reuse needs the author's permission.
- **No clear license** (none, unclear, or one reshelf does not know): read only. Don't copy its code; for a license reshelf does not know, read its LICENSE file first.

Cloning to read is fine for every repo. The license line sits beside every Clone button (inspector and right-click menu), and before you clone a repo that is not permissive, reshelf says its license and asks once. Repos with no clear license are never offered as fits. An ⓘ next to any license explains in plain language what you can do and what you must do.

<p align="center">
  <img src="assets/reshelf-license-light.png" alt="reshelf: the inspector for grafana, an AGPL-3.0 repo, with a box saying share-alike, read and learn, its code goes only into a project under a license that allows it" width="900">
</p>

The ⓘ beside a license opens what it lets you do and what it asks of you:

<p align="center">
  <img src="assets/reshelf-license-info-permissive-light.png" alt="reshelf: the license box for MIT, Permissive, listing what you can do (commercial use, modify, distribute, private use, sublicense) and what you must do (keep the copyright and license notice)" width="900">
</p>

## See what fits your own projects

Press the **+** next to **My Repos** and tick your GitHub repos. Click one and the list shows the repos on your shelf that fit it, best first, each with a one-line **Why it fits** in the inspector, written on your Mac by Apple Intelligence (on a Mac without it, the line names the words they share). Fits run only when you ask (adding a repo, **New Fits**, **Analyze All Fits**), never in the background. **Settings → Fits** sets how many, same language only, recently updated, and hiding GPL, AGPL or archived repos.

<p align="center">
  <img src="assets/reshelf-fits-dark.png" alt="reshelf: the fits of the repo mcpock, three shelf repos best first with a dot for new, each with its shelf; the inspector for ftop opens with Why it fits mcpock, in dark mode" width="900">
</p>

Your agent reads the same list (`shelf.py fits`), and once it has checked a repo's fits it hides the ones that do not fit, so the next session starts from what is left.

## Point your agents at your shelf

Your clones sit in a predictable layout and your catalog exports as plain JSON, so a coding agent can search the real source you saved instead of guessing from old docs.

reshelf ships an **agent skill** in [`extras/reshelf-skill`](extras/reshelf-skill), and the app carries the newest copy:

- **Claude Code:** **Settings → Library → Agent Skill → Install** copies it to `~/.claude/skills/reshelf`; click it again after updating reshelf. If that folder is a link to your own copy, Install leaves it alone.
- **Any other agent:** **Save Copy…** saves the same folder (`SKILL.md`, its README and the scripts `shelf.py` and `shelf-map.sh`, with the copy's own folder written into `SKILL.md`) wherever you pick. Point your agent's instructions at `SKILL.md`; it needs Python 3 and, for reading READMEs and stars, the GitHub CLI.

<p align="center">
  <img src="assets/reshelf-settings-skill-light.png" alt="reshelf: the Settings Library tab, with Clones (clone folder, last updated dates) and Agent Skill with Install for Claude Code and Save Copy for other agents" width="480">
</p>

The skill looks at your **Top Shelf** first, then **The Collector** (never the Yard Sale), reads the source of cloned repos or the README of the others, says each repo's license group before anything about reuse, recommends the best fit, and clones a pick only after you say yes ([README](extras/reshelf-skill/README.md)).

When your agent designs or changes a screen for you, it starts from the repos with the UI mark: it lists them (`shelf.py find --ui`), studies their screenshots and view code first, and tells you which one it took the idea from. Their code still follows the license groups, like any other repo.

### Reshelfed: a thank-you, and a star

When your agent uses code from a shelf repo in one of your projects, it does two things:

1. **It marks the repo as Reshelfed.** It adds a thank-you line to that project's `ACKNOWLEDGEMENTS.md` (the repo, its author, its license and what was used) and reshelf shows "Reshelfed in <project>" in the inspector, with the owl beside the project names. The **Reshelfed** row in the sidebar lists them all.
2. **It offers a GitHub star**, every time, in one line: "Star ueberdosis/tiptap on GitHub to thank its author? yes / no". It stars only after your yes. Ask it "what is Reshelfed?" for the full list, with the license of each and whether you starred it.

A repo is marked only when its code goes into your project, after the license check: a repo with no clear license or a limited-use license is never marked, and a share-alike one only when your project's license allows it. Learning from a repo without copying its code leaves no mark.

<p align="center">
  <img src="assets/reshelf-reshelfed-dark.png" alt="reshelf: the Reshelfed list (lobe-icons, claude-status, syrtis, cortex and SkillDeck, each with the owl beside its name); the inspector for syrtis ends with Reshelfed in mcpock, in dark mode" width="900">
</p>

Built something that talks to reshelf, like a script or another integration? Open an issue or a pull request with a link, or add it under `extras/`.

## Privacy

- **GitHub** is asked only about the repos you save: when you capture or import one (its details and its owner's avatar as the icon), when you pull a clone or use Shelf → Refresh Info, for update checks on clones, and for the list of new commits on a clone that is behind. Missing icons are fetched again at launch.
- **My Repos and fits** read your repo list and READMEs, and the READMEs of the best matches, only when you add your repos or run fits. A GitHub token (Settings → Capture, kept in the Keychain) is optional and adds your private repos.
- **AI** runs on the device only; there is no cloud provider to choose.
- **Updates:** Sparkle fetches a static appcast from GitHub Pages. Every update is EdDSA-signed and notarized; automatic checks can be turned off in Settings.
- No sign-in, no telemetry. Credentials, when used, live in the macOS Keychain.

| What | Where |
|------|-------|
| Catalog (repos, folders, settings) | `~/reshelf/catalog.store` (SwiftData, its own store) |
| Automatic JSON backups | `~/reshelf/backups/` (the last 30 routine ones and the last 40 taken before a big change) |
| Local clones | `~/reshelf/repos/<Category>/<repo>` (full clones, by category) |
| Clone and metadata records | `~/reshelf/database/opensource-shelf.sqlite` (GRDB) |

If the catalog ever comes up empty, reshelf restores it from the newest backup (not when you emptied the shelf yourself). Restore, JSON import and export are in the File menu.

## FAQ

**How is this different from GitHub stars or browser bookmarks?**
Stars are a flat, growing pile on GitHub's servers; bookmarks disappear into the browser. In reshelf every repo is put in a category, on a shelf by how much you value it, and in folders by project, so "what did I save for X, and which one should I use?" takes seconds. And when you are ready to use a repo, reshelf clones it into an organized local library and tells you when it is behind.

**Is it free?**
Yes, free and open source under the MIT license.

**Why did you build it?**
I kept finding great open-source repos in browser tabs, GitHub stars and links I'd never open again, and losing them. I wanted a calm, local place for the ones that matter to me: decide quickly whether something is a keeper, a maybe or a let-go, and pull its code close when I'm ready to learn from it. I use it every day. (Kika)

## Docs

| File | What is in it |
|------|---------|
| [features.md](features.md) | What works today |
| [goals.md](goals.md) | Why the app exists, and its principles |
| [v2.0-roadmap.md](v2.0-roadmap.md) | An older plan for a read-only GitHub login; it needs a rewrite before any work |
| [todo.md](todo.md) | Working checklist and recent history |
| [CHANGELOG.md](CHANGELOG.md) | Every change, version by version |
| [AGENTS.md](AGENTS.md) | Architecture and rules for coding agents |
| [SECURITY.md](SECURITY.md) | How to report a security problem |
| [site/](site) | The landing page at [aka-kika.github.io/reshelf](https://aka-kika.github.io/reshelf/), deployed to the `gh-pages` branch, which also hosts the Sparkle appcast |

## Release

Releases are signed, notarized universal DMGs on the [Releases](https://github.com/aka-kika/reshelf/releases) page; notes per version are in [CHANGELOG.md](CHANGELOG.md) and [docs/release-notes/](docs/release-notes/). The newest is 1.20.0.

## Contributing

Bug reports, fixes, features, docs, design feedback and integrations are all welcome. Start with [CONTRIBUTING.md](CONTRIBUTING.md) for build steps and the one gotcha (new Swift files must be registered in `project.pbxproj`). Use the issue templates.

## License

[MIT](LICENSE) © reshelf contributors. The All Repos row icon is the Git logo by Jason Long (CC BY 3.0); Git and the Git logo are trademarks of Software Freedom Conservancy, Inc. See [ACKNOWLEDGEMENTS.md](ACKNOWLEDGEMENTS.md).

Made by **Kika** ([aka-kika](https://github.com/aka-kika), [akakika.com](https://akakika.com)).
