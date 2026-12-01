# Clinic Workspace

Workspace root and bootstrap scripts for the BITNP Clinic project suite. This repository tracks only workspace-level configuration templates, documentation, and automation scripts; individual project repositories are cloned into subdirectories and kept out of git via [`.gitignore`](.gitignore).

## Repositories

Managed by [`repos.sh`](repos.sh):

| Directory | Role | Toolchain |
| --- | --- | --- |
| `clinic-backend` | Primary backend service | Go |
| `clinic_admin_frontend` | Admin and staff web frontend | pnpm |
| `clinic_dingtalk_frontend` | DingTalk frontend | npm |
| `clinic_guest_test_frontend` | Guest browser stress-test frontend (Vue 3, WebAssembly, WebGPU) | npm |
| `multimeter` | Hardware/system inspector companion to `clinic_guest_test_frontend` | Rust (Cargo) |
| `message-gateway` | Internal messaging gateway | Go |
| `clinic-health-monitor` | Monitors `clinic-backend` and `clinic_admin_frontend`, alerts via `message-gateway` | Go |
| `clinic_proxy_dingtalk` | DingTalk proxy service | .NET |

> Legacy directories (such as `clinic_django`, `clinic_dingtalk_ng`, `clinic_wechat`) are out of scope for active development.

## Prerequisites

- **Core**: `git`, `bash`
- **Project toolchains** (used by `./repos.sh install`): `go`, `pnpm`, `npm`, `cargo`, and optionally `dotnet`
- **Local dev session** (`./run.sh`): `tmux`, `lazygit`, `pi`, `rainfrog`, `sudo`
- **Packaging & publishing** (`./a.sh`, `./b.sh`): `docker`, `scp`, `gh`, `aws`

## Quick Start

1. **Clone all repositories:**

   ```sh
   ./repos.sh clone
   ```

2. **Install dependencies and initialize local config files:**

   ```sh
   ./repos.sh install
   ```

   This downloads Go modules, installs frontend dependencies, builds `multimeter`, restores `clinic_proxy_dingtalk`, and copies missing `.env`, `runtime_settings.json`, and `accounts.json` files from their `*.example.*` templates without overwriting existing ones.

   > Note: After a fresh install, populate `clinic-backend/.env` with valid S3 and API credentials before starting backend storage via `clinic-backend/scripts/dev.sh`.

3. **Configure workspace environment:**

   ```sh
   cp .env.example .env && chmod 600 .env
   ```

   Edit `.env` with your `SERVER_*` SSH settings (used by [`a.sh`](a.sh)) and `S3_*` settings (used by [`b.sh`](b.sh)).

4. **Launch the local development session:**

   ```sh
   ./run.sh
   ```

## Workspace Scripts

### [`repos.sh`](repos.sh)

Manage the workspace repositories (optionally pass one or more repository names to target a subset):

- `./repos.sh clone [repo...]` — clone missing repositories (default command)
- `./repos.sh update [repo...]` — fetch and fast-forward clean worktrees
- `./repos.sh status [repo...]` — show branch, ahead/behind counts, and dirty-file counts
- `./repos.sh install [repo...]` — install dependencies and create missing local config files
- `./repos.sh check [repo...]` — check required and optional workspace tools

### [`run.sh`](run.sh)

Creates or attaches to the `clinic` `tmux` session with windows for `pi`, `backend` (`./scripts/dev.sh`), `admin` (`pnpm dev`), `dingtalk` (`pnpm dev`), `guest-test` (`pnpm dev`), `multimeter` (`sudo ./multimeter`), and `rainfrog`, pairing each project window with a `lazygit` split. Requires `multimeter` to be built first.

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
