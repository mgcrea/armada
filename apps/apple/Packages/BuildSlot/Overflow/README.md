# Build Slots on another Mac

In Armada’s Settings → Build Slots, turn on **Queue builds**. Under **Another Mac**,
enter an SSH alias and choose **Connect**. Use a trusted Mac with matching Swift and
Xcode versions, /usr/bin/python3 and a known SSH host key. SSH must work without prompts.
The connection installs a private copy of buildslot and overflow.py under
`~/.local/lib/armada/worker-v2` on that account. The worker needs no GUI, daemon,
global shims or Armada app. Connect again after upgrading Armada to refresh the worker.

Add individual standalone Swift package folders or self-contained Xcode Git roots.
Enable **Send tests when every slot is taken**. Each worktree requires separate approval.
A free local slot wins. Only a full local queue triggers an offer, and the worker
uses its own Armada slots. An occupied workspace declines the offer.

## Supported commands

- `swift test` with optional `--package-path` and `--filter` pairs.
- `xcodebuild test -project Example.xcodeproj -scheme Example -destination platform=macOS`
  from the project directory. A Debug configuration, derived data path, individual
  `-only-testing:` filters and `CODE_SIGNING_ALLOWED=NO` are supported.
- For a compile check whose products you can leave on the worker, use
  `ARMADA_BUILD_MODE=verify xcodebuild build -project Example.xcodeproj -scheme Example CODE_SIGNING_ALLOWED=NO`.
  macOS and generic iOS Simulator builds qualify. The action must come first.

Use `ARMADA_BUILD_MODE=local` for commands that need local artifacts, environment
variables, interactive input, a specific simulator, signing credentials or a desktop.
The worker owns its SwiftPM scratch directory and DerivedData. Standard output paths
are mapped back to local source. Standard error may show worker paths.
Unsupported commands and preflight failures return to the local queue. Once the worker
may have received the start message, transport failures fail the command to prevent replay.

## Data and trust

The SSH account runs project code, including build scripts. Use an account with limited
access. Review the entire selected folder for secrets before enabling. Git supplies
tracked and nonignored untracked file names, including uncommitted changes. Swift
packages send Package.swift, Package.resolved, Sources and Tests. Other Git-listed files
at the package root, even a README, keep the command local. Xcode sends the
repository except hidden paths and xcuserdata. Avoid ignored generated inputs, external
path dependencies and concurrent edits during snapshotting. Links, unsupported layouts
and snapshots above 64 MiB fall back locally. A transfer that exceeds the 30-second
preflight window also falls back locally. Partial uploads are discarded. The first run copies inputs. Later runs
send hashes and changed contents, and remove deleted files from the next source tree.

Turning off overflow stops new offers. It leaves source and caches on the worker.
To uninstall, remove the worker-v2 folder on that Mac once all remote builds finish.
The sending Mac keeps approvals in `~/Library/Application Support/Armada/build-slots/remote.json`.

Run `/usr/bin/python3 -B -m unittest` in this directory for offline tests.
