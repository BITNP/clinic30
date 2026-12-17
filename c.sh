#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=env.sh
source "$script_dir/env.sh"

REGISTRY_HOST="${FORGEJO_REGISTRY:-git.tryst.online}"
REGISTRY_OWNER="${FORGEJO_OWNER:-potato}"
CLINIC_DEV_STACK="${CLINIC_DEV_STACK:-$HOME/stacks/clinic-dev}"
export REGISTRY_AUTH_FILE="${REGISTRY_AUTH_FILE:-$HOME/.config/containers/auth.json}"

usage() {
  cat >&2 <<EOF
Usage:
  $0 up [--role staff|admin|superadmin|user]  Start all clinic-dev containers (default role: admin)
  $0 sync [repository...]                     Pull and push clinic30 + sub-repos (GitHub + Forgejo)
  $0 [--dry-run] [--no-restart] <b|f|m|all> [tag]
                                           Promote verified Forgejo image(s) to BITNP production

Service flags:
  b    clinic-backend           (${REGISTRY_HOST}/${REGISTRY_OWNER}/clinic-backend:<tag>)
  f    clinic_admin_frontend    (${REGISTRY_HOST}/${REGISTRY_OWNER}/clinic_admin_frontend:<tag>)
  m    message-gateway          (${REGISTRY_HOST}/${REGISTRY_OWNER}/message-gateway:<tag>)
  all  shorthand for bfm

Options:
  --dry-run     Print promotion plan and verify source images without touching BITNP server
  --no-restart  Tag :prev and load images on BITNP server without restarting units
  -h, --help    Show this help

Examples:
  $0 up               # start all clinic-dev containers (fake-cas role: admin)
  $0 up superadmin    # start/switch clinic-dev fake-cas role to superadmin
  $0 up --role staff  # start/switch clinic-dev fake-cas role to staff (alias: user)
  $0 bf               # promote :dev backend and frontend to BITNP production
  $0 all              # promote :dev backend, frontend, and message-gateway to BITNP
  $0 b cd8ec12        # promote a specific tested commit SHA for backend
  $0 --dry-run all    # preview promoting all services
EOF
}

if (($# >= 1)) && [[ "$1" == "sync" ]]; then
  shift
  exec "$script_dir/repos.sh" sync "$@"
fi

if (($# >= 1)) && [[ "$1" == "up" ]]; then
  shift
  cas_role="${CAS_ROLE:-admin}"
  while (($# > 0)); do
    case "$1" in
      --role)
        if (($# < 2)); then
          echo "[c.sh] Missing value for --role" >&2
          usage
          exit 1
        fi
        cas_role="$2"
        shift
        ;;
      --role=*)
        cas_role="${1#*=}"
        ;;
      -h | --help)
        usage
        exit 0
        ;;
      staff | admin | superadmin | user)
        cas_role="$1"
        ;;
      *)
        echo "[c.sh] Unknown argument for up: $1 (choose staff|admin|superadmin|user)" >&2
        usage
        exit 1
        ;;
    esac
    shift
  done

  if [[ "$cas_role" == "user" ]]; then
    echo "[c.sh] Mapping role 'user' -> 'staff'"
    cas_role="staff"
  fi
  case "$cas_role" in
    staff | admin | superadmin) ;;
    *)
      echo "[c.sh] Invalid role: $cas_role (choose staff, admin, superadmin, or user)" >&2
      exit 1
      ;;
  esac

  if [[ ! -f "$CLINIC_DEV_STACK/compose.yml" ]]; then
    echo "[c.sh] Missing $CLINIC_DEV_STACK/compose.yml" >&2
    exit 1
  fi
  echo "[c.sh] Starting all clinic-dev containers (fake-cas role: $cas_role)..."
  (
    cd "$CLINIC_DEV_STACK"
    export CAS_ROLE="$cas_role"
    podman-compose -f compose.yml up -d db redis rustfs napcat fake-dingtalk
    podman-compose -f compose.yml up -d --no-deps --force-recreate fake-cas
    for _ in $(seq 1 30); do
      if curl -fsS http://127.0.0.1:9000/health/ready >/dev/null 2>&1; then
        break
      fi
      sleep 1
    done
    podman-compose -f compose.yml up -d message-gateway backend admin-frontend
  )
  sleep 1
  echo "[c.sh] fake-cas: $(podman logs --tail 1 clinic-dev_fake-cas_1 2>&1 || true)"
  echo "[c.sh] Waiting for clinic-dev app health checks..."
  for url in "http://127.0.0.1:8081/healthz" "http://127.0.0.1:8080/healthz" "http://127.0.0.1:5173/"; do
    ok=0
    for _ in $(seq 1 30); do
      if curl -fsS --max-time 2 "$url" >/dev/null 2>&1; then
        ok=1
        break
      fi
      sleep 1
    done
    if ((ok)); then
      echo "  OK  $url"
    else
      echo "  FAIL $url" >&2
      exit 1
    fi
  done
  podman ps --filter "name=clinic-dev_" --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
  exit 0
fi

dry_run=0
no_restart=0
positional=()
while (($# > 0)); do
  case "$1" in
    --dry-run) dry_run=1 ;;
    --no-restart) no_restart=1 ;;
    -h | --help)
      usage
      exit 0
      ;;
    --)
      shift
      positional+=("$@")
      break
      ;;
    -*)
      echo "Unknown option: $1" >&2
      usage
      exit 1
      ;;
    *)
      positional+=("$1")
      ;;
  esac
  shift
done

if [ ${#positional[@]} -lt 1 ] || [ ${#positional[@]} -gt 2 ] || [ -z "${positional[0]}" ]; then
  usage
  exit 1
fi

flags="${positional[0]}"
tag="${positional[1]:-dev}"
if [[ "$flags" == "all" ]]; then
  flags="bfm"
fi

want_m=0
want_b=0
want_f=0
for flag in $(printf '%s' "$flags" | grep -o .); do
  case "$flag" in
    m) want_m=1 ;;
    b) want_b=1 ;;
    f) want_f=1 ;;
    *)
      echo "Unknown service flag: $flag" >&2
      usage
      exit 1
      ;;
  esac
done

# Build ordered arrays (dependency order: message-gateway -> backend -> frontend)
src_images=()
dst_images=()
units=()
health_cmds=()

if ((want_m)); then
  src_images+=("${REGISTRY_HOST}/${REGISTRY_OWNER}/message-gateway:${tag}")
  dst_images+=("ghcr.io/bitnp/message-gateway:latest")
  units+=("message-gateway.service")
  health_cmds+=("podman exec systemd-message-gateway wget -qO- http://127.0.0.1:8081/healthz")
fi
if ((want_b)); then
  src_images+=("${REGISTRY_HOST}/${REGISTRY_OWNER}/clinic-backend:${tag}")
  dst_images+=("ghcr.io/bitnp/clinic-backend:latest")
  units+=("clinic30-backend.service")
  health_cmds+=("podman exec systemd-clinic30-backend wget -qO- http://127.0.0.1:8080/healthz")
fi
if ((want_f)); then
  src_images+=("${REGISTRY_HOST}/${REGISTRY_OWNER}/clinic_admin_frontend:${tag}")
  dst_images+=("ghcr.io/bitnp/clinic_admin_frontend:latest")
  units+=("clinic30-frontend.service")
  health_cmds+=("curl -skf --resolve clinic.bitnp.net:443:127.0.0.1 https://clinic.bitnp.net/api/announcement/toc")
fi

if ((dry_run)); then
  echo "[c.sh] DRY RUN — no changes will be made on BITNP production"
  if load_env 2>/dev/null; then
    echo "[c.sh] Target server: ${SERVER_USER:-<unset>}@${SERVER_HOST:-<unset>}:${SERVER_PORT:-<unset>} (key: ${SERVER_KEY:-<unset>})"
  else
    echo "[c.sh] Note: $clinic_env_file not configured yet (required for real runs)"
  fi
  for i in "${!src_images[@]}"; do
    echo "  - promote ${src_images[$i]} -> ${dst_images[$i]} (unit: ${units[$i]})"
    if podman image exists "${src_images[$i]}"; then
      echo "    local image: present ($(podman image inspect "${src_images[$i]}" --format '{{.Id}}' | cut -c1-12))"
    else
      echo "    local image: not cached locally (will pull from ${REGISTRY_HOST})"
    fi
  done
  echo "[c.sh] Restart units: $((1 - no_restart))"
  exit 0
fi

load_env || exit 1
require_env SERVER_HOST SERVER_PORT SERVER_USER SERVER_KEY

# 1. Pull exact Forgejo images and retag to BITNP quadlet image names
for i in "${!src_images[@]}"; do
  src="${src_images[$i]}"
  dst="${dst_images[$i]}"
  echo "[c.sh] Pulling ${src}..."
  podman pull --authfile "$REGISTRY_AUTH_FILE" "$src"
  echo "[c.sh] Tagging ${src} -> ${dst}"
  podman tag "$src" "$dst"
done

# 2. Open a single multiplexed SSH connection
ctrl_dir=$(mktemp -d)
ctrl_sock="$ctrl_dir/ssh.sock"
ssh_opts=(
  -i "$SERVER_KEY"
  -p "$SERVER_PORT"
  -o IdentitiesOnly=yes
  -o ControlMaster=auto
  -o "ControlPath=$ctrl_sock"
  -o ControlPersist=120
)
remote="${SERVER_USER}@${SERVER_HOST}"

cleanup() {
  ssh -S "$ctrl_sock" -O exit "$remote" >/dev/null 2>&1 || true
  rm -rf "$ctrl_dir"
}
trap cleanup EXIT

# 3. Tag existing BITNP production images as :prev for instant rollback
echo "[c.sh] Tagging current BITNP images as :prev for rollback..."
for dst in "${dst_images[@]}"; do
  prev="${dst%:latest}:prev"
  ssh "${ssh_opts[@]}" "$remote" \
    "if podman image exists '$dst'; then podman tag '$dst' '$prev' && echo '  tagged $prev'; else echo '  no existing $dst'; fi"
done

# 4. Stream compressed images directly into BITNP podman (no /tmp/*.tar left behind)
echo "[c.sh] Streaming ${#dst_images[@]} image(s) to ${remote}..."
podman save "${dst_images[@]}" | gzip -1 | ssh "${ssh_opts[@]}" "$remote" 'gunzip | podman load'

if ((no_restart)); then
  echo "[c.sh] --no-restart set; images loaded on ${remote}. Restart manually when ready."
  exit 0
fi

# 5. Restart units in dependency order and verify health checks
for i in "${!units[@]}"; do
  unit="${units[$i]}"
  dst="${dst_images[$i]}"
  prev="${dst%:latest}:prev"
  hc="${health_cmds[$i]}"
  echo "[c.sh] Restarting ${unit} on ${remote}..."
  ssh "${ssh_opts[@]}" "$remote" "systemctl --user restart '$unit'"

  echo "[c.sh] Checking health for ${unit}..."
  ok=0
  for _ in $(seq 1 30); do
    if ssh "${ssh_opts[@]}" "$remote" "$hc" >/dev/null 2>&1; then
      ok=1
      break
    fi
    sleep 1
  done

  if ((ok)); then
    echo "[c.sh] ${unit} is healthy!"
  else
    echo "[c.sh] ERROR: ${unit} failed health check within 30s!" >&2
    ssh "${ssh_opts[@]}" "$remote" "journalctl --user -u '$unit' -n 30 --no-pager" >&2 || true
    echo "[c.sh] Rollback command on ${remote}:" >&2
    echo "  podman tag '${prev}' '${dst}' && systemctl --user restart '${unit}'" >&2
    exit 1
  fi
done

echo "[c.sh] Promotion to BITNP production complete!"
