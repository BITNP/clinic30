# Workspace Context

This directory contains multiple clinic-related projects. When working from this workspace, keep these project roles in mind:

- `clinic-backend`: new backend currently in development.
- `clinic_django`: old backend. Out of scope: do not inspect, modify, or test it unless the user explicitly instructs you to work on it.
- `clinic_admin_frontend`: admin and staff frontend.
- `clinic_customer_frontend`: test frontend used to simulate customer behavior.
- `clinic_guest_test_frontend`: frontend page running on the guest's machine, built with Vue 3, WebAssembly, and WebGPU to perform browser stress tests.
- `multimeter`: lightweight Rust hardware and system information inspector for Windows and Linux; its intended behavior is described below.
- `clinic-health-monitor`: monitors `clinic-backend` and the admin frontend health and alerts maintainers through `message-gateway`.
- `clinic_dingtalk_frontend`: DingTalk frontend.
- `clinic_dingtalk_ng`: deprecated DingTalk frontend; do not add new features here.
- `clinic_wechat`: old DingTalk frontend (despite the name).

Prefer `clinic-backend` for backend work; ignore the legacy Django backend by default.

## Agent Delegation

**DO NOT USE SUBAGENTS.** Do not spawn, delegate to, request work from, or
otherwise use sub-agents for any task. Handle all planning, implementation,
testing, and review directly in the primary agent.

### Multimeter

`multimeter` is the source-side companion to `clinic_guest_test_frontend`. It
uses `sysinfo` as the provider for system and hardware information and
`nvml_wrapper` as the provider for NVIDIA GPU information (`nvml_wrapper` is
disabled on unsupported platforms).

Its intended runtime flow is:

1. On startup, probe the available system and sensor providers and determine
   which measurements can be collected on the current machine.
2. Generate a random token for the launch, open the configured frontend URL in
   the system browser with that token, and accept the page's WebSocket
   connection only for the matching session.
3. Communicate with the page bidirectionally over WebSocket. While collection
   is active, periodically send hardware and system information collected
   through `sysinfo` and `nvml_wrapper`.
4. Treat the page as the controller for the collection loop: the page can start
   or stop seeking. Stop sending periodic updates when seeking is stopped and
   resume on a subsequent start command.

## Development Workflow

Use this workflow for every request unless the user explicitly requests a different
process. Before starting any work, give the user a concise plan in advance,
regardless of how small or straightforward the request appears. The plan is a
communication requirement, not a separate approval gate for trivial work.

### Planning

- Before implementation, investigation, or read-only analysis begins, state your
  understanding of the user's intent, the intended scope and actions, and how the
  result will be verified. The plan must be specific enough for the user to catch
  a misunderstanding or wrong assumption before work starts.
- Send the plan before the first action. For small tasks the plan may be short,
  but it must still be explicit; do not replace it with a task checklist.

### Design approval

- For substantial features, structural refactors, or ambiguous behavior, inspect
  the relevant code first, then present a concise design proposal before editing
  implementation code. Wait for the user's approval unless the design is already
  approved in the conversation.
- Include intended behavior and concrete acceptance examples, relevant edge
  cases, proposed ownership and interfaces, key assumptions, the main alternative
  and tradeoff, and how correctness will be verified. Identify decisions that
  require user judgment; do not substitute a long task list for design reasoning.
- Treat the user's implementation suggestions as proposals to evaluate. Explain
  material problems and recommend a better approach before implementation.
- Small, clear fixes that preserve the existing design may proceed directly after
  the required plan has been communicated.
- When a design has consequential uncertainty, propose the smallest working
  end-to-end slice and an early review checkpoint as part of the design. Only
  pause at that checkpoint if it was agreed with the user.

### Autonomous implementation

- After design approval, carry the agreed scope through implementation,
  verification, review, and fixes. Manage stages internally; report progress
  without requesting approval at each stage. Approval continues across turns.
- Choose routine implementation details, follow existing conventions, and fix
  failures within scope without asking the user to supervise each step.
- Pause before a material departure from approved behavior or architecture,
  substantial scope expansion, a new production dependency, an unapproved public
  API compatibility break, or an unresolved product, permission, or data ownership
  decision with materially different outcomes. Explain the issue and recommend a
  concrete choice. Continue independent work that does not depend on the answer.
- A dependency, API change, or other decision explicitly included in the approved
  design does not need approval again. Production operations still follow the
  Execution Protocol below; design approval alone does not authorize them.
- Keep changes focused and reviewable. For long tasks, keep a concise task-specific
  execution note in the affected project's documentation with approved scope,
  decisions, progress, and verification evidence. Do not create process files for
  small tasks or include secrets or production PII in these notes.

### Verification and review

- Run the affected project's required checks and meaningful behavior tests.
  Verify acceptance examples and relevant failure paths; passing tests alone
  does not establish that the design or requirements are correct.
- For substantial code changes, perform a separate self-review pass after
  implementation and disclose that the review was self-review.
- Investigate findings, fix valid issues within scope, and rerun affected checks.
  Do not expand the task to address unrelated findings; report those separately.
- Hand back a concise summary of behavior changes, consequential decisions and
  code locations needing human attention, checks actually run and their results,
  deviations from the design, and remaining concerns or unverified behavior.
- After all work is complete, include in the final response an implementation
  structure overview listing affected files or modules and their responsibilities,
  followed by an explanation of the logic of each key function or code path
  changed, including inputs, outputs, control flow, and important failure handling.
  For documentation-only work, list the changed sections and the purpose of each
  rule instead.
- In the final summary, list every commit created during the task with its
  repository, short commit hash, commit subject, and number of files changed.
  Also report any remaining uncommitted task changes for the user's final
  review. If no commits were created, state that explicitly. Do not equate
  self-review or a local commit with human approval to merge, publish, or
  deploy.

## Version Control

- Do not use `git worktree` or create agent worktrees. Use a regular branch in the
  existing checkout when isolation is needed; normal Git branches are sufficient.
- For `clinic_admin_frontend`, work directly on `master`. Do not create a new
  branch unless the user explicitly requests one.
- Local commits are authorized during implementation of approved work and small,
  clear fixes. Commit when a coherent part of the functionality, milestone, or
  stage is complete; do not wait for approval at each commit. A user request to
  leave changes uncommitted overrides this default.
- Multiple commits per task are allowed and encouraged when the task contains
  separable changes. Each commit must do one thing: contain one focused, coherent,
  reviewable change. Do not combine unrelated fixes, features, or refactors in a
  single commit.
- A commit must not change more than 7 files. If a coherent change would exceed
  that limit, split it into sequential, independently reviewable commits by
  responsibility. Keep each implementation with its relevant tests and required
  documentation rather than separating them into artificial commits.
- Plan commit boundaries around those focused changes. Keep each change's
  implementation, related tests, and required documentation together. Do not
  split a change into commits that cannot stand on their own, create a commit for
  every internal step, or commit knowingly broken intermediate code just to mark
  a stage complete.
- Before each commit, review the intended diff and run checks appropriate to that
  milestone. Fix failures introduced by the change first. If required verification
  cannot run, report the limitation and leave that milestone uncommitted rather
  than implying that it passed. Complete project-required checks before handoff.
- Use the backend's established commit subject style: a simple lowercase English
  verb followed by a brief, concrete description of the change. Prefer verbs such
  as `add`, `remove`, `fix`, `modify`, `make`, or `update`. Use imperative wording,
  sentence case is not needed, and omit the trailing period. Do not add type/scope
  prefixes such as `feat:`, `fix(api):`, or `docs:`. Examples: `add service date
  reminder delivery`, `fix reminder timing and lease recovery`, and `modify compose
  config for message gateway`. Describe the change rather than the workflow;
  avoid generic subjects such as `finish stage 2`.
- Inspect staged and unstaged changes before starting and before committing.
  Stage only changes belonging to the current task; never include unrelated or
  pre-existing user changes without explicit authorization. If changes overlap
  and cannot be safely separated, leave them uncommitted and explain why.
- Preserve the user's staged and unstaged work; do not discard, revert, or stash
  it. Do not amend existing commits, rewrite history, push, or merge unless the
  user explicitly authorizes the action. Use follow-up commits for later fixes.
- This workspace contains separate Git repositories. Make commits in each
  affected repository and report their hashes separately; do not initialize a
  repository in the workspace root merely to create a checkpoint.

## Execution Protocol

- Read-only operations on the production server (`ssh server`) do not require
  prior approval. Before running any state-changing operation or file transfer,
  list the exact commands you intend to run and say which one you will run first;
  then wait for the user's go-ahead.
- This approval requirement does not apply to local executions. Local commands may be run without prior approval.
- For an approved server sequence, report the result of each step before starting the next one unless the user has approved the whole sequence up front.

## Image Staging

- Image tarballs are uploaded to `/tmp` on the server (for example `/tmp/clinic30.tar`, `/tmp/message-gateway.tar`).
- Load them with `podman load -i /tmp/<name>.tar`, confirm the image is present with `podman image exists`, and delete the tarball only after the image is verified.

## Go Service Layout

- `clinic-health-monitor` keeps production Go code in the flat `internal` package. The service entrypoint lives in `cmd/clinic-health-monitor/` and tests live in `tests/`. Do not create subpackages under `internal/`.

## Local Development

- Forgejo (`git.tryst.online/potato/<repo>`) is the workspace source of truth. `origin` and `forgejo` point there; plain `git pull` / `git push` use Forgejo by default. GitHub is configured as the `github` remote and is updated only manually: `./c.sh push-github code` publishes Forgejo-synced branches, and `./c.sh push-github package <b|f|m|all> [tag]` publishes built images to GHCR. `./c.sh pull|push|sync|status|remote-init` wrap the Forgejo-first git flow.
- `clinic-backend/scripts/dev.sh` is the integration point: it should start the gateway bundled stack and must not start a second NapCat.
- The gateway has its own `.env`; callers use the gateway URL and the relevant account's `client_token` from `accounts.json`. The account's `access_token` is the private NapCat token. There is no global gateway key.
- Keep `message-gateway/API.md` current when the gateway API changes.
- Keep `clinic-backend/API.md` current only for public backend endpoints; gateway calls are internal.
## Workspace Bootstrap

- Clone and refresh the project repositories with `./repos.sh`: `clone`
  (default, clones only missing repositories), `update` (fetch + fast-forward,
  skipping worktrees with local changes), `status`, and `install` (dependencies
  plus missing local config files). Pass repository names to limit any command.
- `install` never overwrites an existing `.env`, `runtime_settings.json`, or
  `accounts.json`. After a fresh install, `clinic-backend/.env` still needs real
  S3 and API credentials before `scripts/dev.sh` can start storage.
- Workspace configuration lives in `.env` (gitignored, `chmod 600`); copy
  `.env.example` to create it. It holds the `SERVER_*` connection values and the
  `S3_*` publishing values used by `b.sh`. Load it from scripts with
  `source ./env.sh && load_env`; `require_env` reports missing keys.
- `run.sh` starts the tmux development session and `a.sh` publishes images to
  the server; both assume the repositories above are present.

## Production Server (`ssh server`)

Two machine-local files in this workspace root are **not committed**:
`SERVER.md` (the production runbook) and `EXTRA.md` (additional workspace
workflow rules). They are gitignored; do not un-ignore them. Their committed
templates are `SERVER.example.md` and `EXTRA.example.md`.

- **Read both `SERVER.md` and `EXTRA.md` before any server work or before
  finishing a session.** `SERVER.md` holds the host layout, pods, containers,
  networks, exposed ports, deployment procedures, and known risks. `EXTRA.md`
  holds machine-local workflow requirements, including pushing commits to
  Forgejo and waiting for CI/CD to complete before the session ends.
- **If either file is missing, rebuild it from its example** before changing
  anything: for `SERVER.md`, connect with `ssh server`, run the discovery
  commands in `SERVER.example.md`, and write the findings to `SERVER.md`,
  replacing the placeholders with the real unit and container names; for
  `EXTRA.md`, copy `EXTRA.example.md` and fill in this machine's rules. Keep
  both to structural facts and workflow rules; never copy credentials, tokens,
  `.env` contents, database rows, staff names, or emails into them.
- Connection values come from the workspace `.env`: `SERVER_HOST`,
  `SERVER_PORT`, `SERVER_USER`, `SERVER_KEY`, and `SERVER_PASSPHRASE`. Read them
  through `env.sh`; never print, commit, or paste them elsewhere. The `server`
  alias in `~/.ssh/config` must target the same endpoint.
- The host runs rootless Podman with systemd user units; there is no Docker or
  `docker compose` there, so Compose-based instructions do not apply.
- Staff names and emails are production PII. Query them when needed; never copy
  them into docs, tests, fixtures, `SERVER.md`, or commits.
