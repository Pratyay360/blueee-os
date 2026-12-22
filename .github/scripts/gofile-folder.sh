#!/usr/bin/env bash
# Resolve (or create) a GoFile folder for the current ISO build.
# Inputs:  GOFILE_TOKEN (required when GOFILE_PARENT_FOLDER_ID is set),
#          GOFILE_FOLDER_NAME (optional; defaults to today's UTC date),
#          GOFILE_PARENT_FOLDER_ID (optional; parent folder ID from gofile.io)
# Outputs: folder-id=<created/existing folder ID, or empty when skipped>,
#          folder-name=<resolved folder name>

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/common.sh"

FOLDER_NAME="${GOFILE_FOLDER_NAME:-$(date -u +%Y-%m-%d)}"
PARENT_ID="${GOFILE_PARENT_FOLDER_ID:-}"
API="https://api.gofile.io"

json_field() {
  printf '%s' "$1" | jq -r "${2} // empty" 2>/dev/null || true
}

# GoFile's account and content-listing endpoints (/accounts/getid,
# /accounts/{id}, /contents/{id}) are premium-only. Without a configured
# parent folder ID there is no free way to discover one, so skip folder
# selection and let upload.sh use GoFile's default destination.
if [[ -z "$PARENT_ID" ]]; then
  warn "GOFILE_PARENT_FOLDER_ID is not set; skipping GoFile folder creation. Set it to the parent folder ID from gofile.io to enable date folders."
  github_output "folder-id="
  github_output "folder-name=$FOLDER_NAME"
  exit 0
fi

require_env GOFILE_TOKEN

api_call() {
  local response status
  response="$(curl -sS \
    -H "Authorization: Bearer $GOFILE_TOKEN" \
    -H 'Accept: application/json' "$@")" \
    || die "GoFile API request failed."
  status="$(json_field "$response" '.status // empty')"
  [[ "$status" == "ok" ]] || die "GoFile API error: $response"
  printf '%s' "$response"
}

FOLDER_ID=""
CONTENTS="$(curl -sS -H "Authorization: Bearer $GOFILE_TOKEN" \
  -H 'Accept: application/json' "$API/contents/$PARENT_ID" 2>/dev/null || true)"
if [[ "$(json_field "$CONTENTS" '.status // empty')" == "ok" ]]; then
  FOLDER_ID="$(printf '%s' "$CONTENTS" | jq -r --arg name "$FOLDER_NAME" '
    [ (.data.children // {}) | to_entries[]?
      | select(.value.type == "folder" and .value.name == $name) | .key ] | first // empty
  ' 2>/dev/null || true)"
  [[ "$FOLDER_ID" != "null" ]] || FOLDER_ID=""
fi

if [[ -n "$FOLDER_ID" ]]; then
  log "Using existing GoFile folder '$FOLDER_NAME' ($FOLDER_ID)"
else
  PAYLOAD="$(jq -nc --arg parent "$PARENT_ID" --arg name "$FOLDER_NAME" \
    '{parentFolderId: $parent, folderName: $name, public: true}')"
  CREATED="$(api_call -X POST -H 'Content-Type: application/json' -d "$PAYLOAD" \
    "$API/contents/createFolder")"
  FOLDER_ID="$(json_field "$CREATED" '.data.id // .data.folderId')"
  [[ -n "$FOLDER_ID" && "$FOLDER_ID" != "null" ]] \
    || die "Could not read the created GoFile folder ID."
  log "Created GoFile folder '$FOLDER_NAME' ($FOLDER_ID)"
fi

github_output "folder-id=$FOLDER_ID"
github_output "folder-name=$FOLDER_NAME"
