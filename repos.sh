#!/usr/bin/env bash
# Clone, update, and prepare the clinic project repositories in this workspace.
# Run ./repos.sh --help for the command list.
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
root=${CLINIC_ROOT:-$root}

# Forgejo is the source of truth; the GitHub URL in each spec is a manual
# publish target (`github` remote).
forgejo_base=${FORGEJO_BASE_URL:-https://git.tryst.online}
forgejo_owner=${FORGEJO_OWNER:-potato}

# name|github-url. Keep this list in sync with the agent documentation.
repos=(
  "clinic_admin_frontend|https://github.com/BITNP/clinic_admin_frontend.git"
  "clinic-backend|https://github.com/BITNP/clinic-backend.git"
  "clinic_dingtalk_frontend|https://github.com/BITNP/clinic_dingtalk_frontend.git"
  "clinic_guest_test_frontend|https://github.com/BITNP/clinic_guest_test_frontend.git"
  "clinic-health-monitor|https://github.com/BITNP/clinic-health-monitor.git"
  "clinic_proxy_dingtalk|https://github.com/BITNP/clinic_proxy_dingtalk.git"
  "message-gateway|https://github.com/BITNP/message-gateway.git"
  "multimeter|https://github.com/Potato-Yao/multimeter.git"
)

forgejo_url() {
  printf '%s/%s/%s.git\n' "${forgejo_base%/}" "$forgejo_owner" "$1"
}

die() {
  printf '%s\n' "$*" >&2
  exit 1
}

info() {
  printf '%s\n' "$*"
}

is_git_repo() {
  git -C "$1" rev-parse --git-dir >/dev/null 2>&1
}

repo_dir() {
  if [[ $1 == clinic30 ]]; then
    printf '%s\n' "$root"
  else
    printf '%s\n' "$root/$1"
  fi
}

usage() {
  cat <<'EOF'
Usage: repos.sh <command> [repository...]

Commands:
  clone         Clone missing repositories from Forgejo (default)
  pull|update   Fetch and fast-forward from Forgejo; skip dirty worktrees
  push          Push current branch to Forgejo; skip dirty worktrees
  sync          Pull from and push clean repositories to Forgejo
  remote-init   Set origin -> Forgejo and add github -> GitHub for each repo
  github-push   Push Forgejo-synced branches to GitHub (--dry-run supported)
  status        Show branch, ahead/behind (vs Forgejo), and dirty-file count
  install       Install dependencies and create missing local config files
  check         Check required and optional workspace tools

Repositories:
  clinic30 (workspace root; included in update/sync/status/push/remote-init/github-push)
  clinic_admin_frontend      clinic-backend
  clinic_dingtalk_frontend   clinic_guest_test_frontend
  clinic-health-monitor      clinic_proxy_dingtalk
  message-gateway            multimeter

Environment:
  CLINIC_ROOT        Workspace root (default: this script's directory)
  FORGEJO_BASE_URL   Forgejo base URL (default: https://git.tryst.online)
  FORGEJO_OWNER      Forgejo owner namespace (default: potato)

`status` compares against the last fetched refs; run `pull` first for a
current view. `pull` never discards local commits or uncommitted changes.
`install` uses pnpm for all frontend repositories.
EOF
}

ensure_remotes() {
  local name=$1 dir=$2 github=$3 furl branch
  furl=$(forgejo_url "$name")
  git -C "$dir" config remote.origin.url "$furl"
  if git -C "$dir" config --get-all remote.origin.pushurl >/dev/null 2>&1; then
    git -C "$dir" config --unset-all remote.origin.pushurl
  fi
  if git -C "$dir" remote get-url forgejo >/dev/null 2>&1; then
    git -C "$dir" remote set-url forgejo "$furl"
  else
    git -C "$dir" remote add forgejo "$furl"
  fi
  if git -C "$dir" remote get-url github >/dev/null 2>&1; then
    git -C "$dir" remote set-url github "$github"
  else
    git -C "$dir" remote add github "$github"
  fi
  branch=$(git -C "$dir" symbolic-ref --short HEAD 2>/dev/null || true)
  if [[ -n $branch ]]; then
    git -C "$dir" config "branch.$branch.remote" origin
    git -C "$dir" config "branch.$branch.merge" "refs/heads/$branch"
  fi
}

remote_init_repos() {
  local spec name dir github status=0
  for spec in "${targets[@]}"; do
    name=${spec%%|*}
    github=${spec#*|}
    dir=$(repo_dir "$name")
    if ! is_git_repo "$dir"; then
      printf '%s: missing or not a git repository (run ./repos.sh clone %s)\n' \
        "$name" "$name" >&2
      status=1
      continue
    fi
    ensure_remotes "$name" "$dir" "$github"
    info "$name: origin/forgejo -> $(forgejo_url "$name"), github -> $github"
  done
  return "$status"
}

copy_example() {
  local dir=$1 example=$2 target=$3 name
  name=$(basename "$dir")
  if [[ ! -f $dir/$example ]]; then
    info "  $name: no $example, skipped"
    return 0
  fi
  if [[ -e $dir/$target ]]; then
    info "  $name: $target exists, kept"
    return 0
  fi
  cp -- "$dir/$example" "$dir/$target"
  info "  $name: created $target from $example"
}

clone_repos() {
  local spec name url dir status=0
  for spec in "${targets[@]}"; do
    name=${spec%%|*}
    url=${spec#*|}
    dir=$(repo_dir "$name")
    if [[ -e $dir ]]; then
      if is_git_repo "$dir"; then
        info "$name: already present, skipped"
      else
        printf '%s: %s exists and is not a git repository\n' "$name" "$dir" >&2
        status=1
      fi
      continue
    fi
    info "$name: cloning $(forgejo_url "$name")"
    if ! git clone --quiet "$(forgejo_url "$name")" "$dir"; then
      printf '%s: clone from Forgejo failed\n' "$name" >&2
      status=1
      continue
    fi
    ensure_remotes "$name" "$dir" "$url"
    info "$name: remotes set (origin/forgejo: Forgejo, github: $url)"
  done
  return "$status"
}

update_repos() {
  local spec name dir github upstream before after status=0
  for spec in "${targets[@]}"; do
    name=${spec%%|*}
    github=${spec#*|}
    dir=$(repo_dir "$name")
    if ! is_git_repo "$dir"; then
      printf '%s: missing or not a git repository (run ./repos.sh clone %s)\n' \
        "$name" "$name" >&2
      status=1
      continue
    fi
    ensure_remotes "$name" "$dir" "$github"
    if ! upstream=$(git -C "$dir" rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null); then
      info "$name: no upstream branch, skipped"
      continue
    fi
    if [[ -n $(git -C "$dir" status --porcelain --untracked-files=no) ]]; then
      info "$name: uncommitted changes, skipped:"
      git -C "$dir" status --short --untracked-files=no | sed 's/^/    /'
      continue
    fi
    before=$(git -C "$dir" rev-parse HEAD)
    if ! git -C "$dir" fetch --quiet --prune; then
      printf '%s: fetch failed\n' "$name" >&2
      status=1
      continue
    fi
    if ! git -C "$dir" merge --quiet --ff-only '@{u}' 2>/dev/null; then
      printf '%s: diverged from %s, left untouched\n' "$name" "$upstream" >&2
      status=1
      continue
    fi
    after=$(git -C "$dir" rev-parse HEAD)
    if [[ $before == "$after" ]]; then
      info "$name: up to date ($upstream)"
    else
      info "$name: updated ${before:0:7}..${after:0:7} ($upstream)"
    fi
  done
  [[ $status -eq 0 ]] || printf 'Some repositories need attention (see above).\n' >&2
  return "$status"
}

sync_repos() {
  local spec name dir github upstream before after ahead status=0
  for spec in "${targets[@]}"; do
    name=${spec%%|*}
    github=${spec#*|}
    dir=$(repo_dir "$name")
    if ! is_git_repo "$dir"; then
      printf '%s: missing or not a git repository (run ./repos.sh clone %s)\n' \
        "$name" "$name" >&2
      status=1
      continue
    fi
    ensure_remotes "$name" "$dir" "$github"
    if ! upstream=$(git -C "$dir" rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null); then
      info "$name: no upstream branch, skipped"
      continue
    fi
    if [[ -n $(git -C "$dir" status --porcelain --untracked-files=no) ]]; then
      info "$name: uncommitted changes, skipped:"
      git -C "$dir" status --short --untracked-files=no | sed 's/^/    /'
      continue
    fi
    before=$(git -C "$dir" rev-parse HEAD)
    if ! git -C "$dir" fetch --quiet --prune; then
      printf '%s: fetch failed\n' "$name" >&2
      status=1
      continue
    fi
    if ! git -C "$dir" merge --quiet --ff-only '@{u}' 2>/dev/null; then
      printf '%s: diverged from %s, left untouched\n' "$name" "$upstream" >&2
      status=1
      continue
    fi
    after=$(git -C "$dir" rev-parse HEAD)
    if [[ $before != "$after" ]]; then
      info "$name: pulled ${before:0:7}..${after:0:7} ($upstream)"
    fi

    ahead=$(git -C "$dir" rev-list --count '@{u}..HEAD')
    if ((ahead > 0)); then
      if git -C "$dir" push --quiet; then
        info "$name: pushed $ahead commit(s) to $upstream"
      else
        printf '%s: push to %s failed\n' "$name" "$upstream" >&2
        status=1
        continue
      fi
    elif [[ $before == "$after" ]]; then
      info "$name: up to date ($upstream)"
    fi
  done
  [[ $status -eq 0 ]] || printf 'Some repositories need attention (see above).\n' >&2
  return "$status"
}

push_repos() {
  local spec name dir github branch upstream ahead behind status=0
  for spec in "${targets[@]}"; do
    name=${spec%%|*}
    github=${spec#*|}
    dir=$(repo_dir "$name")
    if ! is_git_repo "$dir"; then
      printf '%s: missing or not a git repository (run ./repos.sh clone %s)\n' \
        "$name" "$name" >&2
      status=1
      continue
    fi
    ensure_remotes "$name" "$dir" "$github"
    if [[ -n $(git -C "$dir" status --porcelain --untracked-files=no) ]]; then
      info "$name: uncommitted changes, skipped:"
      git -C "$dir" status --short --untracked-files=no | sed 's/^/    /'
      continue
    fi
    if ! branch=$(git -C "$dir" symbolic-ref --short HEAD 2>/dev/null); then
      printf '%s: detached HEAD, skipped\n' "$name" >&2
      status=1
      continue
    fi
    if ! git -C "$dir" fetch --quiet --prune; then
      printf '%s: fetch from Forgejo failed\n' "$name" >&2
      status=1
      continue
    fi
    if ! upstream=$(git -C "$dir" rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null) ||
      ! git -C "$dir" rev-parse --verify --quiet '@{u}' >/dev/null; then
      if git -C "$dir" push --quiet --set-upstream origin "HEAD:refs/heads/$branch"; then
        info "$name: pushed $branch to Forgejo (new remote branch)"
      else
        printf '%s: push to Forgejo/%s failed\n' "$name" "$branch" >&2
        status=1
      fi
      continue
    fi
    ahead=$(git -C "$dir" rev-list --count '@{u}..HEAD')
    behind=$(git -C "$dir" rev-list --count 'HEAD..@{u}')
    if ((behind > 0 && ahead > 0)); then
      printf '%s: diverged from %s, left untouched\n' "$name" "$upstream" >&2
      status=1
    elif ((behind > 0)); then
      printf '%s: behind %s, pull first\n' "$name" "$upstream" >&2
      status=1
    elif ((ahead > 0)); then
      if git -C "$dir" push --quiet; then
        info "$name: pushed $ahead commit(s) to $upstream"
      else
        printf '%s: push to %s failed\n' "$name" "$upstream" >&2
        status=1
      fi
    else
      info "$name: up to date ($upstream)"
    fi
  done
  [[ $status -eq 0 ]] || printf 'Some repositories need attention (see above).\n' >&2
  return "$status"
}

github_push_repos() {
  local spec name dir github branch head forgejo_ref dry_run=${GITHUB_PUSH_DRY_RUN:-0} status=0
  for spec in "${targets[@]}"; do
    name=${spec%%|*}
    github=${spec#*|}
    dir=$(repo_dir "$name")
    if ! is_git_repo "$dir"; then
      printf '%s: missing or not a git repository (run ./repos.sh clone %s)\n' \
        "$name" "$name" >&2
      status=1
      continue
    fi
    ensure_remotes "$name" "$dir" "$github"
    if [[ -n $(git -C "$dir" status --porcelain --untracked-files=no) ]]; then
      info "$name: uncommitted changes, skipped:"
      git -C "$dir" status --short --untracked-files=no | sed 's/^/    /'
      continue
    fi
    if ! branch=$(git -C "$dir" symbolic-ref --short HEAD 2>/dev/null); then
      printf '%s: detached HEAD, skipped\n' "$name" >&2
      status=1
      continue
    fi
    head=$(git -C "$dir" rev-parse HEAD)
    if ! git -C "$dir" fetch --quiet origin "$branch"; then
      printf '%s: fetch from Forgejo failed\n' "$name" >&2
      status=1
      continue
    fi
    forgejo_ref=$(git -C "$dir" rev-parse --verify "refs/remotes/origin/$branch" 2>/dev/null || true)
    if [[ -z $forgejo_ref ]]; then
      printf '%s: branch %s does not exist on Forgejo\n' "$name" "$branch" >&2
      status=1
      continue
    fi
    if [[ $forgejo_ref != "$head" ]]; then
      printf '%s: HEAD %s is not pushed to Forgejo origin/%s (%s); run ./repos.sh sync first\n' \
        "$name" "${head:0:7}" "$branch" "${forgejo_ref:0:7}" >&2
      status=1
      continue
    fi
    if ((dry_run)); then
      info "$name: [dry-run] would push ${head:0:7} ($branch) to github ($github)"
      continue
    fi
    if git -C "$dir" push --quiet github "HEAD:refs/heads/$branch"; then
      info "$name: pushed ${head:0:7} ($branch) to github"
    else
      printf '%s: push to github/%s failed\n' "$name" "$branch" >&2
      status=1
    fi
  done
  [[ $status -eq 0 ]] || printf 'Some repositories need attention (see above).\n' >&2
  return "$status"
}

status_repos() {
  local spec name dir branch upstream counts ahead behind dirty
  for spec in "${targets[@]}"; do
    name=${spec%%|*}
    dir=$(repo_dir "$name")
    if [[ ! -d $dir ]]; then
      printf '%-28s missing\n' "$name"
      continue
    fi
    if ! is_git_repo "$dir"; then
      printf '%-28s not a git repository\n' "$name"
      continue
    fi
    branch=$(git -C "$dir" rev-parse --abbrev-ref HEAD)
    dirty=$(git -C "$dir" status --porcelain | wc -l | tr -d ' ')
    if upstream=$(git -C "$dir" rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null); then
      counts=$(git -C "$dir" rev-list --left-right --count "HEAD...$upstream")
      ahead=${counts%%[[:space:]]*}
      behind=${counts##*[[:space:]]}
      printf '%-28s %-8s ahead %-3s behind %-3s dirty %s\n' \
        "$name" "$branch" "$ahead" "$behind" "$dirty"
    else
      printf '%-28s %-8s no upstream, dirty %s\n' "$name" "$branch" "$dirty"
    fi
  done
}

install_repos() {
  local spec name dir status=0
  for spec in "${targets[@]}"; do
    name=${spec%%|*}
    dir=$(repo_dir "$name")
    if ! is_git_repo "$dir"; then
      printf '%s: missing clone, run ./repos.sh clone %s\n' "$name" "$name" >&2
      status=1
      continue
    fi
    case $name in
      clinic-backend|clinic-health-monitor|message-gateway)
        if ! command -v go >/dev/null; then
          printf '%s: go is required\n' "$name" >&2
          status=1
          continue
        fi
        info "$name: go mod download"
        if ! (cd "$dir" && go mod download); then
          status=1
          continue
        fi
        case $name in
          clinic-backend)
            copy_example "$dir" .env.example .env
            copy_example "$dir" runtime_settings.example.json runtime_settings.json
            ;;
          clinic-health-monitor)
            copy_example "$dir" .env.example .env
            ;;
          message-gateway)
            copy_example "$dir" .env.example .env
            copy_example "$dir" accounts.example.json accounts.json
            if [[ -f $dir/accounts.json ]]; then
              chmod 600 "$dir/accounts.json"
            fi
            ;;
        esac
        ;;
      clinic_admin_frontend|clinic_dingtalk_frontend|clinic_guest_test_frontend)
        if ! command -v pnpm >/dev/null; then
          printf '%s: pnpm is required\n' "$name" >&2
          status=1
          continue
        fi
        info "$name: pnpm install --frozen-lockfile"
        if ! (cd "$dir" && pnpm install --frozen-lockfile); then
          status=1
          continue
        fi
        ;;
      multimeter)
        if ! command -v cargo >/dev/null; then
          printf '%s: cargo is required\n' "$name" >&2
          status=1
          continue
        fi
        info "$name: cargo build --locked"
        if ! (cd "$dir" && cargo build --locked); then
          status=1
          continue
        fi
        ;;
      clinic_proxy_dingtalk)
        if command -v dotnet >/dev/null; then
          info "$name: dotnet restore"
          if ! (cd "$dir" && dotnet restore); then
            status=1
            continue
          fi
        else
          printf '%s: dotnet not found, restore skipped\n' "$name" >&2
        fi
        if [[ -f $dir/.gitmodules ]]; then
          info "$name: git submodule update --init --recursive"
          if ! err=$(GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND='ssh -o BatchMode=yes' \
            git -C "$dir" submodule update --init --recursive --quiet 2>&1); then
            printf '%s: submodules not initialized\n' "$name" >&2
            printf '  reason: %s\n' "$(printf '%s\n' "$err" | tail -n 1)" >&2
            printf '  retry with: git -C %s submodule update --init --recursive\n' \
              "$dir" >&2
          fi
        fi
        ;;
    esac
  done
  return "$status"
}

check_tool() {
  local kind=$1 cmd=$2 purpose=$3 path
  if path=$(command -v "$cmd" 2>/dev/null); then
    printf '  [ok]      %-10s %s (%s)\n' "$cmd" "$path" "$purpose"
    return 0
  fi
  printf '  [missing] %-10s %s\n' "$cmd" "$purpose"
  [[ $kind == required ]] && return 1
  return 0
}

check_repos() {
  local spec name status=0
  local need_go=0 need_pnpm=0 need_cargo=0 need_docker=0 need_dotnet=0

  for spec in "${targets[@]}"; do
    name=${spec%%|*}
    case $name in
      clinic-backend) need_go=1; need_docker=1 ;;
      clinic-health-monitor|message-gateway) need_go=1 ;;
      clinic_admin_frontend|clinic_dingtalk_frontend|clinic_guest_test_frontend) need_pnpm=1 ;;
      multimeter) need_cargo=1 ;;
      clinic_proxy_dingtalk) need_dotnet=1 ;;
    esac
  done

  info "Required tools:"
  check_tool required git "repository management" || status=1
  ((need_go)) && { check_tool required go "clinic-backend, clinic-health-monitor, message-gateway" || status=1; }
  ((need_pnpm)) && { check_tool required pnpm "clinic_admin_frontend, clinic_dingtalk_frontend, clinic_guest_test_frontend" || status=1; }
  ((need_cargo)) && { check_tool required cargo "multimeter (Rust)" || status=1; }
  ((need_docker)) && { check_tool required docker "clinic-backend local containers, a.sh image packaging" || status=1; }

  if ((need_dotnet || ${#wanted[@]} == 0)); then
    info "Optional tools:"
    ((need_dotnet)) && check_tool optional dotnet "clinic_proxy_dingtalk restore"
    if ((${#wanted[@]} == 0)); then
      check_tool optional tmux "run.sh dev session"
      check_tool optional lazygit "run.sh git panes"
      check_tool optional pi "run.sh pi window"
      check_tool optional rainfrog "run.sh database window"
      check_tool optional scp "a.sh server upload"
      check_tool optional gh "b.sh release download"
      check_tool optional aws "b.sh S3 publishing"
    fi
  fi

  return "$status"
}

command=${1:-clone}
if (($# > 0)); then
  shift
fi
case $command in
  clone|update|pull|sync|push|remote-init|github-push|status|install|check) ;;
  -h|--help|help)
    usage
    exit 0
    ;;
  *)
    usage >&2
    exit 2
    ;;
esac

if [[ $command == github-push ]]; then
  filtered=()
  for arg in "$@"; do
    case $arg in
      --dry-run) export GITHUB_PUSH_DRY_RUN=1 ;;
      -h|--help)
        usage
        exit 0
        ;;
      -*) die "Unknown option: $arg" ;;
      *) filtered+=("$arg") ;;
    esac
  done
  set -- ${filtered[@]+"${filtered[@]}"}
fi

wanted=("$@")
candidate_repos=("${repos[@]}")
case $command in
  update|pull|sync|push|remote-init|github-push|status)
    candidate_repos=("clinic30|https://github.com/BITNP/clinic30.git" "${repos[@]}")
    ;;
esac

targets=()
for spec in "${candidate_repos[@]}"; do
  name=${spec%%|*}
  if ((${#wanted[@]} == 0)); then
    targets+=("$spec")
    continue
  fi
  for wanted_name in "${wanted[@]}"; do
    if [[ $name == "$wanted_name" ]]; then
      targets+=("$spec")
      break
    fi
  done
done

for wanted_name in "${wanted[@]}"; do
  found=0
  for spec in "${candidate_repos[@]}"; do
    if [[ ${spec%%|*} == "$wanted_name" ]]; then
      found=1
      break
    fi
  done
  if ((!found)); then
    die "Unknown repository: $wanted_name (see ./repos.sh --help)"
  fi
done

rc=0
case $command in
  clone) clone_repos || rc=$? ;;
  update|pull) update_repos || rc=$? ;;
  sync) sync_repos || rc=$? ;;
  push) push_repos || rc=$? ;;
  remote-init) remote_init_repos || rc=$? ;;
  github-push) github_push_repos || rc=$? ;;
  status) status_repos ;;
  install) install_repos || rc=$? ;;
  check) check_repos || rc=$? ;;
esac
exit "$rc"
