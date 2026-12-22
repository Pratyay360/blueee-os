#!/usr/bin/env bash
# Upload an ISO to GoFile and emit a download URL plus QR code URL.
# Inputs:  FILE (required), NAME (required), IMAGE (required),
#          GOFILE_TOKEN (optional; anonymous upload is used when absent),
#          GOFILE_FOLDER_ID (optional; upload into this existing folder),
#          GOFILE_FOLDER_NAME (optional; resolve/create that folder when no ID)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/common.sh"

require_env FILE NAME IMAGE
[[ -f "$FILE" ]] || die "ISO file not found: $FILE"

# Extract a usable download URL from a GoFile API response.
response_url() {
  local url
  url="$(printf '%s' "$1" | jq -r '.data.downloadPage // .data.directLink // empty' 2>/dev/null || true)"
  if [[ -n "$url" && "$url" != "null" ]]; then
    printf '%s' "$url"
  fi
  return 0
}

TOKEN="${GOFILE_TOKEN:-${TOKEN:-}}"
FOLDER_ID="${GOFILE_FOLDER_ID:-}"
if [[ -z "$FOLDER_ID" && -n "${GOFILE_FOLDER_NAME:-}" ]]; then
  FOLDER_OUT="$(mktemp)"
  if ! GOFILE_TOKEN="$TOKEN" GITHUB_OUTPUT="$FOLDER_OUT" \
    "$SCRIPT_DIR/gofile-folder.sh" >&2; then
    rm -f "$FOLDER_OUT"
    die "Could not resolve GoFile folder '$GOFILE_FOLDER_NAME'."
  fi
  FOLDER_ID="$(awk -F= '$1 == "folder-id" { print $2; exit }' "$FOLDER_OUT")"
  rm -f "$FOLDER_OUT"
  if [[ -z "$FOLDER_ID" ]]; then
    warn "Could not resolve GoFile folder '$GOFILE_FOLDER_NAME'; using the default upload destination."
  fi
fi

log "Uploading $FILE ($(du -h "$FILE" | cut -f1)) to GoFile${FOLDER_ID:+ (folder $FOLDER_ID)}..."

UPLOAD_ARGS=(-sS --fail-with-body -X POST -F "file=@$FILE")
[[ -n "$FOLDER_ID" ]] && UPLOAD_ARGS+=(-F "folderId=$FOLDER_ID")

RESPONSE=""
if [[ -n "$TOKEN" ]]; then
  RESPONSE="$(curl "${UPLOAD_ARGS[@]}" -F "token=$TOKEN" \
    https://upload.gofile.io/uploadFile 2>&1)" || RESPONSE=""
  if [[ -z "$(response_url "$RESPONSE")" ]]; then
    RESPONSE="$(curl "${UPLOAD_ARGS[@]}" \
      -H "Authorization: Bearer $TOKEN" https://upload.gofile.io/uploadFile 2>&1)" || RESPONSE=""
  fi
fi
# Only fall back to an anonymous upload when no token was given, so a
# configured token never silently drops the requested destination folder.
if [[ -z "$(response_url "$RESPONSE")" && -z "$TOKEN" ]]; then
  RESPONSE="$(curl "${UPLOAD_ARGS[@]}" https://upload.gofile.io/uploadFile 2>&1)" || RESPONSE=""
fi

log "GoFile response: $RESPONSE"
URL="$(response_url "$RESPONSE")"
[[ -n "$URL" ]] || die "Could not parse a download URL from the GoFile response."

QR_DATA="$(python3 -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1], safe=""))' "$URL")"
QRCODE="https://api.qrserver.com/v1/create-qr-code/?size=256x256&data=${QR_DATA}"

github_output "url=$URL"
github_output "qrcode=$QRCODE"
log "GoFile URL: $URL"
log "GoFile QR:  $QRCODE"
