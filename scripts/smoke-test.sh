#!/usr/bin/env bash
# Builds the image, starts the n8n main and a worker with Postgres and Redis
# (docker-compose.yml) and checks what a template user depends on: the setup
# page is closed and the API needs a login, the generated owner can log in, a
# published webhook workflow runs on the worker and answers, and the owner,
# the session and the workflow survive a restart.
# Used locally and by CI. Needs docker, curl, jq and openssl.
set -euo pipefail

cd "$(dirname "$0")/.."
PORT="${SMOKE_PORT:-39400}"
WORKER_PORT="${SMOKE_WORKER_PORT:-39401}"
BASE="http://127.0.0.1:$PORT"
EMAIL=owner@example.com
export SMOKE_PORT="$PORT" SMOKE_WORKER_PORT="$WORKER_PORT" SMOKE_OWNER_EMAIL="$EMAIL"
export SMOKE_OWNER_PASSWORD="smoke-$(openssl rand -hex 12)"
export SMOKE_ENCRYPTION_KEY="$(openssl rand -hex 24)"
WORK="$(mktemp -d)"
# Git Bash on Windows: native curl needs C:/ paths.
if command -v cygpath >/dev/null; then WORK="$(cygpath -m "$WORK")" && export MSYS_NO_PATHCONV=1; fi
JAR="$WORK/cookies"

compose() { docker compose -p n8n-smoke -f docker-compose.yml "$@"; }

cleanup() {
  compose down -v --remove-orphans >/dev/null 2>&1 || true
  rm -rf "$WORK"
}
trap cleanup EXIT

fail() {
  echo "FAIL: $*" >&2
  compose logs --tail 60 n8n n8n-worker >&2 || true
  exit 1
}

# Usage: code <url>. Prints the HTTP status code.
code() { curl -s -o "$WORK/discard" -w '%{http_code}' "$1" 2>/dev/null || true; }

start() {
  compose up -d >/dev/null 2>&1 || { compose logs --tail 60 >&2; fail "containers did not start"; }
  for _ in $(seq 1 180); do
    [ "$(code "$BASE/healthz/readiness")" = 200 ] && [ "$(code "http://127.0.0.1:$WORKER_PORT/healthz/readiness")" = 200 ] \
      && return 0
    sleep 1
  done
  fail "the main or the worker did not answer /healthz/readiness"
}

# Usage: api <method> <path> [json body]. Uses the cookie jar like a browser.
# Writes the body to $WORK/body and prints the HTTP status code.
api() {
  local args=(-s -o "$WORK/body" -w '%{http_code}' -b "$JAR" -c "$JAR" -X "$1"
    -H "browser-id: smoke-test" -H "Origin: $BASE" -H 'content-type: application/json')
  [ $# -ge 3 ] && args+=(--data-binary "$3")
  curl "${args[@]}" "$BASE$2" || true
}

login() {
  rm -f "$JAR"
  api POST /rest/login "$(jq -n --arg e "$EMAIL" --arg p "$1" '{emailOrLdapLoginId: $e, password: $p}')"
}

psql() { compose exec -T postgres psql -U postgres -d railway -tAc "$1"; }

# Calls the published webhook and prints the answer.
hello() {
  curl -s -X POST -H 'content-type: application/json' -d '{"name":"Railway"}' "$BASE/webhook/smoke-hello" || true
}

if [ -z "${SKIP_BUILD:-}" ]; then
  compose build n8n
fi
compose down -v --remove-orphans >/dev/null 2>&1 || true

echo "== first boot"
start
echo "n8n $(compose exec -T n8n n8n --version | tail -n1)"
for svc in n8n n8n-worker; do
  [ "$(compose exec -T "$svc" node -p 'process.getuid()' | tr -d '\r')" = 1000 ] || fail "$svc is not running as the node user"
done

echo "== the setup page is closed and the API needs a login"
api GET /rest/settings >/dev/null
[ "$(jq -r '.data.userManagement.showSetupOnFirstLoad' "$WORK/body")" = false ] \
  || fail "n8n still offers the owner setup page"
result="$(api POST /rest/owner/setup '{"email":"stranger@example.com","firstName":"A","lastName":"B","password":"Stranger-Pass-123"}')"
[ "$result" != 200 ] || fail "a stranger could set up the owner account"
[ "$(psql 'select count(*) from "user"')" = 1 ] || fail "there is more than one user"
[ "$(api GET /rest/workflows)" = 401 ] || fail "workflows are readable without a login"

echo "== login"
[ "$(login wrong-password-123)" = 401 ] || fail "a wrong password was not refused"
result="$(login "$SMOKE_OWNER_PASSWORD")"
[ "$result" = 200 ] || fail "login with the generated password failed (HTTP $result: $(head -c 300 "$WORK/body"))"
[ "$(jq -r '.data.role' "$WORK/body")" = global:owner ] || fail "the generated user is not the owner"
[ "$(api GET /rest/workflows)" = 200 ] || fail "workflows did not load after login"

echo "== publish a webhook workflow"
workflow="$(jq -n --arg webhook "$(openssl rand -hex 16)" '{
  name: "Smoke hello",
  nodes: [
    {id: "4f6a3b52-0001-4000-8000-000000000001", name: "Webhook", type: "n8n-nodes-base.webhook",
     typeVersion: 2, position: [0, 0], webhookId: $webhook,
     parameters: {httpMethod: "POST", path: "smoke-hello", responseMode: "lastNode", options: {}}},
    {id: "4f6a3b52-0001-4000-8000-000000000002", name: "Greet", type: "n8n-nodes-base.set",
     typeVersion: 3.4, position: [220, 0],
     parameters: {mode: "manual", options: {}, assignments: {assignments: [
       {id: "4f6a3b52-0001-4000-8000-000000000003", name: "greeting", type: "string",
        value: "={{ \"Hello, \" + $json.body.name }}"}]}}}
  ],
  connections: {Webhook: {main: [[{node: "Greet", type: "main", index: 0}]]}},
  settings: {executionOrder: "v1"}
}')"
result="$(api POST /rest/workflows "$workflow")"
[ "$result" = 200 ] || fail "creating a workflow failed (HTTP $result: $(head -c 300 "$WORK/body"))"
id="$(jq -r '.data.id' "$WORK/body")"
version="$(jq -r '.data.versionId' "$WORK/body")"
result="$(api POST "/rest/workflows/$id/activate" "$(jq -n --arg v "$version" '{versionId: $v}')")"
[ "$result" = 200 ] || fail "publishing the workflow failed (HTTP $result: $(head -c 300 "$WORK/body"))"

echo "== the worker runs it"
answer=""
for _ in $(seq 1 30); do
  answer="$(hello)"
  [ "$(jq -r '.greeting? // empty' <<<"$answer" 2>/dev/null)" = "Hello, Railway" ] && break
  sleep 1
done
[ "$(jq -r '.greeting? // empty' <<<"$answer" 2>/dev/null)" = "Hello, Railway" ] \
  || fail "the webhook did not answer with the greeting: '$answer'"
compose logs n8n-worker >"$WORK/worker.log" 2>&1
grep -qiE 'execution [0-9]+' "$WORK/worker.log" || { tail -n 30 "$WORK/worker.log" >&2; fail "the worker did not log the execution"; }
[ "$(psql "select count(*) from execution_entity where status = 'success'")" -ge 1 ] \
  || fail "no successful execution is stored in Postgres"

echo "== restart keeps the data"
compose down >/dev/null 2>&1
start
[ "$(api GET /rest/workflows)" = 200 ] || fail "the session did not survive a restart"
[ "$(login "$SMOKE_OWNER_PASSWORD")" = 200 ] || fail "login failed after restart"
[ "$(psql 'select count(*) from "user"')" = 1 ] || fail "the restart created another user"
answer=""
for _ in $(seq 1 30); do
  answer="$(hello)"
  [ "$(jq -r '.greeting? // empty' <<<"$answer" 2>/dev/null)" = "Hello, Railway" ] && break
  sleep 1
done
[ "$(jq -r '.greeting? // empty' <<<"$answer" 2>/dev/null)" = "Hello, Railway" ] \
  || fail "the published workflow stopped answering after restart: '$answer'"

echo "PASS"
