#!/usr/bin/env bash
set -Eeuo pipefail
if ! command -v gh >/dev/null 2>&1; then
  if ! brew install --quiet gh >/dev/null 2>&1; then
    echo "::error title=Private upload failed::Could not install GitHub CLI; installer output was suppressed."
    exit 1
  fi
fi


# Never deliver an IPA to a public repository, even if the secret is misconfigured.
if ! destination_private="$(gh api "repos/$PRIVATE_SOURCE_REPOSITORY" --jq '.private'   2>"$RUNNER_TEMP/private-visibility-check.log")" || [[ "$destination_private" != "true" ]]; then
  echo "::error title=Private delivery blocked::The destination could not be verified as private."
  exit 1
fi


app_variant="${APP_VARIANT:-dev}"
simulator_test_result="${SIMULATOR_TEST_RESULT:-}"
allow_dev_fallback="${ALLOW_DEV_IPA_AFTER_SIMULATOR_FAILURE:-false}"
if [[ "$allow_dev_fallback" != true && -n "${GITHUB_EVENT_PATH:-}" && -f "$GITHUB_EVENT_PATH" ]]; then
  allow_dev_fallback="$(jq -r ' .inputs.allow_dev_ipa_after_simulator_failure // "false" ' "$GITHUB_EVENT_PATH")"
fi
if [[ "$simulator_test_result" != success ]]; then
  if [[ "$simulator_test_result" != skipped && ( "$app_variant" != dev || "$allow_dev_fallback" != true ) ]]; then
    echo "::error::IPA delivery requires a passing full simulator suite."
    exit 1
  fi
fi


release_tag="ios-build-${GITHUB_RUN_ID}-${GITHUB_RUN_ATTEMPT}"
case "$app_variant" in
  dev)
    variant_label="KnightRoute Dev"
    simulation_note="Developer simulated-bus controls: enabled; the app starts on local sample buses; choosing Off connects to the configured live HTTPS service."
    ;;
  production)
    variant_label="KnightRoute Production"
    simulation_note="Developer simulated-bus controls: disabled; the app uses the configured live transit service."
    ;;
  *) echo "::error title=Private upload failed::Unknown app variant."; exit 1 ;;
esac
case "$simulator_test_result" in
  success) test_note="Simulator UI tests for this revision: passed." ;;
  failure) test_note="Simulator UI tests for this revision: failed. The explicitly enabled Dev fallback was used; this IPA is not test-verified." ;;
  skipped) test_note="Simulator UI tests for this revision: skipped by request; this IPA is not test-verified." ;;
  *) echo "::error title=Private upload failed::Unknown simulator test result."; exit 1 ;;
esac
sheet_style="${SHEET_STYLE:-colored-divider-only}"
case "$sheet_style" in
  accent-rail-gray-divider) style_label="accent rail + gray divider" ;;
  colored-divider-only) style_label="colored divider only" ;;
  *) echo "::error title=Private upload failed::Unknown route sheet style."; exit 1 ;;
esac
release_title="${variant_label} unsigned iOS build ${GITHUB_RUN_ID}-${GITHUB_RUN_ATTEMPT} â€” ${style_label}"
if ! gh release create "$release_tag"   "$RUNNER_TEMP/app-unsigned.ipa"   --repo "$PRIVATE_SOURCE_REPOSITORY"   --target "$(git -C "$GITHUB_WORKSPACE/private-source" rev-parse HEAD)"   --latest=false   --title "$release_title"   --notes "Unsigned iPhone IPA built from the selected private revision by the public build broker. App variant: ${variant_label}. ${simulation_note} Route sheet style: ${style_label}. ${test_note}"   --prerelease >"$RUNNER_TEMP/private-release-upload.log" 2>&1; then
  echo "::error title=Private upload failed::The IPA could not be uploaded to a private release; response details were suppressed."
  exit 1
fi


echo "The unsigned IPA is available in a private prerelease in the private source repository."
