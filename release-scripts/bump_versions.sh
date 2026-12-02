#!/bin/bash
set -ex

SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"

pip install packaging

# The directory of the release checkouts. Each release checkout is on its release tag
RELEASE_DIR="$(cd "$CHECKOUT_DIR" && pwd)"

export CHECKOUT_DIR=$(mktemp -d)
for r in $REPOS; do
    git clone git@github.com:angr/$r.git $CHECKOUT_DIR/$r --depth=1 --recursive
done

for i in $(ls $CHECKOUT_DIR); do
    pushd "$CHECKOUT_DIR/$i"

    # Find the version currently on master
    if [ -f "VERSION" ]; then
        old_version=$(cat VERSION)
    elif [ -f "$i/VERSION" ]; then
        old_version=$(cat $i/VERSION)
    elif [ -e pyproject.toml ]; then
        project_name=$(sed 's/-//g' <<< "$i")
        init_file=$project_name/__init__.py
        old_version=$(cat $init_file | grep '__version__' | head -n 1 | cut -d'"' -f2)
    else
        popd
        continue
    fi

    # We only bump master when master is still at the dev version of this release. Otherwise the version bump commit
    # already exists, or master is not working towards this release.
    release_tag=$(git -C "$RELEASE_DIR/$i" describe --tags | head -n 1)
    release_version=${release_tag#v}
    if [ "$(python $SCRIPT_DIR/versiontool.py undev "$old_version")" != "$release_version" ]; then
        echo "$i: master is at $old_version, not a dev version of $release_version; skipping the version bump"
        popd
        continue
    fi

    if [ -f "VERSION" ]; then
        python $SCRIPT_DIR/versiontool.py bumpmicro $(cat VERSION) > "VERSION"
        VERSION=$(cat VERSION)

    elif [ -f "$i/VERSION" ]; then
        python $SCRIPT_DIR/versiontool.py bumpmicro $(cat $i/VERSION) > "$i/VERSION"
        VERSION=$(cat VERSION)

    elif [ -e pyproject.toml ]; then
        # Replace version in __init__.py
        VERSION=$(python $SCRIPT_DIR/versiontool.py bumpmicro "$old_version")
        sed -i "s/$old_version/$VERSION/g" $init_file
        sed -i "s/$old_version/$VERSION/g" pyproject.toml
        [ -f setup.cfg ] && sed -i "s/$old_version/$VERSION/g" setup.cfg
    fi

    # Commit
    git add --all
    git commit -m "Update version to $VERSION [ci skip]"

    # Push
    if [ "$DRY_RUN" == "false" ]; then
        git push
        push_successful=$?
        if [ $push_successful -ne 0 ]; then
            git pull --rebase
            git push
            push_2_successful=$?
            if [ $push_2_successful -ne 0 ]; then
                git checkout -b bump/$VERSION
                git push origin bump/$VERSION
                gh pr create \
                    --project angr/$CHECKOUT_DIR \
                    --assignees "twizmwazin" \
                    --title "Bump version to $VERSION" \
                    --body "Release pipeline failed to automatically push commit" \
                    --head "bump/$VERSION" \
                    --base "master"
            fi
        fi
    fi

    popd
done
