#!/bin/bash
# One word for the things on the shelf: "repo" (Kika, 29 Nov). Fails when a
# user-facing string calls a shelf repo a "project" again. "Project" for her
# own work ("a project under a license", "these projects of yours") is fine
# and is not matched here: only the phrasings this round replaced.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
app="$here/../../OpenSourceShelf"
bad=$(grep -rnE '"(All Projects|Clone Repository|Project List|Edit Project|Project name)"|Search projects|No projects|project\\\(.*count == 1|projects from the catalog|contains no projects|This project doesn.t have' \
      "$app" --include='*.swift' | grep -v '^\S*:[0-9]*:\s*//')
if [ -n "$bad" ]; then
    echo "FAIL: a shelf repo is called a project again:"
    echo "$bad"
    exit 1
fi
echo "RepoWording: all passed"
