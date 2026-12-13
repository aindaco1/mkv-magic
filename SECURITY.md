# Security policy

## Supported versions

Until the first public release, security fixes are made on `main`. After v1,
the latest stable release receives security support.

## Reporting

Report vulnerabilities privately through GitHub's private vulnerability
reporting for this repository. Do not include private media, credentials,
security bookmarks, or full personal paths. A minimal synthetic reproduction
and sanitized diagnostic report are preferred.

## Product boundary

MKV Magic processes selected files locally. The main application has no client
or server network entitlement. A user-initiated update check is delegated to
Sparkle's separately sandboxed services and accepts only signed updates.

The application never executes arbitrary shell text and never falls back to
tools found on `PATH`. Bundled executables, linked libraries, manifests,
licenses, architectures, signatures, and entitlements are release-gated.

## Automated analysis

[CodeQL](.github/workflows/security.yml) analyzes Swift on pushes to `main`,
on Mondays at 08:41 UTC, and on manual runs. The workflow retains SARIF
for 14 days and uploads results to GitHub code scanning in public repositories.

To prevent [inactivity pauses](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/disable-and-enable-workflows),
scheduled and manual runs on `aindaco1/mkv-magic`'s `main` branch independently
refresh the workflow through GitHub's enable API and check that it is active.
Only the renewal job has Actions write permission. It checks out no code
and respects manual disables. Push runs retain their existing release checks.
If GitHub has already paused the workflow for inactivity, run
`gh workflow enable security.yml` and then `gh workflow run security.yml --ref main`
from this checkout to restart it and verify both jobs.
