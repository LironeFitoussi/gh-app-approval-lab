#!/usr/bin/env bash
# Try to approve (or reject) the pending deployment of RUN_ID with a user's
# GitHub App user access token.
# Usage: scripts/approve.sh <name> [approved|rejected]
#   Reads the token from <name>.token. Never prints it.
# Needs REPO, RUN_ID, ENV_ID in .env (public values).
set -euo pipefail

name="${1:?usage: $0 <name> [approved|rejected]}"
state="${2:-approved}"
token_file="${name}.token"

# RUN_ID can be overridden from the command line: RUN_ID=123 scripts/approve.sh ...
run_override="${RUN_ID:-}"
# shellcheck disable=SC1091
source .env
RUN_ID="${run_override:-${RUN_ID:-}}"
: "${REPO:?}" "${RUN_ID:?}" "${ENV_ID:?}"
echo "Run: ${RUN_ID}"
[[ -s "$token_file" ]] || { echo "No token in ${token_file}" >&2; exit 1; }

api="https://api.github.com"

# The token goes to curl through a header file, so it never shows in output
# or in the process list.
gh_api() {
  curl -sS -H @<(printf 'Authorization: Bearer %s\n' "$(cat "$token_file")") \
    -H "Accept: application/vnd.github+json" \
    -H "X-GitHub-Api-Version: 2022-11-28" \
    "$@"
}

echo "== 1. Who does this token belong to?"
gh_api "$api/user" | jq '{login}'

echo "== 2. What GitHub says before we try (GET pending_deployments)"
gh_api "$api/repos/$REPO/actions/runs/$RUN_ID/pending_deployments" \
  | jq '[.[] | {environment: .environment.name, current_user_can_approve}]'

echo "== 3. POST pending_deployments  state=${state}"
body=$(jq -n --argjson env "$ENV_ID" --arg state "$state" --arg who "$name" \
  '{environment_ids: [$env], state: $state, comment: ("lab test via GitHub App user token (" + $who + ")")}')
resp=$(gh_api -w '\n%{http_code}' -X POST \
  "$api/repos/$REPO/actions/runs/$RUN_ID/pending_deployments" -d "$body")
code=$(tail -n1 <<<"$resp")
echo "HTTP ${code}"
sed '$d' <<<"$resp" | jq '
  if type == "array"
  then [.[] | {id, environment, creator: .creator.login, performed_via_github_app: .performed_via_github_app.slug}]
  else .
  end'
