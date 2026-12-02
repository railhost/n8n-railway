#!/bin/sh
# Starts n8n on $PORT as the main or, with N8N_PROCESS=worker, as a queue worker.
# railway-env.cjs checks the variables and prints the settings n8n reads; it
# exits non-zero with a clear message when something required is missing.
set -eu

env_file="$(mktemp)"
node /usr/local/share/railway/railway-env.cjs >"$env_file"
. "$env_file"
rm -f "$env_file"

if [ "${N8N_PROCESS:-main}" = worker ]; then
  echo "[railway-entrypoint] Starting n8n $(n8n --version) worker"
  exec n8n worker "$@"
fi
echo "[railway-entrypoint] Starting n8n $(n8n --version) on port ${N8N_PORT}"
exec n8n start "$@"
