# Reading Claude Code sessions from disk

Findings from a spike run on 2026-09-10 against Claude Code 2.1.266 and 2.1.267, driven
through the VS Code extension. Written so another agent can pick the idea up cold.

## The idea

A native macOS app that lists every running Claude Code session with its **title** and
**state** (working, idle, and so on). The target use case is many concurrent sessions
opened through the VS Code extension; 16–17 were live during the spike.

## Verdict

- **Listing sessions: solved.** A live registry on disk prunes itself and updates in
  milliseconds.
- **Titles: solved, with two gaps.** The title VS Code shows is stored in the transcript,
  but resumed sessions and never-prompted sessions don't have one on disk.
- **State: reported since 2.1.269, inferred before it.** The registry now carries
  `status` (`busy` / `waiting` / `idle`) and names what a waiting session wants in
  `waitingFor`. It did not in 2.1.266, which is what the inference below was built for;
  that inference survives as the fallback and as the one refinement `status` cannot
  make. See [Correction, 2026-09-12](#correction-2026-09-12-the-registry-reports-state).

**Everything here is undocumented Claude Code internals** except `claude agents --json`.
Formats can change in any release. Design the app to degrade, not crash.

**Check first:** Claude Code ships *agent view* for watching and steering many sessions
from one place (see the cross-session messaging docs). A menu-bar app is a different
surface, not a new capability, so try agent view before building.

## Data sources

| Source | Gives you | Stability |
| --- | --- | --- |
| `~/.claude/sessions/<pid>.json` | The live session list, with state since 2.1.269 | Undocumented |
| `claude agents --json` | The same list minus `version`, `entrypoint`, socket path | Supported CLI |
| `~/.claude/projects/<enc-cwd>/<sessionId>.jsonl` | Title, plus write activity to infer state from | Undocumented |
| `/tmp/cc-socks/<pid>.sock` | Message delivery and idle *subscription*. **Not** a source of state — it has no query verb | Undocumented; protocol read in [the section below](#the-peer-socket-is-an-inbox-not-a-control-channel) |

`claude agents` with no flag refuses to run without a TTY; `--json` is the machine-readable
form. `--all` adds completed background sessions.

> **Do not cross-check the two without checking `CLAUDE_CONFIG_DIR` first.** `claude agents
> --json` reports the folder *its own environment* points at, and a GUI app reports the one
> it resolved. On this Mac that is 5 sessions against 19 — **disjoint sets, both correct**,
> because the two config folders share nothing. Half an hour went into "why does the app
> disagree with the CLI" before the answer turned out to be that the terminal had
> `CLAUDE_CONFIG_DIR=~/.claude-skitrust` exported. See
> [limits-accounts-and-terms.md](limits-accounts-and-terms.md#multiple-accounts-on-one-mac).

## The session registry

One file per live session, named by PID:

```json
{
  "pid": 74885,
  "sessionId": "314456f8-311a-4973-a209-8f45d4e35b5b",
  "cwd": "/Users/olivier/Projects/apps/cupertino",
  "startedAt": 1788990958513,
  "procStart": "Wed Sep  9 21:55:58 2026",
  "version": "2.1.266",
  "peerProtocol": 1,
  "peerFeatures": ["notify_idle", "reply_across_default_dirs", "artifact_yield"],
  "kind": "interactive",
  "entrypoint": "claude-vscode",
  "pidDomain": "darwin",
  "messagingSocketPath": "/tmp/cc-socks/74885.sock",
  "name": "cupertino-74",
  "nameSource": "derived",
  "nameSince": 1788990958513,
  "bridgeSessionId": "session_015DCFfcBRDpvUYps8QoGJCm"
}
```

- Each file sits next to a `<pid>.<hash>.key` file (mode 0600). The app doesn't need it.
- **It prunes itself.** It held 35 files at one point and 16 an hour later, and every
  remaining PID was alive with a matching socket. Still check liveness defensively
  (`kill(pid, 0) == 0 || errno == EPERM`), since a crashed process may leave its file behind.
- **The file is deleted when shutdown starts**, about 0.5–2s before the process actually
  exits.
- `name` is derived from the project directory plus a short suffix (`bastion-ae`). It is
  not the human title.
- A session resumed in VS Code gets a **new** `sessionId` and a new registry row.
- **A headless `claude` answering one control request registers too.** Measured 2026-09-14
  on 2.1.269: `claude --input-format stream-json --output-format stream-json --verbose` writes
  a normal file (`"kind": "interactive"`, `"entrypoint": "sdk-cli"`, its own cwd) for the
  second or so it lives, then deletes it. The registry pid is the spawned process itself, so
  an app that probes has to drop registries whose parent is its own pid. The `sdk-cli`
  entrypoint is not enough on its own: Agent SDK apps write it too.
- **So does a plugin's `claude -p`, and those rows are named `t-XX`.** The remember plugin
  summarizes sessions with `claude -p --no-session-persistence --model haiku`, run with its cwd
  set to the per-user temporary directory. Measured 2026-09-28 on 2.1.283, it writes
  `"kind": "interactive"`, `"entrypoint": "sdk-cli"`, `"cwd": "/private/var/folders/…/T"` and a
  derived `"name": "t-fc"`, and never a transcript. Nothing in the file marks it as `-p`, so
  Armada drops registries whose cwd is exactly that directory
  (`SessionRegistry.isTemporaryDirectorySpawn`).
- **Every headless `claude` also runs the person's hooks and starts their MCP servers**,
  unless it is told not to. `--setting-sources ''` keeps the hooks out, and
  `--strict-mcp-config --mcp-config '{"mcpServers":{}}'` the servers, which live in
  `~/.claude.json` rather than a settings file. See `ClaudeControl.isolation`.

## Transcripts

Path: `~/.claude/projects/<cwd with every "/" replaced by "-">/<sessionId>.jsonl`, e.g.
`/Users/olivier/Projects/apps/bastion` becomes `-Users-olivier-Projects-apps-bastion`.
The encoding is internal, so fall back to searching `projects/*/<sessionId>.jsonl`. Subagent
work lands under `projects/<enc-cwd>/<sessionId>/…`.

Transcripts get large (1–13MB, over 5,000 lines). Never parse a whole one on every change.

**A transcript can be rewritten in place, but only where someone opted in.** This comes from
the Claude Code changelog and env-vars page and was not measured here (read 2026-10-24):
- From 2.1.287 (2026-10-01), `CLAUDE_CODE_TRANSCRIPT_LOCAL_GC=1` trims the transcript of a
  `-p` or Agent SDK session. After each compaction, once the file is over 5 MB, it drops the
  history from before that compaction. Interactive sessions are never trimmed.
- The variable has to be in the environment Claude Code starts from; a settings `env` block
  can't turn it on. Armada's voice `claude` (`-p`) qualifies only if the variable reaches it.
- 2.1.296 (2026-10-09) skips a rewrite that would free under 10%.
- From 2.1.300 (2026-10-14), each API request's system prompt, tools and parameters are
  recorded in the transcript too, so files grow faster. That is true of every session, opted in
  or not.

Two of Armada's readers notice a rewrite:
- `UsageIndexer` treats a file that shrank, or whose first bytes changed, as rewritten.
- `TranscriptContext.compactionAppended` restarts from zero only when the file is shorter than
  its saved offset.

A rewrite followed by enough appends to pass the old offset would get past the second one.
Unverified whether that happens.

Entry `type` values seen: `user`, `assistant`, `attachment`, `ai-title`, `last-prompt`,
`bridge-session`, `queue-operation`, `atis-latch`, `file-history-snapshot`,
`file-history-delta`, `mode`, `permission-mode`, `system`, `cost-state`.

**A session that has never been prompted has no transcript file at all.**

### Forking a session (2.1.269, measured 2026-09-13)

`claude --resume <sessionId> --fork-session`, run from the session's own `cwd`.
`--fork-session` is documented as "When resuming, create a new session ID instead of reusing
the original (use with `--resume` or `--continue`)", and the pairing is what makes this safe to
offer for a session that is still open: plain `--resume` continues the original thread, which
on a live session means two writers on one transcript.

Checked without starting anything, from an empty directory:

```
$ claude --resume 00000000-0000-4000-8000-000000000000 --fork-session -p 'x'
No conversation found with session ID: 00000000-0000-4000-8000-000000000000
```

The flags parse and the id is resolved against the transcripts of the **current** directory's
project folder, so a fork has to be started from the original session's `cwd` — which is what
Armada's startup script `cd`s to anyway.

**Nothing records the relationship.** The fork gets a fresh `sessionId`, a fresh transcript and
a registry row of its own, with no field naming the session it came from — the same gap that
makes a resumed session untitled, and the reason Armada's fork button says so out loud instead
of promising a link. Codex is the opposite here; see `codex-sessions.md`.

**The fork's id can be chosen** (2.1.332, measured 2026-11-30): `--resume <id> --fork-session
--session-id <uuid>` starts the copy under that uuid. Armada uses it to recognise a copy it put
on a Console profile; see [limits-accounts-and-terms.md](limits-accounts-and-terms.md#console-profiles-a-sign-in-outside-every-config-folder-21332-measured-2026-11-30).

### Naming, ending and resuming a session (2.1.273, measured 2026-09-16)

Measured in a pty on the default account, for `armada_start_session` and `armada_close_session`:

- **`--session-id <uuid>` is the registry's `sessionId`, as given.** Passed on a fresh
  interactive launch, the `sessions/<pid>.json` file carried exactly that id.
- **`--resume <id>` in a terminal keeps the id.** The resumed session's registry row had the
  original `sessionId`, unlike a session resumed in VS Code, which gets a new one (above).
- **`SIGTERM` is a clean quit.** An idle session and one running a shell command both exited with
  status 143 in 0.7–0.8s. The registry file was gone at 0.3s, and its MCP server children and the
  running command ended with it. The transcript stays, so the session can be resumed. What
  `SIGKILL` leaves behind was not measured, which is why Armada sends it only to a process still
  there eight seconds after `SIGTERM`.
- **An exited `claude` is a zombie until its parent reaps it**, and `sysctl` still returns its
  start time meanwhile. A check for "still running" has to look at `p_stat` as well
  (`SessionCloserBridge.isSame`).

## Skill uses

Surveyed 2026-11-03 over every transcript on this Mac: 5,277 files, 9.5 GB, two accounts,
2026-09-02 onwards, subagents included. A skill or custom command is used in one of two ways,
and the transcript writes each differently. The two never overlap: typing `/name` writes no
`Skill` tool_use. `ClaudeSkillLine` reads both.

**Auto: Claude loaded it.** An `assistant` entry whose `message.content[]` holds a `tool_use`
block with `name == "Skill"`:

- the skill is `input.skill`, which may carry a plugin prefix (`superpowers:brainstorming`);
- its arguments are `input.args`;
- one line can hold two such blocks, and each is a use;
- the `tool_use` id is the key, so a copy of the session in another folder counts once.

**Slash: the person typed it.** A `user` entry whose `message.content` is a string whose
first tag, after any whitespace, is one of the command tags:

- The name is in `<command-name>/…</command-name>` and the arguments in `<command-args>`.
- **The key is the `timestamp`, the entry's own `cwd` and the name, not the `uuid`.** The
  timestamp is taken as an instant in whole milliseconds, so `…:00.000Z` and `…:00Z` agree, and
  the `cwd` is normalised, or empty when the line has none (`ClaudeSkillLine.slashID`). A
  fork or branch copies the line into another session file with the same timestamp, folder
  and `promptId`, but a new `uuid` and `sessionId`. Over the live transcripts there were 1,640
  slash uuids and only 1,329 distinct (timestamp, cwd, name). `promptId` won't do either: 196
  of them span several commands.
- **The same entry can also come back with another `cwd`.** 25 uuids appear under two folders at
  the same timestamp. In the ten sampled, one is a subfolder of the other. So the indexer
  also counts a use once when its `uuid` was already seen under another key, and remembers
  both identities of every line, so the count is the same in any read order.
- **Both tag orders occur.** In the survey, 1,619 lines open with `<command-message>`, which is
  what skills and newer commands write. 274 open with `<command-name>`: `/compact` 252, `/model`
  10, and `/commit` 9 and `/commit-task` 3 from an older Claude Code.
- **Mid-text tags are not uses.** 5 lines carry `<command-name>` further in, all from workflow
  harnesses relaying a request that quoted one. Only the opening tag counts.

**Only `user` and `assistant` entries count.** `api-request-blob`, `api-request-shape`,
`attachment` and `tools-used` entries repeat the same text, since they copy what was sent, and
would count every use again.

The survey's counts for five skills, deduped:

| Skill | Total | Auto | Slash |
|---|---:|---:|---:|
| project-mail-archive | 304 | 7 | 297 |
| superpowers:brainstorming | 237 | 236 | 1 |
| code-health | 122 | 17 | 105 |
| reply-as-olivier | 81 | 80 | 1 |
| push-testflight-build | 95 | 22 | 73 |

The slash column above deduped on the entry `uuid`, so it counts fork copies again. Keyed on
time, folder and name, the live transcripts read again later that day give 173, 1, 105, 1 and
71 slash uses.

Which names are skills and which are built-ins like `/compact` is not in the transcript. Armada
settles it from the config folder and the project's `.claude/` (`SkillStats`).

## Titles

The title VS Code displays is an `ai-title` entry:

```json
{"type":"ai-title","aiTitle":"Agent communication and MCP standards","sessionId":"…"}
```

This was confirmed against VS Code for one session: the displayed title matched the entry
exactly.

**Take the newest `ai-title`, not the first.** Titles get rewritten throughout a session.
Across the transcripts active in the prior 3 weeks, most titled ones carried many
`ai-title` entries (up to 267), and 289 had a title that *changed*. The typical pattern:

- a draft title around line 15 ("Bastion menu styling"),
- a refined title one line later ("Bastion menu Cupertino redesign"),
- then the refined title re-appended every ~15–25 lines.

Titles can also change late: "Cut a release" became "Continue" at line 47.

**Cost of reading it:** the newest `ai-title` sits a median **15.3KB** from the end of the
file (p90 29.6KB). A **64KB tail read finds it in 96%** of 553 titled transcripts. The
remaining 4% stopped re-appending titles long ago (p99 is 4MB from the end, max 13MB), so
fall back to a full scan for those, and cache the result by file size or mtime.

> **Correction, 2026-09-11: 96% is the wrong number for an app that watches live
> sessions.** Measured against the 19 sessions live on this Mac while building Armada, the
> tail read found the title in **3 of 19 — 16%**. The full scan is the common path, not the
> rare one.
>
> Not noise, and not a contradiction: the two populations differ. The 553 above were
> transcripts *active in the prior 3 weeks*, which is mostly short recent ones. A session
> that is live **right now** skews long-running — 9 to 16 hours old and 0.6–9.5MB here — and
> has therefore had plenty of time to stop re-appending its title. The measurement was
> right about its population; the population was the wrong one to design against.
>
> Cost of the fallback, on the same 19: **54MB and 141ms**, which is too much to do on the
> main thread at launch and grows with both session count and session age. Armada does the
> tail read inline and the full scan in the background, at most once per session, and shows
> the registry `name` until the title lands.

A new session got its first title **0.8s** after its first prompt was submitted.

### Gaps

- **Resumed sessions have no title on disk.** Resuming creates a new `sessionId` and a new
  transcript containing no `ai-title` and **no link back to the original transcript**:
  `leafUuid` values (in `last-prompt` entries) point into the file itself, and the copied
  history gets fresh message uuids, so they don't match the original. VS Code still shows
  the original title from somewhere. It isn't in plaintext in
  `~/Library/Application Support/Code/User/{globalStorage,workspaceStorage}`, so it may be
  held in memory and not flushed yet. **Open question.**
- **Never-prompted sessions** have no transcript, so no title.
- During the spike, 6 of 17 live sessions had no title: 1 never prompted, 2 confirmed
  resumes, and 3 whose transcripts contained no `ai-title` for reasons not established.
  Those 3 could also be resumes: the uuid check can't detect a resume, because copied
  history gets fresh uuids.

## State

> **Superseded for Claude Code 2.1.269 and later.** The registry reports state directly;
> see [the correction below](#correction-2026-09-12-the-registry-reports-state). What
> follows describes 2.1.266, and is still what Armada falls back to on an older build.

No state field existed in the registry, `claude agents --json`, or the transcript format.
The options:

1. **Transcript-write recency (what the spike uses).** A write marks the session working;
   20s of silence marks it idle. Results:
   - A genuinely finished session went idle 21s after its last write. Correct.
   - **False idle during long tool calls.** Nothing is written while a tool runs, so a
     session busy with a 90-second command read as idle. One session flipped to idle 3
     times in 2.5 minutes this way.
   - Quitting a session produces a spurious *working* blip (a shutdown write) about 50ms
     before the registry file disappears.
2. **Untested mitigation:** if the newest transcript entry is an `assistant` message
   containing a `tool_use` block with no following `tool_result`, report **"running a
   tool"** instead of idle. This is the obvious next thing to verify.
3. ~~**The messaging socket** is the authoritative busy/idle source.~~ **Wrong, and
   corrected 2026-09-12 by reading the protocol.** `/tmp/cc-socks/<pid>.sock` has **no
   query verb at all** — nothing in its vocabulary answers "are you busy". `ListAgents`
   gets that state from the registry file, the same place as everything else: it reports
   `statusUpdatedAt` as each agent's `lastActive`, and carries `sock` only as an *address*
   to send to. The socket's `notify_when_idle` is a subscription for a future transition,
   not a question about now. See
   [The peer socket is an inbox](#the-peer-socket-is-an-inbox-not-a-control-channel).

   This entry was a guess from the tool's phrasing, written when the protocol had not
   been read and the registry had no `status` field to attribute it to instead. Both of
   those are now false.

### Correction, 2026-09-12: the registry reports state

Measured against Claude Code **2.1.269**, five live registries, all five carrying every
field below. The 2.1.266 sample earlier in this document has none of them, so this landed
somewhere in between.

```json
"status": "waiting",
"waitingFor": "permission prompt",
"statusUpdatedAt": 1789241495061,
"updatedAt": 1789241495061
```

- **`status` is a closed set: `busy`, `waiting`, `idle`.** Confirmed from the CLI's own
  reading of the field, which maps busy → `active`, waiting → `blocked`, anything else →
  `idle`. Live sample: 2 busy, 2 waiting, 1 idle.
- **`waitingFor` is free-form display text and must never be matched against.** The CLI
  builds it from a per-dialog table; values seen in the binary include `permission
  prompt`, `dialog open`, `input needed` and `sandbox request`, and the set grows with
  every new kind of prompt. Show it verbatim.
- **`updatedAt` moves on every status change**, which makes it a better "last activity"
  than the transcript's mtime: a session parked on a permission prompt writes no
  transcript but does move this.
- **The registry is a live document.** All of the above are rewritten in place under the
  same filename, so a reader that caches the decoded registry when a session first
  appears pins state and activity to that instant. Re-read it on every rescan.

What this fixes: option 1's false-idle-during-long-tool-calls, and the case the original
verdict called "wrong in one common case" — a session stopped on a permission prompt,
which inference reports as "running a tool" and which now reports itself. What it does
**not** give is which *kind* of busy a busy session is; the unanswered-`tool_use` check in
option 2 is still the only thing that separates a running tool from a model writing, and
it is still a guess.

The messaging socket in option 3 remains uninvestigated, and is now less urgent: the two
things it was wanted for — authoritative busy/idle, and "waiting for you" — are both in
the registry. Per-session token usage is not, and would still need it.

## Measured latencies

From a compiled Swift FSEvents watcher (latency 0.05s, file-level events) on
`~/.claude/sessions` and `~/.claude/projects`:

| Event | Latency |
| --- | --- |
| Cold start: all 17 sessions listed with titles | 86ms |
| Session added, after its registry file is created | 12ms and 102ms (two runs) |
| Working, after a transcript write | 3–17ms |
| Removed, after Ctrl-C | 18ms and 64ms |
| First title, after the first prompt is submitted | 823ms |
| Idle, after the last write | 21s (20s threshold + 1s timer tick) |

Watch the directories. Don't poll. `fs.watch` in Node misses atomic renames on macOS, and
FSEvents with `kFSEventStreamCreateFlagFileEvents` doesn't.

## Suggested app shape

- **Registry:** an FSEvents stream on `~/.claude/sessions`. On any event, rescan the
  directory and decode each file. A file caught mid-write fails to decode and is picked up
  on the next event. A 1s timer sweeps PID liveness.
- **Titles:** an FSEvents stream on `~/.claude/projects`, routed to a session by the path
  component after the encoded cwd. On a transcript change, read the last 64KB for the
  newest `ai-title`; fall back to a full scan, cached by size.
- **State:** recency with hysteresis. Working immediately on a write, idle after ~20s of
  silence, and "running a tool" when the newest entry is an unanswered `tool_use` (once
  verified).
- **Fallback:** if the registry format stops decoding, use `claude agents --json`.
- **Resumed sessions:** show `name` + cwd until a title is found.

Bastion (`../bastion`) is a Swift 6 menu-bar app (`LSUIElement`) by the same author, a
reasonable source for the app shell.

## Context usage

Measured 2026-09-12 against 2.1.267, while building Armada's context panel.

### What the transcript records

Every `assistant` entry carries `message.usage`, and the three input figures sum to the
whole prompt:

```json
{"input_tokens":2,"cache_creation_input_tokens":796,"cache_read_input_tokens":388215,
 "output_tokens":914,"output_tokens_details":{"thinking_tokens":0},
 "cache_creation":{"ephemeral_1h_input_tokens":796,"ephemeral_5m_input_tokens":0}}
```

`input_tokens + cache_creation_input_tokens + cache_read_input_tokens` is the same sum
Claude Code's own status line calls `total_input_tokens`. **All three, always** —
`input_tokens` alone was 2 on that 389k prompt, so reading any one of them as "the context"
reports an empty session.

`apiBlockIndex` repeats the same `usage` object across every block of one `requestId`.
Harmless when taking the newest reading; **counts one request two or three times** when
building a series, which understates a growth rate by roughly two thirds.

### Three reads, three costs

| Figure | Where | Cost |
| --- | --- | --- |
| Context now | newest `assistant` in the tail | free — rides the existing 64KB tail read |
| Loaded before the first prompt | first `assistant` in the file | a head read; see below |
| Compaction | `system` / `compact_boundary` | needs the whole file |

**A 64KB tail can contain no `assistant` entry at all**, and this is not rare. Measured on
a live session on 2026-09-12: a burst of edits appended ~140KB of `file-history-snapshot`
and `file-history-delta` entries after the last turn, so both of the file's two assistant
lines sat at ~140KB in a 283KB file while the tail window began at 217KB. A reader that
clears its figures when the tail yields nothing blanks the panel of a session that is merely
busy. Hold the last reading instead — the next assistant turn is appended at the *end* of
the file, so the tail is guaranteed to carry it.

Related: a tail can also begin part-way through a request and hold only its blocks 1 and 2.
They carry the same `usage` object as block 0, so the current total should take whichever
block it finds; only a *series* needs the block-0 filter.

**The first `assistant` entry sits a median 61.6KB into the file** (p90 98KB, max 193KB
across 30 transcripts over 100KB); the preamble ahead of it is the queued prompt,
attachments and file-history entries. 256KB covered every one sampled.

**Compaction cannot be reached from a tail.** Across 40 transcripts over 500KB, only **4
had compacted at all**, and the newest boundary sat **160KB to 8.7MB from the end**. The
record:

```json
{"type":"system","subtype":"compact_boundary",
 "compactMetadata":{"trigger":"manual","preTokens":497468,"postTokens":17143,
   "cumulativeDroppedTokens":…,"durationMs":…,"preCompactDiscoveredTools":[…]}}
```

A compaction that happens *after* a one-off deep scan is still detectable with no re-read:
it is the only thing that makes the running total **fall** between two consecutive
readings, and both are in the tail.

### The context window size is not recorded

Neither is a model id precise enough to derive it. **`message.model` never carries the
`[1m]` suffix** — every distinct value across every transcript on this Mac was a bare id
(`claude-opus-5`, `claude-sonnet-5`, `claude-fable-5-1`), while the same machine's
`settings.json` held `"opus[1m]"`. Four sources, best first:

1. An `attachment` entry of type `model`, which is structured and exact:
   `{"type":"model","identity":{"modelId":"claude-opus-5[1m]","marketingName":"Opus 5 (1M context)"}}`.
   **Present in only 10 of 60 transcripts sampled**, and absent from the largest file on the
   machine — a bonus, not a mechanism.
2. The account's `settings.json` `.model`. Always inside the config folder, unlike
   `.claude.json`. It is the account default, so a session that ran `/model` has diverged.
3. `message.model` against a table, defaulting to 200k.
4. **The session's own usage, as a floor.** A reading above the resolved limit proves the
   window is larger, whatever the table said.

### What cannot be reconstructed, and the route that could

`/context`'s per-category breakdown is **assembled live and never serialized** — not to the
transcript, not to any file under `~/.claude`, not to any stream event. The system prompt
text and CLAUDE.md contents are never written to disk at all, so those two rows are beyond
any reader of the filesystem.

**But `get_context_usage` exists**, a control-protocol subtype beside `get_usage`:

```text
subtype: "get_context_usage", detail: ["summary","full"]?
  "Requests a breakdown of current context window usage by category."
  'full' counts each category with the token-count API; 'summary' answers from the last
  response's usage and local estimates without the per-category token-count calls.
```

Its response is richer than the TUI draws: `categories`, `totalTokens`/`maxTokens`,
`memoryFiles: [{path, type, tokens}]`, `systemPromptSections`, `skills.skillFrontmatter`,
`mcpTools`, `agents`, and a `messageBreakdown` (tool calls by type, attachments by type,
unattributed). The SDK exposes it as a plain `getContextUsage(…)` with **no**
`EXPERIMENTAL_MAY_CHANGE_DO_NOT_RELY_ON_THIS_API_YET` warning, unlike `get_usage`.

### Correction, 2026-09-12: a spawned probe answers it, about itself

The paragraph below was written from the binary and is right about the *watched*
session. It was wrong about what is recoverable at all, and the difference matters.

Running the request against a headless `claude` **works**, in ~1.0–1.3s:

```json
{"categories":[{"name":"System prompt","tokens":3013},{"name":"System tools","tokens":29589},
               {"name":"Memory files","tokens":422},{"name":"Skills","tokens":9417},
               {"name":"System tools (deferred)","tokens":21884,"isDeferred":true},
               {"name":"Autocompact buffer","tokens":33000},{"name":"Free space",...}],
 "totalTokens":42441,"maxTokens":1000000,
 "memoryFiles":[{"path":"~/.claude/CLAUDE.md","tokens":256},{"path":"…/memory/MEMORY.md","tokens":166}],
 "messageBreakdown":{"toolCallTokens":0,"userMessageTokens":0,…}}
```

Three things follow:

- **`memoryFiles` is NOT blanked on the local path.** Only the Remote Control bridge
  strips it (`memoryFiles: []`, unconditionally). A local probe returns per-file paths
  and token counts. An earlier draft here carried the bridge's restriction across to
  the local path; that was wrong.
- **`messageBreakdown` is all zeros**, which is the proof that the answer describes the
  *probe's own* fresh session and not any watched one. That half of the reasoning below
  holds: the subtype takes no session id, and a spawned process has its own context.
- **Deferred categories are excluded from `totalTokens`.** One probe reported
  `MCP tools (deferred): 222,156` against a total of 39,974 — counting them would put a
  session at a quarter of a million tokens before its first prompt. Filtering to
  non-deferred and dropping `Free space` and `Autocompact buffer` reproduces Claude
  Code's own `totalTokens` exactly, which is the check worth keeping.

So the composition of the *startup prefix* is exactly recoverable for a comparable
fresh session in a given cwd and config folder — it is what `ContextProbe` reads — while
a watched session's live total still comes only from its transcript. The probe's cwd is
load-bearing: `claude` resolves project settings and `CLAUDE.md` from it.

**Do not hold the process open.** One process does answer repeated control requests
(verified). An idle one measured **128.4MB RSS, a 206.2MB physical footprint, and three
child MCP server processes** — and what it reports does not change until the config
does, so there is nothing to poll for. Spawn per answer, cache per (folder, cwd).

> **Beware the cleanup.** `pkill -f "input-format stream-json"` matches **every VS Code
> session on the machine** — the extension launches `claude` with exactly those flags.
> It killed 18 of 24 live sessions here on 2026-09-12. Kill the pid you spawned.

**It is unreachable from a watcher, and the reason is structural.** `get_usage` answers
standalone because rate limits are account-scoped; context is session-scoped state in
another process's memory, and the subtype takes no session id. The builder has three
callers:

- the **local stream-json handler**, which answers for the session whose stdin and stdout
  the caller owns — VS Code's, not ours;
- the **Remote Control bridge** (`[bridge:repl]`), gated on *"This session is outbound-only.
  Enable Remote Control locally to allow inbound control."*, with the inbound-allowed set
  `{initialize, file_suggestions, read_file, get_workspace_diff, get_context_usage,
  get_usage, mcp_status}`. It blanks `memoryFiles` unconditionally;
- the interactive `/context` TUI, which on a thin client is *itself* implemented as a
  `get_context_usage` control request.

`claude -p '/context'` is real (a headless-only `type:"local"` command, resolved with no
model call) and equally useless here: it reports the fresh process, not the session being
watched.

**So any session Armada launched itself would yield the exact breakdown for free.** That is
a genuine argument for the launching side of a decision `design.md` left open, and it was
not available when that decision was framed.

## The peer socket is an inbox, not a control channel

Settled 2026-09-12 against 2.1.267, by reading the CLI binary and by connecting to **one
session — the one doing the reading**, with its own token.

Every live registry advertises `"messagingSocketPath": "/tmp/cc-socks/<pid>.sock"`,
`"peerProtocol": 1` and `"peerFeatures": ["notify_idle", "reply_across_default_dirs",
"artifact_yield"]`, and the sockets are real: `srw-------`, one per pid, in a 0700
directory. The `<pid>.<hash>.key` file beside each registry — which `SessionRegistry`
calls unparseable and ignores — is its auth: `{peerToken, procStart|procStartFt,
pidDomain}` at mode 0600, tagged `[uds-auth]`.

**A session does not need that file for itself.** Its own `CLAUDE_CODE_MESSAGING_SOCKET`
and `CLAUDE_CODE_MESSAGING_TOKEN` are already in its environment, which is how this was
tested without reading any other session's key.

**The protocol is newline-delimited JSON**, from the handler's own log strings: `Failed to
parse JSON line`, `Closing a connection that sent no complete line within ${n} ms`, a
maximum line length, and `Dropped ${type} from a connection that did not authenticate;
closing it`. Frames carry a `session_id` and are dropped on mismatch.

**Everything it handles is messaging**, and that is the finding that matters:

| Verb | What it does |
| --- | --- |
| injected `user` message | delivers text into the session's turn |
| `notify_when_idle` | subscribe to a peer's idle transition |
| `peer_idle_notice` | the notification back, correlated by `orig_msg_id` |
| `peer_message_status` | delivery receipt for an outstanding send |
| `artifact_replies_yielded` | the `artifact_yield` feature |
| hold-receipt | acknowledgement before delivery |

**There is no query verb at all** — nothing that returns state. So the socket cannot
report a session's context, its usage, or anything else about it. **`ListAgents`' busy/idle
does not come from here either** — it reads the registry's `status`, and uses
`statusUpdatedAt` as `lastActive`, taking `sock` from the same row purely as an address.
The advertised `peerFeatures` say the same thing.

That closes it for the context panel. The protocol that can answer —
`get_context_usage` — runs over the process's stdio, which belongs to whoever launched it,
so a watched session's figures still come from its transcript.

> **This is a write channel to running agents.** `notify_when_idle` and the user-message
> injection are how one session steers another, and `docs/reaching-agents.md` records that
> Claude *acts* on text delivered this way. Probing it against sessions doing real work is
> not a read-only experiment. Use a session's own socket and own token, or reverse it
> statically.

## Driving a headless session over stream-json

Measured 2026-09-15 against 2.1.270, for voice (`SupervisorProcess`), with a throwaway driver
writing frames to one long-lived process. Armada's MCP endpoint answered 503 the whole time
(the Debug build could not read its token from the Keychain), so every turn ran with the
`armada` server `failed`. Nothing below depends on a tool call.

| Question | Answer |
| --- | --- |
| Several prompts to one process? | Yes. Three `{"type":"user",…}` frames in a row, each turn ending in its own `result`; the second answered a question about the first |
| Arguments | `-p --input-format stream-json --output-format stream-json --verbose --include-partial-messages` |
| First turn, cold | first event at 1.0 s, first `text_delta` at 2.2 s, for a two-word answer |
| Second turn, same process | first event at 5 ms, first `text_delta` at 1.9 s |
| Resume in a new process | `--resume <session_id>` from the same working directory continues the conversation; first `text_delta` at 3.1 s |
| `--append-system-prompt` on resume | Ignored: a resumed conversation keeps the system prompt it began with. Measured 2026-09-17 on 2.1.273 with canaries ("end every reply with PINEAPPLE"): a fresh session followed one every time, a session started with PINEAPPLE and resumed twice with BANANA said PINEAPPLE both times, and resumed forks of a conversation begun without it never did, in stream-json and text alike, with or without `--fork-session`. Voice starts a new conversation whenever its brief changes |
| Interrupt | `{"type":"control_request","request_id":…,"request":{"subtype":"interrupt"}}` mid-turn gives a successful `control_response`, a `user` line reading `[Request interrupted by user]`, then `result` `error_during_execution` with `terminal_reason: aborted_streaming`, 6 ms after the request. The process stays up |
| `--tools ""` | `init.tools` is empty: no built-in tool at all |
| User settings | Loaded by default: a SessionStart hook from user settings ran (`system/hook_started` and `hook_response` before `init`). `--setting-sources local` keeps them out and keeps `--mcp-config` |
| `--safe-mode` | Drops the `--mcp-config` server as well (`mcp_servers: []`), so it is no use to a session that needs exactly one |
| `--disable-slash-commands` | 18 skills and 53 commands in `init` down to none |
| A reasoning turn | `thinking_delta` and `signature_delta` arrive as `stream_event`s beside `text_delta`, and the `assistant` message repeats each block whole |
| Model | The account's default (`claude-opus-5[1m]` here), plus a small Haiku call per turn in `modelUsage` |

`system/init` is emitted at the start of **every turn**, not once per process. `total_cost_usd`
is reported on a subscription too, as a notional figure.

**On-device dictation, the same day,** with the macOS 27.0 SDK and a 5.5 s question recorded
with `say` rather than a live microphone:

- `DictationTranscriber` (`en-US` already installed) transcribed it in 0.2 s.
  `SFSpeechRecognizer.authorizationStatus()` stayed `notDetermined` throughout: no
  speech-recognition prompt. That was a command-line tool; an app bundle may differ.
- Contextual strings `["Armada", "Bastion"]` turned "bastion" into "Bastion". "Armada" was
  right without them.
- **Without `.frequentFinalization`, no result was ever final**, even after
  `finalizeAndFinishThroughEndOfInput`. With it, finished segments arrive final. Results are
  segments: the closing "?" arrived as a result of its own.
- `SpeechDetector` with `reportResults: true` reported nothing on the file, which is why press
  mode ends a question on the input level instead (`SilenceDetector`).

Not measured: a tool call through the live endpoint, a live microphone, and the time from a
key press to the first spoken word.

## Host-answered permission prompts (2.1.274, measured 2026-09-18)

**A headless session hands its permission decisions to whoever holds its stdin and stdout.**
This reverses what the design log assumed on 2026-09-16 ("headless, a tool is either allowed
and runs unasked or denied, so there is no Claude Code prompt to fall back on") and answers
open question 5 below. Spike: `.idea/spike/permissions/`.

The mechanism is one flag. Read out of the CLI binary's own bundled SDK, which builds its
argument list like this:

```js
if (canUseTool) {
  if (permissionPromptToolName) throw Error("canUseTool callback cannot be used with permissionPromptToolName…")
  args.push("--permission-prompt-tool", "stdio")
}
```

So `--permission-prompt-tool stdio` is the whole handshake — no capability negotiation, and
the `initialize` control request is not required for it.

When a call needs consent, the CLI sends the host a `control_request`:

```json
{"type":"control_request","request_id":"e7050043-…","request":{
  "subtype":"can_use_tool","tool_name":"Bash","display_name":"Bash",
  "input":{"command":"rm -rf /tmp/armada-spike-probe-dir","description":"Remove the probe directory"},
  "description":"Remove the probe directory",
  "blocked_path":"/tmp/armada-spike-probe-dir",
  "tool_use_id":"toolu_01WM1qkgV5fuQacugNjtt8BJ",
  "permission_suggestions":[
    {"type":"addRules","rules":[{"toolName":"Bash","ruleContent":"rm -rf /tmp/armada-spike-probe-dir"}],
     "behavior":"allow","destination":"localSettings"},
    {"type":"addDirectories","directories":["/tmp"],"destination":"session"},
    {"type":"setMode","mode":"acceptEdits","destination":"session"}]}}
```

`permission_suggestions` is the terminal dialog's own set of options — an always-allow rule, a
directory grant, a mode change — so a native dialog can offer what the TUI offers rather than
a bare yes/no. The host answers with a `control_response` carrying
`{"behavior":"allow","updatedInput":…}` or `{"behavior":"deny","message":…}`. Both were
measured end to end: allow ran the command in 0.11s, deny returned the host's own sentence to
the model as the tool result, and the model reported it and stopped.

**Four earlier runs reported "no permission request" and were wrong about why.** The prompt
asked for `echo ARMADA_OK`, which is auto-approved as trivially safe before the callback is
consulted. Nothing about the flags was at fault. The CLI's own SDK warning names the three
things that shadow the callback and are worth stating in any design that leans on it:

- `permissionMode: "bypassPermissions"` auto-approves everything except explicit deny rules.
- Bare `allowedTools` entries (a tool name with no parenthesised verb) auto-approve the whole
  tool.
- Allow rules in settings files do the same, and are **not visible to the host** — the warning
  says so explicitly.

To gate *every* call regardless, the CLI points at a `PreToolUse` hook instead.

Two things measured along the way that constrain a host:

- **`--permission-mode manual` is not honoured.** `system/init` reports `permissionMode:
  "default"` whatever is passed, and a `set_permission_mode` control request asking for
  `manual` answers `{"mode":"default"}` — a silent coercion, not an error.
- **`--permission-prompts none` did not deny the safe `echo`**, which is consistent with the
  above: a call that never escalates never reaches the prompt path at all.

The `initialize` control request works and is answered with the session's commands,
`current_permission_mode`, and `pending_permission_requests` — the latter documented as
"always present (possibly empty)… from Claude Code v2.1.268 or later", so a host attaching to
a session that is already parked on a prompt can re-arm it.

## Open questions, in priority order

1. Does the unanswered-`tool_use` rule fix false idle? Verify with a session running a
   long command.
2. ~~**Does `/tmp/cc-socks/<pid>.sock` carry `control_request`?**~~ **Answered
   2026-09-12: no** — see "The peer socket is an inbox" below. The disk-reading approach
   stands.
3. Where does VS Code keep a resumed session's title? That decides whether resumed
   sessions can ever show one.
4. Is the messaging socket protocol simple enough to read busy/idle directly, and is that
   worth coupling to?
5. ~~Which states are worth showing beyond working/idle, such as waiting for a permission
   prompt?~~ **Answered 2026-09-18 for a session Armada owns**: a headless session sends
   `can_use_tool` to whoever holds its pipes, so an owned session's permission wait is known
   exactly, not inferred — see "Host-answered permission prompts" above. For a session
   Armada only watches, the unanswered-`tool_use` rule still cannot tell a running tool from
   a pending approval.

## The spike code

`docs/spike/` holds the throwaway prototype the numbers came from:

- `SessionWatch.swift` is the FSEvents watcher, with registry rescan, title read, state
  inference, and benchmark. **Its title read keeps the first `ai-title`, which is wrong**
  (see Titles). Build with
  `swiftc -O -swift-version 5 SessionWatch.swift -o session-watch`; it logs `ADDED`,
  `WORKING`, `TITLED`, `IDLE` and `REMOVED` lines to stdout.
- `drive.sh` launches a real interactive session in a pty, prompts it, then quits it, and
  writes wall-clock marks to `marks.log` for comparing against the watcher's log.

### Gotchas when driving test sessions

- **Send Enter as a separate keystroke.** A trailing `\r` in the same burst as long
  pasted text lands inside the paste and never submits.
- **Unset the child-session environment.** A `claude` launched from inside another Claude
  Code session inherits `CLAUDE_CODE_CHILD_SESSION=1` (and a messaging socket and token)
  and **skips saving its transcript**. `drive.sh` unsets `CLAUDE_CODE_CHILD_SESSION`,
  `CLAUDE_CODE_MESSAGING_SOCKET`, `CLAUDE_CODE_MESSAGING_TOKEN`, `CLAUDE_CODE_SESSION_ID`,
  `CLAUDECODE`, `CLAUDE_PID`, `CLAUDE_CODE_ENTRYPOINT`, `CLAUDE_AGENT_SDK_VERSION` and
  `CLAUDE_CODE_EXECPATH`.
- **The harness refuses a foreground `sleep`**, so a long tool call can't be staged that
  way. Use a genuinely slow command.
- `-p` (non-interactive) runs behave differently from interactive ones. For example,
  channels aren't polled in `-p` mode. Test in a pty.
- **A dialog before the prompt means no registry file.** A folder that is not trusted shows
  "Quick safety check", and a folder under a repository with a `.mcp.json` shows "New MCP server
  found". Until one is answered the session writes no `sessions/<pid>.json`, so a test waiting on
  the registry times out. Answer it in the pty, or run in a folder that shows neither.
- **Give the pty a quiet stdin.** Redirecting `/dev/zero` into `script ... claude` floods the input
  with NULs, and the session never gets as far as registering.
- **A shell-mode command (`!true`) writes a transcript without a model turn**, which is the cheap
  way to make a session resumable.
- **A `claude -p` run may not exit after it answers.** On 2026-11-30 (2.1.332, under `env -i`
  with `CLAUDE_CONFIG_DIR=~/.claude-skitrust`), each run wrote its complete `--output-format
  json` result, then was still alive 90 to 180 seconds later. Cause not found; the folder's hooks
  and MCP servers are the likely suspects. Run it as `timeout 90 claude -p … < /dev/null >
  out.json` and read the file rather than waiting on the exit.

## Related findings from the same investigation (2026-09-09)

- **Sessions can already message each other.** `ListAgents` and `SendMessage` are built in
  and on by default. They work across local sessions, Remote Control sessions on other
  machines, and cloud sessions. A message arrives as plain text at the receiver's next tool
  round.
- **Channels push external events into a running session.** An MCP server declaring
  `capabilities.experimental["claude/channel"]` and emitting
  `notifications/claude/channel` is delivered live, with no polling. Interactive sessions
  only, research preview. A custom channel needs
  `--dangerously-load-development-channels server:<name>`, and **must not** also be passed
  to `--channels`. **The receiving agent treats channel content as untrusted data**: it
  reads the event but won't follow instructions inside it.
- **Plain MCP `notifications/message` never reaches the model**, in Claude Code or Codex.

## Update from the design work (2026-09-10)

- **Hooks give documented state, so inferring it from write recency becomes a fallback.**
  Hooks live in `settings.json`, which the CLI and the VS Code extension share. Once
  installed, `PermissionRequest` fires the moment approval is requested; `Notification`
  reports `permission_prompt` (after about 6s), `idle_prompt`, `agent_needs_input` and
  `agent_completed`; and `SessionStart`, `UserPromptSubmit`, `Stop` and `SessionEnd` cover
  the lifecycle. Each carries `session_id` and `transcript_path`. That answers how to detect
  permission waits (open question 4) and tells "running a tool" apart from "waiting for
  approval" for sessions with hooks. Transcript inference is still needed for sessions that
  started before the hooks were installed.
- **A snapshot of transcript tails supports the rule in open question 1.** Across 14 live
  sessions, the last user or assistant entry was `stop_reason: end_turn` for sessions idle
  for hours, and an unanswered `tool_use` for sessions that were working. One session had
  sat on an unanswered `tool_use` for 10.5 hours, almost certainly a pending approval.
- **An `asyncRewake` hook can wake an idle session, and Claude acts on what it delivers,**
  unlike channel content. Verified in the terminal and in stream-json mode. See
  [reaching-agents.md](reaching-agents.md).
- The app built on these findings is designed in [design.md](design.md).
