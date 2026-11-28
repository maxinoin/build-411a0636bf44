#!/usr/bin/env bash
set -Eeuo pipefail
# Release assets stay in the private source repository, never in the public Actions cache.
[[ "$(gh api "repos/$PRIVATE_SOURCE_REPOSITORY" --jq '.private')" == true ]] || exit 1
source_dir="$GITHUB_WORKSPACE/private-source/$IOS_PROJECT_DIRECTORY"
key=$( {
  xcodebuild -version
  uname -m
  cat "$source_dir/project.yml"
  # Only source-controlled locks affect the key. A lock produced by the
  # current build must not change the key between restore and save.
  git -C "$source_dir" ls-files -z -- ':(glob)**/Package.resolved' Package.resolved |
    while IFS= read -r -d '' lock; do
      printf '\n%s\n' "$lock"
      git -C "$source_dir" show "HEAD:./$lock"
    done
} | shasum -a 256 | cut -c1-24)
tag="ios-dependencies-v1-$key"
archive="$RUNNER_TEMP/ios-dependencies.tar.gz"
if [[ "$1" == restore ]]; then
  mkdir -p "$RUNNER_TEMP/ios-source-packages"
  if gh release download "$tag" --repo "$PRIVATE_SOURCE_REPOSITORY" --pattern ios-dependencies.tar.gz --dir "$RUNNER_TEMP" >"$RUNNER_TEMP/cache.log" 2>&1; then
    staging=$(mktemp -d "$RUNNER_TEMP/swiftpm-cache.XXXXXX")
    if tar -xzf "$archive" -C "$staging" >>"$RUNNER_TEMP/cache.log" 2>&1 &&
      [[ -d "$staging/ios-source-packages" ]]; then
      rmdir "$RUNNER_TEMP/ios-source-packages"
      mv "$staging/ios-source-packages" "$RUNNER_TEMP/ios-source-packages"
      echo "Private dependency cache restored."
    else
      echo "::warning::Private dependency cache could not be extracted. Resolving normally."
    fi
    rm -rf -- "$staging"
  else
    echo "Private dependency cache miss; resolving normally."
  fi
else
  if gh release view "$tag" --repo "$PRIVATE_SOURCE_REPOSITORY" > /dev/null 2>&1; then exit 0; fi
  tar -czf "$archive" -C "$RUNNER_TEMP" ios-source-packages
  gh release create "$tag" "$archive" --repo "$PRIVATE_SOURCE_REPOSITORY" \
    --target "$(git -C "$GITHUB_WORKSPACE/private-source" rev-parse HEAD)" \
    --prerelease --latest=false --title 'Private iOS dependency cache' \
    --notes 'Swift dependencies only. No app source or DerivedData.' >"$RUNNER_TEMP/cache.log" 2>&1
  echo "Private dependency cache saved."
fi
