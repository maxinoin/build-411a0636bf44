#!/usr/bin/env bash
set -Eeuo pipefail
if [[ ! "$IOS_PROJECT_DIRECTORY" =~ ^[A-Za-z0-9_.-]+(/[A-Za-z0-9_.-]+)*$ ]] ||
   [[ "/$IOS_PROJECT_DIRECTORY/" == *"/../"* ]] ||
   [[ ! "$IOS_SCHEME" =~ ^[A-Za-z0-9_.-]+$ ]]; then
  echo "::error title=Build configuration invalid::Configure the private project directory and scheme secrets."
  exit 1
fi
source_dir="$GITHUB_WORKSPACE/private-source/$IOS_PROJECT_DIRECTORY"

# Use the complete Homebrew installation: XcodeGen requires bundled presets.
if ! command -v xcodegen >/dev/null 2>&1; then
  if ! brew install --quiet xcodegen >/dev/null 2>&1; then
    echo "::error title=Build setup failed::Could not install XcodeGen; installer output was suppressed."
    exit 1
  fi
fi

if ! (cd "$source_dir" && xcodegen generate --spec project.yml) \
  >"$RUNNER_TEMP/xcodegen.log" 2>&1; then
  echo "::error title=Project generation failed::XcodeGen failed; private project diagnostics were suppressed."
  exit 1
fi

mkdir -p "$RUNNER_TEMP/ios-derived" "$RUNNER_TEMP/ios-source-packages"
# The first build resolves the exact versions in project.yml, using the
# restored SwiftPM checkout cache when available.
