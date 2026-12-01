#!/usr/bin/env bash
# Get a GitHub App user access token with the OAuth device flow.
# Usage: scripts/device-flow.sh <name>
#   Writes the token to <name>.token (mode 600, git-ignored). Never prints it.
# Needs CLIENT_ID in .env (public value, not a secret).
set -euo pipefail

name="${1:?usage: $0 <name>   e.g. $0 lirone}"
out="${name}.token"

# shellcheck disable=SC1091
source .env
: "${CLIENT_ID:?CLIENT_ID missing in .env}"

# Step 1: ask GitHub for a device code and a user code.
resp=$(curl -fsS -X POST https://github.com/login/device/code \
  -H "Accept: application/json" \
  --data-urlencode "client_id=${CLIENT_ID}")

device_code=$(jq -r .device_code <<<"$resp")
user_code=$(jq -r .user_code <<<"$resp")
verify_url=$(jq -r .verification_uri <<<"$resp")
interval=$(jq -r .interval <<<"$resp")
expires_in=$(jq -r .expires_in <<<"$resp")

# Step 2: the user opens the URL, signs in as the right account, types the code.
echo "1. Open:  ${verify_url}"
echo "2. Sign in as the GitHub account for '${name}'"
echo "3. Enter: ${user_code}"
echo "Waiting (code valid ${expires_in}s)..."

# Step 3: poll until the user authorizes, refuses, or the code expires.
while true; do
  sleep "$interval"
  resp=$(curl -fsS -X POST https://github.com/login/oauth/access_token \
    -H "Accept: application/json" \
    --data-urlencode "client_id=${CLIENT_ID}" \
    --data-urlencode "device_code=${device_code}" \
    --data-urlencode "grant_type=urn:ietf:params:oauth:grant-type:device_code")

  err=$(jq -r '.error // empty' <<<"$resp")
  case "$err" in
    "")                     break ;;
    authorization_pending)  continue ;;
    slow_down)              interval=$((interval + 5)); continue ;;
    *)                      echo "Failed: ${err}" >&2; exit 1 ;;
  esac
done

# Step 4: save the token only. The refresh token is dropped (not needed for the lab).
umask 077
jq -r .access_token <<<"$resp" > "$out"
echo "Saved to ${out} (prefix $(cut -c1-4 "$out")***, expires in $(jq -r .expires_in <<<"$resp")s)"
