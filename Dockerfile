# n8n for Railway.
# Builds on the official n8n image, pinned to a stable release. The update
# workflow (.github/workflows/update.yml) bumps N8N_VERSION after a smoke test.
#
# One image runs both services: the main (editor, API, webhooks) and the
# worker that runs executions from the Redis queue. N8N_PROCESS=worker picks
# the worker. railway-env.cjs turns the template's variables into the ones n8n
# reads and creates the owner account from N8N_OWNER_EMAIL and
# N8N_OWNER_PASSWORD, so the setup page is never open to a stranger.
ARG N8N_VERSION=3.4.5
FROM n8nio/n8n:${N8N_VERSION}

COPY --chmod=755 docker-entrypoint.sh /usr/local/bin/railway-entrypoint.sh
COPY railway-env.cjs /usr/local/share/railway/railway-env.cjs

# Queue mode needs Postgres and Redis; binary data then defaults to Postgres,
# so neither service needs a volume and workers can scale out.
# Railway's private network may resolve to IPv6 only, hence the dual-stack
# Redis lookup and the :: listen addresses. Railway's proxy is one hop.
ENV PORT=8080 \
    EXECUTIONS_MODE=queue \
    QUEUE_BULL_REDIS_DUALSTACK=true \
    N8N_LISTEN_ADDRESS=:: \
    N8N_WORKER_SERVER_ADDRESS=:: \
    N8N_PROXY_HOPS=1 \
    N8N_ENFORCE_SETTINGS_FILE_PERMISSIONS=true

EXPOSE 8080
ENTRYPOINT ["tini", "--", "/usr/local/bin/railway-entrypoint.sh"]
