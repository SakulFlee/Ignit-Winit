#!/usr/bin/env bash
#
# Package and publish ignit-winit to crates.io.
#
# Usage:
#   .ci/publish-crate.sh              # dry run: package and verify
#   DRY_RUN=0 .ci/publish-crate.sh    # publish (tag pipelines only)
#
# Environment:
#   DRY_RUN              1 (default) to package and verify, 0 to publish
#   CARGO_REGISTRY_TOKEN required when DRY_RUN=0
#   CI_COMMIT_TAG        required when DRY_RUN=0
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

DRY_RUN="${DRY_RUN:-1}"
TAG="${CI_COMMIT_TAG:-}"
CRATE="ignit-winit"
API_URL="https://crates.io/api/v1/crates"

# The repository does not commit Cargo.lock, but cargo pkgid and cargo publish
# require one.
cargo generate-lockfile

version="$(cargo pkgid | sed 's/.*@//')"

if [ "$DRY_RUN" = "0" ]; then
    [ -n "${CARGO_REGISTRY_TOKEN:-}" ] || {
        echo "CARGO_REGISTRY_TOKEN is not configured" >&2
        exit 1
    }
    [ -n "$TAG" ] || {
        echo "Refusing to publish: this job must run from a v* tag" >&2
        exit 1
    }

    tag_version="${TAG#v}"
    [ "$tag_version" != "$TAG" ] || {
        echo "Refusing to publish: tag must start with v" >&2
        exit 1
    }
    [ "$tag_version" = "$version" ] || {
        echo "Refusing to publish: tag $TAG does not match crate version $version" >&2
        exit 1
    }

    git fetch --tags --force --quiet origin
    tag_commit="$(git rev-parse -q --verify "refs/tags/$TAG^{commit}" || true)"
    [ "$tag_commit" = "$(git rev-parse HEAD)" ] || {
        echo "Refusing to publish: checkout is not exactly at tag $TAG" >&2
        exit 1
    }
fi

echo "Packaging $CRATE $version (dry run: $DRY_RUN)"

if [ "$DRY_RUN" = "1" ]; then
    rm -rf target/package
    cargo publish --dry-run
    echo "Crates.io dry run succeeded."
    exit 0
fi

# Publishing is permanent. Skip a version that already exists so an
# interrupted or rate-limited run can be resumed by retrying the pipeline.
if curl -fsS -A "ignit-winit-ci (https://gitlab.com/ignit-gfx/Ignit-Winit)" \
    -o /dev/null "$API_URL/$CRATE/$version"; then
    echo "$CRATE $version is already on crates.io; nothing to do."
    exit 0
fi

# The tag pipeline already ran the dry build above, so skip the duplicate
# verification build here.
cargo publish --no-verify
