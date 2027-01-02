# Build Slots on another Mac

In Armada’s Settings → Build Slots, turn on **Queue builds**. Under **Another Mac**,
enter an SSH alias and choose **Connect**. Use a trusted Mac with matching Swift and
Xcode versions, /usr/bin/python3 and a known SSH host key. SSH must work without prompts.
The connection installs a private copy of buildslot and overflow.py under
`~/.local/lib/armada/worker-v2` on that account. The worker needs no GUI, daemon,
global shims or Armada app. Connect again after upgrading Armada to refresh the worker.

Add a self-contained Git repository to approve its Xcode project and every Swift package
inside it, or a standalone Swift package folder to approve only that package.
Enable **Send tests when every slot is taken**. An approved folder is approved in every
worktree of its repository, including ones created later. The approval lasts while the
folder you added exists, so add the one in the main checkout. A separate clone needs its
own approval, and so does a submodule, which is approved at its root only.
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

## Repositories above 64 MiB

Xcode snapshots hold at most 64 MiB. A larger repository is sent without the folders that
nothing in the build names, such as `Screenshots` beside the project or `apps/website`.
A folder stays when its name appears in the project, a scheme, a test plan, a configuration
file, a script, or a string or include in Swift, C-family or Metal source, package manifests
included, in any folder that stays. Makefiles are not read. Folders are weighed whole, and
files outside any folder always go. If what is left still exceeds 64 MiB, the command runs
locally.

The command prints the folders it did not send. A test that finds such a folder another way,
by building its name or walking up to it, fails on the worker: run it with
`ARMADA_BUILD_MODE=local`, or name the folder in a string.

## Data and trust

The SSH account runs project code, including build scripts. Use an account with limited
access. Review the entire selected folder for secrets before enabling. Git supplies
tracked and nonignored untracked file names, including uncommitted changes. Swift
packages send Package.swift, Package.resolved, Sources and Tests. Other Git-listed files
at the package root, even a README, keep the command local. Xcode sends the
repository except hidden paths and xcuserdata, and leaves folders out of one above 64 MiB
(see above). Avoid ignored generated inputs, external
path dependencies and concurrent edits during snapshotting. Links, unsupported layouts
and snapshots that stay above 64 MiB fall back locally. A transfer that exceeds the 30-second
preflight window also falls back locally. Partial uploads are discarded. The first run copies inputs. Later runs
send hashes and changed contents, and remove deleted files from the next source tree.

Turning off overflow stops new offers. It leaves source and caches on the worker.
To uninstall, remove the worker-v2 folder on that Mac once all remote builds finish.
The sending Mac keeps approvals in `~/Library/Application Support/Armada/build-slots/remote.json`.

Run `/usr/bin/python3 -B -m unittest` in this directory for offline tests.
