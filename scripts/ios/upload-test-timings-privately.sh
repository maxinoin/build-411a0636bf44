#!/usr/bin/env bash
set -Eeuo pipefail
if [[ "$(gh api "repos/$PRIVATE_SOURCE_REPOSITORY" --jq '.private' 2>/dev/null)" != true ]]; then
  echo "::error::The timing report destination could not be verified as private."
  exit 1
fi
if ! xcrun xcresulttool get test-results tests --path "$RUNNER_TEMP/ios-ui-tests.xcresult" \
  >"$RUNNER_TEMP/ios-test-timings.json" 2>"$RUNNER_TEMP/timing-export.log"; then
  echo "::error::Could not export the requested test timing report."
  exit 1
fi
if ! gh release create "ios-test-timings-${GITHUB_RUN_ID}-${GITHUB_RUN_ATTEMPT}-${MATRIX_SHARD}" \
  "$RUNNER_TEMP/ios-test-timings.json" --repo "$PRIVATE_SOURCE_REPOSITORY" \
  --target "$(git -C "$GITHUB_WORKSPACE/private-source" rev-parse HEAD)" \
  --latest=false --prerelease --title "Private iOS timing report (${MATRIX_SHARD})" \
  >"$RUNNER_TEMP/timing-upload.log" 2>&1; then
  echo "::error::Could not upload the requested private timing report."
  exit 1
fi
