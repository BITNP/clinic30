#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=env.sh
source "$script_dir/env.sh"

if [ $# -ne 1 ] || [ -z "$1" ]; then
  echo "Usage: $0 <b|f|r|o|m>" >&2
  echo "  b  backend" >&2
  echo "  f  frontend" >&2
  echo "  r  redis" >&2
  echo "  o  clinic-health-monitor" >&2
  echo "  m  message-gateway" >&2
  echo "Example: $0 bf   # package backend and frontend" >&2
  exit 1
fi

load_env || exit 1

args="$1"
clinic_images=()
gateway_images=()
for flag in $(echo "$args" | grep -o .); do
  case "$flag" in
    b) clinic_images+=("ghcr.io/bitnp/clinic-backend:latest") ;;
    f) clinic_images+=("ghcr.io/bitnp/clinic_admin_frontend:latest") ;;
    r) clinic_images+=("redis:7-alpine") ;;
    o) clinic_images+=("ghcr.io/bitnp/clinic-health-monitor:latest") ;;
    m) gateway_images+=("ghcr.io/bitnp/message-gateway:latest") ;;
    *)
      echo "Unknown argument: $flag" >&2
      exit 1
      ;;
  esac
done

for image in "${clinic_images[@]}" "${gateway_images[@]}"; do
  docker pull "$image"
done

tarballs=()
if [ ${#clinic_images[@]} -gt 0 ]; then
  docker save "${clinic_images[@]}" -o clinic30.tar
  tarballs+=("clinic30.tar")
fi

if [ ${#gateway_images[@]} -gt 0 ]; then
  docker save "${gateway_images[@]}" -o message-gateway.tar
  tarballs+=("message-gateway.tar")
fi

if [ ${#tarballs[@]} -gt 0 ]; then
  require_env SERVER_HOST SERVER_PORT SERVER_USER SERVER_KEY
  scp -i "$SERVER_KEY" -P "$SERVER_PORT" "${tarballs[@]}" "$SERVER_USER@$SERVER_HOST:/tmp/"
fi
