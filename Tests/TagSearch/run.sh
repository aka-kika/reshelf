#!/bin/bash
# Tags in the search panel (⌘K, 21 Dec): one tag for every spelling, the exact
# one first, a leading # searches tags only, repos with the exact tag first.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
app="$here/../../OpenSourceShelf"
base="${TEST_BUILD_DIR:-$(mktemp -d -t reshelf-tests)}"; mkdir -p "$base"
out="$(mktemp -d "$base/TagSearch.XXXXXX")"
swiftc -o "$out/test" \
    "$app/Services/TagSearchIndex.swift" \
    "$app/Models/SidebarItem.swift" \
    "$app/Models/ToolProject.swift" \
    "$app/Models/ProjectStatus.swift" \
    "$app/Services/LiveProject.swift" \
    "$app/Services/Ingestion/GitHubRepositoryURL.swift" \
    "$app/Services/Git/GitClient.swift" \
    "$app/Services/CatalogCloneService.swift" \
    "$app/Services/AppRefresh/AppRefreshBus.swift" \
    "$app/Services/AppRefresh/AppRefreshEvent.swift" \
    "$here/../CloneIndexLayout/Stubs.swift" \
    "$here/main.swift" 2>&1 | grep -v "warning:" || true
[ -x "$out/test" ] || { echo "FAIL: build"; exit 1; }
"$out/test"
