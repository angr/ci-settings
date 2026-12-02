#!/bin/bash
# Fail the release if the version of a repo at RELEASE_TAG is not the version of the tag.
set -euo pipefail

expected_version=${RELEASE_TAG#v}

if [ -n "${RELEASE_VERSION:-}" ] && [ "$RELEASE_VERSION" != "$expected_version" ]; then
    echo "::error::Manual version ($RELEASE_VERSION) does not match the release tag ($RELEASE_TAG)"
    exit 1
fi

for i in $(ls "$CHECKOUT_DIR"); do
    repo="$CHECKOUT_DIR/$i"

    if [ -f "$repo/VERSION" ]; then
        version=$(tr -d '[:space:]' < "$repo/VERSION")
    elif [ -e "$repo/pyproject.toml" ]; then
        version=$(grep -m 1 '__version__' "$repo/${i//-/}/__init__.py" | cut -d'"' -f2)
    else
        continue
    fi

    echo "angr/$i version at $RELEASE_TAG: $version"

    if [ "$version" != "$expected_version" ]; then
        echo "::error::angr/$i is at version $version at tag $RELEASE_TAG, expected $expected_version"
        exit 1
    fi
done
