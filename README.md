# RepoCrew Action

Give workers a coding goal and choose a team size, spending estimate and
time limit. The reusable workflow launches independent GitHub Actions
jobs, coordinates edits on a run branch and optionally opens pull requests.

## Install

1. Copy [the caller](examples/repocrew.yml) to
   `.github/workflows/repocrew.yml` in your repository. For reproducible
   builds, replace `@v1` with a reviewed release commit SHA.
2. Add the `OPENAI_API_KEY` repository Actions secret for live Codex work.
   Configure a trusted verification command in the caller, such as
   `verify: make test`. Include dependency setup as needed.
3. Merge the caller into the default branch. Under **Actions → RepoCrew →
   Run workflow**, enter a goal such as “Fix two open issues” or “Improve
   test coverage of the CLI”. Choose two to six workers.

To test without a model key, set `mode: demo` under `with`. A demo writes
sample files on a new run branch and never delivers PRs. The default live
example uses `delivery: branch`. Adding the workflow does not start a run.

## Inputs

| Input | Default | Meaning |
| --- | --- | --- |
| goal | required | Goal for discovery or issue selection |
| workers | 3 | Concurrent jobs, 2–6 |
| max_spend_usd | '20.00' | Estimated OpenAI text token budget shared by the team |
| max_minutes | 60 | Worker deadline, 1–300 minutes |
| max_tasks | 10 | Maximum tasks, 1–50 |
| mode | codex | Choose codex or demo |
| verify | empty | Trusted shell command for the reviewed changes |
| delivery | branch | Choose branch, pull-requests or auto-merge |
| target | caller | Optional external OWNER/REPO |

Workers can hand off partial work to a fresh session. They can also
suggest a change to another worker, who must implement it or explain a
decline before review finishes. An incomplete task blocks delivery of
other tasks touching the same files. Inspect the returned `branch` output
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
Goals and team notes appear in target branch history. Never include secrets.

PR delivery groups changes by shared files. Peer review comments do not
satisfy GitHub approvals. Auto-merge additionally requires protected CI
checks and repository auto-merge. The workflow requests auto-merge on the
verified head and leaves GitHub to enforce the remaining requirements.

Codex requests use GPT-5.4 mini with standard text pricing. Reservations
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
