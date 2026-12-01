
#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=env.sh
source "$SCRIPT_DIR/env.sh"
load_env || exit 1
require_env S3_ENDPOINT S3_BUCKET

REPO="Potato-Yao/multimeter"
BUCKET=$S3_BUCKET
ENDPOINT=$S3_ENDPOINT
PROFILE=$S3_PROFILE
LOCAL_ENDPOINT=${S3_LOCAL_ENDPOINT:-}
LOCAL_ENV_FILE="$SCRIPT_DIR/clinic-backend/.env"
PROFILE_ARGS=()
if [[ -n $PROFILE ]]; then
    PROFILE_ARGS=(--profile "$PROFILE")
fi
# Shared by the no-static-DXC Windows builds; publish it once per S3 service.
DLL_FILE="$SCRIPT_DIR/dxcompiler.dll"
DLL_KEY="dxcompiler/dxcompiler.dll"

TAG=$(gh release view \
    --repo "$REPO" \
    --json tagName \
    --jq '.tagName')

DIST=$(mktemp -d)
DLL_HEAD_ERROR_FILE=$(mktemp)
trap 'rm -rf "$DIST" "$DLL_HEAD_ERROR_FILE"' EXIT

echo "Downloading $TAG..."

gh release download "$TAG" \
    --repo "$REPO" \
    --pattern '*' \
    --dir "$DIST"

upload() {
    aws "${PROFILE_ARGS[@]}" \
        --endpoint-url "$ENDPOINT" \
        s3 cp "$1" "$2"
}

upload_local() {
    aws \
        --endpoint-url "$LOCAL_ENDPOINT" \
        s3 cp "$1" "$2"
}

check_object() {
    aws "$@" s3api head-object \
        --bucket "$BUCKET" \
        --key "$DLL_KEY" \
        >/dev/null 2>"$DLL_HEAD_ERROR_FILE"
}

ensure_dll() {
    local label=$1
    local uploader=$2
    shift 2

    if check_object "$@"; then
        echo "dxcompiler.dll already exists in s3://$BUCKET/$DLL_KEY on $label"
        return 0
    fi

    if ! grep -Eqi 'not found|404|nosuchkey' "$DLL_HEAD_ERROR_FILE"; then
        echo "Unable to check dxcompiler.dll in s3://$BUCKET/$DLL_KEY on $label" >&2
        cat "$DLL_HEAD_ERROR_FILE" >&2
        return 1
    fi

    if [[ ! -f "$DLL_FILE" ]]; then
        echo "Missing $DLL_FILE; cannot upload dxcompiler.dll to $label" >&2
        return 1
    fi

    "$uploader" "$DLL_FILE" "s3://$BUCKET/$DLL_KEY"
    echo "Uploaded dxcompiler.dll to s3://$BUCKET/$DLL_KEY on $label"
}

publish_latest_locally() {
    if [[ -z ${LOCAL_ENDPOINT:-} ]]; then
        echo "Local publish skipped: S3_LOCAL_ENDPOINT is not set" >&2
        return 1
    fi

    if [[ ! -r "$LOCAL_ENV_FILE" ]]; then
        echo "Local publish skipped: $LOCAL_ENV_FILE is not readable" >&2
        return 1
    fi

    # shellcheck source=/dev/null
    source "$LOCAL_ENV_FILE"

    if [[ -z "${RUSTFS_ACCESS_KEY:-}" || -z "${RUSTFS_SECRET_KEY:-}" ]]; then
        echo "Local publish skipped: RustFS credentials are missing from $LOCAL_ENV_FILE" >&2
        return 1
    fi

    export AWS_ACCESS_KEY_ID="$RUSTFS_ACCESS_KEY"
    export AWS_SECRET_ACCESS_KEY="$RUSTFS_SECRET_KEY"
    export AWS_DEFAULT_REGION="${S3_REGION:-us-east-1}"

    if ! aws --endpoint-url "$LOCAL_ENDPOINT" \
        s3api head-bucket --bucket "$BUCKET" >/dev/null 2>&1; then
        echo "Local publish skipped: s3://$BUCKET is unavailable at $LOCAL_ENDPOINT" >&2
        return 1
    fi

    ensure_dll "$LOCAL_ENDPOINT" upload_local --endpoint-url "$LOCAL_ENDPOINT" || return 1

    for FILE in "$DIST"/*; do
        NAME=$(basename "$FILE")
        STABLE_NAME="${NAME/-$TAG/}"

        if ! upload_local "$FILE" "s3://$BUCKET/multimeter/latest/$STABLE_NAME"; then
            echo "Local publish skipped: failed to upload $NAME" >&2
            return 1
        fi
    done
}

ensure_dll "$ENDPOINT" upload "${PROFILE_ARGS[@]}" --endpoint-url "$ENDPOINT"

for FILE in "$DIST"/*; do
    NAME=$(basename "$FILE")
    STABLE_NAME="${NAME/-$TAG/}"

    # Versioned release
    upload "$FILE" "s3://$BUCKET/multimeter/$TAG/$NAME"

    # Latest release
    upload "$FILE" "s3://$BUCKET/multimeter/latest/$STABLE_NAME"
done

echo "Successfully published $TAG to $ENDPOINT"

if (publish_latest_locally); then
    echo "Successfully published latest $TAG to $LOCAL_ENDPOINT"
else
    echo "Local publication was unavailable; production publication is complete" >&2
fi

