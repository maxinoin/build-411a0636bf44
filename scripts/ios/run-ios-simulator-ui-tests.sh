#!/usr/bin/env bash
set -Eeuo pipefail
source_dir="$GITHUB_WORKSPACE/private-source/$IOS_PROJECT_DIRECTORY"
simulator_id=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; devices=json.load(sys.stdin)["devices"]; print(next(device["udid"] for runtime,rows in devices.items() if "iOS" in runtime for device in rows if device["name"].startswith("iPhone")))') || {
  echo "::error title=Simulator unavailable::No available iPhone Simulator was found."
  exit 1
}

xcodebuild_test_args=(-resultBundlePath "$RUNNER_TEMP/ios-ui-tests.xcresult")
test_workers=2
test_parallel=YES
case "${TEST_SHARD:-focused}" in
  focused)
    case "${TEST_SUITE:-full}" in
      full) ;;
      sheets) xcodebuild_test_args+=(-only-testing:KnightRouteSheetUITests/SheetStateVisualTests) ;;
      picker) xcodebuild_test_args+=(-only-testing:KnightRouteSheetUITests/RoutePickerTransitionTests) ;;
      startup) xcodebuild_test_args+=(-only-testing:KnightRouteSheetUITests/StartupTests) ;;
      map) xcodebuild_test_args+=(-only-testing:KnightRouteSheetUITests/MapInteractionTests) ;;
      gestures)
        xcodebuild_test_args+=(-only-testing:KnightRouteSheetUITests/SheetGestureTests
          -only-testing:KnightRouteSheetUITests/SettingsDismissalTests) ;;
      ownership-check)
        xcodebuild_test_args+=(
          -only-testing:KnightRouteSheetUITests/SheetGestureOwnershipTests/testMapBackdropTapDismissesRoutePicker
          -only-testing:KnightRouteSheetUITests/SheetGestureOwnershipTests/testRouteArrivalRowLimitIsConfigurable
          -only-testing:KnightRouteSheetUITests/SheetGestureOwnershipTests/testSelectingStopFromFullRouteSheetSizesToMeasuredContent
        )
        test_workers=1
        test_parallel=NO ;;
      ownership)
        xcodebuild_test_args+=(-only-testing:KnightRouteSheetUITests/SheetGestureOwnershipTests)
        # This focused suite exercises MapKit gestures. Running cloned app
        # launches in parallel has caused simulator launch-progress timeouts.
        test_workers=1
        test_parallel=NO ;;
      *) echo "::error::Unknown focused test suite"; exit 1 ;;
    esac ;;
  [0-4]) test_workers=1; test_parallel=NO ;;
  *) echo "::error::Unknown simulator test shard"; exit 1 ;;
esac
test_allowance=180
test_maximum=240
if [[ "${TEST_SUITE:-full}" == full ]]; then
  test_allowance=600
  test_maximum=600
fi
script_dir=$(cd "$(dirname "$0")" && pwd)
SECONDS=0
echo "Compiling simulator test products."
if xcodebuild build-for-testing \
  -project "$source_dir/$IOS_SCHEME.xcodeproj" -scheme "$IOS_SCHEME" \
  -configuration Debug -destination "platform=iOS Simulator,id=$simulator_id" \
  -derivedDataPath "$RUNNER_TEMP/ios-derived" \
  -clonedSourcePackagesDirPath "$RUNNER_TEMP/ios-source-packages" \
  CODE_SIGNING_ALLOWED=NO >"$RUNNER_TEMP/xcode-test.log" 2>&1; then
  echo "Simulator compilation: ${SECONDS}s."
else
  echo "::error::Simulator compilation failed. See private diagnostics."
  exit 1
fi

# The compiled test descriptor keeps enumeration and testing independent of
# SwiftPM resolution and the original Xcode project.
descriptors=("$RUNNER_TEMP"/ios-derived/Build/Products/*.xctestrun)
if [[ "${#descriptors[@]}" != 1 || ! -f "${descriptors[0]}" ]]; then
  echo "::error::Expected one compiled simulator test descriptor."
  exit 1
fi
test_command=(xcodebuild test-without-building -xctestrun "${descriptors[0]}"
  -destination "platform=iOS Simulator,id=$simulator_id")
expected_count=
if [[ "${TEST_SHARD:-focused}" != focused ]]; then
  SECONDS=0
  "${test_command[@]}" -enumerate-tests -test-enumeration-style flat \
    -test-enumeration-format json -test-enumeration-output-path "$RUNNER_TEMP/test-inventory.json" \
    >>"$RUNNER_TEMP/xcode-test.log" 2>&1
  python3 "$script_dir/plan-ui-shard.py" "$RUNNER_TEMP/test-inventory.json" "$TEST_SHARD" \
    >"$RUNNER_TEMP/test-selection.txt" 2>>"$RUNNER_TEMP/xcode-test.log"
  while IFS= read -r selection; do
    xcodebuild_test_args+=("$selection")
  done <"$RUNNER_TEMP/test-selection.txt"
  expected_count=$(wc -l <"$RUNNER_TEMP/test-selection.txt" | tr -d ' ')
  echo "Test enumeration and assignment: ${SECONDS}s ($expected_count tests)."
fi

SECONDS=0
test_status=0
"${test_command[@]}" "${xcodebuild_test_args[@]}" \
  -parallel-testing-enabled "$test_parallel" \
  -parallel-testing-worker-count "$test_workers" \
  -test-timeouts-enabled YES \
  -default-test-execution-time-allowance "$test_allowance" \
  -maximum-test-execution-time-allowance "$test_maximum" \
  CODE_SIGNING_ALLOWED=NO \
  >>"$RUNNER_TEMP/xcode-test.log" 2>&1 || test_status=$?
echo "Simulator execution and result collection: ${SECONDS}s."
if [[ "$test_status" != 0 ]]; then
  xcrun simctl spawn "$simulator_id" log show --last 5m --style compact \
    --predicate 'subsystem == "com.knighteta.app" AND category == "Startup"' >>"$RUNNER_TEMP/xcode-test.log" 2>&1 || true
  echo "::error title=Simulator tests failed::The iOS Simulator tests failed (exit $test_status); private test diagnostics were suppressed."
  exit "$test_status"
fi

if [[ -n "$expected_count" ]]; then
  xcrun xcresulttool get test-results summary --path "$RUNNER_TEMP/ios-ui-tests.xcresult" \
    >"$RUNNER_TEMP/test-summary.json" 2>>"$RUNNER_TEMP/xcode-test.log"
  if ! python3 - "$RUNNER_TEMP/test-summary.json" "$expected_count" <<'PYTEST'
import json
import sys
with open(sys.argv[1], encoding="utf-8") as stream:
    summary = json.load(stream)
expected = int(sys.argv[2])
sys.exit(0 if summary["totalTestCount"] == expected and summary["passedTests"] == expected else 1)
PYTEST
  then
    echo "::error::The simulator result did not record a pass for every assigned test."
    exit 1
  fi
fi

echo "The iOS Simulator UI test suite passed."
