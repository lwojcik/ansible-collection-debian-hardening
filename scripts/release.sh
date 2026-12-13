#!/bin/sh
# Releases the next version, worked out from the Conventional Commits since the last tag:
# commits and tags it, pushes to main, creates the GitHub release and publishes to Galaxy.
#
#   scripts/release.sh --dry-run   print the next version and its changelog entry
#   scripts/release.sh             release; run by .github/workflows/release.yml
#
# Safe to run again after a failure: it finishes the steps that are missing.
set -eu

galaxy=https://galaxy.ansible.com/api/v3/plugin/ansible/content/published/collections/index/lwojcik/debian_hardening

cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Prints the changelog entry for version $1.
changelog_entry() {
    git-cliff --unreleased --tag "v$1"
}

next_version() {
    next=$(git-cliff --bumped-version)
    echo "${next#v}"
}

current_version() {
    sed -n 's/^version: //p' galaxy.yml
}

if [ "${1:-}" = --dry-run ]; then
    version=$(next_version)
    if [ "$version" = "$(current_version)" ]; then
        echo "Nothing to release since $version."
    else
        changelog_entry "$version"
    fi
    exit 0
fi

: "${GH_TOKEN:?is not set}" "${GALAXY_API_KEY:?is not set}"

git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"

head=$(git rev-parse HEAD)
git fetch --quiet --tags origin main
tip=$(git rev-parse FETCH_HEAD)

if [ "$tip" != "$head" ]; then
    # Either an earlier attempt of this run already pushed the release, or main has moved on.
    subject=$(git log -1 --format=%s "$tip")
    case $subject in
        "chore: release "*) parent=$(git rev-parse "$tip^") ;;
        *) parent= ;;
    esac
    if [ "$parent" != "$head" ]; then
        echo "main has moved since this pipeline started. Start a new release run." >&2
        exit 1
    fi
    git checkout --quiet "$tip"
    version=$(current_version)
else
    case $(git log -1 --format=%s) in
        "chore: release "*) version=$(current_version) ;;
        *) version=$(next_version) ;;
    esac
fi

if ! git rev-parse --quiet --verify "refs/tags/v$version" >/dev/null; then
    if [ "$version" = "$(current_version)" ]; then
        echo "Nothing to release since $version."
        exit 0
    fi
    changelog_entry "$version" >"$work/entry"
    {
        printf '# Changelog\n\n'
        cat "$work/entry"
        echo
        tail -n +3 CHANGELOG.md
    } >"$work/changelog"
    cp "$work/changelog" CHANGELOG.md

    sed "s/^version: .*/version: $version/" galaxy.yml >"$work/galaxy.yml"
    cp "$work/galaxy.yml" galaxy.yml
    # The install example in the README.
    sed "s/^\(    version: \)[0-9][0-9.]*$/\1$version/" README.md >"$work/README.md"
    cp "$work/README.md" README.md

    # Fail before anything is pushed if Galaxy would reject the collection.
    tests/galaxy_import.sh

    git add CHANGELOG.md README.md galaxy.yml
    git commit --quiet --message "chore: release $version"
    git tag --annotate "v$version" --message "v$version"
    git push --atomic origin HEAD:refs/heads/main "refs/tags/v$version"
elif [ "$(git rev-parse "v$version^{commit}")" != "$(git rev-parse HEAD)" ]; then
    echo "Nothing to release since $version."
    exit 0
fi

# The release notes are this version's changelog section, without its heading.
awk -v heading="## $version" '
    $0 == heading { found = 1; next }
    /^## / { found = 0 }
    found
' CHANGELOG.md >"$work/notes"

if gh release view "v$version" >/dev/null 2>&1; then
    echo "GitHub release v$version already exists."
else
    gh release create "v$version" --verify-tag --title "v$version" --notes-file "$work/notes"
fi

# Prints the HTTP status of a request.
status() {
    curl --silent --show-error --output /dev/null --write-out '%{http_code}' "$@"
}

case $(status "$galaxy/versions/$version/") in
    200) echo "Galaxy already has $version." ;;
    404)
        ansible-galaxy collection build --output-path "$work"
        ansible-galaxy collection publish "$work/lwojcik-debian_hardening-$version.tar.gz" \
            --token "$GALAXY_API_KEY"
        ;;
    *)
        echo "Could not look up $version on Galaxy." >&2
        exit 1
        ;;
esac
