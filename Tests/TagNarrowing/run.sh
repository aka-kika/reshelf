#!/bin/bash
# Picking more than one tag (21 Dec): a repo stays only with every picked tag,
# the bar offers tags that would narrow the list, and tags added or removed by
# hand in the details panel follow GitHub's spelling and never double up.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
app="$here/../../OpenSourceShelf"
base="${TEST_BUILD_DIR:-$(mktemp -d -t reshelf-tests)}"; mkdir -p "$base"
out="$(mktemp -d "$base/TagNarrowing.XXXXXX")"
swiftc -o "$out/test" \
    "$app/Services/TagNarrowing.swift" \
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
