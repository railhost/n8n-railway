// Turns the template's variables into the ones n8n reads and prints them as
// shell `export` lines for docker-entrypoint.sh. Messages go to stderr.
//
// - DATABASE_URL and REDIS_URL are split into n8n's DB_POSTGRESDB_* and
//   QUEUE_BULL_REDIS_* settings, since n8n takes no connection URLs.
// - On the main, N8N_OWNER_EMAIL and N8N_OWNER_PASSWORD become n8n's
//   N8N_INSTANCE_OWNER_* settings. n8n then creates the owner before it
//   serves the setup page, and resets it from these variables on every start.
//   The bcrypt salt comes from the encryption key and the email, so the same
//   password gives the same hash and sessions survive a restart.
// - The worker serves its health check on $PORT so Railway can check it.
"use strict";

const crypto = require("node:crypto");

const env = process.env;
const out = {};

function fail(message) {
  console.error(`[railway-entrypoint] ERROR: ${message}`);
  process.exit(1);
}

for (const name of ["N8N_ENCRYPTION_KEY", "DATABASE_URL", "REDIS_URL"]) {
  if (!env[name]) fail(`${name} is not set. Check the service's Variables tab.`);
}

function parse(name) {
  try {
    return new URL(env[name]);
  } catch {
    fail(`${name} is not a valid URL.`);
  }
}

const db = parse("DATABASE_URL");
out.DB_TYPE = "postgresdb";
out.DB_POSTGRESDB_HOST = db.hostname.replace(/^\[|\]$/g, "");
out.DB_POSTGRESDB_PORT = db.port || "5432";
out.DB_POSTGRESDB_USER = decodeURIComponent(db.username);
out.DB_POSTGRESDB_PASSWORD = decodeURIComponent(db.password);
out.DB_POSTGRESDB_DATABASE = decodeURIComponent(db.pathname.slice(1));

const redis = parse("REDIS_URL");
out.QUEUE_BULL_REDIS_HOST = redis.hostname.replace(/^\[|\]$/g, "");
out.QUEUE_BULL_REDIS_PORT = redis.port || "6379";
out.QUEUE_BULL_REDIS_USERNAME = decodeURIComponent(redis.username);
out.QUEUE_BULL_REDIS_PASSWORD = decodeURIComponent(redis.password);
if (redis.protocol === "rediss:") out.QUEUE_BULL_REDIS_TLS = "true";

const port = env.PORT || "8080";
if ((env.N8N_PROCESS || "main") === "worker") {
  out.QUEUE_HEALTH_CHECK_ACTIVE = "true";
  out.QUEUE_HEALTH_CHECK_PORT = port;
} else {
  out.N8N_PORT = port;

  // Webhook and editor links use the public URL. Fall back to the Railway domain.
  let url = env.N8N_WEBHOOK_URL;
  if (!url && env.RAILWAY_PUBLIC_DOMAIN) url = `https://${env.RAILWAY_PUBLIC_DOMAIN}/`;
  if (url) {
    out.N8N_WEBHOOK_URL = url;
    if (!env.N8N_EDITOR_BASE_URL) out.N8N_EDITOR_BASE_URL = url;
  } else {
    console.error("[railway-entrypoint] WARNING: N8N_WEBHOOK_URL is not set. Webhook URLs will point at localhost.");
  }

  const email = (env.N8N_OWNER_EMAIL || "").trim();
  const password = env.N8N_OWNER_PASSWORD || "";
  // Without an owner, n8n would show its setup page to whoever opens the URL first.
  if (!email || !password) fail("N8N_OWNER_EMAIL and N8N_OWNER_PASSWORD must both be set.");
  if (password.length < 8) fail("N8N_OWNER_PASSWORD must be at least 8 characters.");
  const bcrypt = require(require.resolve("bcryptjs", { paths: ["/usr/local/lib/node_modules/n8n"] }));
  const seed = crypto.createHash("sha256").update(`${env.N8N_ENCRYPTION_KEY}\n${email}`).digest();
  const salt = `$2a$10$${bcrypt.encodeBase64(seed, 16)}`;
  out.N8N_INSTANCE_OWNER_MANAGED_BY_ENV = "true";
  out.N8N_INSTANCE_OWNER_EMAIL = email;
  out.N8N_INSTANCE_OWNER_PASSWORD_HASH = bcrypt.hashSync(password, salt);
}

const quote = (value) => `'${String(value).replace(/'/g, "'\\''")}'`;
for (const [name, value] of Object.entries(out)) {
  process.stdout.write(`export ${name}=${quote(value)}\n`);
}
