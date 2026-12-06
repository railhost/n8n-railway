# n8n on Railway

Run [n8n](https://github.com/n8n-io/n8n), the workflow automation tool, on Railway in queue mode: a main service for the editor and webhooks, a separate worker that runs the workflows, Postgres and Redis. A self-hosted alternative to Zapier and Make with 400+ integrations and AI agents, and no limit on executions.

[![Deploy on Railway](https://railway.com/button.svg)](https://railway.com/deploy/n8n-or-queue-mode-workflow-automation-ma?utm_medium=integration&utm_source=template&utm_campaign=n8n)

## What you get

- The official n8n image, pinned to a tested stable release.
- Queue mode from the start. The main takes webhooks and serves the editor; the worker runs every execution, manual runs included. A slow workflow no longer slows down the editor, and you add workers when you need more.
- Postgres and Redis on a private network, each with its own volume.
- The owner account is created on the first boot from `N8N_OWNER_EMAIL` and a generated password. n8n's setup page never opens, so a stranger can't claim the instance.
- Daily checks for new n8n releases. Each one is built and smoke-tested before it reaches you.

## After deploying

1. Open the n8n service's public URL.
2. Log in with `N8N_OWNER_EMAIL` and `N8N_OWNER_PASSWORD` from the n8n service's **Variables** tab. The password was generated for you.
3. Build a workflow, then publish it. Webhook URLs use your Railway domain.

To use your own domain, add it to the n8n service and set `N8N_WEBHOOK_URL` to `https://<your-domain>/`. The worker reads the same value.

## Variables

n8n service:

| Variable | Default | Purpose |
|---|---|---|
| `N8N_OWNER_EMAIL` | `admin@<your Railway domain>` | Owner login. Change it to your own email if you like |
| `N8N_OWNER_PASSWORD` | generated | Owner password, 8 or more characters |
| `N8N_ENCRYPTION_KEY` | generated | Encrypts saved credentials. Never change it, or they become unreadable |
| `DATABASE_URL` | Postgres service | Workflows, credentials, executions and binary data |
| `REDIS_URL` | Redis service | The queue between the main and the workers |
| `N8N_WEBHOOK_URL` | `https://${{RAILWAY_PUBLIC_DOMAIN}}/` | Public URL for webhooks and links |

n8n Worker service: `N8N_PROCESS=worker`, plus `N8N_ENCRYPTION_KEY` and `N8N_WEBHOOK_URL` from the n8n service and the same `DATABASE_URL` and `REDIS_URL`.

n8n resets the owner to `N8N_OWNER_EMAIL` and `N8N_OWNER_PASSWORD` on every start, so change your login in these variables, not in n8n's settings. Invite more users from **Settings → Users** as usual.

n8n reads many more variables, such as `GENERIC_TIMEZONE` for schedules, `N8N_SMTP_*` for invite emails and `EXECUTIONS_DATA_MAX_AGE` for how long executions are kept. See [n8n's docs](https://docs.n8n.io/hosting/configuration/environment-variables/). Set a variable on both the n8n and the worker service when it affects how workflows run, such as the time zone.

## Scaling

Each worker runs up to 10 executions at once. For more, add a replica to the n8n Worker service in its **Settings**, or duplicate the service. Workers keep no files, so replicas need nothing else.

Community nodes must be installed on every worker too. Set `N8N_COMMUNITY_PACKAGES_MANAGED_BY_ENV=true` and list the packages in `N8N_COMMUNITY_PACKAGES` on both services; n8n installs them on each start.

## Storage

- Postgres keeps workflows, credentials, execution history and binary data (files that workflows read or write) on its volume.
- Redis keeps the queue on its volume.
- The n8n services keep nothing on disk, so they have no volume.

## How the owner account is locked

A fresh n8n shows a setup page where the first visitor creates the owner account. This template uses n8n's own `N8N_INSTANCE_OWNER_*` settings instead: the entrypoint (`railway-env.cjs`) hashes `N8N_OWNER_PASSWORD` and passes it to n8n, which creates the owner before it serves any page. If the owner variables are empty, the main refuses to start rather than open the setup page.

The entrypoint also splits `DATABASE_URL` and `REDIS_URL` into the separate settings n8n reads, and sets the worker's health check to Railway's port.

## Updates

The template follows n8n's current stable release line and skips betas. A GitHub Action checks for a new release once a day, builds it and runs the smoke test (`scripts/smoke-test.sh`). Only releases that pass are merged. Failures open an issue instead.

When a bump lands, Railway shows an **update available** notice in your project. Updates are opt-in: apply them when it suits you. n8n migrates the database on start, and your volumes are kept. Update the main and the worker together; they must run the same version.

## Local testing

`scripts/smoke-test.sh` builds the image and starts the main and a worker with Postgres and Redis from `docker-compose.yml`. It checks that the setup page is closed and the API needs a login, that the generated owner can log in, that a published webhook workflow runs on the worker and answers, and that the owner, the session and the workflow survive a restart.

## License

The files in this repository are MIT licensed. n8n is [fair-code](https://github.com/n8n-io/n8n/blob/master/LICENSE.md) under the Sustainable Use License, made by [n8n GmbH](https://n8n.io). This template runs the official image unmodified.
