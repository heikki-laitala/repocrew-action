# RepoCrew Action

Give workers a coding goal and choose a team size, spending estimate and
time limit. The reusable workflow launches independent GitHub Actions
jobs, coordinates edits on task branches and optionally opens pull requests.

## How RepoCrew works

A **worker** is a GitHub Actions job. A **task** is a unit of work that can
pass between workers. In Factory mode, branches follow tasks, so a worker
can implement one change and review another.

```mermaid
flowchart TD
    Start["Run Factory in your repository<br/>Goal, workers, preset and limits"] --> Init["Check the starting commit<br/>and initialize the run"]
    Init --> Pool["2–6 workers claim tasks"]
    Pool --> A["Task 1 branch<br/>Edit, check and review"]
    Pool --> B["Task 2 branch<br/>Edit, check and review"]
    A --> Report["Report after workers finish"]
    B --> Report
    Report --> Verify["Verify each approved commit<br/>in its own job"]
    Verify --> Branch["Branch only"]
    Verify --> PR["Open a PR per passing task"]
    Verify --> Merge["PR with auto-merge"]
```

This example shows two successful tasks. **A failed task can leave the run
red while another task ships.** Only reviewed changes with no pending
suggestions qualify for final verification.

**Explore the diagrams** · [Setup and goals](#setup-and-goals) ·
[Inside a run](#inside-a-run) · [Review and recovery](#review-and-recovery) ·
[Delivery and stopping](#delivery-and-stopping) · [Hill Climb](#hill-climb-rounds)

## Install

1. Copy [the caller](examples/repocrew.yml) to
   `.github/workflows/repocrew.yml` in your repository. For reproducible
   builds, replace `@v1` with a reviewed release commit SHA.
2. For live work add `OPENAI_API_KEY` and generate `REPOCREW_STATE_KEY`
   as described below.
   Factory detects checks automatically for supported projects.
3. Merge the caller into the default branch. Under **Actions → RepoCrew Factory →
   Run workflow**, enter a goal such as “Fix two open issues” or “Improve
   test coverage of the CLI”. Choose two to six workers.

Choose `preflight` to validate the project or `demo` to simulate a team. A demo writes
sample files on new task branches and never delivers PRs. The live
example uses `delivery: branch`. Adding the workflow does not start a run.

## Factory worker isolation

On GitHub Actions, live Factory implementation sessions run Codex with
`--yolo` inside a disposable Docker container. This lets a worker edit
tracked project instructions such as `.codex/skills/.../SKILL.md` without
an approval prompt. Discovery and review stay read-only. Hill climbing
and local CLI sessions keep their existing sandbox settings.

The container runs as a non-root user with no external network, no Docker
socket and a read-only system image. The disposable checkout is writable
except for Git metadata. RepoCrew captures the diff and handles commits.
The worker uses a temporary home and a separate output directory. Only
short-lived session tokens enter the container. RepoCrew relays API and
team requests over Docker standard input and output. The host retains
the OpenAI key, GitHub credentials, state key and spending controls.

The pinned worker image includes Git and Node. Use `crew.check_changes`
for project-specific tools in the configured validation image. If Docker
cannot start the worker, the job never runs unrestricted Codex on the
runner. Isolation does not guarantee that generated code is safe. Review
changes to project instructions and code that runs in CI with particular care.

## Factory task branches

Since v1.10, the Factory workflow keeps the run branch at the starting commit.
Each task with edits has its own branch named `factory/<run>-<attempt>-task-<number>`.
The Actions summary lists these branches. A handoff continues on the same
task branch. Two tasks can edit the same file independently. Their PRs may
still conflict when merged. Hill Climb continues to use one branch.

After the workers finish, each peer-approved revision runs its own verification
job. PR delivery requires a worker check or a trusted `verify` command.
A separate job rechecks the review snapshot and branch revision before
opening the PR. A worker or task failure leaves the run red while eligible
tasks can still ship. Cancelling the run stops pending delivery.

Reviewers select a public reason such as missing requirements or insufficient
tests. Detailed feedback stays in encrypted live state. Command failures
show the operation and exit code when available, without command arguments
or raw diagnostics.

## Commit messages

For public dispatches (`dispatch_inputs: true`), each coding worker
writes a title and short description for its actual edits. RepoCrew asks
it to follow the target repository's commit style and use Conventional
Commits by default. For issue tasks, RepoCrew adds the issue number,
for example `feat: filter check results by path (#115)`.

RepoCrew uses the commit subject as the PR title. Private-goal runs,
demos and invalid titles use a file-based subject.

### Pull request descriptions

For public Factory runs the approving reviewer writes a summary of the
final diff and describes the regression tests during the existing review.
RepoCrew keeps this text separate from the Git history and private notes.
It adds issue closing links and links to the workflow run when the caller
and target are the same repository.

RepoCrew reads a single `pull_request_template.md` or
`PULL_REQUEST_TEMPLATE.md` from the base commit in `.github/`, the root
or `docs/`. It uses up to eight Markdown level-two or level-three headings
and keeps checklist items unchecked. It omits comments, placeholder text
and link targets. Without a supported template the description explains
what changed, why and how it was verified.

Public paragraphs use the commit privacy filters. If the summary is
missing or rejected, RepoCrew falls back to the first public commit
description or a file summary. Private-goal runs use the file summary.
Treat generated text as public and check it before merging.

## Automatic PR follow-up

Set `follow_up: true` in the Factory caller to request `@codex review`
after PR delivery. This is off by default. Branch delivery, demos, preflight
and hill climbing skip it. Configure Codex review on the target repository
and provide an offline worker check or auto detection. The delivery token
needs access to read checks and commit statuses, push commits, comment on
PRs and resolve review threads.

The controller waits for a completed Codex review of the exact PR head.
It sends open Codex findings and failed check names to a fresh worker.
Each PR gets up to three repair attempts within the original time and
estimated API budget. GitHub Codex reviews use the connected account
separately. Cancel the workflow to stop further work. Already submitted
reviews and CI jobs can finish independently.

Each repair must pass the offline check and an independent peer review.
RepoCrew pushes only if the expected head still matches, replies to the
Codex threads with the repair commit, resolves them and requests review
again. Human threads are left for maintainers. Missing checks, an unknown
review format or a pending required approval can leave a PR open at timeout.
PR-only delivery always leaves merging to maintainers. With auto-merge,
RepoCrew requires green checks, a clean review and a mergeable head under
the target rules. It submits a SHA-pinned merge without queuing a later one.

## Keep goals out of the run log

GitHub prints manual inputs in job setup logs before the first step runs.
The standard form is for public goals and budgets. For a private brief use
[the private goal caller](examples/private-goal.yml). Set `REPOCREW_GOAL`
and `REPOCREW_BUDGET` (for example `5.00`) as repository secrets in
addition to the two live keys. This caller reads the stored values on each
run without asking for approval. The goal is shared with the model.
Generated changes can reveal the intent. Avoid sensitive data in the brief.

## Upgrade to 1.2

Replace the caller with the current example or remove `with.goal` and
`with.max_spend_usd` and set `with.dispatch_inputs: true`. Keep both fields
on the manual dispatch form. RepoCrew reads them from the event file during
initialization. For other triggers, omit `dispatch_inputs` and pass
`REPOCREW_GOAL` and `REPOCREW_BUDGET` as workflow secrets. A missing live
budget stops the run before discovery.

For live work, generate one independent random 32-byte key per calling
repository. Run this once in the caller's checkout, then map
`REPOCREW_STATE_KEY` as shown in the example. Avoid replacing it during a run.

```sh
openssl rand -hex 32 | gh secret set REPOCREW_STATE_KEY
```

This key encrypts the live task board so reports and delivery can read it
without the OpenAI key. Rotating it makes old snapshots unreadable with
the new key. Git stores snapshots in a per-run notes ref. Claims, reviews and
usage accounting update only that ref. File changes advance the run
branch and notes together. Delivery checks both revisions. Demo runs need neither key. Their synthetic
board is public and omits the dispatch label.

The workflow has no manual approval step. Only use repository secrets when
you trust everyone with write access to the caller. Repository rules still
apply to merges. GitHub may retain dispatch inputs. Never put credentials
in a goal, verification command or issue. Treat generated code, file names,
linked issues, logs and PRs as public. These changes do not erase old runs
or Git history.

## Hill climbing

For a separate **RepoCrew Hill Climb** form, copy
[the hill-climbing caller](examples/repocrew-hill.yml) into
`.github/workflows/`. Use it to optimize one numeric metric.
The default `factory` strategy still handles independent tasks. A hill
climb uses the goal as an optimization brief, even if it mentions issues.

Try demo mode with three workers, `minimize`, and patience 1. The demo
uses a synthetic score in `demo-hill.txt`. It improves from 100 to 97 to
94 and then deliberately tries worse changes. The worker pool stops after
the first unsuccessful round. This checks coordination without paid calls.
It does not measure your project's performance.

### Set up a live benchmark

Configure these Actions variables in the repository running the example
caller, or pass their values directly to the reusable workflow in trusted
YAML. These values are visible in run logs. Keep credentials out of them.

| Repository variable | Workflow input | Value |
| --- | --- | --- |
| `REPOCREW_BENCHMARK_IMAGE` | `benchmark_image` | Trusted Linux image pinned with `@sha256:` and its full digest. Include `/bin/sh`, `tar`, tools and offline dependencies. |
| `REPOCREW_BENCHMARK` | `benchmark` | Shell command that checks correctness and prints exactly one finite number to standard output. Exit nonzero to reject the candidate. |
| `REPOCREW_EDITABLE` | `editable` | One literal relative file per line. A trailing slash allows a whole directory. Keep tests, benchmark code and fixtures outside these paths. |

For example, to minimize the byte size of a JavaScript bundle, allow edits
to `src/`, install the compiler and test tooling in the image and use a
benchmark like this in a project with these scripts.

```sh
./ci/test.sh >&2
./ci/build.sh >&2
wc -c < dist/app.js
```

Each sample gets a fresh Docker container with a copy of the staged tree
and no Git metadata, host mounts, network or runner credentials. It runs
as UID 65534 with a read-only root filesystem, a 1 GiB temporary workspace
and 2 GiB of memory. Use trusted images and check the metric independently
of candidate code. An editable program can still game a poorly designed
benchmark. Keep the final `verify` command as an independent gate.

### Selection and stopping

- Set `direction` to `minimize` or `maximize`. Worker 1 measures the current
  baseline before proposals. Workers propose in parallel in separate clones.
  Worker 1 scores each proposal in turn on the same runner. Patches are
  limited to 256 KiB of text and regular files.
- Each baseline and candidate gets five samples. All five candidate samples
  must improve by at least 1% over the better of the current baseline median
  and the best accepted median. At zero, any strict improvement qualifies.
  The best qualifying median wins, with ties going to the lowest worker
  number. This rule reduces sensitivity to noise without establishing statistical significance.
- Another worker reviews the winning patch. Only an approved winner changes
  the run branch. The next round sees the last five rounds of ideas and
  scores. The Actions summary reports scores, accepted workers and the
  stopping reason. Avoid sensitive metrics.
- `max_tasks` caps rounds (1–50). `patience` caps consecutive rounds without
  an accepted improvement (1–50, default 3). The existing deadline and API
  budget still apply. A failed baseline stops the run. With PR delivery,
  cumulative improvements ship together in one PR. No improvement means
  no PR.

## Model presets

Select a preset when starting the workflow. The selection applies to every
worker and stays fixed for that run. Each session logs the model it uses.

| Preset | Discovery and issue ranking | Implementation and suggestion replies | Peer review |
| --- | --- | --- | --- |
| Economy | GPT-6 Luna | GPT-6 Luna | GPT-5.4 mini |
| Balanced (default) | GPT-6 Luna | GPT-5.4 mini | GPT-6.2 Sol |
| Quality | GPT-6.2 Sol | GPT-6.2 Sol | GPT-6.2 Sol |

Set `preset: Balanced` under `with` when calling the workflow directly.
Existing callers that omit it default to Balanced. Copy the updated
example to get the dropdown. Demo mode shows the selection without API calls.
The API project needs access to every selected model. A failed request
does not silently switch to another model.

All models spend from the same run budget. For GPT-6, RepoCrew counts
input tokens before generation, reserves for default 30-minute cache writes
and up to 16,384 output tokens, and applies long-context rates above
272,000 input tokens. It reconciles the reservation with reported usage.
GPT-5.4 mini retains a full-context reservation of $0.373728 per request.
The model prices follow [standard API rates](https://developers.openai.com/api/docs/pricing/).

## Inputs

| Input | Default | Meaning |
| --- | --- | --- |
| preset | Balanced | Economy, Balanced or Quality |
| dispatch_inputs | false | Read goal and budget from the manual event |
| workers | 3 | Concurrent jobs, 2–6 |
| max_minutes | 60 | Worker deadline, 1–300 minutes |
| max_tasks | 10 | Maximum tasks, 1–50 |
| mode | codex | Choose codex or demo |
| verify | empty | Trusted shell command for the reviewed changes |
| delivery | branch | Choose branch, pull-requests or auto-merge |
| target | caller | Optional external OWNER/REPO |

Workers can hand off partial work to a fresh session. They can also
suggest a change to another worker, who must implement it or explain a
decline before review finishes. Pending suggestions block delivery of that task. Inspect the returned `branch` output
and Actions summary. Run branches remain in the target after a run.

Issue counts select recent unassigned open issues across labels. Broader
issue goals rank up to 50 candidates. A PR referencing an issue may close
it when merged. Review issue content before starting a live run.

## Permissions and costs

The caller needs contents write and issues read. For PR delivery or an
external target, pass `REPOCREW_TOKEN` as a secret. Use a fine-grained token
limited to the target, with contents and pull requests read/write and
issues read. Avoid bypass and workflow-edit permissions. Use only trusted
repositories and manual triggers. Unreviewed code can run on workers.
The report shows estimated spend and omits the configured cap. Never include secrets in inputs.

Peer review comments do not
satisfy GitHub approvals. Auto-merge additionally requires protected CI
checks and repository auto-merge. The workflow requests auto-merge on the
verified head and leaves GitHub to enforce the remaining requirements.

Reservations
use a conservative token estimate. The budget is not a provider billing
guarantee. A run can stop early when funds are reserved. GitHub Actions
usage is separate. Setup, verification and delivery can outlast the deadline.

## Install just the CLI

```yaml
- uses: heikki-laitala/repocrew-action@v1
- run: repocrew --version
```

The installer supports Linux x64 and verifies the binary against the
SHA-256 digest in the selected Action revision. It optionally installs
Codex with `codex: 'true'`. [Releases](https://github.com/heikki-laitala/repocrew-action/releases) distribute the
compiled engine. The source archives contain the public installer and
workflow files. Runner subcommands require disposable Git checkouts.

## Stop a run

Open the run in the calling repository's Actions tab and choose
**Cancel workflow**, or use `gh run cancel RUN_ID --repo OWNER/REPO`.
Stopping a run cannot undo charges for submitted requests, pushes, or
merges. Disable pending auto-merge separately on any already published PR.

## Automatic Factory checks

Starting with v1.9, leave `worker_dockerfile` and `worker_check` unset for
automatic detection. Run **Preflight** first to see the selected commands
in the Actions summary and confirm they pass without paying for a model.
RepoCrew checks the root of the base commit and builds dependencies before
starting workers. It runs the checks offline on the baseline, drafts,
submitted patches and each reviewed task. A trusted `verify` command overrides
only the final check. Demo and Hill Climb skip detection.

| Root files | Default checks |
| --- | --- |
| `package.json` and `package-lock.json` | Node 22 and npm |
| `package.json` and `pnpm-lock.yaml` | Node 22 and pnpm (declared version or v10) |
| `go.mod` | Go 1.27 build, vet and test |
| `pyproject.toml` | Python 3.13 compileall, Ruff and pytest |
| `Cargo.toml` and `Cargo.lock` | Rust build, test and Clippy |
| `pom.xml` | Maven verify with JDK 21 |

RepoCrew asks workers to read the target's applicable `AGENTS.md` files,
inspect CI and build scripts, follow project conventions and record test
evidence or blocked checks for review. These are instructions to the model.
Only the configured checks automatically block a failing patch.

For Go, Node, Python and Rust, matching literal `build`, `lint` and `test`
targets in a root Makefile take priority over the defaults. Node also
recognizes `make typecheck`. Detection reads target names without evaluating
recipes. Use custom inputs for generated targets or additional tools.
RepoCrew never turns arbitrary Markdown instructions into shell commands.

For Node projects, RepoCrew runs available `typecheck`, `type-check`, `lint`,
`test` and `build` scripts. A root `tsconfig.json` without a typecheck
script adds `tsc --noEmit` using the project's TypeScript dependency.
Dependency installation skips lifecycle scripts. Dependencies come from
the original revision, so changes requiring new packages need a custom check.

Use only trusted repositories. Image builds have network access and can
run project build logic. For workspaces, multiple root projects, unsupported
tools or different runtime versions, set both worker inputs explicitly.
Ambiguous or unsupported detection stops before planning. To intentionally
run without worker checks, set `auto_detect: false` and omit both inputs.
A partial override always fails for live Factory runs.

## Custom Factory checks

Set both `worker_dockerfile` and `worker_check` in the trusted caller to
test each proposed patch before sharing it. Each live Factory worker builds
the image once from the original checkout using the supplied Dockerfile.
Install dependencies during that build. Checks run offline as UID 65534
with a read-only root and a writable copy of the proposed tree in /tmp.
Keep the final `verify` step for integration checks.

With a worker check configured, Factory asks each coding worker to run
`check_changes` before submitting. It snapshots local edits, including
untracked files, without changing the Git index. The worker can run the
configured offline check up to three times per session and use the output
to repair the draft. RepoCrew independently validates submitted patches
against the latest branch even if the worker skips the tool.

Factory rejects a draft that removes a net 50 or more lines from a
single recognized test file, even if the remaining tests pass. Workers
receive the affected path and must retry from a clean checkout after a
rejected submission. This heuristic can flag legitimate moves and misses
smaller deletions and tests embedded in ordinary source files. Reviewers
also check the diff against the base commit for weakened tests.

Failed checks return bounded diagnostics and drafts up to 512 KiB to the
next attempt through encrypted state. In a team, a failed coding check
requests help and routes the repair to another worker when retries remain.
Repeated failures raise a blocker. If the identical draft fails again,
the next attempt starts clean with diagnostics. Independent tasks may
finish and ship after another task fails. Public reports omit raw check output.

## Factory retries and handoffs

### Resolving a review finding

In a live Factory run, a reviewer requesting changes must give one to six
specific findings. Each names the affected file or symbol, expected behavior,
observed problem and a way to verify the fix. For a test gap, the reviewer
must identify the missing case. Each finding requires either a runnable
regression test or an explanation of why a test is impractical and an
alternative check. The repair worker inspects and adapts proposed tests
before running them. RepoCrew never runs reviewer text as a command.

If another attempt is available, the worker that found the problem claims
the repair when it records the rejection. A fresh implementation session
gets the checklist and reports evidence for each finding. Project checks
still apply. Another worker must review the revised patch and provide a
verification result for every previous finding. Missing or contradictory
review evidence consumes a review attempt and cannot approve a task.
The engine checks the structure of the evidence. The reviewer evaluates
whether it supports the decision.

The run log shows counts. The summary can show a reported cause such as
permission denied or tooling unavailable. Detailed evidence stays in
encrypted state. A blocked worker cannot bypass the sandbox or approve its
own edits. When a coding worker reports a required edit is inaccessible,
or a patch approval fails and the session produces no edits, RepoCrew
stops that task and keeps the last validated revision. A different task
can still pass review, verification and PR delivery. The overall run
remains incomplete. Existing attempt, budget and time limits still apply.

### Handoff limits

Factory allows **one voluntary handoff per task**. A worker can request it
before the first review if another coding attempt remains, no transfer has
occurred, the patch passes validation and the note explains what remains.
The next worker must finish the task or explain any unresolved concerns
for independent review. An implementation worker cannot approve the task.

Review fixes, last attempts and assignments received from another worker
omit the handoff option. RepoCrew enforces the same rule when processing
results. It routes valid changes to a reviewer even if the worker asks for
another transfer. Reviewers must reject incomplete work. An unchanged
rejected revision cannot return to review.

The Actions summary counts voluntary and automatic transfers separately.
Automatic recovery for failed checks and missing edits still uses the
task's retry limits. It never grants a voluntary continuation.

RepoCrew compares the final checkout with the commit that started the
assignment. The patch includes local commits and remaining staged,
unstaged and new non-ignored files. RepoCrew validates the net changes
before publishing them. Local commit messages and history stay in the
disposable clone. The log shows whether HEAD moved and whether edits remain.

If a coding session returns no edits when a change is needed, a different
worker gets the next attempt when one remains. Two consecutive empty
submissions stop that task, including empty handoffs. A worker can still
verify a previously submitted handoff without another edit if there is no
outstanding feedback or failed draft. Independent peer review still applies.

Each task starts with three coding attempts. A voluntary handoff adds
one continuation. The first interrupted coding session or
expired coding lease adds one replacement. Each review requesting changes
adds one revision when another review is possible, up to two revisions.
The maximum is seven coding sessions, three reviews and three replies per
task. All sessions share the original run deadline and API spending limit.
Extra attempts can increase actual spend within that estimate.

A recoverable Codex exit or interrupted model connection releases the
assignment and file claims immediately. A fresh session can pick up the
task with its previous feedback. Unsubmitted edits from the interrupted
session are discarded. If a runner disappears entirely, recovery still
waits for the lease to expire. A handoff needs a different worker, and
a verification-only handoff keeps the last editor ineligible for review.
A final review rejection fails the task without another paid coding session.

A broken model stream, including a network read error, uses the same bounded
recovery path. If usage is unknown, the request keeps its reserved cost.
Review findings stay in encrypted live state for later coding and review
sessions. A handoff without edits preserves outstanding feedback. Workers
must submit a revision before the rejected task can return to review.

## Following a run

Open a Factory worker log for task transitions and retry counts. The
report job writes a table to the run summary even when a task reaches
its retry limit. It includes attempts, worker check results, exit codes
and retry categories. Detailed diagnostics and drafts stay encrypted.
Estimates use provider usage and the preset pricing model. Outstanding
reservations are shown separately and may be released. Neither figure
is a provider invoice. Anyone with access to the run can see these
estimates, including for a private goal.

To inspect the encrypted snapshot history, substitute the run ID and
attempt number from the branch name in the following commands.

```sh
ref=refs/notes/repocrew/RUN_ID-ATTEMPT
git fetch origin "$ref:$ref"
git log --oneline "$ref"
git ls-tree "$ref"
```

Each snapshot contains one note for the corresponding code commit.
Several snapshots can refer to the same commit. Earlier snapshots are
available through the notes history.

## Worker communication

Factory and Hill Climb workers get a local MCP server for each live
Codex session. It uses the existing run state key and Git notes. No chat
service or additional secret is required. The server assigns the sender
from the worker session. A direct message is filtered to its recipient
before it enters a prompt. All workers share the run encryption key, so
this routing does not provide separate encryption for each recipient.

| Tool | Purpose |
| --- | --- |
| `send_message` | Send a message to another worker number. |
| `broadcast` | Announce a change of plan to peers. |
| `read_messages` | Read up to eight incoming messages after a given ID. |
| `share_finding` | Record a verified fact or an approach that failed. |
| `request_help` | Ask the team a question. Workers can reply directly. |
| `claim_files` | Announce up to eight paths to peers. |
| `report_blocker` | Tell peers what is blocking progress. |

Sessions start with up to eight recent incoming messages. Between model
calls, workers check for new messages at most once every ten seconds.
Explicit inbox reads fetch the latest state. Messages do not interrupt
running commands, start new sessions or guarantee a reply. Claims expire
after ten minutes or at the run deadline, whichever comes first. Factory
releases claims when an assignment finishes or expires. Claims are advisory.

Each worker can publish 20 posts per run. Each session can call the communication tools
12 times, including inbox reads. Text is limited to 600 characters. Repeat
posts from the same worker to the same audience with the same type and
content are suppressed. Message context counts toward model usage.
The summary lists aggregate counts. Live message text and paths remain
in encrypted state and are shared with the relevant model sessions.
Never include credentials. Demo runs exchange synthetic, public review
notices and acknowledgements without calling a model.

See [third-party notices](THIRD_PARTY_NOTICES.txt) for binary dependencies.

## Preflight and diagnostics

Live Factory runs configured with a worker check first run that check
against the unmodified commit, before any model calls. The preflight
and workers build from the same commit using the same Dockerfile and
offline test command. Pin images and dependencies for reproducibility.
A baseline failure blocks planning. The final integration check is separate.

Set `mode: preflight` to run only this check. It uses automatic detection
or your explicit worker settings. It does not start a team,
create a branch or require an OpenAI key. Runner time still applies.

Set `debug: true` to include recognized error categories and TypeScript error
codes and positions, and tracked Go source locations in the log. For a previous live run, use preflight mode,
enable debug and supply `debug_run` as a numeric run ID or
`RUN_ID-ATTEMPT`. The attempt defaults to 1. Pass the original
`REPOCREW_STATE_KEY` for that step. Keep the run branch and notes.
Inspection reads the latest 64 snapshots without running any old drafts.
The baseline check always tests the currently selected revision.

Reports log estimated spend and message counts, including zero. Debug
output can also show issue numbers, Go source locations, failing test
names and missing identifiers matched to the checkout or draft. These
are public in a public repository. Live notes stay encrypted. Raw
diagnostics, drafts and private messages are excluded from the report.

## Visual guide

Expand a question to see its diagram. These examples describe live runs unless a different mode is named.

### Setup and goals

<details>
<summary><strong>Where do the code and jobs run?</strong></summary>

The repository that calls the workflow supplies the runners and pays for
any billable Actions usage. In the usual setup it also owns the code being
changed. The installer downloads a Linux binary and verifies its checksum.

```mermaid
flowchart TD
    Engine["Private Go source"] -->|Build and publish| Release["Public release<br/>Binary and SHA-256 checksum"]
    Caller["Your repository<br/>Manual workflow"] -->|Calls pinned revision| Flow["RepoCrew reusable workflow"]
    Flow --> Jobs["Jobs in the caller's Actions run"]
    Release -->|Installer verifies binary| Jobs
    Jobs -->|Check out and push| Target["Target repository<br/>Branches, notes and PRs"]
    Jobs -->|Live model requests| API["OpenAI API"]
```

</details>

<details>
<summary><strong>Which Factory mode should I choose?</strong></summary>

Start with preflight to check the unchanged project. A demo exercises the
workflow with synthetic files. Only live mode sends requests to a model.

```mermaid
flowchart TD
    Mode{"Factory mode"}
    Mode -->|preflight| Base["Run configured project checks"]
    Base --> Result["Report baseline result and stop"]
    Mode -->|demo| Demo["Simulate edits and peer review"]
    Demo --> Samples["Verify sample branches<br/>No PRs"]
    Mode -->|codex| Live["Check credentials and limits"]
    Live --> Checks["Run baseline checks when configured"]
    Checks -->|Ready| Work["Start live work"]
    Checks -->|Failed| Stop["Stop before planning"]
```

</details>

<details>
<summary><strong>How does a goal become tasks?</strong></summary>

“Fix two open issues” takes the exact-count path. A request that names
specific issues goes through ranking, so check the selected issue links
in the initialization summary.

```mermaid
flowchart TD
    Goal{"What does the goal ask for?"}
    Goal -->|Exact issue count| Recent["Select the newest N<br/>open unassigned issues"]
    Goal -->|Broader issue goal| Rank["Rank up to 50 open<br/>unassigned issues"]
    Goal -->|Other coding goal| Discover["Workers inspect the repository<br/>and propose independent tasks"]
    Recent --> Fixed["One task per selected issue"]
    Rank --> Fixed
    Fixed --> Board["Shared task board"]
    Discover -->|New task key| Board
    Board -->|Open goal with room for more tasks| Discover
```

</details>

### Inside a run

<details>
<summary><strong>What do three workers do with two issues?</strong></summary>

One possible schedule is shown below. The third worker can review the first
patch while another worker is still coding. Workers claim assignments
dynamically. Their numbers do not give them permanent roles.

```mermaid
sequenceDiagram
    participant A as Worker 1
    participant B as Worker 2
    participant C as Worker 3
    participant G as Shared board
    par Independent edits
        A->>G: Claim task A
        A->>G: Submit checked patch A
    and
        B->>G: Claim task B
        B->>G: Submit checked patch B
    end
    C->>G: Claim review of A
    C->>G: Request a regression test
    A->>G: Claim revision of A
    A->>G: Submit fix and test
    B->>G: Review and approve A
    C->>G: Review and approve B
```

</details>

<details>
<summary><strong>What is inside one worker job?</strong></summary>

A worker starts fresh Codex sessions as it changes assignments. RepoCrew
keeps Git operations and the model API key outside the Codex process.

```mermaid
flowchart TD
    Job["Worker job"] --> Engine["RepoCrew engine"]
    Engine --> Clone["Disposable clone at task tip"]
    Clone --> Box["Factory implementation container"]
    Box --> CLI["Codex CLI with --yolo"]
    Clone --> Reader["Read-only discovery and review"]
    Reader --> Proxy
    CLI -->|Local token| Proxy["Local metering proxy"]
    Proxy -->|API key| API["OpenAI API"]
    CLI -->|Crew tools| Tools["Local MCP server"]
    Tools -->|Check draft| Sandbox["Offline check container"]
    Tools -->|Messages| Board["Encrypted run state"]
    CLI -->|Net edits since checkout| Engine
    Engine -->|Validate and commit| Git["Task branch"]
```

</details>

<details>
<summary><strong>How do workers avoid overwriting one another?</strong></summary>

All Factory tasks start at the same commit. A handoff continues the existing
branch. Two tasks may edit the same file. GitHub may still require conflict
resolution when those PRs merge.

```mermaid
flowchart TD
    Base["Starting commit<br/>factory/RUN-ATTEMPT"] --> A["Task 1 · first patch"]
    Base --> B["Task 2 · first patch"]
    A --> A2["Task 1 · handoff revision"]
    A2 --> RefA["factory/RUN-ATTEMPT-task-1"]
    B --> RefB["factory/RUN-ATTEMPT-task-2"]
    RefA -.->|Tip recorded in| State["Encrypted Git notes<br/>Claims, reviews, messages and spend"]
    RefB -.->|Tip recorded in| State
```

</details>

<details>
<summary><strong>What happens when two workers update the board together?</strong></summary>

Git notes hold the shared snapshot. Each push requires the expected notes
revision. When a patch changes code, Git updates the task branch and notes
atomically. A stale claim cannot overwrite a newer assignment.

```mermaid
sequenceDiagram
    participant A as Worker A
    participant G as Git remote
    participant B as Worker B
    A->>G: Fetch snapshot 7
    B->>G: Fetch snapshot 7
    A->>G: Claim task 1 if snapshot is still 7
    G-->>A: Accepted as snapshot 8
    B->>G: Claim task 1 using snapshot 7
    G-->>B: Reject stale update
    B->>G: Reload snapshot 8
    B->>G: Claim another available task
```

</details>

<details>
<summary><strong>How do workers ask for help?</strong></summary>

Messages travel through the shared board. A worker sees incoming messages
at session start, between model calls or on an explicit read. A direct
message is filtered by recipient. Workers share the same encryption key.

```mermaid
sequenceDiagram
    participant A as Worker A
    participant G as Encrypted Git notes
    participant B as Worker B
    A->>G: claim_files announces planned edits
    A->>G: request_help asks about a failing test
    B->>G: read_messages
    G-->>B: Return relevant messages
    B->>G: send_message replies to A
    A->>G: Read inbox
    G-->>A: Return B's advice
    A->>A: Verify advice against the code
```

</details>

### Review and recovery

<details>
<summary><strong>Which checks run before a PR?</strong></summary>

This is the live Factory path with worker checks enabled. A worker can
request draft checks. RepoCrew independently checks each submitted patch.
A trusted custom verification command replaces only the final check.

```mermaid
flowchart TD
    Baseline{"Base passes?"} -->|No| Stop["Stop before planning"]
    Baseline -->|Yes| Edit["Edit with optional draft checks"]
    Edit --> Submit{"Patch passes?"}
    Submit -->|No| Fix["Repair within retry limits"]
    Fix --> Edit
    Submit -->|Yes| Review["Commit for peer review"]
    Review -->|Approved| Verify["Verify exact commit in a new job"]
    Verify -->|Custom verify supplied| Custom["Run project command"]
    Verify -->|Otherwise| Offline["Repeat offline checks"]
```

</details>

<details>
<summary><strong>How does a task get approved?</strong></summary>

A reviewer must be different from the task author. A suggestion can reopen
an approved task. The author must adopt it with an edit or explain the
decline before another review.

```mermaid
flowchart TD
    Ready["Implementation ready"] --> Pending{"Unanswered suggestion?"}
    Pending -->|Yes| Reply["Author adopts or declines"]
    Reply --> Pending
    Pending -->|No| Review["Peer checks the full diff<br/>and prior findings"]
    Review -->|Changes requested| Revise["Reviewer claims the repair<br/>if attempts remain"]
    Revise -->|Checked revision| Ready
    Review -->|Approved| Done["Approved task"]
    Done -->|New suggestion| Pending
    Done -->|No pending work at report time| Verify["Eligible for verification"]
    Revise -->|Attempts exhausted| Failed["No PR for this task"]
```

</details>

<details>
<summary><strong>Who fixes a rejected patch?</strong></summary>

The worker that requested changes switches roles. A separate worker
reviews the result. This example starts with a missing regression test.

```mermaid
sequenceDiagram
    participant A as Worker A
    participant G as Shared board
    participant B as Worker B
    A->>G: Submit checked patch
    B->>G: Record the missing case and claim repair
    G-->>B: Start a fresh coding session
    B->>B: Add regression test and run checks
    B->>G: Submit revision with evidence
    A->>G: Claim independent review of the revision
    A->>A: Recheck each finding against the diff
    A->>G: Record evidence and approve or reject
```

</details>

<details>
<summary><strong>Can a worker hand off the same task again?</strong></summary>

The worker receiving a partial patch may complete it or verify the existing
edits. The original editor remains ineligible to approve an unchanged patch.
A failed check follows the separate recovery path.

```mermaid
flowchart TD
    Patch["Patch passes validation"] --> Ask{"Handoff requested<br/>with a note?"}
    Ask -->|No| Review["Independent peer review"]
    Ask -->|Yes| Eligible{"No prior transfer or review<br/>and attempts remain?"}
    Eligible -->|No| Review
    Eligible -->|Yes| Transfer["Transfer once with findings"]
    Transfer --> Finish["Next worker finishes or verifies<br/>and reports unresolved concerns"]
    Finish --> Review
    Review -->|Changes requested| Fix["Revise and validate"]
    Fix -->|Checked revision| Review
    Review -->|Approved| Verify["Eligible for final verification"]
```

</details>

<details>
<summary><strong>What happens when a worker stops?</strong></summary>

Recovery preserves the last committed revision and review findings. A
failed validation can also save a bounded draft. Each retry uses the same
time and spending limits.

```mermaid
flowchart TD
    Event{"What happened?"}
    Event -->|Broken model stream| Release["Release assignment and file claims"]
    Event -->|Runner disappeared| Wait["Wait for the lease to expire"]
    Wait --> Release
    Event -->|Eligible voluntary handoff| Next["Require a different worker"]
    Release --> Retry{"Can retry?"}
    Next --> Retry
    Retry -->|Yes| Resume["Resume from the task branch<br/>with prior feedback"]
    Retry -->|No| EndTask["Leave unfinished work undelivered"]
```

</details>

### Delivery and stopping

<details>
<summary><strong>How can a red run still produce a PR?</strong></summary>

Example with PR delivery enabled. Once the workers finish, the report lists
approved commits. Each gets an independent verification job. One failed
check cannot cancel another task's verification.

```mermaid
flowchart TD
    Report["Report after workers finish"] --> A["Task A approved"]
    Report --> B["Task B exhausted retries"]
    A --> Check{"Checks pass?"}
    Check -->|Yes| Guard{"Same snapshot<br/>and commit?"}
    Guard -->|Yes| PR["Open PR for task A"]
    Guard -->|No| Reject["Block delivery for A"]
    Check -->|No| Reject
    B --> Skip["No PR for task B"]
    Skip --> Red["Run marked failed"]
```

</details>

<details>
<summary><strong>Who decides whether a PR merges?</strong></summary>

Branch delivery leaves the task commits in the target repository. With
auto-merge enabled, GitHub enforces the repository's merge requirements.
A RepoCrew peer review comment cannot satisfy a required GitHub approval.

```mermaid
flowchart TD
    Choice{"Delivery setting"}
    Choice -->|branch| Keep["Leave commits on task branches"]
    Choice -->|pull-requests| Open["Open verified PRs for maintainers"]
    Choice -->|auto-merge| Request["Open verified PRs and request auto-merge"]
    Request --> Gate{"Ready to merge?"}
    Gate -->|No| Pending["PR stays open"]
    Gate -->|Yes| Merge["GitHub merges the matching head"]
```

</details>

<details>
<summary><strong>How does the team share a budget?</strong></summary>

The cap is an estimate for model usage per attempt. It excludes runner
charges. Each session can hold funds for several requests, so a new
reservation can fail before the displayed spend reaches the cap.

```mermaid
sequenceDiagram
    participant C as Codex
    participant P as Local proxy
    participant G as Run ledger
    participant A as OpenAI API
    C->>P: Request generation
    P->>P: Check deadline and estimate cost
    opt More funds needed
        P->>G: Request funds against shared cap
        G-->>P: Grant or deny
    end
    alt Enough funds
        P->>A: Send metered request
        A-->>P: Stream response and usage if available
        P-->>C: Return response
        P->>G: Settle at session end
    else Insufficient funds
        P-->>C: Stop before generation
    end
```

</details>

<details>
<summary><strong>When does Factory stop?</strong></summary>

Budget and deadline checks stop new paid work. Reporting, verification and
delivery can continue for eligible tasks. Cancelling the workflow stops
pending jobs. Check existing PRs separately for queued auto-merges.

```mermaid
flowchart TD
    Run["Active Factory run"] --> Cancel["User cancels workflow"]
    Cancel --> Halt["Stop pending delivery"]
    Run --> Limits["Deadline or insufficient budget"]
    Run --> Fixed["Selected issue tasks finished<br/>or task cap reached and work finished"]
    Run --> Votes["Open goal complete<br/>Two distinct workers vote to stop"]
    Limits --> Report["Report eligible work"]
    Fixed --> Report
    Votes --> Report
```

</details>

<details>
<summary><strong>Where should I look if no PR appears?</strong></summary>

Start with the Actions run summary. A branch proves that a patch was
committed. It does not prove that the reviewer approved it or that the
final checks passed.

```mermaid
flowchart TD
    Mode{"Live PR delivery enabled?"}
    Mode -->|No| Branch["Check the selected mode and delivery setting"]
    Mode -->|Yes| Init{"Setup passed?"}
    Init -->|No| Setup["Inspect initialize and baseline checks"]
    Init -->|Yes| Eligible{"Task approved?"}
    Eligible -->|No| Logs["Read worker logs and report retry reasons"]
    Eligible -->|Yes| Verified{"Verified?"}
    Verified -->|No| Checks["Inspect the task verification job"]
    Verified -->|Yes| Deliver["Inspect delivery logs for changed refs,<br/>permissions or cancellation"]
```

</details>

### Hill Climb rounds

<details>
<summary><strong>How does Hill Climb choose a winner?</strong></summary>

Hill Climb optimizes one numeric metric. Proposals compete against the
same baseline. Accepted improvements accumulate on one branch and can
ship together in a single PR. The run stops at the round, patience, budget or time
limit. See [selection and stopping](#selection-and-stopping) for the scoring rule.

```mermaid
flowchart TD
    Base["Worker 1 measures the baseline"] --> Propose["Parallel proposals"]
    Propose --> Score["Worker 1 takes five samples per proposal"]
    Score --> Winner{"Winner?"}
    Winner -->|Yes| Review{"Peer approves?"}
    Review -->|Yes| Accept["Advance the run branch"]
    Winner -->|No| Keep["Keep current revision"]
    Review -->|No| Keep
    Accept --> Stop{"Stop?"}
    Keep --> Stop
    Stop -->|No| Propose
    Stop -->|Yes| Finish["Report the cumulative result"]
```

</details>

[Back to the overview](#how-repocrew-works)
