# iOS operations

Builds are dispatched manually for Dev and automatically for published Production releases from the private KnightRoute repository. The public broker reads the exact private source revision supplied by the caller, or the shared `codex/ipa-queue` revision for a direct manual dispatch.

| Operation | Inputs | Validation |
| --- | --- | --- |
| Swift contracts only | deliver_private_ipa=false, run_ui_tests=false | Independent Swift checks in parallel |
| Focused tests | deliver_private_ipa=false, run_ui_tests=true, test_suite=picker, sheets, startup, map, gestures or ownership | Swift contracts plus selected simulator tests |
| Full tests | deliver_private_ipa=false, run_ui_tests=true, test_suite=full | Five parallel macOS shards; all five must pass |
| Dev IPA, on demand | app_variant=dev, deliver_private_ipa=true | Local sample data starts enabled; simulation controls are available |
| Production IPA, on release | app_variant=production, deliver_private_ipa=true | Live service is used; simulation controls are disabled |
| IPA, tested | deliver_private_ipa=true, run_ui_tests=true | Five parallel macOS shards; packaging starts only after the full suite passes |

Scripts live in `scripts/ios`. Each run checks out the exact public workflow revision. The full suite uses five duration-balanced shards, each on its own Mac runner with one simulator; focused suites use one Mac runner with two simulator workers. Device Release products require a separate compilation.

Dependency cache assets live exclusively in private KnightRoute prereleases tagged `ios-dependencies-v1-*`. Keys include the project specification, tracked SwiftPM lockfiles, Xcode version, architecture and cache schema. Only downloaded Swift packages are cached; app source, credentials, data and DerivedData are excluded. Delete these private cache releases to clear the cache. Missing caches resolve dependencies normally. Saving a cache is best effort; tests and builds still decide success.

Test-only and IPA operations use separate concurrency groups. Backend checks stay on the developer PC. The private legacy build entry points users to this broker.

## IPA delivery

One dispatch builds an unsigned IPA for a private prerelease. Choose `app_variant` to build Dev or Production and `sheet_style` to build the accent-rail/gray-divider or colored-divider-only variant. Dev starts with local sample data and exposes simulation controls; switching it to live uses localhost only. Production uses the configured live service and does not expose simulation controls. Both variants use the same app target, map, ETA, and UI source. Each broker run assigns a higher iOS build number, so a newer IPA can replace an earlier install of the same app variant. The `private_source_sha` input selects the exact private revision; with the input empty, a direct manual Dev dispatch resolves the current queue commit. Production also requires `production_release_tag`; the broker verifies the source release is published, non-prerelease, and points to that exact commit.

The private repository's release workflow dispatches Production builds to this broker. It requires a repository Actions secret named `KNIGHTROUTE_IPA_BROKER_TOKEN` with `actions:write` access to this broker repository. That credential is used only by GitHub Actions to start the broker workflow; it is not passed to Xcode or included in either IPA. The private release workflow uses the same dispatch for an on-demand Dev build when run manually.

IPA delivery requires a pass for every assigned UI test and all Swift contracts at the packaged revision. Focused and contracts-only runs do not package an IPA. A newer unpinned Dev IPA request supersedes an older request for the same sheet style. Explicit source revisions and Production releases have separate concurrency groups.

### Timing and diagnostics

- Public job logs report simulator compilation, enumeration, assigned test count, and simulator execution including result collection. GitHub job timestamps supply runner queue and packaging time.
- Failure prereleases in the private source repository contain the summary, full Xcode logs and the original compressed `.xcresult` with screenshots and attachments when XCTest produces one. Download these before cleaning up the private prerelease.
- Set `record_test_timings=true` for a benchmark. Successful full-suite shards save an XCTest timing report as a private prerelease. Download the reports and remove those temporary prereleases after analysis. Compare the same source revision, runner image, cache state and workflow mode. Record queue time separately.
- Revisit shard weights using medians from completed runs. New tests are discovered from Xcode's compiled inventory and receive a suite-level estimate automatically.

### November 2026 baseline

In run [46178593603](https://github.com/maxinoin/build-411a0636bf44/actions/runs/46178593603), dispatch to private candidate upload took 23m 34s. The full shard steps took 8m 11s (startup/picker), 13m 45s (gestures/settings), 14m 28s (ownership), 15m 18s (map), and 19m (visuals). Device packaging and upload after the gate took about 2m 50s including setup. A packaging-only reference, [46182871107](https://github.com/maxinoin/build-411a0636bf44/actions/runs/46182871107), took 3m 30s from dispatch through upload.

The critical visuals shard reported 748.6s of case execution. Compilation took 76s and the test invocation took 17m 25s, leaving nearly 5m outside measured case time. Another visuals run, [46069919824](https://github.com/maxinoin/build-411a0636bf44/actions/runs/46069919824), spent 24m in test invocation. Per-case history mostly survived for failures, so estimates combine those samples with suite averages. Replaying the 46 current test identifiers produces estimated shard workloads of 451–479s. The 270s difference from the historical visuals case total is a projection for execution alone, before simulator boot, enumeration, result collection and runner queues.

| Priority | Change | Expected effect | Complexity / risk |
| --- | --- | --- | --- |
| 1 | Distribute long cases across five existing runners | Up to about 4m 30s less case execution on the critical shard in the replay | Medium. XCTest count must match the assignment on every shard. |
| 2 | Resolve packages in the build, then run from the compiled test descriptor | Removes a redundant Xcode invocation. Previously, generation plus explicit resolution took 26–28s per shard, so the net gain is smaller and needs measurement. | Low. Retains exact package requirements and cache invalidation. |
| 3 | Cancel superseded Dev queue requests | Reduces contention during overlapping requests. No single-run speedup. | Low. Producers pinned to a revision have distinct groups. |
| Defer | Build simulator products once and fan out | Could help with scarce Mac slots. With five slots free it replaces parallel compilation with a required build plus upload, downloads, and extraction. | High. Requires private transport and a benchmark of transfer size, queue time, cold/warm caches, and bundle portability. |

The simulator runner has no fixed sleeps or erase cycle. Xcode manages simulator initialization. Keep diagnostic collection enabled and measure the time it adds on both successful and failing shards. The device Release build uses a different SDK and configuration from simulator Debug and remains behind the test gate.

## Dependency maintenance

The dependency broker supports runtime, training and development locks. It
resolves related locks inside a credential-free, manifest-only uv container,
then updates only those locks on authenticated same-repository Dependabot PRs.
Set DEPENDENCY_UPDATE_TOKEN in this broker's Actions secrets with Contents
read/write on the private source repository only. If separate read/status
secrets are absent, also grant Pull requests read and Commit statuses read/write
to the updater token; the trusted orchestrator uses it for those API calls too.
Existing separate read/status credentials take precedence. No code calls the merge API.
Contents write is a repository-wide GitHub permission; trusted code restricts
writes to generated lockfiles on validated Dependabot branches. Restrict broker
write access because its maintainers can edit the workflow that uses the token.

Every three hours the broker checks new dependency PR commits; once per UTC day
it also audits main against current Python/npm advisory databases. Failures and
new advisories notify the configured Discord user/channel. Missing Copilot
reviews no longer block a passed-check review reminder. Notifications describe
AI review as pending where appropriate. Public output remains generic.

Merge this broker update before the private dependency split. It accepts legacy
branches without the new locks. Lock resolution is limited to registry packages
and allowlisted requirements includes; private PR scripts are never executed
with writer credentials. Missing writer permission is reported as a failed lock
refresh whenever related locks need a commit. Do not reuse release credentials.

Local regression check: `python -m unittest discover -s tests -v`.
Docker-based integration checks require Docker/WSL and are a separate gate.
