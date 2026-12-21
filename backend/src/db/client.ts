import { drizzle } from "drizzle-orm/postgres-js";
import postgres from "postgres";
import { databaseUrl, type Env } from "../types";
import * as schema from "./schema";

export type Db = ReturnType<typeof createDb>;

/**
 * Workers-safe Postgres client: one connection per isolate, no prepared
 * statements (required by most serverless Postgres poolers), TLS required
 * for remote databases. For production pooling, Cloudflare Hyperdrive is
 * the recommended upgrade (see wrangler.toml / README).
 */
export function createDb(env: Env) {
  const url = databaseUrl(env);
  if (!url) {
    throw new Error(
      "DATABASE_URL (or POSTGRES_URL) is not configured. Set it in .dev.vars locally or via `wrangler secret put DATABASE_URL`.",
    );
  }
  const isLocal = /localhost|127\.0\.0\.1/.test(url);
  // Workers' TLS stack cannot provide the certificate hash that
  // channel_binding=require needs (Neon URLs include it), which fails
  // every query with CHANNEL_BINDING_REQUIRED. TLS stays required via
  // the ssl option below; only the binding parameter is dropped.
  let connectionUrl = url;
  try {
    const parsed = new URL(url);
    parsed.searchParams.delete("channel_binding");
    connectionUrl = parsed.toString();
  } catch {
    connectionUrl = url.replace(/([?&])channel_binding=[^&]*&?/i, "$1");
  }
  const client = postgres(connectionUrl, {
    max: 1,
    prepare: false,
    ssl: isLocal ? false : "require",
    connect_timeout: 10,
    idle_timeout: 20,
  });
  return drizzle(client, { schema });
}
