# Clinic Workspace

Workspace root and bootstrap scripts for the BITNP Clinic project suite. This repository tracks only workspace-level configuration templates, documentation, and automation scripts; individual project repositories are cloned into subdirectories and kept out of git via [`.gitignore`](.gitignore).

## Repositories

Managed by [`repos.sh`](repos.sh):

| Directory | Role | Toolchain |
| --- | --- | --- |
| `clinic-backend` | Primary backend service | Go |
| `clinic_admin_frontend` | Admin and staff web frontend | pnpm |
| `clinic_dingtalk_frontend` | DingTalk frontend | pnpm |
| `clinic_guest_test_frontend` | Guest browser stress-test frontend (Vue 3, WebAssembly, WebGPU) | pnpm |
| `multimeter` | Hardware/system inspector companion to `clinic_guest_test_frontend` | Rust (Cargo) |
| `message-gateway` | Internal messaging gateway | Go |
| `clinic-health-monitor` | Monitors `clinic-backend` and `clinic_admin_frontend`, alerts via `message-gateway` | Go |
| `clinic_proxy_dingtalk` | DingTalk proxy service | .NET |

> Legacy directories (such as `clinic_django`, `clinic_dingtalk_ng`, `clinic_wechat`) are out of scope for active development.

## Prerequisites

- **Core**: `git`, `bash`
- **Project toolchains** (used by `./repos.sh install` and `clinic-backend`): `go`, `pnpm`, `cargo`, `docker`, and optionally `dotnet`
- **Local dev session** (`./run.sh`): `tmux`, `lazygit`, `pi`, `rainfrog`, `sudo`
- **Packaging & publishing** (`./a.sh`, `./b.sh`): `scp`, `gh`, `aws`

## Fast Local Workflow

Follow these steps to go from a fresh checkout to a running local Clinic stack:

1. **Verify required tools:**

   ```sh
   ./repos.sh check
   ```

   Install any `[missing]` required tools (`git`, `go`, `pnpm`, `cargo`, `docker`). Optional tools (`tmux`, `lazygit`, `scp`, etc.) are only needed for the scripts noted in the output.

2. **Clone repositories and install dependencies:**

   ```sh
   ./repos.sh clone
   ./repos.sh install
   ```

   `install` downloads Go modules, installs frontend packages, builds `multimeter`, and copies missing `.env`, `runtime_settings.json`, and `accounts.json` files from their `*.example.*` templates without overwriting existing ones.

3. **Configure credentials:**

   - **Workspace `.env`** (for server/S3 scripts):

     ```sh
     cp .env.example .env && chmod 600 .env
     ```

   - **Backend `.env`**: edit `clinic-backend/.env` and fill in your S3 and API credentials before starting local storage.

4. **Start the local stack:**

   - **Option A — All-in-one `tmux` session (recommended):**

     ```sh
     ./run.sh
     ```

     Launches `clinic-backend/scripts/dev.sh`, `clinic_admin_frontend`, `clinic_dingtalk_frontend`, `clinic_guest_test_frontend`, and `multimeter` (with `lazygit` splits), plus `pi` and `rainfrog` windows.

   - **Option B — Run services directly (without `tmux`):**

     ```sh
     cd clinic-backend && ./scripts/dev.sh
     ```

     `scripts/dev.sh` starts PostgreSQL (`5432`), Redis (`6379`), RustFS (`9000`, when S3 storage is local), fake CAS (`9999`), fake DingTalk (`9998`), `message-gateway` (`8081` with fake NapCat), and `clinic-backend` (`8080`). Then start whichever frontends you need in separate terminals (`pnpm dev` in `clinic_admin_frontend`, `clinic_dingtalk_frontend`, or `clinic_guest_test_frontend`).

## `repos.sh` Guide

[`repos.sh`](repos.sh) manages all 8 workspace repositories from one place:

```sh
./repos.sh <command> [repository...]
```

### Commands

| Command | Behavior | Example |
| --- | --- | --- |
| `check` | Checks required and optional tools in `PATH`; exits non-zero only if a required tool is missing | `./repos.sh check` |
| `clone` | Clones any missing repositories from Forgejo (default command if omitted) | `./repos.sh clone` |
| `install` | Installs dependencies (`go mod download`, `pnpm install`, `cargo build --locked`, `dotnet restore` + submodules) and creates missing local config files | `./repos.sh install` |
| `remote-init` | Makes Forgejo the `origin`/`forgejo` remote and adds GitHub as the `github` remote for every repository | `./repos.sh remote-init` |
| `pull` (alias `update`) | Fetches and fast-forwards (`--ff-only`) clean worktrees from Forgejo; skips repositories with local changes or diverged branches | `./repos.sh pull` |
| `push` | Pushes the current branch to Forgejo for clean worktrees | `./repos.sh push` |
| `sync` | Runs fast-forward pull on clean worktrees, then pushes local commits to Forgejo | `./repos.sh sync` |
| `push-github` (`github-push`) | Pushes branches that are already synced to Forgejo out to GitHub; `--dry-run` prints the plan | `./repos.sh github-push --dry-run` |
| `status` | Prints current branch, ahead/behind counts against Forgejo, and dirty-file count | `./repos.sh status` |

### Common Patterns

- **Target specific repositories:** pass one or more directory names after any command:

  ```sh
  ./repos.sh check clinic-backend message-gateway
  ./repos.sh install clinic_admin_frontend
  ./repos.sh update clinic-backend
  ```

- **Forgejo is the source of truth:** `origin` (and the `forgejo` alias) point at `https://git.tryst.online/potato/<repo>.git`, so plain `git pull` / `git push` already use Forgejo. GitHub is configured as the `github` remote and is only updated explicitly with `./c.sh push-github code`.
- **Refresh `status` accurately:** `status` compares against locally cached remote refs, so run `./repos.sh pull` (or `./c.sh pull`) first for an up-to-date view.
- **Override workspace path:** set `CLINIC_ROOT=/path/to/workspace` if invoking `repos.sh` for another directory.
- **Safe re-runs:** `clone` skips existing repos, `update` never discards local commits or uncommitted edits, and `install` never overwrites existing `.env`, `runtime_settings.json`, or `accounts.json` files.

## Other Workspace Scripts

### [`run.sh`](run.sh)

Creates or attaches to the `clinic` `tmux` session with windows for `pi`, `backend` (`./scripts/dev.sh`), `admin` (`pnpm dev`), `dingtalk` (`pnpm dev`), `guest-test` (`pnpm dev`), `multimeter` (`sudo ./multimeter`), and `rainfrog`, pairing each project window with a `lazygit` split. Requires `multimeter` to be built first.

### [`c.sh`](c.sh)

Workspace operations: local dev stack, Forgejo-first git operations, manual GitHub publishing, and production promotion to the BITNP server.

```sh
./c.sh up [--role staff|admin|superadmin|user]   # start clinic-dev stack
./c.sh sync [repository...]                      # pull + push via Forgejo
./c.sh pull [repository...]                      # fast-forward pull via Forgejo
./c.sh push [repository...]                      # push current branch via Forgejo
./c.sh remote-init [repository...]               # set origin -> Forgejo, github -> GitHub
./c.sh push-github code [--dry-run] [repository...]   # publish synced code to GitHub
./c.sh push-github package [--dry-run] <b|f|m|all> [tag]  # publish built images to GHCR
./c.sh [--dry-run] [--no-restart] <b|f|m|all> [tag]   # promote Forgejo images to BITNP production
```

Day-to-day work stays on Forgejo: agents commit and push to `origin` (Forgejo). When changes are verified, publish them to GitHub manually with `./c.sh push-github code`, optionally publish the Forgejo-built container images with `./c.sh push-github package <flags> [tag]` (pushes `ghcr.io/bitnp/<repo>:latest` and `:<tag>`), then promote to BITNP production with `./c.sh <flags> [tag]`.

`push-github code` refuses to push unless `HEAD` already matches the Forgejo branch and the worktree is clean. `push-github package` requires existing podman auth for `ghcr.io` in `REGISTRY_AUTH_FILE`.

### [`a.sh`](a.sh)

Pulls container images, saves them to tarballs (`clinic30.tar` / `message-gateway.tar`), and uploads them via `scp` to `/tmp/` on `SERVER_HOST`:

```sh
./a.sh <b|f|r|o|m>
# b: clinic-backend, f: clinic_admin_frontend, r: redis, o: clinic-health-monitor, m: message-gateway
# Example: ./a.sh bf
```

### [`b.sh`](b.sh)

Downloads the latest `Potato-Yao/multimeter` GitHub release, ensures [`dxcompiler.dll`](dxcompiler.dll) is present in `s3://$S3_BUCKET/dxcompiler/dxcompiler.dll`, publishes versioned and `latest` binaries to `S3_ENDPOINT`, and optionally mirrors `latest` to `S3_LOCAL_ENDPOINT` using credentials from `clinic-backend/.env`.

### [`env.sh`](env.sh)

Shared helper sourced by workspace scripts (`source ./env.sh && load_env`) to load `.env` literally without `eval` and validate required variables with `require_env`.

## Production Server Runbook

The production host runs rootless Podman with systemd user units (no Docker or Compose). Machine-local infrastructure details live in `SERVER.md` (gitignored). To bootstrap `SERVER.md` on a new machine, follow the read-only discovery commands in [`SERVER.example.md`](SERVER.example.md). Never commit credentials, tokens, `.env` files, or PII.

## Repository Tracking

[`.gitignore`](.gitignore) ignores all files by default (`/*`) and explicitly un-ignores tracked workspace files. If you add a new root-level file that should be tracked, un-ignore it in [`.gitignore`](.gitignore).
